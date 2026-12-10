-- MinidoracatSafehouse/Spawns.lua：新角色出生點的保護區（卡 #254 第 11 題，服主 2026-12-10 照計畫頁 safehouse-spawnguard-plan-1210 裁定）。
-- 起因：正式服馬爾德勞出生點 (10637,10267) 整格落在玩家安全屋裡，新角色被移到 1 格寬的死巷出不去。
-- 出生點表：載入期掛 OnSpawnRegionsLoaded 記下引擎開服時用的同一張表（Sp.take），startup hook 才展開（GameServer.doMinimumInit → SpawnPoints.initServer1 →
--   Lua SpawnRegionMgr.getSpawnRegions，回傳前觸發事件；GameServer.java:784、1538，SpawnRegions.lua:87-92）。事件在 OnLoadedMapZones
--   之前（IsoWorld.init 在 :798），只觸發一次；/reloadlua 不會重觸發，所以收下的點存在 MSH.Spawns 上、不在 local。
--   點的換算照引擎：有 worldX 時 worldX*300+posX，否則 posX（CreatePlayerPacket.java:223-248）；position＝center 這類特殊點略過、計入 bad。
-- 伺服器設定 SpawnPoint（不是 0,0 的 x,y,z）：建角時每次都讀（CreatePlayerPacket.java:196-209），執行期可用 changeoption 改，
--   所以每次檢查重讀字串、變了才重查建築（Sp.iniBox）。它有效時引擎只用它、不看出生區（CreatePlayerPacket 的 SpawnPoint 分支在
--   出生區之前；開服有效時 SpawnPoints.initServer2 也不展開出生區，SpawnPoints.java:33-36），所以這時只保護它（Sp.points）。
-- 保護區（服主決定 1）：出生點所在建築的室內房間（z>=0、不含 emptyoutside 與玩家圍出來的 userDefined）的每個 RoomRect
--   各往外沙盒 SpawnPointMargin 格；出生點不在建築室內（戶外、院子）時再加出生格往外 max(N, OUTDOOR_MIN) 格。不用 BuildingDef
--   外框：外框含門廊、院子並跨樓層（BuildingDef.java:225-279；原版 89 棟出生建築有 45 棟被撐大）。
--   找建築用單一 8×8 IsoMetaChunk（IsoMetaGrid.java:1369-1373、IsoMetaChunk.java:346-359），不必載入 chunk；先找出生點那一層、
--   再找 z=0、再找院子 getEmptyOutsideAt（IsoMetaChunk.java:301-310）。不用 IsoMetaGrid.getRoomsIntersecting：它的 cell 迴圈上界
--   用了地圖格數（IsoMetaGrid.java:434-436）。
-- 判定（Claims C.STEPS 的 spawn）：任一塊壓到任一保護區就 SPAWN_POINT { areas }（壓到的部分，扁平 x, y, w, h，客戶端標紅；
--   不帶出生點座標）。只做矩形比對，沒帶地契的預檢也照跑。
-- 讀不到出生點（服主決定 2）：事件沒觸發或 0 點、而且沒有 SpawnPoint 時這項不擋（Sp.ready＝false，STEPS 整組不跑），
--   開服稽核 SPAWNS_MISSING、管理員面板警告。
-- 已經壓到的舊屋（服主決定 3）：不自動裁切；開服逐間稽核 SPAWN_CONFLICT；adminSpawns 列給管理員面板（本 MOD 的 active、
--   lapsed 與原版屋）；屋主可以不限時重新框選讓出（Claims C.redrawTarget、C.checkSpawnFix）。
-- 字串字面值只用 ASCII（server-core.md 已知坑）。

if isClient() then return end

require "MinidoracatSafehouse/Contract"
require "MinidoracatSafehouse/Settings"
require "MinidoracatSafehouse/Audit"
require "MinidoracatSafehouse/Registry"
require "MinidoracatSafehouse/Server"

local MSH = MinidoracatSafehouse
local first = MSH.Spawns == nil
local Sp = MSH.Spawns or {}
MSH.Spawns = Sp

