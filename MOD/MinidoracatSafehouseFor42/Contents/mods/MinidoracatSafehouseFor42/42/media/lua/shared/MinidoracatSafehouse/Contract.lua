-- MinidoracatSafehouse/Contract.lua：伺服器與客戶端共用的常數、結果碼、矩形與輸入驗證。
-- 設計見 .omc/plans/minidoracat-safehouse-management-plan.md §4（資料模型）、§6.1（指令契約）。
-- Kahlua：不用 next／xpcall／table.sort／os.clock（verify_mod.py 靜態掃描）。

MinidoracatSafehouse = MinidoracatSafehouse or {}
local MSH = MinidoracatSafehouse

MSH.MOD_ID = "MinidoracatSafehouseFor42"
MSH.MODULE = "MinidoracatSafehouse"   -- sendClientCommand／sendServerCommand 的 module
MSH.PROTOCOL = 1                      -- 指令協定版本；不相同就拒絕（§6.1 第 1 點）
MSH.TAG = "MinidoracatSafehouse"      -- Global ModData：公開的 canonical registry（§4.2）
MSH.SCHEMA = 2                        -- registry schemaVersion（2：一間多塊，紀錄的 rect 改成 rects）
MSH.LOG_PREFIX = "[MinidoracatSafehouseFor42] "
MSH.SERVICE_PREFIX = "@MSH:"          -- managed 原生安全屋的 owner：@MSH:<claimId>（§4.2）
MSH.DEED_PREFIX = "MinidoracatSafehouse.Deed"
MSH.MAX_TIER = 8

MSH.LIMIT = {
    -- 任何等級的外框邊長與面積上限（使用者 2026-11-08 放寬：管理員可以把外框設到 150，各級預設照舊 ≤ 96）
    HARD_SIDE = 150,
    HARD_AREA = 22500,             -- 150 × 150
    -- 開著避開道路時，預檢與建立逐格讀「每塊往外擴 RoadMargin 格」的範圍，讀到沒載入的格子就是 NOT_LOADED。伺服器
    -- 載入玩家所在格前後各「客戶端區塊格數 ÷ 2 × 8」格涵蓋到的 64 × 64 載入單位（ServerMap.characterIn、CellSize）。
    -- 區塊格數照螢幕算、最多 19（IsoChunkMap.CalcChunkWidth：1920×1080 以上都是 19），伺服器夾在 12–20
    -- （GameServer.java:2836）：1280×720 以下前後各 48 格、1920×1080 以上 72 格，所以讀取寬 98／146 以內站在中間兩格之一
    -- 一定載得到。外框的門檻＝這個寬 − 2 × RoadMargin（Settings.loadSide，預設 RoadMargin 1 時 96／144）；
    -- 管理員面板、建立面板與 NOT_LOADED 的文字照它寫提醒（使用者 2026-11-08）
    LOAD_READ = 98,
    LOAD_READ_HD = 146,
    -- 協定、紀錄與容量預算接受的塊數上限＝沙盒 MaxPieces 的最大值；一間實際可以幾塊看 MaxPieces（預設 4，
    -- 使用者 2026-10-12：管理員可調高）。調低後已建好的照樣合法，所以紀錄與收斂只看這個硬上限
    MAX_PIECES = 8,
    MAX_CLAIMS = 384,              -- 全服 managed／legacy（released 以外）筆數上限（作者 2026-12-22，issue #3：256 → 384）
    TOMBSTONE_SOFT = 1024,         -- released tombstone 軟上限
    TOMBSTONE_GC_MS = 30 * 24 * 3600 * 1000,
    -- registry 序列化大小上限（估算值）。本 MOD 的客戶端不抓整份（屋主名用 owners 查詢），但任何客戶端都能 ModData.request，
    -- 那時整份放進一個封包，連線緩衝固定 1,000,000 bytes（UdpConnection.java:43）。不算分享名單，384 間每間 8 塊
    -- ＋1,024 筆 8 塊的 tombstone 最壞約 802 KB，所以取 832 KiB，讓 MAX_CLAIMS 先擋（SERVER_FULL）；
    -- 分享名單很長的伺服器可能在間數滿之前就先 REGISTRY_FULL
    REGISTRY_BYTES = 832 * 1024,
    -- 全部 managed 原生名單的名字總數上限。shortcut: 只數名字、不算登入那一包（MetaDataPacket）的 bytes；開放中文帳名、
    -- 384 間各 4 塊、8,192 個名字平均超過約 26 個中文字才會超過 1,000,000 bytes，再調高上限前要改成算 bytes
    NATIVE_NAMES = 8192,
    FACTION_PROJECTION = 64,       -- 陣營分享投影進原生名單的人數上限（M2）
    TITLE_CHARS = 40,
    USERNAME_CHARS = 32,           -- ServerWorldDatabase.java:766-788
    REQUEST_ID_MIN = 8,
    REQUEST_ID_MAX = 64,
    CACHE_TTL_MS = 60000,          -- 同 requestId 結果快取（§4.3）
    CACHE_PER_ACTOR = 64,
    CALIBRATE_MAX = 3072,          -- 客戶端校正最多帶幾筆（MAX_CLAIMS × MAX_PIECES 個原生）
    -- 一次校正最多替幾個原生觸發廣播（正常客戶端登入時已拿到全部，§6.3）；同一間整組一起送，所以至少要放得下一整間
    CALIBRATE_UPSERTS = 8,
    INDOOR_REACH = 40,             -- 室內檢查只查玩家附近的格子（server Indoor.lua；客戶端送出前先比，太遠就不送）
    -- 管理員禁建區（server Zones.lua）：最多幾個、每個的外框邊長上限。禁建區只做矩形比對、不掃地板，邊長不必受 HARD_SIDE 限；
    -- 客戶端只染畫面看得到的格子（FloorTint.setRects 照視窗裁切）
    MAX_ZONES = 100,
    ZONE_SIDE = 1000,
    MAX_ZONE_ID = 999999999,       -- 區域編號上限（zones.json 的 id／next、adminRemoveZone 的 zoneId）；下一個編號超過就不能新增
    STORAGE_PICKS = 50,            -- 遠距拿取一次最多幾件（server Storage.lua；客戶端數量對話框照這個上限）
    MAX_SHARES = 32,               -- 沙盒 MaxShares 的最大值；shareEdit／unshareMany 一次最多幾位（server Server.lua TYPES.users）
}

