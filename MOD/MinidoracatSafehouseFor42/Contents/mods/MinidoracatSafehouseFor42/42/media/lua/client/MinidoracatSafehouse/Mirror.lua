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
-- ConnectPacket.java:38-42），清單到了指紋就對得上。缺號＝已經知道漏了，直接送整份。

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
M.TIMEOUT_MS = 10000       -- 這麼久沒回覆就不再等（同 Client.TIMEOUT_MS）
M.tombs = M.tombs or {}    -- claimId → tombstone 到期時間
M.ftombs = M.ftombs or {}  -- 原版屋（foreignRemove）"x,y,w,h|owner" → { exp, x, y, w, h, owner }
M.rejects = M.rejects or 0   -- 指紋連續被拒幾次
M.gap = M.gap or false       -- remove 序號缺號，還沒送整份
M.purging = false

-- 本地 SafeHouse 清單（SafeHouse.getSafehouseList SafeHouse.java:652、getOwner :656）
local function localHouses()
    return MSH.toArray(SafeHouse.getSafehouseList())
end

-- 先收集再逐一移除（native2-mp removeOwned）。客戶端 removeSafeHouse 會同步觸發 OnSafehousesChanged
-- （SafeHouse.java:306-320），purging 旗標擋掉自己觸發的巢狀事件。
local function removeWhere(match, arg)
    local hit = {}
    for _, h in ipairs(localHouses()) do
        if match(h, arg) then hit[#hit + 1] = h end
    end
    if #hit == 0 then return 0 end
    M.purging = true
    local ok, err = pcall(function()
        for _, h in ipairs(hit) do SafeHouse.removeSafeHouse(h) end
    end)
    M.purging = false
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

-- remove delta 序號：每次伺服器 boot（含熱重載）一組；換 bootId 就重設基準，同一 boot 有缺號就排校正
local function track(bootId, seq)
    if type(bootId) ~= "string" or not MSH.isInt(seq) then return end
    if bootId ~= M.bootId then
        M.bootId, M.seq = bootId, seq
        return
    end
    if seq > M.seq + 1 then M.want, M.gap = true, true end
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

-- 校正結果：full＝指紋不同，間隔滿了再送一次；其餘照 remove 清單移除（同樣留 tombstone），序號基準換成伺服器回覆當下的值
function M.onCalibrated(res)
    local now = getTimestampMs()
    M.busy, M.doneAt = false, now
    if res.ok ~= true then return end
    if res.full == true then
        M.rejects, M.want = M.rejects + 1, true
        return
    end
    if type(res.remove) ~= "table" then return end
    M.rejects = 0
    for _, id in ipairs(res.remove) do
        if MSH.isInt(id) then removeWithTomb(id, now) end
    end
    if type(res.bootId) == "string" and MSH.isInt(res.seq) then
        if res.bootId ~= M.bootId or M.seq == nil or res.seq > M.seq then M.bootId, M.seq = res.bootId, res.seq end
    end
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
    elseif command == "result" and args.command == "calibrate" then
        M.onCalibrated(args)
    elseif command == "sandboxSync" then
        M.onSandboxSync(args)
    elseif command == "zonesSync" then
        MSH.Client.takeZones(args)
    end
end

-- 晚到的舊 SafehouseSync 把已移除的屋加回來時（SafehouseSyncPacket.java:99 觸發）：tombstone 期間再移除；過期的丟掉
function M.onSafehousesChanged()
    if M.purging then return end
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
local function localSum()
    local sum = { n = 0, a = 0, b = 0 }
    for _, h in ipairs(localHouses()) do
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

-- 送校正（指紋或整份，見檔頭）；查詢不帶 requestId：晚到的回覆照樣處理。
-- sendClientCommand(player, ...)（LuaManager.java:8872-8887）、getSpecificPlayer（:4184）
function M.calibrate(now)
    local player = getSpecificPlayer(0)
    if player == nil then return false end
    local payload = { protocol = MSH.PROTOCOL }
    local full = M.gap or M.rejects >= 2
    if not full then
        local sum = localSum()
        full = M.rejects == 1 and MSH.sameSum(sum, M.sum)
        M.sum = sum
    end
    if full then
        payload.houses = localMarked()
        M.gap, M.rejects = false, 0
    else
        payload.sum = M.sum
    end
    if M.bootId ~= nil then payload.bootId = M.bootId end
    sendClientCommand(player, MSH.MODULE, "calibrate", payload)
    M.sentAt, M.want, M.busy = now, false, true
    return true
end

-- 一次性：OnGameStart 只掛它；第一行先移除自己再送（pitfalls.md 同條的固定形狀）
local function firstTick()
    Events.OnTick.Remove(firstTick)
    M.started = true
    M.calibrate(getTimestampMs())
end

function M.onGameStart()
    Events.OnTick.Add(firstTick)
end

-- 常駐：每 10 分鐘、seq 缺號、首次因沒有玩家沒送成時補送。同時一筆，上一筆回覆（或 10 秒沒回覆）之後滿 RETRY_MS 才送
-- 下一筆（從回覆算，同 Client.refreshSlots：伺服器卡頓時從送出算，第二筆可能在冷卻內到、被丟）
function M.onTick()
    if not M.started then return end
    local now = getTimestampMs()
    if M.sentAt == nil or now - M.sentAt >= M.PERIOD_MS then M.want = true end
    if M.busy and now - M.sentAt >= M.TIMEOUT_MS then M.busy, M.doneAt = false, M.sentAt + M.TIMEOUT_MS end
    if M.want and not M.busy and (M.doneAt == nil or now - M.doneAt >= M.RETRY_MS) then M.calibrate(now) end
end

if first then
    Events.OnServerCommand.Add(function(module, command, args) MSH.Mirror.onServerCommand(module, command, args) end)
    Events.OnSafehousesChanged.Add(function() MSH.Mirror.onSafehousesChanged() end)
    Events.OnGameStart.Add(function() MSH.Mirror.onGameStart() end)
    Events.OnTick.Add(function() MSH.Mirror.onTick() end)
end
