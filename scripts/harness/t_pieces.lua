-- 多塊安全屋的伺服器行為（使用者 2026-10-11 裁定一間可以多塊、每塊一個原生、共用 @MSH:<id>；2026-10-12 塊數上限
-- 改成沙盒 MaxPieces，預設 4、管理員可調高）：建立與規則、每一塊的在場／佔用／重疊、權限、收斂（缺一塊只補那塊、
-- 重複或對不上隔離）、放棄、撤銷順序、校正、名單容量、重新框選、改名、孤兒接回、塊數上限調高與調低。
return function(T)
    local check = T.check
    local D1 = "MinidoracatSafehouse.Deed1"
    local RESTART = { keepGmd = true, keepFiles = true, keepHouses = true }
    local function r(x, y, w, h) return { x = x, y = y, w = w, h = h } end
    -- L 形：左邊直條＋底下往右的橫條（兩塊，凹處在右上）
    local function L(x, y) return { r(x, y, 4, 10), r(x + 4, y + 6, 8, 4) } end
    local function housesOf(owner)
        local out = {}
        for _, hs in ipairs(T.houses) do if hs.owner == owner then out[#out + 1] = hs end end
        return out
    end
    local function deeds(p) return p.inv:getAllTypeRecurse(D1):size() end
    local function checkOf(res, name)
        for _, c in ipairs(res.checks or {}) do if c.name == name then return c end end
        return nil
    end
    local function removes(id)
        local n = 0
        for _, a in ipairs(T.broadcastsOf("nativeRemove")) do if a.claimId == id then n = n + 1 end end
        return n
    end
    -- 跨過一次收斂全掃週期（T.tick 每次 100 ms）
    local function sweepNow() T.tick(math.ceil(MinidoracatSafehouse.Reconcile.SWEEP_MS / 100)) end

    T.section("建立：L 形兩塊")
    local MSH = T.boot()
    local R, N = MSH.Registry, MSH.Native
    local alice = T.player({ name = "alice", x = 102, y = 102, items = { D1 } })
    local res = T.cmd(alice, "create", { rects = L(100, 100), deedType = D1, title = "L" })
    local hs = housesOf("@MSH:1")
    check(res.ok and #res.rects == 2 and #hs == 2 and deeds(alice) == 0, "建立成功：兩個原生、只扣一張地契")
    check(hs[1].players:contains("alice") and hs[2].players:contains("alice") and hs[1].title == "L" and hs[2].title == "L",
        "兩塊都有屋主名單與標題")
    local rec = R.get(1)
    check(#rec.rects == 2 and rec.rects[1].created == hs[1].created and rec.rects[2].created == hs[2].created
        and rec.rects[2].x == 104 and rec.rects[2].y == 106, "紀錄每塊都有自己原生的指紋")

    T.section("建立：伺服器照同一套形狀與大小規則")
    R.setOverride("alice", 10)
    local function rejects(rects, code, reason, label)
        alice.inv:AddItem(D1)
        local houses, nextId = #T.houses, R.md.nextClaimId
        local x = rects[1] and rects[1].x or 0
        alice.x, alice.y = x + 0.5, (rects[1] and rects[1].y or 0) + 0.5
        local out = T.cmd(alice, "create", { rects = rects, deedType = D1 })
        check(out ~= nil and out.code == code and (reason == nil or out.reason == reason) and #T.houses == houses
            and deeds(alice) == 1 and R.md.nextClaimId == nextId, label .. "（實際 " .. tostring(out and out.code)
            .. " " .. tostring(out and out.reason) .. "）")
        alice.inv:Remove(alice.inv:getFirstTypeRecurse(D1))
    end
    rejects({ r(200, 200, 4, 4), r(204, 204, 4, 4) }, "BAD_SHAPE", "SPLIT", "只碰到角：不建、不扣地契")
    rejects({ r(200, 200, 6, 6), r(204, 204, 4, 4) }, "BAD_SHAPE", "OVERLAP", "塊與塊重疊")
    rejects({ r(200, 200, 6, 2), r(200, 202, 2, 2), r(204, 202, 2, 2), r(200, 204, 6, 2) }, "BAD_SHAPE", "HOLE",
        "圍出洞")
    local five = { r(200, 200, 1, 1), r(201, 200, 1, 1), r(202, 200, 1, 1), r(203, 200, 1, 1), r(204, 200, 1, 1) }
    rejects(five, "BAD_SHAPE", "PIECES", "5 塊：超過沙盒 MaxPieces（預設 4）")
    local nine = {}
    for i = 1, MSH.LIMIT.MAX_PIECES + 1 do nine[i] = r(199 + i, 200, 1, 1) end
    rejects(nine, "BAD_ARGS", nil, "超過硬上限的塊數：協定就擋")
    rejects({ r(200, 200, 90, 2), r(290, 200, 61, 2) }, "BAD_ARGS", nil, "外框超過 HARD_SIDE（151）：協定就擋")
    rejects({ r(200, 200, 24, 2), r(224, 200, 25, 2) }, "TOO_BIG", nil, "每塊都不大，外框寬 49 超過 1 級外框上限 48")
    T.sandbox("Tier1Area", 100)
    rejects({ r(200, 200, 10, 10), r(210, 200, 2, 2) }, "TOO_BIG", nil, "面積看各塊總和：104 超過 100")
    T.sandbox("Tier1Area", 576)

    T.section("每一塊：在場、佔用、重疊")
    local function preview(rects)
        T.advance(600)   -- 預檢每人 500 ms 冷卻（Claims.lua cooldownMs）
        return T.cmd(alice, "preview", { rects = rects, deedType = D1 })
    end
    alice.x, alice.y = 210.5, 207.5   -- 只在第二塊裡
    res = preview(L(200, 200))
    check(res.ok and checkOf(res, "onsite").ok, "站在第二塊：在場")
    alice.x, alice.y = 210.5, 202.5   -- L 的凹處：外框內、兩塊都不含
    res = preview(L(200, 200))
    check(not checkOf(res, "onsite").ok and checkOf(res, "onsite").code == "NOT_ON_SITE", "站在凹處：不在場")
    alice.x, alice.y = 201.5, 201.5
    local bob = T.player({ name = "bob", x = 210.5, y = 207.5 })
    res = preview(L(200, 200))
    check(checkOf(res, "occupancy").code == "OCCUPIED", "別人站在第二塊：佔用")
    bob.x, bob.y = 210.5, 202.5
    res = preview(L(200, 200))
    check(checkOf(res, "occupancy").ok, "（對照）別人站在凹處：不算佔用")
    res = preview({ r(110, 108, 4, 4) })
    local ov = checkOf(res, "overlap")
    check(ov.code == "OVERLAP" and ov.x == 104 and ov.y == 106 and ov.w == 8,
        "壓到這間的第二塊：OVERLAP，標出那一塊")
    -- 四塊一模一樣的 96×96：形狀不合規則就不掃地圖（不然同一片地掃四次，預檢可以拿來放大伺服器的工作量）
    local reads = T.squareReads
    local big = r(300, 300, 96, 96)
    res = preview({ big, big, big, big })
    check(res.ok and checkOf(res, "size").code == "BAD_SHAPE" and checkOf(res, "roads") == nil
        and T.squareReads == reads, "形狀不合規則：預檢回 BAD_SHAPE、不逐格掃道路")
    -- 使用者 2026-10-12 截圖：外框 25 × 20、330 格的 L 形，舊的 1 級（外框＝邊長 24）擋下；以格數為主後放行
    alice.x, alice.y = 200.5, 200.5
    res = preview({ r(200, 200, 25, 10), r(200, 210, 10, 10) })
    check(checkOf(res, "size").ok, "外框 25 × 20、350 格的 L 形：1 級（576 格、外框 48）大小過關")

    T.section("細分權限：每一塊都算這間")
    check(MSH.Permissions.claimAt(110, 107) == rec and MSH.Permissions.claimAt(101, 101) == rec,
        "兩塊裡的格子都屬於這間")
    check(MSH.Permissions.claimAt(110, 102) == nil, "凹處不屬於這間")

    T.section("收斂：缺一塊只補那塊")
    local p1, p2 = hs[1], hs[2]
    N.remove(p2)
    T.advance(5000)
    sweepNow()
    local now = housesOf("@MSH:1")
    local fresh = nil
    for _, h in ipairs(now) do if h ~= p1 then fresh = h end end
    check(#now == 2 and now[1] == p1 and fresh ~= nil and fresh.x == 104 and fresh.y == 106 and fresh.w == 8,
        "第二塊重建，第一塊還是原來那個原生")
    check(rec.lifecycle == "active" and rec.rects[2].created == fresh.created and fresh.created ~= p2.created
        and rec.rects[1].created == p1.created and fresh.players:contains("alice"), "只更新重建那塊的指紋，名單照紀錄")
    -- 原版 owner 封包改掉其中一塊的屋主：其他塊的標記還在，照樣要認出這塊、換回標記（不是當成缺塊去重建撞到自己）
    fresh:setOwner("thief")
    sweepNow()
    check(fresh.owner == "@MSH:1" and rec.lifecycle == "active" and #housesOf("@MSH:1") == 2,
        "一塊的屋主被改：換回標記，這間照常 active")

    T.section("收斂：同一人在每一塊被補回，一輪只算一次干擾")
    T.player({ name = "carol", x = 500, y = 500 })   -- 分享對象要是伺服器認得的玩家（在線）
    local four = T.cmd(alice, "share", { claimId = 1, expectedRevision = rec.revision, targetUsername = "carol",
        bits = MSH.SHARE.MEMBER })
    check(four.ok, "（前置）分享給 carol")
    for _ = 1, 3 do
        for _, h in ipairs(housesOf("@MSH:1")) do h:removePlayer("carol") end
        T.advance(1000)
        sweepNow()
    end
    local flags = MSH.Reconcile.claimFlags[1]
    check(housesOf("@MSH:1")[2].players:contains("carol") and not (flags and flags.interference),
        "三輪各被移掉一次：補回來，不算受干擾（每塊各算一次會變 6 次，超過 5）")

    T.section("收斂：同一塊兩個原生、對不上的原生都隔離")
    local MSH2 = T.boot()
    local R2 = MSH2.Registry
    local function seed(id, rects, grants)
        local rr = R2.newRecord({ claimId = id, rects = rects, title = "s" .. id, owner = "alice", source = MSH2.SOURCE.DEED,
            deedTier = 1, grants = grants or {}, createdAt = T.now })
        local built = MSH2.Native.build(rr, {})
        for i, h in ipairs(built) do rr.rects[i].created = h:getDatetimeCreated() end
        R2.put(rr)
        R2.raiseNextId(id)
        return rr, built
    end
    local dup = seed(1, L(300, 300))
    SafeHouse.addSafeHouse(300, 300, 4, 10, MSH2.marker(1)).created = dup.rects[1].created
    local odd = seed(2, L(400, 400))
    SafeHouse.addSafeHouse(430, 430, 3, 3, MSH2.marker(2))
    local blocked, bh = seed(3, L(500, 500))
    MSH2.Native.remove(bh[2])
    SafeHouse.addSafeHouse(506, 506, 2, 2, "stranger")
    sweepNow()
    check(dup.lifecycle == "quarantined" and dup.quarantineReason == "DUPLICATE", "同一塊兩個原生：隔離 DUPLICATE")
    check(odd.lifecycle == "quarantined" and odd.quarantineReason == "MISMATCH", "標記原生對不上任何一塊：隔離 MISMATCH")
    check(blocked.lifecycle == "quarantined" and blocked.quarantineReason == "REBUILD_OVERLAP"
        and #housesOf(MSH2.marker(3)) == 1, "缺的那塊位置被別人佔了：隔離、不硬建")

    T.section("放棄：每塊都拆、一個 remove delta、tombstone 記兩塊")
    MSH = T.boot()
    R, N = MSH.Registry, MSH.Native
    alice = T.player({ name = "alice", x = 102, y = 102, items = { D1 } })
    res = T.cmd(alice, "create", { rects = L(100, 100), deedType = D1, title = "L" })
    rec = R.get(res.claimId)
    local created2 = rec.rects[2].created
    res = T.cmd(alice, "release", { claimId = rec.claimId, expectedRevision = rec.revision })
    local tomb = R.tomb(1)
    check(res.ok and #housesOf("@MSH:1") == 0 and removes(1) == 1, "兩塊都拆掉，只送一次 remove delta")
    check(tomb ~= nil and #tomb.rects == 2 and tomb.rects[2].created == created2 and tomb.rects[2].w == 8,
        "tombstone 記下兩塊的範圍與指紋")
    -- 舊存檔的同一代原生重現（例如放棄途中當機回滾）：開服時認出來移除
    SafeHouse.addSafeHouse(104, 106, 8, 4, "@MSH:1").created = created2
    T.boot(RESTART)
    check(#housesOf("@MSH:1") == 0, "重開：同一代的那塊原生被移除")

    -- 把一塊原生的屋主改成別人、標記留在名單（原版換屋主的結果）
    local function steal(h, who, id)
        h:setOwner(who)
        h:addPlayer("@MSH:" .. id)
    end
    local function pieceAt(x)
        for _, h in ipairs(T.houses) do if h.x == x then return h end end
    end
    local function oneForeign(x, owner)
        local fr = T.broadcastsOf("foreignRemove")
        for _, a in ipairs(fr) do if a.x == x and a.owner == owner then return #fr == 1 end end
        return false
    end

    T.section("放棄：屋主不是標記的塊先換回，照樣全拆、另外通知客戶端移除那塊")
    MSH = T.boot()
    R, N = MSH.Registry, MSH.Native
    alice = T.player({ name = "alice", x = 102, y = 102, items = { D1 } })
    res = T.cmd(alice, "create", { rects = L(100, 100), deedType = D1, title = "L" })
    rec = R.get(res.claimId)
    steal(pieceAt(104), "thief", 1)
    local realSend, lockedAt = sendServerCommand, nil
    sendServerCommand = function(p1, p2, p3, p4)
        if p2 == "foreignRemove" then lockedAt = MSH.Srv.locked end
        return realSend(p1, p2, p3, p4)
    end
    local syncs0 = #T.syncs
    res = T.cmd(alice, "release", { claimId = 1, expectedRevision = rec.revision })
    sendServerCommand = realSend
    local fr = T.broadcastsOf("foreignRemove")[1]
    check(res.ok and #T.houses == 0 and removes(1) == 1, "那塊也拆掉，只送一次 remove delta")
    check(oneForeign(104, "thief") and fr.y == 106 and fr.w == 8 and fr.h == 4 and lockedAt == false,
        "那塊另送一次 foreignRemove（範圍＋換回前的屋主），在放鎖之後")
    check(#T.syncs == syncs0 and T.logged("OWNER_DRIFT") and #R.tomb(1).rects == 2,
        "不廣播（客戶端會把它加回去）；寫 OWNER_DRIFT；tombstone 照樣記兩塊")

    T.section("放棄：兩塊屋主都不是標記（單塊屋同理：照標記一塊都找不到）")
    MSH = T.boot()
    R = MSH.Registry
    alice = T.player({ name = "alice", x = 102, y = 102, items = { D1 } })
    res = T.cmd(alice, "create", { rects = L(100, 100), deedType = D1, title = "L" })
    rec = R.get(res.claimId)
    steal(pieceAt(100), "thief", 1)
    steal(pieceAt(104), "thief2", 1)
    res = T.cmd(alice, "release", { claimId = 1, expectedRevision = rec.revision })
    check(res.ok and #T.houses == 0 and removes(1) == 1 and #T.broadcastsOf("foreignRemove") == 2,
        "兩塊都拆、remove delta 一次、foreignRemove 各一次")

    T.section("放棄：同範圍但建立時間不同的原版屋不是自己的塊，不動")
    MSH = T.boot()
    R, N = MSH.Registry, MSH.Native
    alice = T.player({ name = "alice", x = 102, y = 102, items = { D1 } })
    res = T.cmd(alice, "create", { rects = L(100, 100), deedType = D1, title = "L" })
    rec = R.get(res.claimId)
    local gone = pieceAt(104)
    N.remove(gone)
    SafeHouse.addSafeHouse(104, 106, 8, 4, "innocent").created = gone.created + 1
    res = T.cmd(alice, "release", { claimId = 1, expectedRevision = rec.revision })
    check(res.ok and pieceAt(104) ~= nil and pieceAt(104).owner == "innocent" and #T.broadcastsOf("foreignRemove") == 0
        and not T.logged("OWNER_DRIFT"), "指紋對不上：原版屋留著、屋主照舊、不送 foreignRemove、不寫 OWNER_DRIFT")

    T.section("管理員放棄隔離中的屋：屋主不是標記的塊一樣換回再拆")
    MSH = T.boot()
    R = MSH.Registry
    alice = T.player({ name = "alice", x = 102, y = 102, items = { D1 } })
    res = T.cmd(alice, "create", { rects = L(100, 100), deedType = D1, title = "L" })
    rec = R.get(res.claimId)
    R.markQuarantined(rec, "TEST")
    steal(pieceAt(104), "thief", 1)
    sweepNow()
    check(pieceAt(104).owner == "thief", "（前置）隔離中：收斂不換回")
    res = T.cmd(T.player({ name = "admin1", admin = true }), "adminRecover", { claimId = 1, action = "release" })
    check(res.ok and #T.houses == 0 and oneForeign(104, "thief"), "管理員放棄：兩塊都拆、那塊送 foreignRemove")

    T.section("管理員放棄沒有指紋的隔離紀錄：同範圍別人的原版屋不動")
    MSH = T.boot()
    R, N = MSH.Registry, MSH.Native
    alice = T.player({ name = "alice", x = 102, y = 102, items = { D1 } })
    res = T.cmd(alice, "create", { rects = L(100, 100), deedType = D1, title = "L" })
    rec = R.get(res.claimId)
    R.markQuarantined(rec, "TEST")
    N.remove(pieceAt(104))
    rec.rects[2].created = nil
    SafeHouse.addSafeHouse(104, 106, 8, 4, "innocent")
    res = T.cmd(T.player({ name = "admin1", admin = true }), "adminRecover", { claimId = 1, action = "release" })
    check(res.ok and pieceAt(104) ~= nil and pieceAt(104).owner == "innocent" and pieceAt(100) == nil
        and #T.broadcastsOf("foreignRemove") == 0 and not T.logged("OWNER_DRIFT"),
        "只拆自己標記的那塊；只比得到範圍的原版屋不換屋主、不拆、不送 foreignRemove")

    -- 放棄拆到一半失敗：換回的塊照實際結果通知客戶端（拆了送 foreignRemove、留著的再廣播標記屋主）
    local function failingRelease(stolenX, failX)
        MSH = T.boot()
        R, N = MSH.Registry, MSH.Native
        alice = T.player({ name = "alice", x = 102, y = 102, items = { D1 } })
        res = T.cmd(alice, "create", { rects = L(100, 100), deedType = D1, title = "L" })
        rec = R.get(res.claimId)
        steal(pieceAt(stolenX), "thief", 1)
        local stuck, realRemove = pieceAt(failX), N.remove
        N.remove = function(h)
            if h == stuck then return false end
            return realRemove(h)
        end
        local s0 = #T.syncs
        res = T.cmd(alice, "release", { claimId = 1, expectedRevision = rec.revision })
        N.remove = realRemove
        local synced = nil
        for i = s0 + 1, #T.syncs do if T.syncs[i].house.x == stolenX then synced = T.syncs[i] end end
        return synced
    end
    T.section("放棄拆到一半失敗：換回的那塊已經拆掉 → 只送 foreignRemove")
    local synced = failingRelease(100, 104)
    check(res.code == "RELEASE_FAILED" and rec.lifecycle == "quarantined" and pieceAt(100) == nil
        and oneForeign(100, "thief") and synced == nil and removes(1) == 0,
        "隔離、那塊已拆：送 foreignRemove、不廣播、不送 remove delta")
    T.section("放棄拆到一半失敗：換回的那塊還留著 → foreignRemove＋廣播標記屋主")
    synced = failingRelease(104, 100)
    check(res.code == "RELEASE_FAILED" and pieceAt(104).owner == "@MSH:1" and oneForeign(104, "thief")
        and synced ~= nil and synced.owner == "@MSH:1", "那塊留著：送 foreignRemove，並廣播屋主是標記")

    T.section("放棄中（releasing）：收斂換回屋主、拆掉，那塊送 foreignRemove、不廣播")
    MSH = T.boot()
    R = MSH.Registry
    alice = T.player({ name = "alice", x = 102, y = 102, items = { D1 } })
    res = T.cmd(alice, "create", { rects = L(100, 100), deedType = D1, title = "L" })
    rec = R.get(res.claimId)
    steal(pieceAt(104), "mallory", 1)
    R.markReleasing(rec, "op-test")
    syncs0 = #T.syncs
    sweepNow()
    check(#T.houses == 0 and removes(1) == 1 and oneForeign(104, "mallory") and #T.syncs == syncs0,
        "兩塊都拆、remove delta 一次、換回的那塊送 foreignRemove、不廣播")

    T.section("放棄中（releasing）：收斂換回的那塊拆不掉 → 隔離、foreignRemove＋廣播標記屋主")
    MSH = T.boot()
    R, N = MSH.Registry, MSH.Native
    alice = T.player({ name = "alice", x = 102, y = 102, items = { D1 } })
    res = T.cmd(alice, "create", { rects = L(100, 100), deedType = D1, title = "L" })
    rec = R.get(res.claimId)
    local stuck = pieceAt(104)
    steal(stuck, "mallory", 1)
    R.markReleasing(rec, "op-test")
    local realRemove = N.remove
    N.remove = function(h)
        if h == stuck then return false end
        return realRemove(h)
    end
    syncs0 = #T.syncs
    sweepNow()
    N.remove = realRemove
    synced = nil
    for i = syncs0 + 1, #T.syncs do if T.syncs[i].house == stuck then synced = T.syncs[i] end end
    check(rec.lifecycle == "quarantined" and stuck.owner == "@MSH:1" and oneForeign(104, "mallory")
        and synced ~= nil and synced.owner == "@MSH:1" and removes(1) == 0,
        "隔離；那塊還在：送 foreignRemove，並廣播屋主是標記、不送 remove delta")

    T.section("撤銷：先把人從每一塊移掉才傳送")
    MSH = T.boot()
    R, N = MSH.Registry, MSH.Native
    alice = T.player({ name = "alice", x = 501, y = 501 })
    bob = T.player({ name = "bob", x = 503.5, y = 504.5 })
    -- 第二塊的落點 (501, 503) 在第一塊裡：被移出第二塊的人會落進第一塊
    local rr = R.newRecord({ claimId = R.allocId(), rects = { r(500, 500, 2, 6), r(502, 504, 4, 2) }, title = "k",
        owner = "alice", source = MSH.SOURCE.DEED, deedTier = 1, createdAt = T.now,
        grants = { { user = "bob", bits = MSH.SHARE.MEMBER } } })
    local kb = N.build(rr, {})
    for i, h in ipairs(kb) do rr.rects[i].created = h:getDatetimeCreated() end
    R.put(rr)
    sweepNow()
    local stillListed = nil
    local origRevoke = N.revoke
    N.revoke = function(house, user)
        if stillListed == nil then
            stillListed = false
            for _, h in ipairs(kb) do if h.players:contains(user) then stillListed = true end end
        end
        return origRevoke(house, user)
    end
    res = T.cmd(alice, "unshareMany", { claimId = rr.claimId, expectedRevision = rr.revision, users = { "bob" } })
    N.revoke = origRevoke
    check(res.ok and stillListed == false, "第一次傳送前，bob 已不在任何一塊的名單")
    check(bob.x == 501 and bob.y == 503 and not kb[1].players:contains("bob") and not kb[2].players:contains("bob"),
        "bob 從第二塊被傳到 (501, 503)，落進第一塊也不在名單（下一次越界檢查會再傳出）")

    T.section("撤銷：屋主不是標記的塊先換回再撤銷（那塊也傳出、不留 NOT_CANONICAL）")
    local carol = T.player({ name = "carol", x = 503.5, y = 504.5 })
    res = T.cmd(alice, "share", { claimId = rr.claimId, expectedRevision = rr.revision, targetUsername = "carol",
        bits = MSH.SHARE.MEMBER })
    check(res.ok, "（前置）分享給 carol")
    local id = rr.claimId
    steal(kb[2], "thief", id)
    local revoked = {}
    N.revoke = function(house, user)
        revoked[#revoked + 1] = house
        return origRevoke(house, user)
    end
    res = T.cmd(alice, "unshareMany", { claimId = id, expectedRevision = rr.revision, users = { "carol" } })
    N.revoke = origRevoke
    check(res.ok and kb[2].owner == "@MSH:" .. id and not kb[1].players:contains("carol")
        and not kb[2].players:contains("carol") and #revoked == 2, "那塊換回標記；兩塊都移掉 carol、各 revoke 一次")
    check(carol.x == 501 and carol.y == 503 and oneForeign(502, "thief"),
        "carol 從換回的那塊被傳出；那塊送 foreignRemove")
    sweepNow()
    check(not T.logged("NOT_CANONICAL"), "之後的收斂不再記 ROSTER_REMOVED NOT_CANONICAL")

    T.section("改權限（沒人增減）：換回屋主的塊也要廣播標記屋主")
    T.player({ name = "dave", x = 900, y = 900 })
    res = T.cmd(alice, "share", { claimId = id, expectedRevision = rr.revision, targetUsername = "dave",
        bits = MSH.SHARE.MEMBER })
    check(res.ok, "（前置）分享給 dave")
    steal(kb[2], "thief", id)
    local before = #T.syncs
    res = T.cmd(alice, "shareEdit", { claimId = id, expectedRevision = rr.revision, users = { "dave" },
        add = MSH.SHARE.USE, remove = 0 })
    local last = nil
    for i = before + 1, #T.syncs do if T.syncs[i].house == kb[2] then last = T.syncs[i] end end
    check(res.ok and kb[2].owner == "@MSH:" .. id and last ~= nil and last.owner == "@MSH:" .. id
        and #T.broadcastsOf("foreignRemove") == 2, "那塊換回標記，並廣播一次（屋主是標記）、送 foreignRemove")

    T.section("校正：客戶端少報一塊就補送整間")
    MSH = T.boot()
    R, N = MSH.Registry, MSH.Native
    alice = T.player({ name = "alice", x = 102, y = 102, items = { D1 } })
    res = T.cmd(alice, "create", { rects = L(100, 100), deedType = D1 })
    local syncs = #T.syncs
    T.cmd(alice, "calibrate", { houses = { { claimId = 1, x = 100, y = 100, w = 4, h = 10 } } })
    check(#T.syncs == syncs + 2, "只報第一塊：兩塊都重新廣播")
    T.advance(15000)
    syncs = #T.syncs
    T.cmd(alice, "calibrate", { houses = { { claimId = 1, x = 100, y = 100, w = 4, h = 10 },
        { claimId = 1, x = 104, y = 106, w = 8, h = 4 } } })
    check(#T.syncs == syncs, "兩塊都報了：不廣播")

    T.section("名單容量：每塊各算一份")
    local maxNames = MSH.LIMIT.NATIVE_NAMES
    MSH.LIMIT.NATIVE_NAMES = 3
    T.player({ name = "bob", x = 500, y = 500 })
    rec = R.get(1)
    res = T.cmd(alice, "share", { claimId = 1, expectedRevision = rec.revision, targetUsername = "bob",
        bits = MSH.SHARE.MEMBER })
    check(res.code == "ROSTER_FULL", "兩塊的屋：屋主 2 份＋新成員 2 份＝4，超過 3")
    MSH.LIMIT.NATIVE_NAMES = 4
    res = T.cmd(alice, "share", { claimId = 1, expectedRevision = rec.revision, targetUsername = "bob",
        bits = MSH.SHARE.MEMBER })
    check(res.ok and housesOf("@MSH:1")[2].players:contains("bob"), "（對照）上限 4：分享成功，兩塊都有 bob")
    MSH.LIMIT.NATIVE_NAMES = maxNames

    T.section("改名與重新框選")
    rec = R.get(1)
    res = T.cmd(alice, "rename", { claimId = 1, title = "新名", expectedRevision = rec.revision })
    local named = housesOf("@MSH:1")
    check(res.ok and named[1].title == "新名" and named[2].title == "新名", "改名：每一塊的標題都改")
    rec = R.get(1)
    local U = { r(100, 100, 4, 10), r(104, 106, 4, 4), r(108, 100, 4, 10) }
    res = T.cmd(alice, "redraw", { claimId = 1, rects = U, expectedRevision = rec.revision })
    check(res.ok and res.replaced == 1 and #res.rects == 3 and #housesOf(MSH.marker(res.claimId)) == 3
        and #housesOf("@MSH:1") == 0 and removes(1) == 1, "兩塊重畫成 U 形三塊：新屋三個原生、舊屋全拆")
    check(R.get(res.claimId).grants[1].user == "bob" and housesOf(MSH.marker(res.claimId))[3].players:contains("bob"),
        "分享照搬到新屋的每一塊")

    T.section("重新框選：拆舊屋拆到一半失敗，舊屋補回來")
    MSH = T.boot()
    R, N = MSH.Registry, MSH.Native
    alice = T.player({ name = "alice", x = 102, y = 102, items = { D1 } })
    res = T.cmd(alice, "create", { rects = L(100, 100), deedType = D1 })
    rec = R.get(res.claimId)
    local oldHouses = housesOf("@MSH:1")
    local origRemove = N.remove
    N.remove = function(h)
        if h == oldHouses[2] then return false end   -- 第二塊拆不掉（第一塊已經拆了）
        return origRemove(h)
    end
    res = T.cmd(alice, "redraw", { claimId = 1, rects = { r(100, 100, 6, 10) }, expectedRevision = rec.revision })
    N.remove = origRemove
    local back = housesOf("@MSH:1")
    check(not res.ok and res.code == "RELEASE_FAILED" and #housesOf("@MSH:2") == 0, "重畫失敗、新屋拆掉")
    check(rec.lifecycle == "active" and #back == 2 and back[1] == oldHouses[2] and back[2].x == 100 and back[2].h == 10,
        "舊屋回 active：拆掉的第一塊補回來，沒拆掉的第二塊還是原來那個")

    T.section("孤兒接回：同標記的原生是同一間的各塊")
    MSH = T.boot({ beforeStart = function()
        SafeHouse.addSafeHouse(600, 600, 4, 10, "@MSH:7").players:add("alice")
        SafeHouse.addSafeHouse(604, 606, 8, 4, "@MSH:7").players:add("alice")
        SafeHouse.addSafeHouse(700, 700, 4, 4, "@MSH:8")
        SafeHouse.addSafeHouse(700, 700, 4, 4, "@MSH:8")
    end })
    R = MSH.Registry
    local orphan, twin = R.get(7), R.get(8)
    check(orphan ~= nil and orphan.lifecycle == "quarantined" and orphan.quarantineReason == "RECOVERED"
        and #orphan.rects == 2, "兩塊相連：RECOVERED，兩塊都記進紀錄")
    check(twin ~= nil and twin.quarantineReason == "RECOVERED_DUPLICATE", "同一塊兩個原生：RECOVERED_DUPLICATE")
    local admin = T.player({ name = "admin1", admin = true })
    res = T.cmd(admin, "adminRecover", { claimId = 7, action = "rebind", targetUsername = "alice" })
    check(res.ok and orphan.lifecycle == "active" and orphan.owner == "alice"
        and orphan.rects[2].created == housesOf("@MSH:7")[2].created, "管理員接回：轉 active，兩塊的指紋對上")
    res = T.cmd(admin, "adminRecover", { claimId = 8, action = "rebind", targetUsername = "alice" })
    check(res.code == "WRONG_LIFECYCLE" and res.reason == "NATIVE_MISMATCH" and twin.lifecycle == "quarantined",
        "重複的那間不能接回")

    T.section("舊存檔：schema 1 的單塊紀錄升級")
    local old = nil
    MSH = T.boot({ beforeStart = function()
        local md = ModData.getOrCreate("MinidoracatSafehouse")
        md.schemaVersion, md.protocolVersion, md.generation, md.nextClaimId, md.bootSeq = 1, 1, 3, 3, 1
        old = SafeHouse.addSafeHouse(800, 800, 6, 6, "@MSH:1")
        old.players:add("alice")
        md.claims = { [1] = { claimId = 1, revision = 2, lifecycle = "active", rect = r(800, 800, 6, 6), title = "old",
            deedTier = 1, owner = "alice", source = "deed", grants = {}, nativeCreatedAt = old.created, bootSeen = 1,
            createdAt = T.now } }
        md.tombs = { [2] = "900,900,5,5," .. tostring(T.now) .. ",1," .. tostring(T.now), [3] = "-1,-1,-1,-1,-1,1,5" }
    end })
    R = MSH.Registry
    rec = R.get(1)
    check(R.md.schemaVersion == 2 and rec ~= nil and rec.lifecycle == "active" and rec.rect == nil and #rec.rects == 1
        and rec.rects[1].x == 800 and rec.rects[1].created == old.created, "紀錄的範圍與指紋變成第一塊，照常 active")
    check(#housesOf("@MSH:1") == 1 and housesOf("@MSH:1")[1] == old, "原本的原生認得出來，不重建、不隔離")
    local t2, t3 = R.tomb(2), R.tomb(3)
    check(t2 ~= nil and t2.rects[1].x == 900 and t2.rects[1].created == T.now and t2.bootSeen == 1
        and t3 ~= nil and t3.rects == nil and t3.releasedAt == 5, "舊 tombstone 換成新格式（沒有範圍的只留時間）")

    T.section("沙盒 MaxPieces：調高可以多塊；調低後已建好的照舊，重新框選照新上限")
    MSH = T.boot({ sandbox = { MaxPieces = 6 } })
    R = MSH.Registry
    alice = T.player({ name = "alice", x = 1000.5, y = 1000.5, items = { D1 } })
    -- 階梯：每階 2 格高、往下每階多 2 格寬，n 階剛好要 n 塊
    local function stairs(n)
        local out = {}
        for i = 0, n - 1 do out[#out + 1] = r(1000, 1000 + i * 2, (i + 1) * 2, 2) end
        return out
    end
    res = T.cmd(alice, "create", { rects = stairs(5), deedType = D1 })
    local fiveId = res.claimId
    check(res.ok and #housesOf(MSH.marker(fiveId)) == 5, "MaxPieces 6：五塊建成五個原生")
    syncs = #T.syncs
    T.cmd(alice, "calibrate", { houses = {} })
    check(#T.syncs == syncs + 5, "客戶端少報這間：五塊一起重新廣播（一次校正的上限放得下一整間）")
    MSH = T.boot({ keepGmd = true, keepFiles = true, keepHouses = true, sandbox = { MaxPieces = 4 } })
    R = MSH.Registry
    sweepNow()
    rec = R.get(fiveId)
    check(rec ~= nil and rec.lifecycle == "active" and #rec.rects == 5 and #housesOf(MSH.marker(fiveId)) == 5,
        "調回 4 後重開：五塊的那間照常 active，不隔離、不拆")
    alice = T.player({ name = "alice", x = 1000.5, y = 1000.5 })
    res = T.cmd(alice, "redraw", { claimId = fiveId, rects = stairs(5), expectedRevision = rec.revision })
    check(res ~= nil and res.code == "BAD_SHAPE" and res.reason == "PIECES" and #housesOf(MSH.marker(fiveId)) == 5,
        "調回 4 後重新框選五塊：BAD_SHAPE PIECES，舊屋不動")
    T.advance(2000)
    res = T.cmd(alice, "redraw", { claimId = fiveId, rects = stairs(4), expectedRevision = rec.revision })
    check(res ~= nil and res.ok and #housesOf(MSH.marker(res.claimId)) == 4 and #housesOf(MSH.marker(fiveId)) == 0,
        "（對照）重新框選四塊：照常換成新屋")

    T.section("細分權限：claimAt 內聯後和逐筆呼叫 Rect.listContains 一樣")
    MSH = T.boot()
    R = MSH.Registry
    local LC, P = MSH.LIFECYCLE, MSH.Permissions
    -- 規格：內聯前的寫法
    local function spec(x, y)
        for id, sr in pairs(R.md.claims) do
            if MSH.isInt(id) and type(sr) == "table" and not sr.malformed and MSH.GUARDED[sr.lifecycle]
                and MSH.Rect.listContains(sr.rects, x, y) then
                return sr
            end
        end
        return nil
    end
    local function put(rects, lifecycle)
        local pr = R.newRecord({ claimId = R.allocId(), rects = rects, title = "c", owner = "alice", source = MSH.SOURCE.DEED,
            deedTier = 1, createdAt = T.now, lifecycle = lifecycle })
        R.put(pr)
        return pr
    end
    R.md.claims[0] = { lifecycle = LC.ACTIVE, rects = {} }   -- 沒驗過的紀錄（見下面 id ≤ 0），沒有塊
    check(P.claimAt(nil, nil) == nil, "受保護的紀錄都沒有塊：座標不是數字也照舊回 nil（碰到第一塊才取整）")
    local A = put(L(100, 100))                                 -- 兩塊
    local lapsed = put({ r(120, 100, 6, 6) }, LC.LAPSED)
    put({ r(100, 120, 6, 6) }, LC.RELEASING)
    put({ r(110, 120, 6, 6) }, LC.QUARANTINED)
    put({ r(120, 120, 6, 6) }).malformed = true
    local o1, o2 = put({ r(140, 100, 10, 6) }), put({ r(145, 100, 10, 6) })   -- 部分重疊：接管沒排除的那種
    R.md.claims[1.5] = { lifecycle = LC.ACTIVE, rects = { r(130, 100, 4, 4) } }       -- 不是整數的 id
    R.md.claims[math.huge] = { lifecycle = LC.ACTIVE, rects = { r(130, 110, 4, 4) } }
    R.md.claims[R.allocId()] = "junk"
    R.md.claims[R.allocId()] = true
    -- id ≤ 0 不會被驗證（quarantineMalformed 只記 MALFORMED_KEY）：範圍中間有洞、座標是數字字串、邊界是小數
    local zero = { lifecycle = LC.ACTIVE, rects = { r(100, 130, 4, 4), nil, r(110, 130, 4, 4) } }
    local negative = { lifecycle = LC.ACTIVE, rects = { { x = "120", y = "130", w = 4, h = 4 } } }
    local frac = { lifecycle = LC.ACTIVE, rects = { { x = 125.5, y = 130, w = 4, h = 4 } } }
    R.md.claims[0], R.md.claims[-1], R.md.claims[-2] = zero, negative, frac
    local n = 0
    for y = 95, 135, 0.5 do                                    -- x 兩個方向都掃：記住上一間的快取在重疊處會和逐筆掃不同
        for x = 95, 160, 0.5 do
            if P.claimAt(x, y) ~= spec(x, y) then n = n + 1 end
        end
        for x = 160, 95, -0.5 do
            if P.claimAt(x, y) ~= spec(x, y) then n = n + 1 end
        end
    end
    local overlap = spec(147, 103)
    check(n == 0 and P.claimAt(101.5, 109.9) == A and P.claimAt(105, 107) == A and P.claimAt(121, 101) == lapsed
        and (overlap == o1 or overlap == o2) and P.claimAt(101, 131) == zero and P.claimAt(111, 131) == nil
        and P.claimAt(121, 131) == negative and P.claimAt(125.75, 131) == nil and P.claimAt(126, 131) == frac,
        "各種 lifecycle、malformed、不是整數的 id、部分重疊、沒驗過的紀錄（有洞、數字字串、小數邊界）、小數座標：和逐筆掃一樣")
end