local S = MSH.Srv
local CODE = MSH.CODE
local Rect = MSH.Rect

Sp.MAX_AREAS = 64     -- SPAWN_POINT 回給客戶端標紅的矩形上限（同 Zones.MAX_AREAS）
Sp.LIST_MAX = 50      -- adminSpawns 最多列幾間壓到的屋，其餘只給間數
Sp.OUTDOOR_MIN = 2    -- 出生格本身至少留幾格（戶外點、院子裡的點）

-- Sp.raw：{ { x, y, z } } 去重後；Sp.fired：事件有沒有觸發；Sp.bad：解不出座標的條目數
-- Sp.boxes：每個點的保護區（Sp.build）；Sp.ini：{ text, box } 伺服器設定 SpawnPoint 與它的保護區
Sp.fired, Sp.bad = Sp.fired or false, Sp.bad or 0

local function pointXYZ(pt)
    if type(pt) ~= "table" then return nil end
    local px, py, pz = pt.posX, pt.posY, pt.posZ or 0
    if type(px) ~= "number" or type(py) ~= "number" or type(pz) ~= "number" then return nil end
    if pt.worldX ~= nil then
        if type(pt.worldX) ~= "number" or type(pt.worldY) ~= "number" then return nil end
        px, py = pt.worldX * 300 + px, pt.worldY * 300 + py
    end
    return math.floor(px), math.floor(py), math.floor(pz)
end