-- 全服用量的三項（卡 #484）：伺服器每分鐘看有沒有到提示門檻（server Admin.lua capacityWatch），管理員面板狀態頁列出來。
-- limit＝LIMIT 的鍵；id 也是 adminClaims 回覆 usage 的鍵，以及提示碼 CAPACITY_<id>、翻譯鍵的結尾
MSH.CAPACITY = {
    { id = "CLAIMS", limit = "MAX_CLAIMS" },
    { id = "NAMES", limit = "NATIVE_NAMES" },
    { id = "RECORDS", limit = "TOMBSTONE_SOFT" },
}
MSH.CAPACITY_WARN = 90             -- 用量到這個百分比先提示一次，到 100 再一次

-- 管理員畫的區域種類（server Zones.lua；zones.json 的 kind、zones／zonesSync／adminZones 每筆的 kind、adminAddZone 的 kind）：
-- 禁建區擋建立；道路豁免區只豁免道路這一步。兩種共用 LIMIT.MAX_ZONES
MSH.ZONE_KIND = { NOBUILD = "nobuild", ROADEXEMPT = "roadexempt" }

MSH.LIFECYCLE = {
    ACTIVE = "active",
    LAPSED = "lapsed",
    RELEASING = "releasing",
    RELEASED = "released",
    QUARANTINED = "quarantined",
}

-- 有原生、受保護的 lifecycle：lapsed 在保留期內照樣保護，期滿才釋出（使用者 2026-11-15，decisions.md）
MSH.GUARDED = { [MSH.LIFECYCLE.ACTIVE] = true, [MSH.LIFECYCLE.LAPSED] = true }

MSH.SOURCE = { FREE = "free", DEED = "deed", LEGACY = "legacy" }

-- 分享權限位元（§6.5）；其他位元一定要搭配 MEMBER。
-- INVITE（使用者 2026-10-11）：只能邀請還不在名單的新人、給自己有的一般位元；不能改、移除既有成員（那是 MANAGE）
-- TAKE（使用者 2026-10-20）：遠距拿取，站在安全屋裡把別處容器的東西直接拿進背包（server Storage.lua；沙盒 StorageMode
-- 選「可以遠距拿」時才用得到）
MSH.SHARE = { MEMBER = 1, USE = 2, MOVE = 4, BUILD = 8, FARM = 16, MANAGE = 32, INVITE = 64, TAKE = 128 }
MSH.SHARE_ALL = 255
-- 遷移來的成員等同原版成員能做的事（§9 第 4 點）；沒有邀請、管理，也沒有原版沒有的遠距拿取
MSH.SHARE_LEGACY = 1 + 2 + 4 + 8 + 16
-- 陣營分享能給的位元上限：成員、用電器、搬家具、建造、農耕、遠距拿取；不給邀請與管理（主代理 2026-10-11 裁定，使用者可改）。
-- 原因：陣營名單由領袖決定，陣營給的邀請／管理邀進來的人是永久個人 grant，停止陣營分享後還留著（遠距拿取沒有這個問題，
-- 主代理 2026-10-20）
MSH.SHARE_FACTION_MAX = 1 + 2 + 4 + 8 + 16 + 128

