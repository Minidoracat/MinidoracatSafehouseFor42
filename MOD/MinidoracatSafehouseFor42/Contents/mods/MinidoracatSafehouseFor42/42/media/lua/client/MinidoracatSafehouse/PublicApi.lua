-- MinidoracatSafehouse/PublicApi.lua：給其他 MOD 用的客戶端公開 API（MinidoracatSafehouse.v1）。對外契約：docs/public-api.md。
--   v1 = { API_MAJOR = 1, API_REVISION = 2, CAPABILITIES = { ownerName = true, denies = true }, BITS, ownerName, denies }
--   ownerName(owner)：owner 是原生 SafeHouse:getOwner() 的字串；managed（@MSH:<claimId>）回真正屋主帳號名，
--     資料還沒到或不是 managed 回 nil。不配置 table、不丟錯、當下不送封包，每幀呼叫也可以（查本機快取）。
--   denies(player, x, y, z, bit[, opts])：和伺服器同簽名，只給游標預覽這類提示用（本機的原生清單＋自己的安全屋清單，
--     MSH.Client.bitsAt）；不寫稽核、不推通知，opts 不影響結果。伺服器的 v1.denies（Permissions.lua）才是防線。
-- 資料來源：伺服器查詢 owners（Claims.lua），全服的「編號 → 屋主」一包，每間十幾到三十幾 bytes。2026-12-22 以前是
--   ModData.request 整份 registry，384 間約 481 KB，只用到屋主。
-- 節流：同時最多一個 request。沒看過的 owner 查不到時，兩次 request 至少隔 30 秒；回覆後仍查不到的記成「已知查不到」，
--   只在原生安全屋清單變動（OnSafehousesChanged，SafeHouse.java:81、318、SafehouseSyncPacket.java:99）之後才再確認，
--   而且只為了更新（已知查不到、已命中的屋主可能換人）的 request 至少隔 5 分鐘：清單一直在變時（例：成員同步被干擾，
--   每輪收斂廣播）每個客戶端最多 5 分鐘抓一次。只有送出當下要的 owner 才會被回覆判成查不到（回覆可能比新屋的
--   原生同步晚到）。進場不主動抓，第一次查不到才抓。查詢只登記要什麼，一律由 OnTick 送：OnGameStart 時送會走錯路徑
--   （pitfalls.md「MP client 不可在 OnGameStart 直接送」），而且地面範圍只在重算時查一次，沒人再查的話被節流擋下的
--   新屋會一直分不出類（sh-rel-ranges-1013a：同陣營的第二間 29 秒後仍沒畫）。

if not isClient() then return end

require "MinidoracatSafehouse/Contract"
require "MinidoracatSafehouse/Client"

local MSH = MinidoracatSafehouse
local first = MSH.PublicApi == nil
local P = MSH.PublicApi or {}
MSH.PublicApi = P

P.INTERVAL_MS = 30000          -- 沒看過的 owner 查不到：兩次 request 至少間隔
P.REFRESH_MS = 300000          -- 清單變過、只為了更新，或連兩次沒要到：兩次 request 至少間隔
P.TIMEOUT_MS = 60000           -- 等回覆多久：全服名單比一般查詢大，慢的網路 10 秒不一定到
P.COOLDOWN_MS = 5500           -- 伺服器冷卻 5 秒（Claims.lua），從上一筆回覆算，太快會被丟、沒有回覆
P.names = P.names or {}        -- "@MSH:<id>" → 屋主帳號名（最近一次回覆的內容）
P.missing = P.missing or {}    -- 回覆後仍查不到的 owner 字串
P.wanted = P.wanted or {}      -- 查不到、還沒送出 request 的 owner 字串
P.hasWanted = P.hasWanted or false   -- wanted 裡有東西（Kahlua 沒有 next，用旗標）
P.asked = P.asked or {}        -- 送出中的 request 要的 owner 字串（回覆只判這些）
P.sentAt = P.sentAt or nil     -- 上次送出 request 的時間
P.inflight = P.inflight or false
P.stale = P.stale or false     -- 上次送出之後原生清單變過
P.refresh = P.refresh or false   -- 清單變過之後有人查過：要更新
P.fails = P.fails or 0         -- 連續幾次沒要到
P.rev = P.rev or 0             -- 每收到一次回覆加 1：存了屋主名的畫面（Entry 原版安全屋清單的列）照它重組