-- regions：{ { name, file|serverfile, points = { [職業] = { 點, ... } } }, ... }。三層都照引擎用 pairs 走（SpawnPoints.java:85-93、
-- 107-115 用 KahluaTableIterator，不要求連續編號：別的 MOD 把某一區設成 nil 時，後面的區照樣有效）
function Sp.collect(regions)
    local seen, out, bad = {}, {}, 0
    for _, r in pairs(type(regions) == "table" and regions or {}) do
        local byProf = type(r) == "table" and r.points or nil
        for _, pts in pairs(type(byProf) == "table" and byProf or {}) do
            for _, pt in pairs(type(pts) == "table" and pts or {}) do
                local x, y, z = pointXYZ(pt)
                if x == nil then
                    bad = bad + 1
                else
                    local k = x .. "," .. y .. "," .. z
                    if not seen[k] then
                        seen[k] = true
                        out[#out + 1] = { x = x, y = y, z = z }
                    end
                end
            end
        end
    end
    Sp.raw, Sp.bad, Sp.boxes = out, bad, nil
end

-- 事件只記下表：同一個事件後面的監聽器（別的 MOD）還能改這張表，引擎在全部回呼之後才用它（SpawnRegions.lua:87-92），
-- 所以到 Sp.build（startup hook）才展開
function Sp.take(regions)
    Sp.pending, Sp.fired, Sp.boxes = regions, true, nil
end

-- 出生點所在的建築：那一層的室內房間 → z=0 的室內房間 → 院子（emptyoutside）。回 BuildingDef 或 nil，與出生格本身在不在
-- 保護的室內房間裡（只有那一層、z>=0 的室內房間才算；退回 z=0 找到的是屋頂、露台或地下室，出生格要另外保護）
function Sp.buildingOf(x, y, z)
    local chunk = getWorld():getMetaGrid():getChunkDataFromTile(x, y)
    if chunk == nil then return nil end
    local list = ArrayList.new()
    chunk:getRoomsIntersecting(x, y, 1, 1, list)
    local ground = nil
    for i = 0, list:size() - 1 do
        local r = list:get(i)
        if not r:isUserDefined() and not r:isEmptyOutside() then
            if r:getZ() == z then return r:getBuilding(), z >= 0 end
            if ground == nil and r:getZ() == 0 then ground = r end
        end
    end
    if ground ~= nil then return ground:getBuilding(), false end
    local eo = chunk:getEmptyOutsideAt(x, y, z) or (z ~= 0 and chunk:getEmptyOutsideAt(x, y, 0)) or nil
    return eo and eo:getBuilding() or nil, false
end

-- 建築的室內房間矩形（z>=0，只由建築決定，同一棟的點共用）；跨樓層同座標的去重
function Sp.rectsOf(b)
    local out, seen = {}, {}
    local rooms = b:getRooms()
    for i = 0, rooms:size() - 1 do
        local r = rooms:get(i)
        if r:getZ() >= 0 and not r:isEmptyOutside() and not r:isUserDefined() then
            local rr = r:getRects()
            for j = 0, rr:size() - 1 do
                local q = rr:get(j)
                local k = q:getX() .. "," .. q:getY() .. "," .. q:getW() .. "," .. q:getH()
                if not seen[k] then
                    seen[k] = true
                    out[#out + 1] = { x = q:getX(), y = q:getY(), w = q:getW(), h = q:getH() }
                end
            end
        end
    end
    return out
end

-- 一個點的保護區：rects（室內房間，往外 N 格）、cell（出生格，往外 max(N, OUTDOOR_MIN)；點在室內時沒有）、bbox（快篩）。
-- cache：同一棟建築只查一次房間（build 時傳）
function Sp.boxOf(x, y, z, cache)
    local b, indoor = Sp.buildingOf(x, y, z)
    local rects = {}
    if b ~= nil then
        rects = cache and cache[b] or Sp.rectsOf(b)
        if cache then cache[b] = rects end
    end
    local box = { x = x, y = y, z = z, rects = rects, building = #rects > 0 }
    if not indoor or #rects == 0 then box.cell = { x = x, y = y, w = 1, h = 1 } end
    local all = {}
    for i, r in ipairs(rects) do all[i] = r end
    if box.cell then all[#all + 1] = box.cell end
    box.bbox = Rect.bounds(all)
    return box
end

-- 每個點換成保護區（開服 startup hook；事件晚到時第一次用到再建）
function Sp.build()
    if Sp.pending ~= nil then
        Sp.collect(Sp.pending)
        Sp.pending = nil
    end
    if Sp.raw == nil then
        Sp.boxes = nil
        return
    end
    local cache, boxes, seen = {}, {}, {}
    local nb, nout = 0, 0
    for _, p in ipairs(Sp.raw) do
        local box = Sp.boxOf(p.x, p.y, p.z, cache)
        boxes[#boxes + 1] = box
        if box.building then
            -- 同一棟的點共用 cache 裡同一份 rects
            if not seen[box.rects] then
                seen[box.rects] = true
                nb = nb + 1
            end
        else
            nout = nout + 1
        end
    end
    Sp.boxes, Sp.buildings, Sp.outdoor = boxes, nb, nout
end

function Sp.current()
    if Sp.boxes == nil and (Sp.raw ~= nil or Sp.pending ~= nil) then Sp.build() end
    return Sp.boxes or {}
end

local INT_MAX = 2147483647

-- 一欄照 Java Integer.parseInt：可帶一個 + 或 -，其餘每個字都要是數字（Character.digit：ASCII 與全形 U+FF10-FF19；Kahlua 字串
-- 是 Java 字串，string.byte 回 UTF-16 碼，StringLib.java:720-748），值在 int 範圍內
-- shortcut: 其他文字的十進位數字（阿拉伯、天城文等）引擎也收、這裡不收；服主真的這樣寫再補
local function parseInt(s)
    local len = string.len(s)
    if len == 0 then return nil end
    local c, i, sign, n = string.byte(s, 1), 1, 1, 0
    if c == 43 or c == 45 then
        if len == 1 then return nil end
        sign, i = c == 45 and -1 or 1, 2
    end
    for k = i, len do
        c = string.byte(s, k)
        local d = (c >= 48 and c <= 57) and c - 48 or (c >= 65296 and c <= 65305) and c - 65296 or nil
        if d == nil then return nil end
        n = n * 10 + d
        if n > INT_MAX + 1 then return nil end
    end
    n = sign * n
    if n > INT_MAX then return nil end
    return n
end

-- Java String.trim：兩端碼值 <= 32 的字
local function trim(s)
    local a, b = 1, string.len(s)
    while a <= b and string.byte(s, a) <= 32 do a = a + 1 end
    while b >= a and string.byte(s, b) <= 32 do b = b - 1 end
    return string.sub(s, a, b)
end

-- 伺服器設定 SpawnPoint 建角時實際的落點（CreatePlayerPacket.java:180-209、260）：split(",")（結尾的空欄位丟掉）要剛好 3 欄，
-- 逐欄 trim 後 parseInt、照順序寫進 x,y,z（初值 0），某一欄解不出就停在那裡、前面的保留；x 與 y 都是 0 時引擎改用後備清單。
-- 字串沒變就沿用上次的保護區
function Sp.iniBox()
    local text = tostring(getServerOptions():getOption("SpawnPoint"))
    local c = Sp.ini
    if c ~= nil and c.text == text then return c.box end
    local parts, v = {}, { 0, 0, 0 }
    for f in string.gmatch(text .. ",", "([^,]*),") do parts[#parts + 1] = f end
    while #parts > 0 and parts[#parts] == "" do parts[#parts] = nil end
    if #parts == 3 then
        for i = 1, 3 do
            local n = parseInt(trim(parts[i]))
            if n == nil then break end
            v[i] = n
        end
    end
    local box = nil
    if v[1] ~= 0 or v[2] ~= 0 then box = Sp.boxOf(v[1], v[2], v[3], nil) end
    Sp.ini = { text = text, box = box }
    return box
end

-- 新角色實際會用的出生點：SpawnPoint 有效時只有它，否則出生區的點
function Sp.points()
    local ini = Sp.iniBox()
    if ini ~= nil then return { ini } end
    return Sp.current()
end

-- 有出生點資料可比：出生區表有點，或伺服器設定 SpawnPoint 有效
function Sp.ready()
    return #Sp.current() > 0 or Sp.iniBox() ~= nil
end

-- p（範圍的一塊）與 r 往外擴 d 格的交集；有交集時把它加進 areas（給了的話）
local function clip(p, r, d, areas)
    local x0, y0 = math.max(p.x, r.x - d), math.max(p.y, r.y - d)
    local x1, y1 = math.min(p.x + p.w, r.x + r.w + d), math.min(p.y + p.h, r.y + r.h + d)
    if x0 >= x1 or y0 >= y1 then return false end
    if areas ~= nil and #areas < Sp.MAX_AREAS * 4 then
        local n = #areas
        areas[n + 1], areas[n + 2], areas[n + 3], areas[n + 4] = x0, y0, x1 - x0, y1 - y0
    end
    return true
end

-- 一個點的保護區壓不壓到範圍；areas＝nil 時第一處就回。done：這次已經比過的房間（同一棟的點共用一份 rects，不重複標）
local NONE = {}
local function boxHit(box, rects, n, areas, done)
    local big = math.max(n, Sp.OUTDOOR_MIN)
    local hit = false
    local skip = done ~= nil and done[box.rects]
    if done ~= nil then done[box.rects] = true end
    for _, p in ipairs(rects) do
        if Rect.overlaps(p, box.bbox, big) then
            for _, r in ipairs(skip and NONE or box.rects) do
                if clip(p, r, n, areas) then
                    if areas == nil then return true end
                    hit = true
                end
            end
            if box.cell ~= nil and clip(p, box.cell, big, areas) then
                if areas == nil then return true end
                hit = true
            end
        end
    end
    return hit
end

-- 第一個壓到的點（衝突清單寫出生點座標用）；沒有回 nil。done：同一棟比過沒壓到就不再比
function Sp.firstHit(rects, cfg)
    local n, done = cfg.spawnPointMargin, {}
    for _, box in ipairs(Sp.points()) do
        if boxHit(box, rects, n, nil, done) then return box end
    end
    return nil
end

-- 範圍（各塊）壓到保護區：回 nil 或 SPAWN_POINT, { areas }
function Sp.hit(rects, cfg)
    local n, areas, any, done = cfg.spawnPointMargin, {}, false, {}
    for _, box in ipairs(Sp.points()) do
        if boxHit(box, rects, n, areas, done) then any = true end
    end
    if not any then return nil end
    return CODE.SPAWN_POINT, { areas = areas }
end

-- 這間（本 MOD 受保護的紀錄）壓到保護區：屋主可以不限時讓出（Claims C.redrawTarget）、管理視窗提示
function Sp.conflictOf(rec, cfg)
    return cfg.avoidSpawnPoints and type(rec.rects) == "table" and Sp.ready() and Sp.firstHit(rec.rects, cfg) ~= nil
end

-- 壓到保護區的屋：本 MOD 的 active、lapsed（kind＝claim）與原版屋（kind＝foreign，Foreign.rows）。回 rows（最多 limit，
-- 預設 LIST_MAX）、總數
function Sp.conflicts(cfg, now, limit)
    local rows, total, max = {}, 0, limit or Sp.LIST_MAX
    local function add(row, box)
        total = total + 1
        if #rows < max then
            row.point = { x = box.x, y = box.y, z = box.z }
            rows[#rows + 1] = row
        end
    end
    for _, rec in ipairs(MSH.Registry.list()) do
        if MSH.GUARDED[rec.lifecycle] and type(rec.rects) == "table" then
            local box = Sp.firstHit(rec.rects, cfg)
            if box ~= nil then
                add({ kind = "claim", claimId = rec.claimId, revision = rec.revision, owner = rec.owner, title = rec.title,
                    lifecycle = rec.lifecycle }, box)
            end
        end
    end
    for _, f in ipairs(MSH.Foreign and MSH.Foreign.rows(now) or {}) do
        local box = Sp.firstHit({ f.rect }, cfg)
        if box ~= nil then
            add({ kind = "foreign", rect = f.rect, owner = f.owner, title = f.title, created = f.created }, box)
        end
    end
    return rows, total
end

-- 管理員面板排除頁（只限管理員、同 adminForeign 不設冷卻，客戶端不必排隊）：開關與邊界照沙盒；資料狀態（點數、建築、戶外、bad、SpawnPoint）與衝突清單
S.define("adminSpawns", { kind = "query", admin = true, fields = {}, run = function(ctx)
    local cfg = MSH.Settings.get()
    local boxes = Sp.current()
    local ini = Sp.iniBox()
    local rows, total = {}, 0
    local ready = Sp.ready()
    if ready then rows, total = Sp.conflicts(cfg, ctx.now, nil) end
    return S.ok({ fired = Sp.fired, ready = ready, points = #boxes, buildings = Sp.buildings or 0, outdoor = Sp.outdoor or 0,
        bad = Sp.bad, ini = ini and { x = ini.x, y = ini.y, z = ini.z } or nil, conflicts = rows,
        more = math.max(0, total - #rows) })
end })

-- 開服：沒有資料寫 SPAWNS_MISSING（noEvent＝事件沒觸發，例如別的 MOD 換掉 SpawnRegionMgr；noPoints＝表是空的）；
-- 開著這項檢查時每間衝突寫一行 SPAWN_CONFLICT（全部，不截斷：面板只列 LIST_MAX 間），不改範圍
function Sp.audit(now)
    local A = MSH.Audit
    if not Sp.ready() then
        A.write("SPAWNS_MISSING", { detail = Sp.fired and "noPoints" or "noEvent" })
        return
    end
    local cfg = MSH.Settings.get()
    if not cfg.avoidSpawnPoints then return end
    local rows = Sp.conflicts(cfg, now, math.huge)
    for _, r in ipairs(rows) do
        local at = r.point.x .. "," .. r.point.y
        if r.kind == "claim" then
            A.write("SPAWN_CONFLICT", { actor = r.owner, claimId = r.claimId, detail = at })
        else
            A.write("SPAWN_CONFLICT", { actor = r.owner, code = "foreign", detail = at .. " " .. MSH.Native.rectKey(r.rect) })
        end
    end
end

S.hook("startup", "spawns", function() MSH.Spawns.build() end, nil)
S.hook("serverStarted", "spawnAudit", function() MSH.Spawns.audit(getTimestampMs()) end, nil)

if first then
    Events.OnSpawnRegionsLoaded.Add(function(regions) MSH.Spawns.take(regions) end)
end
