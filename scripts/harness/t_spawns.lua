-- 新角色出生點的保護區（Spawns.lua，卡 #254，服主 2026-12-10）：出生點表展開（worldX 換算、去重、壞點）、找建築（點那一層、
-- z=0、院子、戶外）、保護區（室內房間往外 N 格、不含 emptyoutside 與 userDefined、戶外點 max(N,2)）、SPAWN_POINT 的 areas、
-- 沒資料時這項不擋並稽核 SPAWNS_MISSING、關掉時不擋、伺服器設定 SpawnPoint 熱改、壓到的舊屋（adminSpawns、SPAWN_CONFLICT、
-- 屋主 detail 的 spawnFix）、不限時讓出只能縮（SPAWN_FIX_GROW）、升級也要避開、原版屋列給管理員。
return function(T)
    local check = T.check
    local D1, D2 = "MinidoracatSafehouse.Deed1", "MinidoracatSafehouse.Deed2"
    local MSH
    local function rect(x, y, w, h) return { x = x, y = y, w = w, h = h } end
    local function sameFlat(a, want)
        if type(a) ~= "table" or #a ~= #want then return false end
        for i = 1, #want do
            if a[i] ~= want[i] then return false end
        end
        return true
    end
    local function logged(event, pattern)
        for _, line in ipairs(T.logs) do
            if string.find(line, "^" .. event .. "\t") and (pattern == nil or string.find(line, pattern, 1, true)) then return true end
        end
        return false
    end
    local function checkOf(res, name)
        for _, c in ipairs(res and res.checks or {}) do
            if c.name == name then return c end
        end
        return nil
    end
    -- 一棟建築：rooms＝{ { name, z, rects, user } }；房間外框取各塊聯集（假 metagrid 用它找房間）
    local function building(rooms)
        local names = {}
        for i, s in ipairs(rooms) do names[i] = s.name end
        local b = T.building(0, 0, 1, 1, names)
        for i, s in ipairs(rooms) do
            local r, bb = b.rooms[i], MSH.Rect.bounds(s.rects)
            r.x, r.y, r.w, r.h, r.z, r.rects, r.userDefined = bb.x, bb.y, bb.w, bb.h, s.z or 0, s.rects, s.user
        end
        return b
    end
    -- A：廚房、L 形臥室（兩塊）、閣樓（z=1）、整片院子（emptyoutside）、玩家圍出來的房間（userDefined）
    -- B：一樓 10×10、二樓只有中間 4×4（出生點在二樓；一樓突出的部分也要保護）
    -- C：只有一樓 10×10（伺服器設定的出生點放在它的屋頂 z=1：那一層沒有房間，出生格要另外保護）
    local function world()
        building({
            { name = "kitchen", rects = { rect(1000, 1000, 6, 5) } },
            { name = "bedroom", rects = { rect(1006, 1000, 4, 5), rect(1000, 1005, 3, 3) } },
            { name = "attic", z = 1, rects = { rect(1002, 1001, 3, 3) } },
            { name = "emptyoutside", rects = { rect(990, 990, 40, 40) } },
            { name = "shed", user = true, rects = { rect(1012, 1000, 4, 4) } },
        })
        building({
            { name = "living", rects = { rect(2000, 2000, 10, 10) } },
            { name = "bedroom", z = 1, rects = { rect(2002, 2002, 4, 4) } },
        })
        building({ { name = "store", rects = { rect(4000, 4000, 10, 10) } } })
    end
    local REGIONS = {
        { name = "Town", file = "media/maps/Town/spawnpoints.lua", points = {
            unemployed = {
                { worldX = 3, worldY = 3, posX = 102, posY = 102, posZ = 0 },   -- 1002,1002（廚房）
                { posX = 1002, posY = 1002 },                                     -- 同一點（posZ 預設 0）：去重
                { posX = 1018.5, posY = 1018 },                                   -- 院子
                { position = "center" },                                          -- 特殊點：略過、計入 bad
                { posX = "x", posY = 1 },                                         -- 壞的
            },
            carpenter = {
                { posX = 3000, posY = 3000, posZ = 0 },                           -- 戶外
                { posX = 2003, posY = 2003, posZ = 1 },                           -- B 的二樓
            } } },
        { name = "Empty", serverfile = "x.lua", points = {} },
    }
    local function boot(opts)
        opts = opts or {}
        local before = opts.beforeStart
        opts.beforeStart = function(env)
            MSH = MinidoracatSafehouse
            world()
            if opts.regions ~= false then env.fire("OnSpawnRegionsLoaded", opts.regions or REGIONS) end
            if before then before(env) end
        end
        MSH = T.boot(opts)
        return MSH
    end
    local alice
    -- 站進範圍中央再預檢（onsite）；回 spawn 那一組
    local function pv(r, p)
        p = p or alice
        p.x, p.y = r.x + math.floor(r.w / 2), r.y + math.floor(r.h / 2)
        T.advance(600)
        local res = T.cmd(p, "preview", { rects = { r }, deedType = D1 })
        return checkOf(res, "spawn"), res
    end

    T.section("Spawns：出生點表、找建築、保護區")
    boot()
    local Sp = MSH.Spawns
    check(Sp.fired and #Sp.raw == 4 and Sp.bad == 2, "展開職業清單：worldX*300+posX、posZ 預設 0、去重、center 與壞點計入 bad（"
        .. #Sp.raw .. " 點、bad " .. Sp.bad .. "）")
    local reads = T.chunkReads
    check(#Sp.boxes == 4 and Sp.buildings == 2 and Sp.outdoor == 1, "開服就建好保護區：4 點、2 棟（院子的點算那一棟）、1 個戶外")
    -- 職業清單是 pairs 走的，點的順序不固定：照座標找
    local function boxAt(x, y)
        for _, b in ipairs(Sp.boxes) do
            if b.x == x and b.y == y then return b end
        end
        return nil
    end
    local a, yard, out = boxAt(1002, 1002), boxAt(1018, 1018), boxAt(3000, 3000)
    local keys = {}
    for _, r in ipairs(a.rects) do keys[#keys + 1] = r.x .. "," .. r.y .. "," .. r.w .. "," .. r.h end
    table.sort(keys)
    check(table.concat(keys, ";") == "1000,1000,6,5;1000,1005,3,3;1002,1001,3,3;1006,1000,4,5" and a.cell == nil,
        "室內的點：各房間的每一塊（含二樓），不含院子與玩家圍的房間、沒有出生格（" .. table.concat(keys, ";") .. "）")
    check(yard.cell ~= nil and #yard.rects == 4 and yard.rects == a.rects,
        "院子裡的點：那棟的室內房間（同一份）加出生格")
    check(out.cell ~= nil and #out.rects == 0 and not out.building and boxAt(2003, 2003).z == 1, "戶外的點：只有出生格")
    alice = T.player({ name = "alice", items = { D1, D1, D2 } })
    local boss = T.player({ name = "boss", admin = true, x = 5000, y = 5000 })

    T.section("Spawns：建立、預檢擋保護區（N＝2）")
    local c = pv(rect(1012, 1000, 5, 5))
    check(c ~= nil and c.ok, "離房間 3 格（中間隔 2 格）：通過；玩家圍的房間不算")
    c = pv(rect(1011, 1000, 5, 5))
    check(c ~= nil and c.ok == false and c.code == "SPAWN_POINT" and sameFlat(c.areas, { 1011, 1000, 1, 5 }),
        "離房間 2 格：SPAWN_POINT，只標壓到的那一條（" .. table.concat(c and c.areas or {}, ",") .. "）")
    check(T.chunkReads == reads, "檢查不再查地圖（保護區開服建好）")
    c = pv(rect(1022, 1022, 4, 4))
    check(c.ok, "院子裡、離出生格 3 格以上：通過（院子本身不擋）")
    c = pv(rect(1020, 1020, 3, 3))
    check(c.ok == false and sameFlat(c.areas, { 1020, 1020, 1, 1 }), "院子裡的點：出生格往外 2 格擋")
    c = pv(rect(2998, 2998, 5, 5))
    check(c.ok == false and sameFlat(c.areas, { 2998, 2998, 5, 5 }), "戶外的點：5×5 整塊被擋")
    c = pv(rect(2011, 2000, 3, 3))
    check(c.ok == false and sameFlat(c.areas, { 2011, 2000, 1, 3 }), "二樓的點：一樓突出的部分也保護")
    alice.x, alice.y = 1013, 1002
    local res = T.cmd(alice, "create", { rects = { rect(1011, 1000, 5, 5) }, deedType = D1 })
    check(res.code == "SPAWN_POINT" and sameFlat(res.areas, { 1011, 1000, 1, 5 }) and alice.inv:getAllTypeRecurse(D1):size() == 2,
        "建立被擋：SPAWN_POINT 帶 areas、不扣地契")
    T.sandbox("SpawnPointMargin", 0)
    c = pv(rect(1010, 1000, 5, 5))
    local c2 = pv(rect(2998, 2998, 5, 5))
    check(c.ok and c2.ok == false, "N＝0：緊貼房間可以；戶外點照樣至少 2 格")
    T.sandbox("SpawnPointMargin", 2)
    T.sandbox("AvoidSpawnPoints", false)
    c = pv(rect(1011, 1000, 5, 5))
    check(c == nil, "關掉：預檢不列這一項、不擋")
    T.sandbox("AvoidSpawnPoints", true)

    T.section("Spawns：伺服器設定 SpawnPoint 熱改")
    c = pv(rect(3500, 3500, 3, 3))
    check(c.ok, "沒設 SpawnPoint：那裡不擋")
    T.serverOptions.SpawnPoint = "3501,3501,0"
    c = pv(rect(3500, 3500, 3, 3))
    check(c.ok == false and c.code == "SPAWN_POINT", "改成 3501,3501,0：下一次預檢就擋")
    res = T.cmd(boss, "adminSpawns", {})
    check(res.ok and res.ini ~= nil and res.ini.x == 3501 and res.points == 4, "adminSpawns 寫出 SpawnPoint")
    c = pv(rect(1011, 1000, 5, 5))
    check(c.ok, "SpawnPoint 有效時引擎只用它、不看出生區：出生區那棟不再擋")
    T.serverOptions.SpawnPoint = " 3601 , 3601 , 0 "
    c = pv(rect(3500, 3500, 3, 3))
    c2 = pv(rect(3600, 3600, 3, 3))
    check(c.ok and c2.ok == false, "再改：舊的不擋、新的擋（前後空白照引擎 trim）")
    T.serverOptions.SpawnPoint = "0,0,0"
    c = pv(rect(3600, 3600, 3, 3))
    check(c.ok, "改回 0,0,0：不再保護")
    T.sandbox("SpawnPointMargin", 0)
    T.serverOptions.SpawnPoint = "+4009,4009,1"
    c = pv(rect(4010, 4000, 3, 12))
    check(c.ok == false and sameFlat(c.areas, { 4010, 4007, 2, 5 }),
        "屋頂上的點（那一層沒有房間）：N＝0 時房間不擋，出生格照樣至少 2 格；設定值帶正號也照引擎收（"
        .. table.concat(c.areas or {}, ",") .. "）")
    -- 照 CreatePlayerPacket 逐欄讀：解不出的那一欄起停下、前面的保留（z 初值 0）；x、y 都是 0 才改用出生區
    local function ini(text)
        T.serverOptions.SpawnPoint = text
        local b = MSH.Spawns.iniBox()
        return b and (b.x .. "," .. b.y .. "," .. b.z) or "nil"
    end
    local cases = { { "4009,4009,1,", "4009,4009,1" }, { "4009,4009,99999999999", "4009,4009,0" },
        { "4009,99999999999,1", "4009,0,0" }, { "-2147483648,5,0", "-2147483648,5,0" }, { "2147483648,5,0", "nil" },
        { "x,4009,1", "nil" }, { "4009,4009", "nil" }, { "4009,4009,1,2", "nil" }, { "4009,+,1", "4009,0,0" } }
    for _, k in ipairs(cases) do
        local got = ini(k[1])
        check(got == k[2], "SpawnPoint「" .. k[1] .. "」照引擎落在 " .. k[2] .. "（實際 " .. got .. "）")
    end
    T.sandbox("SpawnPointMargin", 2)
    T.serverOptions.SpawnPoint = "0,0,0"

    T.section("Spawns：沒有出生點資料時不擋、寫稽核")
    boot({ regions = false })
    alice = T.player({ name = "alice", items = { D1 } })
    boss = T.player({ name = "boss", admin = true, x = 5000, y = 5000 })
    c = pv(rect(1011, 1000, 5, 5))
    check(c == nil and logged("SPAWNS_MISSING", "noEvent"), "事件沒觸發：預檢不列、SPAWNS_MISSING noEvent")
    res = T.cmd(boss, "adminSpawns", {})
    check(res.ok and res.ready == false and res.fired == false and res.points == 0, "adminSpawns：ready false、fired false")
    T.serverOptions.SpawnPoint = "1002,1002,0"
    c = pv(rect(1011, 1000, 5, 5))
    check(c ~= nil and c.ok == false, "沒有出生區、但 SpawnPoint 有設：照樣保護它")
    boot({ regions = {} })
    check(logged("SPAWNS_MISSING", "noPoints") and not MSH.Spawns.ready(), "出生區是空的：SPAWNS_MISSING noPoints")
    local late = { { name = "Late", file = "x.lua", points = {
        u = { [1] = { posX = 5000, posY = 5000 }, [3] = { posX = 5100, posY = 5100 } } } } }
    boot({ regions = late, beforeStart = function() late[1].points.u[4] = { posX = 5200, posY = 5200 } end })
    check(#MSH.Spawns.raw == 3, "點表不連號也照收；同一個事件後面的監聽器改了表，開服照改過的建保護區（"
        .. #MSH.Spawns.raw .. " 點）")
    local RI, olds = MSH.Rect.inside, { rect(0, 0, 10, 10), rect(5, 0, 10, 10) }
    check(RI(rect(0, 0, 15, 10), olds) and not RI(rect(0, 0, 16, 10), olds)
        and not RI(rect(0, 0, 15, 11), olds) and RI(rect(3, 2, 9, 5), olds)
        and not RI(rect(0, 0, 10, 10), { rect(0, 0, 10, 5), rect(0, 5, 5, 5) }),
        "子集判斷：舊範圍各塊互相重疊時照樣準（面積相加會把 15×10 判成超出）、L 形缺角算超出")

    T.section("Spawns：已經壓到的屋（管理員清單、開服稽核、屋主讓出）")
    boot({ sandbox = { AvoidSpawnPoints = false, Tier2FreeSlots = 1 } })
    alice = T.player({ name = "alice", items = { D1, D2 } })
    boss = T.player({ name = "boss", admin = true, x = 5000, y = 5000 })
    alice.x, alice.y = 1012, 1003
    res = T.cmd(alice, "create", { rects = { rect(1008, 1000, 12, 8) }, deedType = D1 })
    check(res.ok, "關掉時建了一間壓到保護區的屋")
    local id = res.claimId
    local zed = SafeHouse.addSafeHouse(2996, 2996, 6, 6, "zed")
    T.sandbox("AvoidSpawnPoints", true)
    res = T.cmd(boss, "adminSpawns", {})
    local mine, foreign
    for _, r in ipairs(res.conflicts or {}) do
        if r.kind == "claim" then mine = r else foreign = r end
    end
    check(res.ok and res.ready and #res.conflicts == 2 and mine.claimId == id and mine.owner == "alice"
        and mine.point.x == 1002 and mine.point.y == 1002 and foreign.owner == "zed" and foreign.rect.x == 2996
        and foreign.created == zed.created and foreign.point.x == 3000, "打開後 adminSpawns 列出壓到的本 MOD 屋與原版屋、各附出生點")
    res = T.cmd(alice, "adminSpawns", {})
    check(res.code == "NOT_ADMIN", "非管理員查：NOT_ADMIN")
    res = T.cmd(alice, "detail", { claimId = id })
    check(res.ok and res.actions.spawnFix == true, "屋主 detail：actions.spawnFix")
    T.advance(31 * 60000)
    alice.x, alice.y = 1015, 1004
    local rec = MSH.Registry.get(id)
    res = T.cmd(alice, "redraw", { claimId = id, rects = { rect(1012, 1000, 9, 8) }, expectedRevision = rec.revision })
    check(res.code == "SPAWN_FIX_GROW" and MSH.Registry.get(id) == rec, "時限過了：讓出時往外擴 SPAWN_FIX_GROW、舊屋不動")
    local function names(r)
        local out = {}
        for _, e in ipairs(r and r.checks or {}) do out[e.name] = e end
        return out
    end
    T.advance(600)
    alice.x, alice.y = 1030, 1030
    local reads0 = T.squareReads
    res = T.cmd(alice, "preview", { claimId = id, rects = { rect(1000, 1000, 60, 60) } })
    local byName = names(res)
    check(res.ok and byName.size and byName.size.code == "SPAWN_FIX_GROW" and byName.roads == nil and byName.resources == nil
        and T.squareReads == reads0, "預檢讓出時往外擴：SPAWN_FIX_GROW、不逐格掃地圖")
    alice.x, alice.y = 1015, 1004
    res = T.cmd(alice, "redraw", { claimId = id, rects = { rect(1010, 1000, 10, 8) }, expectedRevision = rec.revision })
    check(res.code == "SPAWN_POINT", "縮了但還壓到：SPAWN_POINT")
    res = T.cmd(alice, "redraw", { claimId = id, rects = { rect(1008, 1000, 12, 8) }, expectedRevision = rec.revision,
        deedType = D2 })
    check(res.code == "SPAWN_POINT" and alice.inv:getAllTypeRecurse(D2):size() == 1,
        "用地契升級也要避開：SPAWN_POINT、不扣地契（實際 " .. tostring(res.code) .. "）")
    T.advance(600)
    res = T.cmd(alice, "preview", { claimId = id, rects = { rect(1012, 1000, 8, 8) } })
    byName = names(res)
    check(res.ok and res.pass and byName.roads == nil and byName.resources == nil, "預檢讓出（縮到保護區外）：全部通過、子集不掃道路與資源點")
    res = T.cmd(alice, "redraw", { claimId = id, rects = { rect(1012, 1000, 8, 8) }, expectedRevision = rec.revision })
    check(res.ok and MSH.Registry.get(res.claimId).redraws == 1, "讓出成功（次數照算）")
    local fixed = res.claimId
    res = T.cmd(alice, "detail", { claimId = fixed })
    check(res.ok and res.actions.spawnFix == false, "讓出後不再有 spawnFix")
    res = T.cmd(alice, "redraw", { claimId = fixed, rects = { rect(1013, 1000, 7, 8) },
        expectedRevision = MSH.Registry.get(fixed).revision })
    check(res.code == "REDRAW_CLOSED", "不再壓到：時限過了就照常 REDRAW_CLOSED")
    -- legacy 接管屋：超過 1 級上限、離別人的屋不到 ClaimGap，讓出到舊範圍內照樣可以（子集不會多出違規）
    local R = MSH.Registry
    local function seed(owner, rects, source)
        local s = R.newRecord({ claimId = R.allocId(), rects = rects, title = "t", owner = owner, source = source, deedTier = 1,
            createdAt = T.now })
        for i, hs in ipairs(MSH.Native.build(s, {})) do s.rects[i].created = hs:getDatetimeCreated() end
        R.put(s)
        return s
    end
    local lena = T.player({ name = "lena", x = 1050, y = 1020 })
    local old = seed("lena", { rect(1015, 1015, 70, 10) }, MSH.SOURCE.LEGACY)
    seed("nick", { rect(1022, 1026, 5, 5) }, MSH.SOURCE.DEED)
    res = T.cmd(lena, "detail", { claimId = old.claimId })
    check(res.ok and res.actions.spawnFix == true, "legacy 屋壓到院子的出生點：spawnFix")
    T.advance(600)
    res = T.cmd(lena, "preview", { claimId = old.claimId, rects = { rect(1022, 1015, 63, 10) } })
    byName = names(res)
    check(res.ok and res.pass and byName.roads == nil and byName.resources == nil,
        "legacy 讓出預檢：超過 1 級上限、離別人的屋 1 格也通過，不掃道路與資源點")
    res = T.cmd(lena, "redraw", { claimId = old.claimId, rects = { rect(1022, 1015, 63, 10) }, expectedRevision = old.revision })
    local nrec = res.ok and R.get(res.claimId) or nil
    check(nrec ~= nil and nrec.source == MSH.SOURCE.LEGACY and nrec.rects[1].x == 1022 and nrec.rects[1].w == 63
        and (R.get(old.claimId) == nil or R.get(old.claimId).lifecycle ~= "active"),
        "legacy 讓出成功：仍是 legacy、換成新範圍、舊的那間放掉（" .. tostring(res.code) .. "）")
    -- 重開：開服稽核原版屋那一間（本 MOD 那間已讓出）
    boot({ keepGmd = true, keepFiles = true, keepHouses = true })
    check(logged("SPAWN_CONFLICT", "3000,3000") and not logged("SPAWN_CONFLICT", "1002,1002"),
        "重開：原版屋寫 SPAWN_CONFLICT、讓出過的不寫")

    T.section("Spawns：衝突超過面板上限（51 間）")
    boot()
    boss = T.player({ name = "boss", admin = true, x = 5000, y = 5000 })
    R = MSH.Registry
    for i = 0, 50 do seed("p" .. i, { rect(998 + i % 12, 998 + math.floor(i / 12), 1, 1) }, MSH.SOURCE.DEED) end
    local before = #T.logs
    MSH.Spawns.audit(T.now)
    local audited = {}
    for i = before + 1, #T.logs do
        local id = string.match(T.logs[i], "^SPAWN_CONFLICT\t[^\t]*\t(%d+)\t")
        if id then audited[id] = true end
    end
    local n = 0
    for _ in pairs(audited) do n = n + 1 end
    res = T.cmd(boss, "adminSpawns", {})
    check(n == 51 and res.ok and #res.conflicts == MSH.Spawns.LIST_MAX and res.more == 1,
        "開服稽核逐間寫滿 51 間；面板只列 " .. MSH.Spawns.LIST_MAX .. " 間、more＝1（稽核 " .. n .. " 間、面板 "
        .. tostring(res.conflicts and #res.conflicts) .. "）")
end
