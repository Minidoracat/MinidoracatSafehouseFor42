-- MinidoracatSafehouse/Exclusions.lua：道路／資源點排除，建立確認當下判定一次（計畫 §8.1–8.3）。
-- 道路＝地面層地板圖塊（只看 getFloor，路緣、標線等覆蓋圖掛在 attachedAnimSprite、不看：CellLoader.java:256-264），
-- 倒土、蓋地板蓋掉的原地板照樣算（floorKind）；地圖房間裡的格子不算路（mapRooms；兩條都是使用者 2026-10-14 裁定）；
-- 自家車道放寬（使用者 2026-10-10 裁定 driveway、parkingsrc）：住宅外框＋roadMargin＋2 格內只有主要道路與 MiniMap 停車場算路；
-- 住宅的獨立車庫等附屬建築也有近區（和住宅合起來的外框＋同樣格數，見 addOutbuilding）。
-- 資源點＝MiniMap `MinidoracatMiniMapResourceAPI.buildingsIn`；MiniMap 缺席或版本不符＝不擋、設定隱藏（§8.2）。
-- 成本（§12.4）：每塊範圍（含邊界）每格讀一次，相鄰塊的邊界帶會重疊多讀幾格；道路違規時照樣掃完（和通過時一樣多），
-- 違規格合併成矩形回給客戶端標紅（使用者 2026-10-11 裁定預檢標紅）；配置只隨請求（住宅數、附屬建築數（各多查一次
-- RoomDef）、地圖房間數、停車區數、道路矩形數）成長，不逐格建表。範圍是一間的各塊（rects，使用者 2026-10-11 裁定多塊）。
-- 回傳一律 nil（通過）或 code, detail：ROAD { x, y, kind, areas }（第一格與它的類別；areas＝全部違規格的矩形，
-- 扁平 x, y, w, h, ...）、NOT_LOADED { x, y }、RESOURCE { cat, x, y, w, h }、RESOURCE_PENDING、RESOURCE_ERROR。

if isClient() then return end

require "MinidoracatSafehouse/Contract"
require "MinidoracatSafehouse/Settings"
require "MinidoracatSafehouse/Audit"
require "MinidoracatSafehouse/Registry"
require "MinidoracatSafehouse/Server"

local MSH = MinidoracatSafehouse
local E = MSH.Exclusions or {}
MSH.Exclusions = E

local CODE = MSH.CODE
local RULE = MSH.Settings.RULE
local Rect = MSH.Rect

-- ===== 地板圖塊分類（§8.1；E2E roadcov-sp 的 category 收斂成四類）=====
-- 不算路：blends_street_01_0–7（破損補丁）、64–71（籃球場）、其他編號、floors_exterior_street*、carpentry_02*。
function E.classify(name)
    if type(name) ~= "string" then return nil end
    local i = tonumber(string.match(name, "^blends_street_01_(%d+)$"))
    if i then
        if i >= 80 and i <= 87 then return "main" end
        if i >= 96 and i <= 103 then return "street" end
        if (i >= 32 and i <= 39) or (i >= 48 and i <= 55) then return "gravel" end
        if i >= 16 and i <= 21 then return "sidewalk" end
        return nil
    end
    if string.find(name, "^floors_exterior_tilesandstone_01_%d+$") then return "sidewalk" end
    return nil
end

-- 扁平陣列 { x0, y0, x1, y1, ... }（半開）是否有一區包含 (x, y)
local function inAny(boxes, x, y)
    for k = 1, #boxes, 4 do
        if x >= boxes[k] and y >= boxes[k + 1] and x < boxes[k + 2] and y < boxes[k + 3] then return true end
    end
    return false
end

local function hasBedroom(building)
    local rooms = building:getRooms()                     -- BuildingDef.java:98-100
    for i = 0, rooms:size() - 1 do
        if rooms:get(i):getName() == "bedroom" then return true end   -- RoomDef.java:215-217
    end
    return false
end