-- 公開 API v1.denies 能查的位元（伺服器 Permissions.lua、客戶端 PublicApi.lua 共用；契約 docs/public-api.md）
MSH.API_BITS = { USE = MSH.SHARE.USE, MOVE = MSH.SHARE.MOVE, BUILD = MSH.SHARE.BUILD, FARM = MSH.SHARE.FARM }

-- 結果碼：伺服器只回這些字串；客戶端照碼顯示「原因＋動作」（M3）。
MSH.CODE = {
    OK = "OK",
    -- 指令層
    PROTOCOL_MISMATCH = "PROTOCOL_MISMATCH", UNKNOWN_COMMAND = "UNKNOWN_COMMAND",
    BAD_ARGS = "BAD_ARGS", BAD_REQUEST_ID = "BAD_REQUEST_ID", RATE_LIMITED = "RATE_LIMITED",
    BUSY = "BUSY", NOT_READY = "NOT_READY", DEDICATED_ONLY = "DEDICATED_ONLY",
    IDENTITY_UNVERIFIED = "IDENTITY_UNVERIFIED", NOT_ADMIN = "NOT_ADMIN",
    HEALTH_BLOCKED = "HEALTH_BLOCKED",
    INTERNAL_ERROR = "INTERNAL_ERROR",
    -- claim 解析與權限
    NOT_FOUND = "NOT_FOUND", NOT_OWNER = "NOT_OWNER", STALE_REVISION = "STALE_REVISION",
    WRONG_LIFECYCLE = "WRONG_LIFECYCLE",
    -- 建立驗證（§7.3）
    DEAD = "DEAD", NOT_SURVIVED = "NOT_SURVIVED", NOT_ON_SITE = "NOT_ON_SITE",
    NO_DEED = "NO_DEED", BAD_DEED = "BAD_DEED",
    TIER_DISABLED = "TIER_DISABLED", KIND_CLOSED = "KIND_CLOSED", TOO_BIG = "TOO_BIG",
    BAD_RECT = "BAD_RECT", BAD_SHAPE = "BAD_SHAPE", ONLINE_ID_COLLISION = "ONLINE_ID_COLLISION",
    QUOTA_FULL = "QUOTA_FULL", TIER_FULL = "TIER_FULL", SERVER_FULL = "SERVER_FULL",
    -- SERVER_FULL＝全服間數；RECORDS_FULL＝釋出紀錄（tombstone）到軟上限，連重新框選、升級也擋（卡 #484）
    RECORDS_FULL = "RECORDS_FULL",
    REGISTRY_FULL = "REGISTRY_FULL", ROSTER_FULL = "ROSTER_FULL", BAD_TITLE = "BAD_TITLE",
    OVERLAP = "OVERLAP", TOO_CLOSE = "TOO_CLOSE", OCCUPIED = "OCCUPIED",
    ROAD = "ROAD", ROAD_FILE = "ROAD_FILE", NOT_LOADED = "NOT_LOADED", NO_BUILD = "NO_BUILD",
    RESOURCE = "RESOURCE", RESOURCE_PENDING = "RESOURCE_PENDING", RESOURCE_ERROR = "RESOURCE_ERROR",
    NATIVE_FAILED = "NATIVE_FAILED", DEED_REMOVE_FAILED = "DEED_REMOVE_FAILED",
    REDRAW_CLOSED = "REDRAW_CLOSED",
    -- 用地契升級：只能換比這間高的等級
    TIER_NOT_HIGHER = "TIER_NOT_HIGHER",
    -- 新角色出生點的保護區（server Spawns.lua，卡 #254）：範圍壓到保護區；壓到保護區的舊屋讓出時新範圍超出舊範圍
    SPAWN_POINT = "SPAWN_POINT", SPAWN_FIX_GROW = "SPAWN_FIX_GROW",
    -- 放棄與收斂
    RELEASE_FAILED = "RELEASE_FAILED",
    -- 管理員
    SAVE_FAILED = "SAVE_FAILED", BAD_OPTION = "BAD_OPTION", BAD_USER = "BAD_USER",
    -- 分享與細分權限（M2，§6.5、§6.6）
    SHARE_FULL = "SHARE_FULL", NO_FACTION = "NO_FACTION", FACTION_DISABLED = "FACTION_DISABLED",
    FACTION_GONE = "FACTION_GONE", BAD_FACTION = "BAD_FACTION", PERM_DENIED = "PERM_DENIED",
    UNKNOWN_PLAYER = "UNKNOWN_PLAYER",
    -- 別人安全屋裡的車不能拖走、開走（2026-12-30，server Vehicles.lua；只走 denied 推送）
    VEHICLE_KEPT = "VEHICLE_KEPT",
    -- Economy（M4，§1.3）
    ECONOMY_UNAVAILABLE = "ECONOMY_UNAVAILABLE", INVALID_PLAN = "INVALID_PLAN",
    -- 閒置保險（2026-10-14）：validatePurchase 拒絕的原因（IdleInsure 關著或閒置收回整個關著；沒有那一級的安全屋）
    INSURE_CLOSED = "INSURE_CLOSED", NOT_INSURABLE = "NOT_INSURABLE",
    -- 安全屋重生點（2026-10-14）：伺服器設定 SafehouseAllowRespawn 關著
    RESPAWN_DISABLED = "RESPAWN_DISABLED",
    -- 室內檢查（2026-10-15）：要查的格子離玩家超過 LIMIT.INDOOR_REACH
    TOO_FAR = "TOO_FAR",
    -- 遠距拿取（2026-10-20，server Storage.lua）：沙盒沒開「可以遠距拿」；東西已經不在那裡；背包放不下；
    -- 拿取中斷（離開原地、等太久、還沒到時間就送完成）
    STORAGE_OFF = "STORAGE_OFF", GONE = "GONE", NO_ROOM = "NO_ROOM", TAKE_STOPPED = "TAKE_STOPPED",
}

