-- MinidoracatSafehouse/Mirror.lua：客戶端原生安全屋 mirror 的 remove 與校正、沙盒同步、禁建區推送（zonesSync 交給
-- Client.takeZones，和 zones 查詢的回覆同一條路；計畫 §6.3、§7.1）。
-- upsert 走原生 SafehouseSync（伺服器 kickUserFromSafehouse 觸發），不需要這裡處理；原生沒有 remove 廣播，
-- 伺服器送自訂 nativeRemove。只移除 owner 恰好等於 @MSH:<claimId> 的本地物件：SafehouseSync（RELIABLE 非 ORDERED）
-- 和自訂指令沒有順序保證，同 rect 可能已是新 claim，所以不比 rect；永不清空整份清單。foreign 在伺服器送 foreignRemove 時
-- 移除範圍與屋主都相同的那間：管理員釋出原版屋（Foreign.lua），以及伺服器換回屋主的塊（Lifecycle.sendReclaimed；
-- 留著的塊隨後由屋主是標記的 SafehouseSync 加回）。
-- 晚到的舊 SafehouseSync 會把屋加回來（SafehouseSyncPacket.java:87-89）：每個 remove 保留 60 秒 tombstone，
-- 期間 OnSafehousesChanged 再移除；之後靠校正兜底（native2-mp 2026-10-10 實測）。
-- 校正：首次在 OnGameStart 掛的一次性 OnTick（OnGameStart 當下送會走錯路徑，pitfalls.md「MP client 不可在
-- OnGameStart 直接送 sendClientCommand」）、之後每 10 分鐘、remove seq 有缺號時。
-- 平常只送指紋（Contract addToSum），伺服器說不同（full）才送整份：間隔滿了重算，指紋和被拒的那份一樣、或連拒兩次就送整份，
-- 變了就再比一次。原因：網路慢時第一個 tick 登入那份清單還沒到（伺服器先讓玩家進場才送 MetaDataPacket，
-- ConnectPacket.java:38-42），清單到了指紋就對得上。缺號＝已經知道漏了，直接送整份。沒回覆或被拒就再送一次同樣的，
-- 再失敗才等下一輪；整份也回覆了就結束這一輪，不追到指紋相同（客戶端多一塊時伺服器不會叫它移除，指紋永遠不同）。

if not isClient() then return end

require "MinidoracatSafehouse/Contract"
require "MinidoracatSafehouse/Settings"
require "MinidoracatSafehouse/Client"

local MSH = MinidoracatSafehouse
local first = MSH.Mirror == nil
local M = MSH.Mirror or {}
MSH.Mirror = M

M.TOMB_MS = 60000
M.PERIOD_MS = 600000
M.RETRY_MS = 5500          -- 伺服器校正 cooldown 5 秒（Calibrate.lua），太快重送會被丟、沒有回覆；從上一筆回覆算
M.tombs = M.tombs or {}    -- claimId → tombstone 到期時間
M.ftombs = M.ftombs or {}  -- 原版屋（foreignRemove）"x,y,w,h|owner" → { exp, x, y, w, h, owner }
M.rejects = M.rejects or 0   -- 指紋連續被拒幾次
M.full = M.full or false     -- 下一筆直接送整份（remove 序號缺號，或整份沒回覆）
M.retried = M.retried or false   -- 這一輪沒回覆的補送用過了
M.purging = false

-- 本地 SafeHouse 清單（SafeHouse.getSafehouseList SafeHouse.java:652、getOwner :656）
local function localHouses()
    return MSH.toArray(SafeHouse.getSafehouseList())
end

-- 記住清單現在的樣子（間數與第一間是哪個物件）；changed＝之後被換過、還沒處理（登入那份清單沒有事件，見 onTick）
local function snap()
    local l = SafeHouse.getSafehouseList()
    M.size = l:size()
    M.head = M.size > 0 and l:get(0) or nil