-- 附屬建築（獨立車庫、車棚、工具間）：沒有臥室、每間房都在 OUTBUILDING_ROOMS、外框面積 ≤ OUTBUILDING_MAX_AREA，
-- 而且外框往外 OUTBUILDING_REACH 格內有住宅的房間。房名照 2026-10-13 離線房屋分類的附屬建築名單；修車廠等商用車庫
-- 有 mechanic／office 等房、不算。面積上限：原版住宅旁的附屬建築外框 p99 56 格、最大的雙車庫 60 格。
-- 往外 5 格＝和住宅的房間之間最多隔 4 格空地，同地塊分組的間距 4；量的是房間（getRoomsIntersecting），外框含
-- emptyoutside、比房間大，改量 4 格時原版 493 塊被擋的地還有 58 塊救不回來（5 格剩 16 塊，其中 8 塊是主要道路）。
local OUTBUILDING_ROOMS = { garage = true, garagestorage = true, garage_storage = true, shed = true, ww_shed = true,
    woodshed = true, storage = true, miscstorage = true, gardeningstorage = true, hunterstorage = true, boathouse = true,
    empty = true, Empty = true, closet = true, laundry = true, bathroom = true }
local OUTBUILDING_MAX_AREA = 100
local OUTBUILDING_REACH = 5

local function isOutbuilding(building)
    if building:getW() * building:getH() > OUTBUILDING_MAX_AREA then return false end
    local rooms = building:getRooms()
    for i = 0, rooms:size() - 1 do
        if not OUTBUILDING_ROOMS[rooms:get(i):getName()] then return false end
    end
    return true
end

-- 扁平陣列加一區：[x0, x1)×[y0, y1) 往外 d 格
local function addZone(zones, x0, y0, x1, y1, d)
    local n = #zones
    zones[n + 1], zones[n + 2], zones[n + 3], zones[n + 4] = x0 - d, y0 - d, x1 + d, y1 + d
end

-- 附屬建築的近區＝它和附近每棟住宅合起來的外框往外 d 格：圈住屋子＋車庫的矩形常蓋到車庫門口往外 4–5 格的車道，
-- 只給車庫外框＋d 不夠（2026-10-13 離線：原版 493 塊「住宅＋附屬建築」地被街道格擋下，車庫外框＋d 只救 160 塊，合起來救 477 塊）
local function addOutbuilding(zones, b, d)
    local x, y, w, h = b:getX(), b:getY(), b:getW(), b:getH()
    local r = OUTBUILDING_REACH
    local list = ArrayList.new()
    getWorld():getMetaGrid():getRoomsIntersecting(x - r, y - r, w + 2 * r, h + 2 * r, list)
    local done = {}
    for i = 0, list:size() - 1 do
        local house = list:get(i):getBuilding()
        if house ~= nil and not done[house] then
            done[house] = true
            if hasBedroom(house) then
                local hx, hy = house:getX(), house:getY()
                addZone(zones, math.min(x, hx), math.min(y, hy), math.max(x + w, hx + house:getW()),
                    math.max(y + h, hy + house:getH()), d)
            end
        end
    end
end

-- 範圍碰到的住宅（任一房叫 bedroom 的 BuildingDef）外框往外 d 格，與附屬建築的近區；每塊各查一次，同一棟只記一次
local function nearZones(rects, d)
    local seen, zones = {}, {}
    for _, rect in ipairs(rects) do
        local list = ArrayList.new()   -- 原版用例 ISWidgetCraftLogicInputControl.lua:16
        -- IsoMetaGrid.java:434-449（void，結果放進 list；所有樓層、不必載入 chunk，§2.8）
        getWorld():getMetaGrid():getRoomsIntersecting(rect.x, rect.y, rect.w, rect.h, list)
        for i = 0, list:size() - 1 do
            local b = list:get(i):getBuilding()           -- RoomDef.java:207-209
            if b ~= nil and not seen[b] then
                seen[b] = true
                if hasBedroom(b) then
                    local x, y = b:getX(), b:getY()        -- BuildingDef.java:186-209
                    addZone(zones, x, y, x + b:getW(), y + b:getH(), d)
                elseif isOutbuilding(b) then
                    addOutbuilding(zones, b, d)
                end
            end
        end
    end
    return zones
