-- MinidoracatSafehouse/Native.lua：原生 SafeHouse 的轉接層（計畫 §2.1、§2.3、§4.4、§6.3）。
-- 原生安全屋是保護用的原件；owner 固定 @MSH:<claimId>，真實玩家都放 players。一間有幾塊範圍就有幾個原生，
-- 共用同一個標記與名單（使用者 2026-10-11 裁定多塊）。
-- 不呼叫 SafeHouse.intersects（逐格 getOrCreateGridSquare，SafeHouse.java:805-815）；重疊一律用矩形比對。

if isClient() then return end

require "MinidoracatSafehouse/Contract"
require "MinidoracatSafehouse/Settings"
require "MinidoracatSafehouse/Audit"

local MSH = MinidoracatSafehouse
local N = MSH.Native or {}
MSH.Native = N

local Rect = MSH.Rect

-- 每次載入（含 /reloadlua）都算新的 boot：客戶端靠 bootId＋seq 判斷 remove delta 有沒有漏（§6.3）
N.bootId = tostring(getTimestampMs())
N.seq = 0

function N.list()
    return MSH.toArray(SafeHouse.getSafehouseList())
end

function N.rectOf(house)
    return { x = house:getX(), y = house:getY(), w = house:getW(), h = house:getH() }
end

function N.rectKey(r)
    return r.x .. "," .. r.y .. "," .. r.w .. "," .. r.h
end