-- 送出 request（節流在 tick 判斷）。還沒有玩家：Client.send 回 nil，下一個 tick 再試
function P.request(now)
    local rid = MSH.Client.send("owners", {}, function(res) MSH.PublicApi.onReply(res) end, { timeoutMs = P.TIMEOUT_MS })
    if rid == nil then return end
    P.sentAt, P.inflight, P.stale, P.refresh = now, true, false, false
    P.asked, P.wanted, P.hasWanted = P.wanted, {}, false
end

-- 每幀可呼叫：命中且清單沒變只做一次查表；其餘路徑不建 table、不切字串（string.find 只回位置）
function P.ownerName(owner)
    if type(owner) ~= "string" then return nil end
    local name = P.names[owner]
    if name == nil then
        if string.find(owner, "^@MSH:%d+$") == nil then return nil end
        if not P.missing[owner] then
            if not P.asked[owner] then P.wanted[owner], P.hasWanted = true, true end
            return nil
        end
    end
    if P.stale then P.refresh = true end
    return name
end

-- OnTick：沒有要查的只比旗標；沒有進行中、距上次送出滿間隔、距上次回覆滿冷卻才送。連兩次沒要到就改成 5 分鐘一次：
-- 身分不符（Server.lua unverified 不回）之類一直要不到的情況，不要整場每 30 秒送一次
function P.tick()
    if P.inflight or not (P.hasWanted or P.refresh) then return end
    local now = getTimestampMs()
    if P.sentAt ~= nil and now - P.sentAt < (P.hasWanted and P.fails < 2 and P.INTERVAL_MS or P.REFRESH_MS) then return end
    if P.doneAt == nil or now - P.doneAt >= P.COOLDOWN_MS then P.request(now) end
end

-- 回覆（Client.send 的 cb；TIMEOUT_MS 沒回覆是 NO_REPLY）。成功整份換新（放棄的屋不再留名字）；
-- 失敗留著舊名字，這次要的放回去、照節流再送
function P.onReply(res)
    local asked = P.asked
    P.inflight, P.asked, P.doneAt = false, {}, getTimestampMs()
    if res.ok ~= true or type(res.owners) ~= "table" then
        P.refresh, P.fails = true, P.fails + 1
        for owner in pairs(asked) do P.wanted[owner], P.hasWanted = true, true end
        return
    end
    local names = {}
    for id, owner in pairs(res.owners) do
        if MSH.isInt(id) and type(owner) == "string" and owner ~= "" then names[MSH.marker(id)] = owner end
    end
    P.names, P.rev, P.fails = names, P.rev + 1, 0
    for owner in pairs(asked) do
        if names[owner] == nil then P.missing[owner] = true end
    end
    -- 送出後才查的，這份已經有的就不必再送一次
    local wanted = P.wanted
    P.wanted, P.hasWanted = {}, false
    for owner in pairs(wanted) do
        if names[owner] == nil then P.wanted[owner], P.hasWanted = true, true end
    end
    MSH.Client.emit("owners", nil)
end

-- 原生清單變了（新建、放棄、重建、管理員重新綁定）：已知查不到的可能有了、已命中的屋主可能換人，下次查詢時更新
function P.onSafehousesChanged()
    P.stale = true
end

-- 客戶端 denies：判斷同伺服器的 P.deniesAt（managed 範圍裡缺這個位元＝拒絕）。只有 0 號玩家有安全屋清單（Client.lua），
-- 分割畫面第 2–4 位玩家在 managed 範圍裡一律拒絕，和伺服器（沒有 principal）一樣。
function P.denies(player, x, y, z, bit, opts)
    if not MSH.apiArgsOk(player, x, y, z, bit, opts) then return true, MSH.CODE.BAD_ARGS end
    local CL = MSH.Client
    if CL == nil then return false end
    local bits = CL.bitsAt(math.floor(x), math.floor(y))
    if bits == nil then return false end
    if player:getPlayerNum() ~= 0 then bits = 0 end
    if MSH.hasBit(bits, bit) then return false end
    return true, MSH.CODE.PERM_DENIED
end

local v1 = MSH.v1 or {}
MSH.v1 = v1
v1.API_MAJOR = 1
v1.API_REVISION = math.max(v1.API_REVISION or 0, 2)
v1.CAPABILITIES = v1.CAPABILITIES or {}
v1.CAPABILITIES.ownerName = true
v1.CAPABILITIES.denies = true
v1.BITS = MSH.API_BITS
v1.ownerName = P.ownerName
v1.denies = function(...) return MSH.PublicApi.denies(...) end

if first then
    -- OnSafehousesChanged：LuaEventManager.java:775；OnTick：:593
    Events.OnSafehousesChanged.Add(function() MSH.PublicApi.onSafehousesChanged() end)
    Events.OnTick.Add(function() MSH.PublicApi.tick() end)
end