end

-- MiniMap 停車場查詢（v4）：MiniMap docs/addon-api.md:795、816-827（守衛）、848-856（parkingIn）；
-- MinidoracatMiniMapResources.lua:460（resourceApiVersion = 4）、492-523（parkingIn）；行號照 MiniMap 938d829。
local function parkingApi()
    local R = MinidoracatMiniMapResourceAPI
    if type(R) == "table" and type(R.resourceApiVersion) == "number" and R.resourceApiVersion >= 4
        and type(R.parkingIn) == "function" then return R end
    return nil
end

-- 走道落在掃描範圍內的停車區外框（查詢範圍＝掃描範圍往外 1 格，外框在範圍外 1 格的也算），各往外 1 格當走道；
-- 沒有資料（缺席、版本不夠、丟錯、回 nil）＝空清單
local function parkingLots(scan)
    local R = parkingApi()
    if R == nil then return {} end
    local q = Rect.expand(scan, 1)
    local ok, boxes = pcall(function()
        local lots, n = R.parkingIn(q.x, q.y, q.w, q.h)
        local out = {}
        if lots == nil then return out end
        for i = 1, n do
            local p = lots[i]
            out[#out + 1], out[#out + 2] = p.x - 1, p.y - 1
            out[#out + 1], out[#out + 2] = p.x + p.w + 1, p.y + p.h + 1
        end
        return out
    end)
    if not ok then
        MSH.Audit.throttled("EXCL|parking", 60000, "INTERNAL_ERROR",
            { code = "PARKING_ERROR", detail = tostring(boxes) }, getTimestampMs())
        return {}
    end
    return boxes
end

-- 倒土／沙（ISNaturalFloor:create → addFloor）與建造地板（BuildRecipeCode.floor.OnCreate 刪掉格上其他 solidfloor 物件，
-- buildRecipeCode.lua:372-397）會換掉原地板；第一次鏟碎石路不換物件、但也不留原圖塊（ISShovelGround.lua:77-80）。
-- 原圖塊記在伺服器私有的道路紀錄檔（每行 R<TAB>x<TAB>y<TAB>圖塊名，- ＝確定原本不是路；同一格只記一次，先寫的為準），
-- 不記在地板物件：物件 modData 客戶端能整份換掉或清空（ObjectModDataPacket.java:21-27, 50-72 只要求已登入）。
-- 不用 Global ModData：它只跟世界存檔落盤，地板卻隨區塊卸載落盤，兩者之間當機會留下新地板、丟掉紀錄
-- （decisions.md「三樣東西各自落盤」）。檔案在動作的同一次 Lua 呼叫寫完、close 就交給作業系統（Registry.writeLines）；
-- 反過來地板沒存到、紀錄先存了也無妨：紀錄寫的是原本的地板，地板回到原樣時照樣對。
-- 紀錄只來自伺服器當下讀到的地板圖塊（surfaceRoad）；倒土留在地板上的 shovelledSprites[1]（ISNaturalFloor.lua:7-13，
-- 客戶端改得到）只能把碎石判成倒上去的、不能把柏油類降級，也只在沒有紀錄的格子（更新前就倒過土）當判定後備、
-- 不寫進紀錄。地板整個沒了（大鎚、火燒）也照紀錄判。
-- 檔名帶存檔名（Core.gameSaveWorld：專用伺服器＝伺服器名 IsoWorld.java:1820，單機＝存檔資料夾），同名重開新世界時
-- 舊紀錄留著：寫的是原地圖那格原本的圖塊，地圖沒換就照樣對。
E.ROADS_MAX_LINES = 500000

local function roadsPath()
    local world = getWorld():getWorld()                    -- IsoWorld.java:3220
    if type(world) ~= "string" or world == "" then world = "default" end
    return MSH.Registry.privateFile("roads-" .. string.gsub(world, "[^%w_%-]", "_") .. ".txt")
end

-- 一行紀錄：回 x, y, 圖塊名（- ＝原本不是路）；不合格回 nil
local function roadLine(line)
    local f = MSH.Registry.splitTabs(line)
    local x, y = tonumber(f[2]), tonumber(f[3])
    if f[1] == "R" and #f == 4 and MSH.isInt(x) and MSH.isInt(y) and f[4] ~= "" then return x, y, f[4] end
    return nil
end

local function reportLost(path)
    MSH.Audit.write("ROADS_FILE", { code = "WRITE_LOST" })
    MSH.Audit.alertAdmins("ROAD_LOST", MSH.Registry.displayPath(path))
end

-- 區塊可能比世界資料先存。原生動作前把中斷標記寫到磁碟，不能靠事後的 GMD 旗標。
local guarded
local guardDone = "ok"   -- 這次開服是 merged 就一直寫 merged（見 roadsMerge）
local function finishGuard(path)
    if not guarded then return true end
    if not MSH.Registry.writeGuard(path, guardDone) then return false end
    guarded = nil
    return true
end

-- 上次動地板時紀錄沒寫妥（中斷標記不是 ok；merged 見 roadsMerge）。回 沒寫妥, 標記內容
local function guardLeft(path)
    local guard = MSH.Registry.readLines(path .. ".guard.txt", 2)
    local text = guard and #guard == 1 and guard[1]
    return guard ~= nil and text ~= "ok" and text ~= "merged", text
end

-- 只有能證明還沒碰主檔的批次才重試一次；下一個 tick 前有人用到就提前重試。
local pendingRoads
local function roadStore()
    local store = E.roadRecs
    if pendingRoads then
        local R, path = MSH.Registry, roadsPath()
        if R.writeLog(path, pendingRoads, true) and finishGuard(path) then
            E.roadWritable, R.md.roadWriteLost = true, nil
        else
            reportLost(path)
        end
        pendingRoads = nil
    end
    if store ~= nil then return store end
    store = {}
    E.roadRecs = store
    local path, md = roadsPath(), MSH.Registry.md
    local lost = (md and md.roadWriteLost) or guardLeft(path)
    if lost then reportLost(path) end
    E.roadWritable = false
    local lines = MSH.Registry.openLog(path, E.ROADS_MAX_LINES, nil)   -- 兩根都有的在開服時合過了（roadsMerge）
    if lines == false then
        MSH.Audit.write("ROADS_FILE", { code = "FILE_UNREADABLE" })
        MSH.Audit.alertAdmins("ROAD_FILE", MSH.Registry.displayPath(path))
        MSH.log("road record file unreadable, tiles recorded before this boot are not applied: " .. path)
        return store
    end
    local bad = 0
    for i = 1, math.min(#lines, E.ROADS_MAX_LINES) do
        local x, y, name = roadLine(lines[i])
        if x then
            local row = store[x] or {}
            store[x] = row
            if row[y] == nil then row[y] = name ~= "-" and name end
        else
            bad = bad + 1
        end
    end
    E.roadWritable = bad == 0 and #lines <= E.ROADS_MAX_LINES
    if not E.roadWritable then MSH.Audit.alertAdmins("ROAD_FILE", MSH.Registry.displayPath(path)) end
    if lost then E.roadWritable = false end
    if bad > 0 then MSH.Audit.write("ROADS_FILE", { code = "BAD_LINES", detail = "n=" .. bad }) end
    if #lines > E.ROADS_MAX_LINES then MSH.Audit.write("ROADS_FILE", { code = "TOO_LONG", detail = "max=" .. E.ROADS_MAX_LINES }) end
    return store
end

-- 紀錄：圖塊名、false（確定原本不是路）或 nil（沒有紀錄）
local function recordAt(store, x, y)
    local row = store[x]
    if row == nil then return nil end
    return row[y]
end

local function floorSprite(floor)
    local sprite = floor and floor:getSprite()             -- IsoObject.java:2016
    return sprite and sprite:getName()                     -- IsoSprite.java:1956
end

-- 伺服器現在讀到的地板若算原本的路，回圖塊名。碎石玩家倒得出來（ISInventoryBuildMenu 倒碎石，
-- shovelledSprites[1]＝倒之前的地板）：那一格是不算路的圖塊就當倒上去的、不算；柏油類、人行道玩家倒不出來，不看它
local function surfaceRoad(floor)
    local name = floorSprite(floor)
    local kind = E.classify(name)
    if kind == nil then return nil end
    if kind == "gravel" and floor:hasModData() then       -- 沒有 modData 時不呼叫 getModData（會建一張空表）
        local old = floor:getModData().shovelledSprites
        old = type(old) == "table" and old[1]
        if type(old) == "string" and E.classify(old) == nil then return nil end
    end
    return name
end

-- 建造、鏟土（Permissions 包的 Actions.build、ISShovelGround.complete）前：z=0 各格原本的路（surfaceRoad），
-- 不算回 false。已有原始紀錄不用再預寫；回 nil 時呼叫端不能改地板。
function E.roadTiles(cells)
    local cell, out, protect = getCell(), {}, false
    for i = 1, #cells, 2 do
        local sq = cell:getGridSquare(cells[i], cells[i + 1], 0)
        local n = #out
        local name = surfaceRoad(sq and sq:getFloor())
        out[n + 1], out[n + 2], out[n + 3] = cells[i], cells[i + 1], name or false
        if name and not protect and recordAt(roadStore(), cells[i], cells[i + 1]) == nil then protect = true end
    end
    if protect then
        local R = MSH.Registry
        if guarded or not E.roadWritable or not (R.ready() or R.recoveryBlocked) then return nil end
        local path = roadsPath()
        if not R.writeGuard(path, "pending") then
            MSH.Audit.throttled("EXCL|guard", 60000, "ROADS_FILE", { code = "GUARD_FAILED" }, getTimestampMs())
            return nil
        end
        guarded = out
    end
    return out
end

-- 建造、鏟土後，沒有紀錄的格子：原本是路、現在的地板讀不出同一類 → 記原圖塊名（存名不存類別：管理員之後改 RoadKinds
-- 照樣對）；現在是主要道路就不記（更新前倒的碎石鏟回原本的主要道路時，倒上去那層不能記成原本的路）。
-- 原本不是路、現在的地板是路（草地倒碎石）→ 記 false，倒上去的碎石不算路、之後鏟回或蓋掉也不會被當成原本的路
function E.keepRoads(tiles)
    local R = MSH.Registry
    if not R.ready() and not R.recoveryBlocked then return end
    local cell, store, lines, lost = getCell(), roadStore(), {}, false
    for i = 1, #tiles, 3 do
        local x, y, name = tiles[i], tiles[i + 1], tiles[i + 2]
        if recordAt(store, x, y) == nil then
            local sq = cell:getGridSquare(x, y, 0)
            local now = E.classify(floorSprite(sq and sq:getFloor()))
            local rec
            if name then
                if now ~= E.classify(name) and now ~= "main" then rec = name end
            elseif now then
                rec = false
            end
            if rec ~= nil then
                -- 失讀後看到的路只能用來擋，泥土不能證明原本沒有路。
                if E.roadWritable or rec then
                    store[x] = store[x] or {}
                    store[x][y] = rec
                end
                if E.roadWritable then
                    lines[#lines + 1] = string.format("R\t%.0f\t%.0f\t%s", x, y, rec or "-")
                else
                    lost = true
                end
            end
        end
    end
    if #lines == 0 and not lost and guarded ~= tiles then return end
    local path = roadsPath()
    if not lost then
        local saved, retry = true, false
        if #lines > 0 then saved, retry = R.writeLog(path, lines, true) end
        if saved and (guarded ~= tiles or finishGuard(path)) then return end
        if retry then pendingRoads = lines end
    end
    -- 日誌讀不開時仍認得世界格式。地板已改，世界只記有漏寫，不記座標。
    local first = not R.md.roadWriteLost
    E.roadWritable, R.md.roadWriteLost = false, true
    if pendingRoads then MSH.Audit.alertAdmins("ROAD_FILE", R.displayPath(path))
    elseif first then reportLost(path) end
    MSH.Audit.throttled("EXCL|roadsWrite", 60000, "ROADS_FILE", { code = "WRITE_FAILED" }, getTimestampMs())
end

-- kind 與 name 那一類取較嚴的（只算勾選的類別；主要道路不吃住宅近區放寬）
local function stricter(kind, name, kinds)
    local k = E.classify(name)
    if k and kinds[k] and (kind == nil or k == "main") then return k end
    return kind
end

-- 這格算哪一類路（只回勾選的類別）：紀錄是 false 就不算路；有紀錄時取紀錄與現在的地板（surfaceRoad）較嚴的；
-- 沒有紀錄時現在的地板與倒土前的地板（後備）取較嚴的。地板沒了照紀錄判
local function floorKind(store, x, y, floor, kinds)
    local rec = recordAt(store, x, y)
    if rec == false then return nil end
    local kind = stricter(nil, rec, kinds)
    if kind == "main" or floor == nil then return kind end
    kind = stricter(kind, surfaceRoad(floor), kinds)
    if rec == nil and kind ~= "main" and floor:hasModData() then   -- 沒有 modData 時不呼叫 getModData（會建一張空表）
        local old = floor:getModData().shovelledSprites
        kind = stricter(kind, type(old) == "table" and old[1] or nil, kinds)
    end
    return kind
end

-- 掃描範圍（各塊含邊界）碰到的地圖房間：lotheader 的 RoomDef，z=0，不含 emptyoutside（院子等戶外區）與 userDefined。
-- B42 會把玩家圍起來的房子轉成 userDefined 的 RoomDef（WorldRegionToMetaGrid.java:275），格子的 getRoom 還優先回它
-- （IsoMetaChunk.java:282-299），所以不用 sq:getRoom()：在路上圍牆不會讓路變成房間。每次 roads 最多查一次
local function mapRooms(rects, margin)
    local out, seen = {}, {}
    for _, rect in ipairs(rects) do
        local s = Rect.expand(rect, margin)
        local list = ArrayList.new()
        getWorld():getMetaGrid():getRoomsIntersecting(s.x, s.y, s.w, s.h, list)   -- IsoMetaGrid.java:434-449
        for i = 0, list:size() - 1 do
            local r = list:get(i)
            if not seen[r] then
                seen[r] = true
                -- RoomDef.java:253-255（getZ）、355-357（isEmptyOutside）、474-476（isUserDefined）
                if r:getZ() == 0 and not r:isEmptyOutside() and not r:isUserDefined() then out[#out + 1] = r end
            end
        end
    end
    return out
end

local function inRoom(rooms, x, y)
    for i = 1, #rooms do
        if rooms[i]:contains(x, y) then return true end   -- RoomDef.java:83-91（逐個 RoomRect，半開）
    end
    return false
end

-- ===== 道路（§8.1）=====
E.MAX_ROAD_AREAS = 128   -- 回給客戶端標紅的矩形上限（封包大小與每幀繪製數）；滿了就停掃，結果照樣是 ROAD

-- 一列內連續的道路格 [x0, x1)：上一列有同起點、同寬的矩形就往下延伸（直的路併成一塊），否則新開一個
local function addRun(st, x0, x1, y)
    local areas = st.areas
    local i = st.prev[x0]
    if i ~= nil and areas[i + 2] == x1 - x0 then
        areas[i + 3] = areas[i + 3] + 1
    elseif #areas >= E.MAX_ROAD_AREAS * 4 then
        st.full = true
        return
    else
        i = #areas + 1
        areas[i], areas[i + 1], areas[i + 2], areas[i + 3] = x0, y, x1 - x0, 1
    end
    st.cur[x0] = i
end

-- 豁免盒（扁平 x0, y0, x1, y1）照 x0 排序成 { {x0, y0, x1, y1}, … }：每次 roads 排一次
local function sortBoxes(flat)
    local boxes = {}
    for k = 1, #flat, 4 do boxes[#boxes + 1] = { flat[k], flat[k + 1], flat[k + 2], flat[k + 3] } end
    return MSH.sortSafe(boxes, function(a, b) return a[1] < b[1] end)
end

-- 第 y 列被豁免的格：蓋到這一列的盒合併成不相交、由左到右的半開區間，扁平 a1, b1, a2, b2…（相接的併成一段）
local function exemptRow(boxes, y)
    local out, n = {}, 0
    for _, b in ipairs(boxes) do
        if y >= b[2] and y < b[4] then
            if n > 0 and b[1] <= out[n] then
                if b[3] > out[n] then out[n] = b[3] end
            else
                out[n + 1], out[n + 2] = b[1], b[3]
                n = n + 2
            end
        end
    end
    return out
end

-- exempt（選填）：道路豁免區的盒（Zones.exemptBoxes，扁平 x0, y0, x1, y1），盒內的格不讀地板、不算路。不逐格比對每個盒
-- （最多 800 個）：盒先照 x0 排序，每列算一次合併後的區間，x 往右走時用指標前進
function E.roads(rects, cfg, exempt)
    if not cfg.avoidRoads then return nil end
    local kinds = cfg.roadKinds
    local cell, store = getCell(), roadStore()
    local near, lots   -- 第一次遇到非主要道路的勾選類別才查（每次 roads 最多一次）
    local rooms        -- 第一次遇到道路格才查
    local hit, st      -- 第一個違規格（回傳的 detail）與合併矩形的狀態
    local unknown = false
    local boxes = exempt ~= nil and sortBoxes(exempt) or nil
    for _, rect in ipairs(rects) do
        local scan = Rect.expand(rect, cfg.roadMargin)
        local xEnd = scan.x + scan.w
        if st ~= nil then st.prev, st.cur = {}, {} end   -- 換一塊：上一塊最後一列的段不往下接
        for y = scan.y, scan.y + scan.h - 1 do
            local run = nil   -- 這一列進行中的違規段起點
            local ex, k = boxes and exemptRow(boxes, y), 1   -- 這一列的豁免區間與目前指到的那段
            for x = scan.x, xEnd - 1 do
                -- 伺服器走 ServerMap，chunk 沒載入回 nil（IsoCell.java:3190-3192）；已經確定是 ROAD 時只當成不是路。
                -- 道路豁免格先跳過、不讀地板：整塊在道路豁免區內時道路這一步不會 NOT_LOADED
                local kind, skip = nil, false
                if ex then
                    while ex[k] ~= nil and x >= ex[k + 1] do k = k + 2 end
                    skip = ex[k] ~= nil and x >= ex[k]
                end
                if not skip then
                    if guarded or not E.roadWritable then unknown = true end
                    local sq = cell:getGridSquare(x, y, 0)
                    if sq == nil and hit == nil then return CODE.NOT_LOADED, { x = x, y = y } end
                    -- getFloor：IsoGridSquare.java:4637（第一個 solidfloor 物件）；沒有地板時照紀錄
                    kind = sq and floorKind(store, x, y, sq:getFloor(), kinds)
                end
                if kind then
                    rooms = rooms or mapRooms(rects, cfg.roadMargin)
                    if inRoom(rooms, x, y) then kind = nil end
                end
                if kind and kind ~= "main" then
                    if near == nil then
                        near = nearZones(rects, cfg.roadMargin + 2)
                        lots = #near > 0 and parkingLots(Rect.expand(Rect.bounds(rects), cfg.roadMargin)) or {}
                    end
                    if inAny(near, x, y) and not inAny(lots, x, y) then kind = nil end
                end
                if kind then
                    if hit == nil then
                        st = { areas = {}, prev = {}, cur = {} }
                        hit = { x = x, y = y, kind = kind, areas = st.areas }
                    end
                    run = run or x
                elseif run ~= nil then
                    addRun(st, run, x, y)
                    run = nil
                end
            end
            if run ~= nil then addRun(st, run, xEnd, y) end
            if st ~= nil then
                if st.full then return CODE.ROAD, hit end
                st.prev, st.cur = st.cur, {}
            end
        end
    end
    if hit ~= nil then return CODE.ROAD, hit end
    if unknown then return CODE.ROAD_FILE end
    return nil
end

-- ===== 資源點（§8.2；MiniMap docs/addon-api.md:782-863 §3.19，MinidoracatMiniMapResources.lua:460-487，MiniMap 938d829）=====
local function resourceApi()
    local R = MinidoracatMiniMapResourceAPI
    if type(R) == "table" and type(R.resourceApiVersion) == "number" and R.resourceApiVersion >= 1
        and type(R.buildingsIn) == "function" and type(R.prepare) == "function" then return R end
    return nil
end

local function queryResources(R, rect, cfg)
    local gap = cfg.claimGap
    local version = cfg.resourceRule == RULE.ROOMS and "rooms" or "minimap"
    local hits, n = R.buildingsIn(rect.x - gap, rect.y - gap, rect.w + 2 * gap, rect.h + 2 * gap, version)
    if hits == nil then
        if n == "pending" then return CODE.RESOURCE_PENDING end
        error("buildingsIn: " .. tostring(n))
    end
    local cats = cfg.resourceCats
    for i = 1, n do
        local b = hits[i]
        for cat in pairs(b.cats) do
            if cats[cat] then return CODE.RESOURCE, { cat = cat, x = b.x, y = b.y, w = b.w, h = b.h } end
        end
    end
    return nil
end

-- 每塊各查一次（含 claimGap 邊界），第一個資源點就停
function E.resources(rects, cfg)
    if not cfg.avoidResources then return nil end
    local R = resourceApi()
    if R == nil then return nil end
    for _, rect in ipairs(rects) do
        local ok, code, detail = pcall(queryResources, R, rect, cfg)
        if not ok then
            MSH.Audit.throttled("EXCL|resource", 60000, "INTERNAL_ERROR",
                { code = CODE.RESOURCE_ERROR, detail = tostring(code) }, getTimestampMs())
            return CODE.RESOURCE_ERROR
        end
        if code ~= nil then return code, detail end
    end
    return nil
end

function E.status()
    return { resourceApi = resourceApi() ~= nil, parkingApi = parkingApi() ~= nil }
end

MSH.Srv.hook("tick", "roadRetry", function() if pendingRoads then roadStore() end end, nil)

local function roadsCheck(lines)
    for _, line in ipairs(lines) do
        local x, _, name = roadLine(line)
        if not x or (name ~= "-" and not E.classify(name)) then return false end
    end
    return true
end

-- 兩根都有道路檔時在開服就合併，不留到有人建造時才搬大檔。沒合成的，照舊等第一次用到道路才報（那時管理員收得到提示）。
-- 兩份並存期間 roadTiles 不准蓋掉沒記過的路，漏記的（roadWriteLost）只會是「原本不是路」：少了只會判得更嚴，合好就解除。
-- 旗標跟著世界存檔，存檔前當機會跟著回來，所以動手合併前就記在中斷標記（merged）、每次開服照做；之後蓋掉路時標記先改
-- pending、寫妥才改回 merged，真的漏記停在 pending、不解除。
MSH.Srv.hook("startup", "roadsMerge", function()
    local R, path = MSH.Registry, roadsPath()
    if R.readOnly or guardLeft(path) then return end   -- 紀錄整份唯讀、或上次動地板沒寫妥：保全現場
    if R.bothUnmarked(path) then
        if R.md.roadWriteLost then R.writeGuard(path, "merged") end
        if not R.openLog(path, E.ROADS_MAX_LINES, R.appended(roadsCheck)) then return end
    end
    local _, guard = guardLeft(path)
    if guard == "merged" then guardDone, R.md.roadWriteLost = guard, nil end
end, nil)

-- 房間資料模式開服就先開始背景掃描（MiniMap 守衛範本 addon-api.md:803-804；不呼叫也行，第一次查詢回 pending）
MSH.Srv.hook("serverStarted", "exclusionsPrepare", function()
    local R = resourceApi()
    if R == nil then return end
    local cfg = MSH.Settings.get()
    if cfg.avoidResources and cfg.resourceRule == RULE.ROOMS then R.prepare("rooms") end
end, nil)