-- ===== 小工具 =====

function MSH.log(msg)
    print(MSH.LOG_PREFIX .. tostring(msg))
end

-- 整數（擋 NaN、±Infinity、小數）：n*0 對 NaN／Inf 不等於 0
function MSH.isInt(n)
    return type(n) == "number" and n * 0 == 0 and n == math.floor(n)
end

function MSH.isFinite(n)
    return type(n) == "number" and n * 0 == 0
end

-- 穩定的由下而上合併排序（Kahlua 的 table.sort 是遞迴 quicksort，已排序的大陣列會爆堆疊）
-- less(a, b) 只在 a 一定排在 b 前面時回 true
function MSH.sortSafe(list, less)
    local n = #list
    if n < 2 then return list end
    local buf, width = {}, 1
    while width < n do
        local i = 1
        while i <= n do
            local midEnd = math.min(i + width - 1, n)
            local hiEnd = math.min(i + width * 2 - 1, n)
            local a, b, k = i, midEnd + 1, i
            while a <= midEnd and b <= hiEnd do
                if less(list[b], list[a]) then buf[k] = list[b]; b = b + 1
                else buf[k] = list[a]; a = a + 1 end
                k = k + 1
            end
            while a <= midEnd do buf[k] = list[a]; a = a + 1; k = k + 1 end
            while b <= hiEnd do buf[k] = list[b]; b = b + 1; k = k + 1 end
            i = i + width * 2
        end
        for j = 1, n do list[j] = buf[j] end
        width = width * 2
    end
    return list
end

-- 權限位元測試（Kahlua 沒有位元運算子）
function MSH.hasBit(bits, bit)
    return MSH.isInt(bits) and bits >= 0 and math.floor(bits / bit) % 2 == 1
end

-- v1.denies(player, x, y, z, bit[, opts]) 的參數檢查（兩端共用）：有玩家、座標是有限數字、bit 是 API_BITS 之一、opts 是表或 nil
function MSH.apiArgsOk(player, x, y, z, bit, opts)
    local B = MSH.API_BITS
    return player ~= nil and MSH.isFinite(x) and MSH.isFinite(y) and MSH.isFinite(z)
        and (bit == B.USE or bit == B.MOVE or bit == B.BUILD or bit == B.FARM)
        and (opts == nil or type(opts) == "table")
end

-- bits 只留 mask 也有的位元（位元 AND；Kahlua 沒有位元運算子）
function MSH.maskBits(bits, mask)
    local out = 0
    for _, bit in pairs(MSH.SHARE) do
        if MSH.hasBit(bits, bit) and MSH.hasBit(mask, bit) then out = out + bit end
    end
    return out
end