end

local function changed()
    local l = SafeHouse.getSafehouseList()
    local size = l:size()
    return size ~= M.size or (size > 0 and l:get(0) ~= M.head)
end

-- 先收集再逐一移除（native2-mp removeOwned）。客戶端 removeSafeHouse 會同步觸發 OnSafehousesChanged
-- （SafeHouse.java:306-320），purging 旗標擋掉自己觸發的巢狀事件。
local function removeWhere(match, arg)
    local hit = {}
    for _, h in ipairs(localHouses()) do
        if match(h, arg) then hit[#hit + 1] = h end
    end
    if #hit == 0 then return 0 end
    local pending = changed()   -- 清單剛被換掉、還沒處理：移除完不記新樣子，留給 onTick 補觸發
    M.purging = true
    local ok, err = pcall(function()
        for _, h in ipairs(hit) do SafeHouse.removeSafeHouse(h) end
    end)
    M.purging = false
    if not pending then snap() end
    if not ok then MSH.log("mirror remove failed: " .. tostring(err)) end
    return #hit
end

local function ownedBy(h, owner) return h:getOwner() == owner end

-- 原版屋：範圍與屋主都相同。不比建立時間：SafehouseSync 不帶它（SafehouseSyncPacket.java:43-83），客戶端那份是本機建立時間
local function sameForeign(h, t)
    return h:getOwner() == t.owner and h:getX() == t.x and h:getY() == t.y and h:getW() == t.w and h:getH() == t.h
end

local function removeOwned(claimId) return removeWhere(ownedBy, MSH.marker(claimId)) end

local function removeWithTomb(claimId, now)
    M.tombs[claimId] = now + M.TOMB_MS
    removeOwned(claimId)
end

-- remove delta 序號：每次伺服器 boot（含熱重載）一組。換 bootId 就重設基準、回 false；bootId 是開機當下的毫秒（Native.lua，
-- 都是 13 位，字串直接比大小），比基準舊的是晚到的封包，不把基準換回去
local function sameBoot(bootId, seq)
    if type(bootId) ~= "string" or not MSH.isInt(seq) then return false end
    if bootId == M.bootId then return true end
    if M.bootId == nil or bootId > M.bootId then M.bootId, M.seq = bootId, seq end
    return false
end

-- 同一 boot 有缺號就排校正
local function track(bootId, seq)
    if not sameBoot(bootId, seq) then return end
    if seq > M.seq + 1 then M.want, M.full, M.retried = true, true, false end
    if seq > M.seq then M.seq = seq end
end

function M.onNativeRemove(args)
    if not MSH.isInt(args.claimId) then return end
    removeWithTomb(args.claimId, getTimestampMs())
    track(args.bootId, args.seq)
end

-- 管理員面板釋出原版屋（伺服器 Foreign.lua）與伺服器換回屋主的塊（留著的塊隨後由屋主是標記的同步加回）：
-- 同 nativeRemove 留 TOMB_MS 的 tombstone（晚到的舊 SafehouseSync 會加回來）
-- ponytail: 同步不帶建立時間，60 秒內同屋主在同範圍又建一間時，這個客戶端也會把新屋拿掉（伺服器照留，重新登入或下次同步
-- 那間時回來；PlayerSafehouse 關著，只有管理員或其他 MOD 建得出來）。真的發生再讓校正請求也回 foreign 的指紋
function M.onForeignRemove(args)
    if not (MSH.isInt(args.x) and MSH.isInt(args.y) and MSH.isInt(args.w) and MSH.isInt(args.h)
        and type(args.owner) == "string") then return end
    local t = { exp = getTimestampMs() + M.TOMB_MS, x = args.x, y = args.y, w = args.w, h = args.h, owner = args.owner }
    M.ftombs[args.x .. "," .. args.y .. "," .. args.w .. "," .. args.h .. "|" .. args.owner] = t
    removeWhere(sameForeign, t)
end

-- 校正結果（Client.send 的 cb，沒回覆是 NO_REPLY；whole＝送的是整份，sum＝那一筆的指紋）。full＝指紋不同，間隔滿了再送一次；
-- 其餘照 remove 清單移除（同樣留 tombstone；claimId 不重用，晚到的也還對），序號基準換成伺服器回覆當下的值
function M.onCalibrated(res, whole, sum)
    local now = getTimestampMs()
    M.busy, M.doneAt = false, now
    if res.ok ~= true then
        -- 等回覆時又排了一筆（缺號）：本來就會送，不用掉它自己的補送
        if not M.want and not M.retried then M.retried, M.want, M.full = true, true, whole end
        return
    end
    M.retried = false
    if res.full == true then
        M.rejects, M.want, M.refused = M.rejects + 1, true, sum
        return
    end
    if type(res.remove) ~= "table" then return end
    M.rejects = 0
    for _, id in ipairs(res.remove) do
        if MSH.isInt(id) then removeWithTomb(id, now) end
    end
    if sameBoot(res.bootId, res.seq) and res.seq > M.seq then M.seq = res.seq end
end

local function typeOk(o, v)
    if o.type == "bool" then return type(v) == "boolean" end
    if o.type == "string" then return type(v) == "string" end
    if o.type == "double" then return MSH.isFinite(v) end
    return MSH.isInt(v)
end

-- 伺服器存好沙盒後的快照：本機 SandboxOptions 跟著改再投影到 SandboxVars，否則原版沙盒 UI 存檔會把舊值整份送回
-- （GameServer.java:1732-1746；VM MinidoracatVehicleManager_Client.lua:123-135 同法）。
-- 只收 Settings 認得、型別相符的鍵（set 遇到未知選項名會丟例外，SandboxOptions.java:568-578；toLua :279-285）
function M.onSandboxSync(args)
    local opts, any = getSandboxOptions(), false   -- LuaManager.java:5836
    for k, v in pairs(args) do
        local o = type(k) == "string" and MSH.Settings.BY_KEY[k] or nil
        if o ~= nil and typeOk(o, v) then
            local ok, err = pcall(function() opts:set(MSH.Settings.optionName(k), v) end)
            if ok then any = true else MSH.log("sandboxSync " .. k .. " failed: " .. tostring(err)) end
        end
    end
    if any then
        opts:toLua()
        MSH.Client.emit("sandbox")   -- 地面範圍、管理視窗照新的開放範圍重畫
    end
end

-- OnServerCommand（GameClient.java:993）
function M.onServerCommand(module, command, args)
    if module ~= MSH.MODULE or type(args) ~= "table" then return end
    if command == "nativeRemove" then
        M.onNativeRemove(args)
    elseif command == "foreignRemove" then
        M.onForeignRemove(args)
    elseif command == "sandboxSync" then
        M.onSandboxSync(args)
    elseif command == "zonesSync" then
        MSH.Client.takeZones(args)
    end
end

-- 晚到的舊 SafehouseSync 把已移除的屋加回來時（SafehouseSyncPacket.java:99 觸發）：tombstone 期間再移除；過期的丟掉
function M.onSafehousesChanged()
    if M.purging then return end
    snap()
    local now = getTimestampMs()
    local expired, live = {}, {}
    for id, exp in pairs(M.tombs) do
        if now >= exp then expired[#expired + 1] = id else live[#live + 1] = id end
    end
    for _, id in ipairs(expired) do M.tombs[id] = nil end
    for _, id in ipairs(live) do removeOwned(id) end
    local gone, back = {}, {}
    for key, t in pairs(M.ftombs) do
        if now >= t.exp then gone[#gone + 1] = key else back[#back + 1] = t end
    end
    for _, key in ipairs(gone) do M.ftombs[key] = nil end
    for _, t in ipairs(back) do removeWhere(sameForeign, t) end
end

-- 本地 owner 是標記的原生安全屋：指紋，與整份（最多 CALIBRATE_MAX 筆）
function M.localSum()
    local sum, l = { n = 0, a = 0, b = 0 }, SafeHouse.getSafehouseList()
    for i = 0, l:size() - 1 do
        local h = l:get(i)
        local id = MSH.claimIdOf(h:getOwner())
        if id ~= nil then MSH.addToSum(sum, id, h:getX(), h:getY(), h:getW(), h:getH()) end
    end
    return sum
end

local function localMarked()
    local houses = {}
    for _, h in ipairs(localHouses()) do
        local id = MSH.claimIdOf(h:getOwner())
        if id ~= nil and #houses < MSH.LIMIT.CALIBRATE_MAX then
            houses[#houses + 1] = { claimId = id, x = h:getX(), y = h:getY(), w = h:getW(), h = h:getH() }
        end
    end
    return houses
end

-- 送校正（指紋或整份，見檔頭；塊數超過整份的上限時指紋送不過伺服器的檢查，也送整份）。沒有玩家（進場前、重生中）就等
-- 下一個 tick，先看再算指紋
function M.calibrate(now)
    if getSpecificPlayer(0) == nil then return false end
    local sum = M.localSum()
    local whole = M.full or M.rejects >= 2 or sum.n > MSH.LIMIT.CALIBRATE_MAX
        or (M.rejects == 1 and MSH.sameSum(sum, M.refused))
    local payload = { bootId = M.bootId }
    if whole then payload.houses = localMarked() else payload.sum = sum end
    local rid = MSH.Client.send("calibrate", payload, function(res) MSH.Mirror.onCalibrated(res, whole, sum) end, nil)
    if rid == nil then return false end
    M.sentAt, M.want, M.busy = now, false, true
    if whole then M.full, M.rejects = false, 0 end
    return true
end

-- 一次性：OnGameStart 只掛它；第一行先移除自己再送（pitfalls.md 同條的固定形狀）
local function firstTick()
    Events.OnTick.Remove(firstTick)
    M.started = true
    M.onSafehousesChanged()   -- 進場前清單就可能換過：先套一次 tombstone、記住樣子（其他檔這時都還沒算過，不必補事件）
    M.calibrate(getTimestampMs())
end

function M.onGameStart()
    Events.OnTick.Add(firstTick)
end

-- 常駐：每 10 分鐘、seq 缺號、首次因沒有玩家沒送成時補送。同時一筆，上一筆回覆（或 10 秒沒回覆）之後滿 RETRY_MS 才送
-- 下一筆（從回覆算，同 Client.refreshSlots：伺服器卡頓時從送出算，第二筆可能在冷卻內到、被丟）
-- 登入那份清單整批換掉時引擎不觸發 OnSafehousesChanged（MetaDataPacket.java:71-77），網路慢時它在進場後才到：看到清單
-- 不同就補觸發一次，本檔的 tombstone、地面範圍、屋主名與原版安全屋清單才會跟著更新
function M.onTick()
    if not M.started then return end
    if changed() then triggerEvent("OnSafehousesChanged") end
    local now = getTimestampMs()
    if M.sentAt == nil or now - M.sentAt >= M.PERIOD_MS then M.want, M.retried, M.rejects = true, false, 0 end
    if M.want and not M.busy and (M.doneAt == nil or now - M.doneAt >= M.RETRY_MS) then M.calibrate(now) end
end

if first then
    Events.OnServerCommand.Add(function(module, command, args) MSH.Mirror.onServerCommand(module, command, args) end)
    Events.OnSafehousesChanged.Add(function() MSH.Mirror.onSafehousesChanged() end)
    Events.OnGameStart.Add(function() MSH.Mirror.onGameStart() end)
    Events.OnTick.Add(function() MSH.Mirror.onTick() end)
end