-- 名單（不含 owner 本身；restart 後 load() 會把 owner 也放進 players，§2.1）
function N.players(house)
    local out, owner = {}, house:getOwner()
    local l = house:getPlayers()
    for i = 0, l:size() - 1 do
        local u = tostring(l:get(i))
        if u ~= owner then out[#out + 1] = u end
    end
    return out
end

-- 掃一次原生清單建索引：每輪 reconcile 與每次建立各掃一次（§6.2）
-- entry = { house, rect, owner, claimId（owner 是標記時）, onlineId }
-- 每次呼叫都重讀每個原生的 owner、範圍與 onlineId（setX／setOwner 等都是 Lua 叫得到的，SafeHouse.java:600-627），
-- 全部和上次的索引相同就回同一個 idx：收斂每 SWEEP_MS 一輪，常態沒有變動，不必每輪重配 table、組 rectKey、解析標記。
-- 清單本身（哪些物件、什麼順序）和建索引時存的 Java 複本 idx.snap 比 ArrayList.equals：一次引擎呼叫走完整份
-- （SafeHouse 沒有覆寫 equals，比的是同一個物件，SafeHouse.java／Invite.java），不必逐個 list:get(i)。
-- 呼叫端只讀 idx 與 entry、不改它們（改了，下一個拿到同一份的呼叫端就看到改過的）。
N.indexCache = nil

local function unchanged(idx, list)
    if idx == nil or not list:equals(idx.snap) then return false end
    local all = idx.all
    for i = 1, #all do
        local e = all[i]
        local house, r = e.house, e.rect
        if e.owner ~= house:getOwner() or e.onlineId ~= house:getOnlineID()
            or r.x ~= house:getX() or r.y ~= house:getY() or r.w ~= house:getW() or r.h ~= house:getH() then
            return false
        end
    end
    return true
end

function N.index()
    local list = SafeHouse.getSafehouseList()   -- SafeHouse.java:652-654（live ArrayList）
    if unchanged(N.indexCache, list) then return N.indexCache end
    local n = list:size()
    local idx = { all = {}, byClaim = {}, byRect = {}, foreign = {}, onlineIds = {}, count = 0, snap = ArrayList.new() }
    idx.snap:addAll(list)
    for i = 0, n - 1 do
        local house = list:get(i)
        local owner = house:getOwner()
        local e = { house = house, rect = N.rectOf(house), owner = owner, claimId = MSH.claimIdOf(owner),
            onlineId = house:getOnlineID() }
        idx.count = idx.count + 1
        idx.all[#idx.all + 1] = e
        idx.onlineIds[e.onlineId] = (idx.onlineIds[e.onlineId] or 0) + 1
        local key = N.rectKey(e.rect)
        local same = idx.byRect[key] or {}
        same[#same + 1] = e
        idx.byRect[key] = same
        if e.claimId then
            local l = idx.byClaim[e.claimId] or {}
            l[#l + 1] = e
            idx.byClaim[e.claimId] = l
        else
            idx.foreign[#idx.foreign + 1] = e
        end
    end
    N.indexCache = idx
    return idx
end

-- 全部標記原生的指紋（Calibrate.lua 拿來和客戶端的比）；存在索引上，清單沒變就不重算
function N.mirrorSum()
    local idx = N.index()
    if idx.sum == nil then
        local sum = { n = 0, a = 0, b = 0 }
        for _, e in ipairs(idx.all) do
            local r = e.rect
            if e.claimId then MSH.addToSum(sum, e.claimId, r.x, r.y, r.w, r.h) end
        end
        idx.sum = sum
    end
    return idx.sum
end

-- 與 rect（往外擴 gap）相交的原生安全屋；skip(e) 回 true 的略過
function N.overlapping(idx, rect, gap, skip)
    local out = {}
    for _, e in ipairs(idx.all) do
        if not (skip and skip(e)) and Rect.overlaps(rect, e.rect, gap) then out[#out + 1] = e end
    end
    return out
end

-- 陣營分享的 Faction 物件快取（§4.3）：claimId → 上次確認有效的 live Faction，只在記憶體。
-- 照 VM R.factionRefs（MinidoracatVehicleManager_OwnershipSystem.lua:37-38,836）：同一進程內同名陣營重建是新物件，視為不同陣營。
N.factionRefs = N.factionRefs or {}

-- 陣營分享綁定的陣營（§6.5；照 VM boundFaction／factionAllows，OwnershipSystem.lua:779-787,829-838）。
-- 回 f（有效）或 nil, reason：GONE（不存在、改名、同進程同名重建）、LEADER_CHANGED、OWNER_LEFT；
-- 沒有 GRANTED 的分享回 nil, nil。全服開關不在這裡看（關掉只是不投影，見 factionMembers）。
-- Faction.getFaction：characters/Faction.java:140；getOwner :281；isOwner :150；isMember :154
function N.faction(rec)
    local fs = rec.factionShare
    if type(fs) ~= "table" or fs.state ~= "GRANTED" then return nil, nil end
    local f = type(fs.name) == "string" and Faction.getFaction(fs.name) or nil
    local ref = N.factionRefs[rec.claimId]
    if f == nil or (ref ~= nil and ref ~= f) then return nil, "GONE" end
    if f:getOwner() ~= fs.leader then return nil, "LEADER_CHANGED" end
    if type(rec.owner) ~= "string" or not (f:isOwner(rec.owner) or f:isMember(rec.owner)) then return nil, "OWNER_LEFT" end
    N.factionRefs[rec.claimId] = f
    return f, nil
end

-- 陣營分享目前有效時的成員：領袖＋players（Faction.java:241）；分享無效或全服關閉 AllowFactionShare 回 nil。
-- 回傳的陣列只讀：每次都重讀 players，和這間上次讀到的 Java 複本 ArrayList.equals 相同（一次引擎呼叫）、領袖也相同
-- 就回上次那個陣列（收斂每輪、分享每秒都問），不同就換新的。領袖用 fs.leader：N.faction 剛確認過 f:getOwner() 等於它。
-- 快取照 claimId 放 N.members，Server 每分鐘清空。
N.members = {}

function N.factionMembers(rec)
    local f = N.faction(rec)
    if f == nil or not MSH.Settings.allowFactionShare() then return nil end
    local leader = rec.factionShare.leader
    local l = f:getPlayers()
    local c = N.members[rec.claimId]
    if c ~= nil and c.leader == leader and l:equals(c.snap) then return c.out end
    local out, seen = { leader }, { [leader] = true }
    for i = 0, l:size() - 1 do
        local u = tostring(l:get(i))
        if not seen[u] then
            seen[u] = true
            out[#out + 1] = u
        end
    end
    if rec.claimId ~= nil then
        local snap = ArrayList.new()
        snap:addAll(l)
        N.members[rec.claimId] = { leader = leader, snap = snap, out = out }
    end
    return out
end

-- 投影進原生名單、也算進 Claims.roleOf 的陣營成員：有效、分享帶 MEMBER、人數 ≤ LIMIT.FACTION_PROJECTION。
-- 超過上限整批不投影（不靜默截斷，§4.2 第 227、238 行；Claims.healthSummary 給 FACTION_TOO_LARGE）
function N.projectedMembers(rec, idx)
    local fs = rec.factionShare
    if type(fs) ~= "table" or not MSH.hasBit(fs.bits, MSH.SHARE.MEMBER) then return nil end
    local members = N.factionMembers(rec)
    if members == nil or #members > MSH.LIMIT.FACTION_PROJECTION then return nil end
    if not MSH.Registry.recoveryBlocked then return members end
    -- 唯讀期間不補人。查詢、細分權限和原生名單都只認每塊已核對且仍在陣營的成員。
    local entries = (idx or N.index()).byClaim[rec.claimId]
    if not entries or #entries ~= #rec.rects then return nil end
    local seen, allowed = {}, {}
    for _, e in ipairs(entries) do
        local part = N.pieceOf(rec, e)
        if not part or not rec.rects[part].created or seen[part] then return nil end
        seen[part] = true
    end
    for _, u in ipairs(members) do
        local present = true
        for _, e in ipairs(entries) do
            if not e.house:getPlayers():contains(u) then present = false; break end
        end
        if present then allowed[#allowed + 1] = u end
    end
    return allowed
end

-- 這筆紀錄應該在原生名單裡的人：屋主＋帶 MEMBER 的指定玩家＋投影中的陣營成員（§4.4）。
-- Reconcile、Admin 修名單、Sharing 都以它為準，所以收斂與分享同步不會一加一減。
-- 回傳陣列與同一批名字的集合（收斂與分享同步拿集合比對，不必再建一次）；兩個都只讀。
-- 上次算的結果照 claimId 留在 N.desired：每次呼叫都比對輸入（同一筆紀錄、屋主、每個 grant 的名字與位元、這次重讀的
-- 陣營投影），全部相同就回上次那兩個 table，不同就重算、換新的（不改舊的）。陣營投影每次照樣重讀
-- （N.faction 會更新 factionRefs，行為不變）。收斂每輪每間都叫，常態沒有變動。Server 每分鐘清空（放棄的不留著）。
N.desired = {}
local NO_GRANTS = {}

local function addName(out, seen, u)
    if type(u) == "string" and u ~= "" and not seen[u] then
        seen[u] = true
        out[#out + 1] = u
    end
end

-- 陣營投影沒變時 factionMembers 回同一個陣列：先比是不是同一個，不必逐個比
local function sameList(a, b)
    if a == b then return true end
    if a == nil or b == nil then return false end
    if #a ~= #b then return false end
    for i = 1, #a do
        if a[i] ~= b[i] then return false end
    end
    return true
end

local function cacheHit(c, rec, projected)
    if c == nil or c.rec ~= rec or c.owner ~= rec.owner then return false end
    local users, bits, n = c.users, c.bits, 0
    for i, g in ipairs(rec.grants or NO_GRANTS) do
        if i > c.n or g.user ~= users[i] or g.bits ~= bits[i] then return false end
        n = i
    end
    return n == c.n and sameList(projected, c.proj)
end

function N.desiredPlayers(rec, ...)
    local idx = ...
    local projected = N.projectedMembers(rec, idx)
    local c = N.desired[rec.claimId]
    if cacheHit(c, rec, projected) then return c.out, c.seen end
    local out, seen, users, bits, n = {}, {}, {}, {}, 0
    addName(out, seen, rec.owner)
    local member = MSH.SHARE.MEMBER
    for i, g in ipairs(rec.grants or NO_GRANTS) do
        users[i], bits[i], n = g.user, g.bits, i
        if MSH.hasBit(g.bits, member) then addName(out, seen, g.user) end
    end
    if projected ~= nil then
        for _, u in ipairs(projected) do addName(out, seen, u) end
    end
    if rec.claimId ~= nil then
        N.desired[rec.claimId] = { rec = rec, owner = rec.owner, n = n, users = users, bits = bits, proj = projected,
            out = out, seen = seen }
    end
    return out, seen
end

-- 這間佔掉的原生名單名字數：每塊的原生各放一份名單，登入時 MetaDataPacket 整份送（§4.2）；malformed 沒有塊
function N.nameCount(rec)
    return #N.desiredPlayers(rec) * #(rec.rects or {})
end

-- 原生是這筆紀錄的第幾塊：範圍相同、建立時間相同（每塊的 created 是能拿到最好的指紋，§4.2）；對不上回 nil
function N.pieceOf(rec, e)
    for i, p in ipairs(rec.rects or {}) do
        if Rect.equals(p, e.rect) and (p.created == nil or e.house:getDatetimeCreated() == p.created) then return i end
    end
    return nil
end

-- 依紀錄建一塊原生安全屋。addSafeHouse 本身不驗重疊（SafeHouse.java:68-85）；呼叫前由呼叫端驗完。
-- 回傳 house 或 nil, 結果碼
function N.buildPiece(rec, r)
    local ok, house = pcall(function()
        return SafeHouse.addSafeHouse(r.x, r.y, r.w, r.h, MSH.marker(rec.claimId))
    end)
    if not ok or house == nil then
        MSH.log("addSafeHouse failed for claim " .. tostring(rec.claimId) .. ": " .. tostring(house))
        return nil, MSH.CODE.NATIVE_FAILED
    end
    -- addSafeHouse 以出生區推算 location（setLocation(null)，SafeHouse.java:702-725）；推不出來就不建，
    -- 存檔要寫這個字串（§7.3 最後一條：失敗不消耗地契）
    if house:getLocation() == nil then
        SafeHouse.removeSafeHouse(house)
        return nil, MSH.CODE.NATIVE_FAILED
    end
    -- 名單與標題設失敗也拆掉，不留沒人管的標記原生
    local set, err = pcall(function()
        house:setTitle(rec.title)
        for _, u in ipairs(N.desiredPlayers(rec)) do house:addPlayer(u) end
    end)
    if not set then
        MSH.log("native setup failed for claim " .. tostring(rec.claimId) .. ": " .. tostring(err))
        SafeHouse.removeSafeHouse(house)
        return nil, MSH.CODE.NATIVE_FAILED
    end
    -- 收斂的 sentinel 基準當場跟著加：建好到下一個 tick 之間別間被刪，長度才不會剛好抵掉（Reconcile.tick）
    local Rc = MSH.Reconcile
    if Rc ~= nil and Rc.expected ~= nil then Rc.expected = Rc.expected + 1 end
    return house
end

-- 整間的每一塊都建，建好的依序放進呼叫端給的 houses（和 rec.rects 同序；中途丟錯時呼叫端照它回滾）。
-- 有一塊建不起來就把這次建好的移除、清空 houses、回 nil, 結果碼
function N.build(rec, houses)
    for i, r in ipairs(rec.rects) do
        local house, code = N.buildPiece(rec, r)
        if house == nil then
            for j = #houses, 1, -1 do
                N.remove(houses[j])
                houses[j] = nil
            end
            return nil, code
        end
        houses[i] = house
    end
    return houses
end

-- removeSafeHouse 是 void、不回報（SafeHouse.java:306-320）：移除後重掃確認真的不在了
function N.remove(house)
    SafeHouse.removeSafeHouse(house)
    for _, h in ipairs(N.list()) do
        if h == house then return false end
    end
    return true
end

-- OnServerStarted 之前沒有任何連線，getOnlinePlayers 會 NPE 並回 nil（Server.lua S.netUp）
function N.onlinePlayer(name)
    if not MSH.Srv.netUp then return nil end
    local list = getOnlinePlayers()
    for i = 0, list:size() - 1 do
        local p = list:get(i)
        if p:getUsername() == name and (MSH.claimIdOf(name) or MSH.Identity.principal(p) == name) then return p end
    end
    return nil
end

-- 原生 upsert 廣播：以 service-owner 呼叫 kickUserFromSafehouse（SafeHouse.java:832-850）。
-- 副作用只有兩個：移除 load() 殘留在 players 的標記、把冒名 @MSH:<id> 站在屋內的人傳出去（§2.3）。
function N.broadcast(house)
    -- 開服首輪（OnLoadedMapZones）還沒有人連得上：玩家登入時 MetaDataPacket 會送整份原生清單（§2.3），不必廣播；
    -- kickUserFromSafehouse 的 sendToAll 這時也會碰到 null 的 udpEngine
    if not MSH.Srv.netUp then return true end
    local owner = house:getOwner()
    if MSH.claimIdOf(owner) ~= nil and N.onlinePlayer(owner) ~= nil then
        -- 有人用 service-owner 的名字在線：身分異常，照樣廣播（會把他傳出屋外），寫 audit（§6.3）
        MSH.Audit.throttled("IMPERSONATE|" .. owner, 60000, "IDENTITY_ANOMALY",
            { actor = owner, code = "SERVICE_OWNER_ONLINE" }, getTimestampMs())
    end
    local ok, err = pcall(function() SafeHouse.kickUserFromSafehouse(house, owner) end)
    if not ok then MSH.log("broadcast failed: " .. tostring(err)) end
    return ok
end

-- 先移除名單再廣播，人在屋內就立即傳出（坐在車上的先下車）。只給 manager 撤銷與擋車保底（Vehicles.lua）用，
-- 收斂路徑不得對真實玩家呼叫（§6.2）
function N.revoke(house, username)
    local ok, err = pcall(function() SafeHouse.kickUserFromSafehouse(house, username) end)
    if not ok then MSH.log("revoke failed: " .. tostring(err)) end
    return ok
end

-- 原生沒有伺服器 Lua 可用的 remove 廣播（§2.3）：送自訂 remove delta 給全部客戶端（sendServerCommand 不帶玩家＝廣播）。
-- 客戶端照 owner 標記移除這間的全部塊（Mirror.lua）
function N.sendRemove(claimId)
    if not MSH.Srv.netUp then return end   -- 同 broadcast：開服前沒有客戶端，登入時的清單已經不含它
    N.seq = N.seq + 1
    sendServerCommand(MSH.MODULE, "nativeRemove", { claimId = claimId, bootId = N.bootId, seq = N.seq })
end