-- 容器上了密碼鎖，或掛了鎖而這個人身上沒有鑰匙：物品搜尋不列、遠距拿取不拿（2026-10-20 審查；原版只在戰利品視窗擋，
-- ISInventoryPage.lua:1744-1750，伺服器的搬運不查鎖）。照 IsoThumpable.isLockedToCharacter（IsoThumpable.java:2502-2513）
-- 但不放行管理員能力：那支在伺服器上本來就不看能力，兩端用同一個判斷，才不會客戶端列出來、伺服器說不在了
function MSH.lockedFor(c, player)
    local o = c:getParent()
    if o == nil or not instanceof(o, "IsoThumpable") then return false end
    if o:getLockedByCode() > 0 then return true end
    if not o:isLockedByPadlock() then return false end
    local inv = player:getInventory()
    return inv == nil or inv:haveThisKeyId(o:getKeyId()) == nil
end

-- 世界物件要查權限的格子（扁平 x1, y1, x2, y2…；第一組是物件所在格），給破壞、撬開、路障這類動作；伺服器 Permissions.lua
-- 與客戶端 PermissionsClient.lua 共用。邊上的物件在所在格的北邊或西邊，另一側是 (x, y-1) 或 (x-1, y)，兩側都列
-- （使用者 2026-11-10）。哪些算邊上：
-- · 門、窗、窗框照 getNorth（GridSquareEdgeElement.java；IsoThumpable 只有 isDoor 的才照它，木箱這類也是 IsoThumpable）。
-- · 其他照圖塊：屬性 cutN／collideN／WindowN／TallHoppableN 是北邊，cutW／collideW／WindowW／TallHoppableW 是西邊
--   （牆、門框牆、窗框牆、柵欄、高柵欄；IsoWorld.java:882-1010；轉角牆兩邊都有），圖塊型別 doorFrN／doorFrW 的門框也是
--   （原版大鎚游標「從另一側也拆得到」同一組：ISDestroyCursor.lua:268-291）。
-- · 牆角柱（WallSE）載入時也帶 cutW（IsoWorld.java:978-982），但它不擋任何一邊（IsoGridSquare.getWall 也排除它，
--   IsoGridSquare.java:4590-4607），只算所在格。
-- 路障物件另外加它釘的那個門窗的格子（IsoBarricade.getBarricadedObject，IsoBarricade.java:667-703）。
-- 不是世界物件、沒有格子回空表。
function MSH.edgeCells(obj)
    local cells = {}
    if obj == nil or not instanceof(obj, "IsoObject") then return cells end
    local sq = obj:getSquare()
    if sq == nil then return cells end
    local x, y = sq:getX(), sq:getY()
    cells[1], cells[2] = x, y
    local n, w = false, false
    if instanceof(obj, "IsoDoor") or instanceof(obj, "IsoWindow") or instanceof(obj, "IsoWindowFrame")
        or (instanceof(obj, "IsoThumpable") and obj:isDoor()) then
        n = obj:getNorth() == true
        w = not n
    else
        local props = obj:getProperties()
        if props ~= nil then
            local F = IsoFlagType
            n = props:has(F.cutN) or props:has(F.collideN) or props:has(F.WindowN) or props:has(F.TallHoppableN)
            w = (props:has(F.cutW) and not props:has(F.WallSE)) or props:has(F.collideW) or props:has(F.WindowW)
                or props:has(F.TallHoppableW)
        end
        local t = obj:getType()
        n = n or t == IsoObjectType.doorFrN
        w = w or t == IsoObjectType.doorFrW
    end
    if n then
        cells[#cells + 1] = x
        cells[#cells + 1] = y - 1
    end
    if w then
        cells[#cells + 1] = x - 1
        cells[#cells + 1] = y
    end
    if instanceof(obj, "IsoBarricade") then
        local more = MSH.edgeCells(obj:getBarricadedObject())
        for i = 1, #more do cells[#cells + 1] = more[i] end
    end
    return cells
end

-- java.util.List 轉 Lua 陣列（0-based size()/get(i)）
function MSH.toArray(list)
    local out = {}
    if list == nil then return out end
    for i = 0, list:size() - 1 do out[#out + 1] = list:get(i) end
    return out
end

-- 原版「拆除」拆得掉的東西：玩家用建造選單蓋的（原版同一個判斷，ISDestroyCursor.lua:308）。
-- 撿起再放下的家具也是 IsoThumpable，但不是 dismantable（ISMoveableSpriteProps.lua:2336, 2379）。
function MSH.isBuilt(obj)
    return obj ~= nil and instanceof(obj, "IsoThumpable") and obj:isDismantable() == true
end

-- 搬家具的「拆解」要不要另外有 BUILD：目標是玩家蓋的、撿不起來的東西（牆、樓梯、門框這類）。props 是原版照目標建的
-- moveProps（ISMoveableSpriteProps.fromObject，isMoveable 是圖塊屬性 IsMoveAble，ISMoveableSpriteProps.lua:130）。
-- 撿得起來的（木箱、家具）不算：撿起只要 MOVE，放下後也不再是 dismantable。
function MSH.scrapNeedsBuild(props)
    return type(props) == "table" and props.isMoveable ~= true and MSH.isBuilt(props.object)
end

-- ===== service-owner 標記（§4.2）=====

function MSH.marker(claimId)
    return MSH.SERVICE_PREFIX .. tostring(claimId)
end

-- "@MSH:12" → 12；不是標記回 nil
function MSH.claimIdOf(owner)
    if type(owner) ~= "string" then return nil end
    local digits = string.match(owner, "^@MSH:(%d+)$")
    if digits == nil or #digits > 9 then return nil end
    return tonumber(digits)
end

-- 校正的指紋（客戶端 Mirror.localSum、伺服器 Native.mirrorSum）：一塊標記原生的編號與範圍折成兩個數，{ n, a, b }＝塊數
-- 與兩個數各自的總和，和順序無關。每混一欄就取五次方：只用一次式的話總和只剩各欄的總和，1 號、4 號換成 2 號、3 號也會
-- 算成一樣；用平方則兩個輸入會折成同一個數，越混越容易撞（2026-12-22 oracle 審查，兩種都有實例，t_admin）。這兩個模數
-- 是小於 2^26 的質數、減 1 都不是 5 的倍數，五次方是一對一；乘積小於 2^52，double 算得準，商也在 Kahlua % 轉 int 的
-- 範圍內（KahluaThread.java:1044-1051）。不同的清單仍可能撞，機率約 2^-52
local function mix(s, v, p)
    s = (s + v) % p
    local q = s * s % p
    return q * q % p * s % p
end

local function fold(s, p, id, x, y, w, h)
    return mix(mix(mix(mix(mix(s, id, p), x, p), y, p), w, p), h, p)
end

function MSH.addToSum(sum, id, x, y, w, h)
    sum.n = sum.n + 1
    sum.a = sum.a + fold(40503, 67108859, id, x, y, w, h)
    sum.b = sum.b + fold(60493, 67108837, id, x, y, w, h)
end

function MSH.sameSum(p, q)
    return p.n == q.n and p.a == q.a and p.b == q.b
end

-- ===== 地契等級：只由 full type 決定（物品 modData 不可信，§2.8）=====

function MSH.deedType(tier)
    return MSH.DEED_PREFIX .. tostring(tier)
end

function MSH.tierOfDeed(fullType)
    if type(fullType) ~= "string" then return nil end
    local digits = string.match(fullType, "^MinidoracatSafehouse%.Deed(%d)$")
    local tier = digits and tonumber(digits)
    if tier == nil or tier < 1 or tier > MSH.MAX_TIER then return nil end
    return tier
end

-- ===== 矩形：一律用原生的 {x, y, w, h}，半開區間 [x, x+w) × [y, y+h)，跨所有 Z（§4.1）=====

local Rect = {}
MSH.Rect = Rect

-- 框選的兩個角格是 inclusive；只在這裡轉成半開矩形
function Rect.fromCorners(ax, ay, bx, by)
    local x0, x1 = math.min(ax, bx), math.max(ax, bx)
    local y0, y1 = math.min(ay, by), math.max(ay, by)
    return { x = x0, y = y0, w = x1 - x0 + 1, h = y1 - y0 + 1 }
end

function Rect.copy(r)
    return { x = r.x, y = r.y, w = r.w, h = r.h }
end

-- 座標必須是非負整數：原生 onlineId 用 32 位元 int 計算，負座標會撞號（§2.1）
function Rect.valid(r)
    return type(r) == "table" and MSH.isInt(r.x) and MSH.isInt(r.y) and MSH.isInt(r.w) and MSH.isInt(r.h)
        and r.x >= 0 and r.y >= 0 and r.w >= 1 and r.h >= 1
        and r.x + r.w <= 1000000 and r.y + r.h <= 1000000
end

function Rect.area(r)
    return r.w * r.h
end

function Rect.equals(a, b)
    return a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h
end

-- a 往外擴 gap 格後與 b 是否相交（半開 AABB）
function Rect.overlaps(a, b, gap)
    gap = gap or 0
    return a.x - gap < b.x + b.w and b.x < a.x + a.w + gap
        and a.y - gap < b.y + b.h and b.y < a.y + a.h + gap
end

-- 玩家所在格 (floor(x), floor(y)) 是否在範圍內（任何 Z）；d＝往外多算幾格（遠距拿取站的位置，沙盒 StorageReach），預設 0
function Rect.containsPoint(r, x, y, d)
    local fx, fy = math.floor(x), math.floor(y)
    d = d or 0
    return fx >= r.x - d and fx < r.x + r.w + d and fy >= r.y - d and fy < r.y + r.h + d
end

function Rect.expand(r, d)
    return { x = r.x - d, y = r.y - d, w = r.w + d * 2, h = r.h + d * 2 }
end

-- ===== 多塊範圍（使用者 2026-10-11 裁定）=====
-- 一間安全屋＝1–沙盒 MaxPieces 塊矩形（硬上限 LIMIT.MAX_PIECES），每塊一個原生 SafeHouse，共用 @MSH:<id> 標記。塊與塊不重疊、
-- 每塊至少和另一塊共用一段邊（只碰到角不算）、中間不能圍出沒圈到的洞（圍住別人走不出去）；
-- 大小看整間的外框邊長與總面積（Claims.checkSize）。客戶端框選工具與伺服器驗證共用 Rect.shapeError。

function Rect.copyList(rects)
    local out = {}
    for i, r in ipairs(rects) do out[i] = Rect.copy(r) end
    return out
end

-- 外框（rects 至少一塊）
function Rect.bounds(rects)
    local f = rects[1]
    local x0, y0, x1, y1 = f.x, f.y, f.x + f.w, f.y + f.h
    for i = 2, #rects do
        local r = rects[i]
        x0, y0 = math.min(x0, r.x), math.min(y0, r.y)
        x1, y1 = math.max(x1, r.x + r.w), math.max(y1, r.y + r.h)
    end
    return { x = x0, y = y0, w = x1 - x0, h = y1 - y0 }
end

function Rect.listArea(rects)
    local n = 0
    for _, r in ipairs(rects) do n = n + r.w * r.h end
    return n
end

function Rect.listContains(rects, x, y, d)
    for _, r in ipairs(rects) do
        if Rect.containsPoint(r, x, y, d) then return true end
    end
    return false
end

-- 範圍 p 的每一格都在 rects 的聯集內。rects 可能互相重疊（管理員 rebind 回來的孤兒），不能用交集面積相加：
-- 座標壓縮，p 照各塊的邊切成小格，每個小格的左上角在某一塊裡就整格被蓋住。讓出出生點範圍用（伺服器 Claims、建立面板）
function Rect.inside(p, rects)
    local x1, y1 = p.x + p.w, p.y + p.h
    local xs, ys = { p.x }, { p.y }
    for _, r in ipairs(rects) do
        if r.x > p.x and r.x < x1 then xs[#xs + 1] = r.x end
        if r.x + r.w > p.x and r.x + r.w < x1 then xs[#xs + 1] = r.x + r.w end
        if r.y > p.y and r.y < y1 then ys[#ys + 1] = r.y end
        if r.y + r.h > p.y and r.y + r.h < y1 then ys[#ys + 1] = r.y + r.h end
    end
    for _, x in ipairs(xs) do
        for _, y in ipairs(ys) do
            if not Rect.listContains(rects, x, y, nil) then return false end
        end
    end
    return true
end

-- list 的每一塊都在 rects 的聯集內
function Rect.listInside(list, rects)
    for _, p in ipairs(list) do
        if not Rect.inside(p, rects) then return false end
    end
    return true
end

-- "x,y,w,h;x,y,w,h"（audit 與 log）
function Rect.listKey(rects)
    local parts = {}
    for i, r in ipairs(rects) do parts[i] = r.x .. "," .. r.y .. "," .. r.w .. "," .. r.h end
    return table.concat(parts, ";")
end

-- 兩塊共用一段長度 ≥ 1 的邊（只碰到角不算相連）
function Rect.touches(a, b)
    if a.x + a.w == b.x or b.x + b.w == a.x then
        return math.max(a.y, b.y) < math.min(a.y + a.h, b.y + b.h)
    end
    if a.y + a.h == b.y or b.y + b.h == a.y then
        return math.max(a.x, b.x) < math.min(a.x + a.w, b.x + b.w)
    end
    return false
end

local DX, DY = { 1, -1, 0, 0 }, { 0, 0, 1, -1 }

local function ascending(a, b) return a < b end

local function addCoord(list, seen, v)
    if not seen[v] then
        seen[v] = true
        list[#list + 1] = v
    end
end

-- 座標壓縮：每塊的邊加上外框外一格切出的格子（每格是一段半開區間）；inside[j][i]＝第 (i, j) 格在範圍內
local function compress(rects)
    local b = Rect.bounds(rects)
    local xs, ys, sx, sy = {}, {}, {}, {}
    addCoord(xs, sx, b.x - 1)
    addCoord(xs, sx, b.x + b.w + 1)
    addCoord(ys, sy, b.y - 1)
    addCoord(ys, sy, b.y + b.h + 1)
    for _, r in ipairs(rects) do
        addCoord(xs, sx, r.x)
        addCoord(xs, sx, r.x + r.w)
        addCoord(ys, sy, r.y)
        addCoord(ys, sy, r.y + r.h)
    end
    MSH.sortSafe(xs, ascending)
    MSH.sortSafe(ys, ascending)
    local inside = {}
    for j = 1, #ys - 1 do
        local row = {}
        for i = 1, #xs - 1 do row[i] = Rect.listContains(rects, xs[i], ys[j]) end
        inside[j] = row
    end
    return xs, ys, inside
end

-- 洞：從外框外一格（一定在範圍外）沿上下左右走空格，走不到的空格就是被範圍圍住的
local function hasHole(rects)
    local xs, ys, inside = compress(rects)
    local nx, ny = #xs - 1, #ys - 1
    local seen, stack = { [1] = true }, { 1 }
    while #stack > 0 do
        local k = table.remove(stack)
        local i, j = (k - 1) % nx + 1, math.floor((k - 1) / nx) + 1
        for d = 1, 4 do
            local ni, nj = i + DX[d], j + DY[d]
            if ni >= 1 and ni <= nx and nj >= 1 and nj <= ny and not inside[nj][ni] then
                local nk = (nj - 1) * nx + ni
                if not seen[nk] then
                    seen[nk] = true
                    stack[#stack + 1] = nk
                end
            end
        end
    end
    for j = 1, ny do
        for i = 1, nx do
            if not inside[j][i] and not seen[(j - 1) * nx + i] then return true end
        end
    end
    return false
end

-- 回傳 nil（合規）或 "PIECES"（塊數不在 1–max 或有不合法的塊）、"OVERLAP"、"SPLIT"（沒有連成一片）、"HOLE"。
-- max：這次允許的塊數（建立與重新框選傳沙盒 MaxPieces）；不傳時用硬上限，給已存在的紀錄用
function Rect.shapeError(rects, max)
    local n = type(rects) == "table" and #rects or 0
    if n < 1 or n > (max or MSH.LIMIT.MAX_PIECES) then return "PIECES" end
    for i = 1, n do
        if not Rect.valid(rects[i]) then return "PIECES" end
        for j = 1, i - 1 do
            if Rect.overlaps(rects[i], rects[j], 0) then return "OVERLAP" end
        end
    end
    local seen, stack, count = { true }, { 1 }, 1
    while #stack > 0 do
        local i = table.remove(stack)
        for j = 1, n do
            if not seen[j] and Rect.touches(rects[i], rects[j]) then
                seen[j], count = true, count + 1
                stack[#stack + 1] = j
            end
        end
    end
    if count < n then return "SPLIT" end
    if n > 1 and hasHole(rects) then return "HOLE" end
    return nil
end

-- ===== 輸入驗證 =====

-- 名稱與標題都不收控制字元；寫進 log 的欄位另外清 [] 與 tab（pitfalls.md「Log」）
function MSH.hasControl(s)
    return string.find(s, "%c") ~= nil
end

function MSH.trim(s)
    local t = string.gsub(s, "^%s+", "")
    t = string.gsub(t, "%s+$", "")
    return t
end

-- 標題：去頭尾空白、1–40 字、不含控制字元與 []（§4.2）；回傳清理後的字串或 nil
function MSH.cleanTitle(s)
    if type(s) ~= "string" then return nil end
    local t = MSH.trim(s)
    if #t < 1 or #t > MSH.LIMIT.TITLE_CHARS then return nil end
    if MSH.hasControl(t) or string.find(t, "[%[%]]") then return nil end
    return t
end

-- 玩家名：照原版 isValidUserName（伺服器上才有這個全域；客戶端只檢查長度與字元）
function MSH.validUsername(s)
    if type(s) ~= "string" or #s < 1 or #s > MSH.LIMIT.USERNAME_CHARS or MSH.hasControl(s) then
        return false
    end
    if isValidUserName ~= nil then return isValidUserName(s) == true end
    return true
end

function MSH.validRequestId(s)
    return type(s) == "string" and #s >= MSH.LIMIT.REQUEST_ID_MIN and #s <= MSH.LIMIT.REQUEST_ID_MAX
        and string.find(s, "^[%w%-_]+$") ~= nil
end

-- log 欄位：去掉換行、tab 與方括號，避免偽造分欄（pitfalls.md「Log」）
function MSH.logSafe(v)
    local s = tostring(v)
    return (string.gsub(s, "[\r\n\t%[%]]", "_"))
end
