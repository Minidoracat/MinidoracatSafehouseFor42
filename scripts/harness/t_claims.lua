-- Claims：建立、預檢、放棄、重新框選、改名、清單與詳細（計畫 §7.1-§7.6、§6.4、§10.3、§12.1 第 1、4、6、9、14、18、27、30、32 項）。
return function(T)
    local check = T.check
    local D1, D2, D3, D4 = "MinidoracatSafehouse.Deed1", "MinidoracatSafehouse.Deed2",
        "MinidoracatSafehouse.Deed3", "MinidoracatSafehouse.Deed4"
    local MSH, R

    local function boot(opts)
        MSH = T.boot(opts)
        R = MSH.Registry
        return MSH
    end
    local function rect(x, y, w, h) return { x = x, y = y, w = w, h = h } end
    local function deeds(p, t) return p.inv:getAllTypeRecurse(t):size() end
    local function recCount() return #R.list() end
    -- 直接放一筆紀錄（＋原生），不經指令
    local function seed(owner, r, f)
        f = f or {}
        local id = R.allocId()
        local rec = R.newRecord({ claimId = id, rects = { r }, title = f.title or "t", owner = owner,
            source = f.source or MSH.SOURCE.DEED, deedTier = f.tier or 1, createdAt = f.createdAt or T.now,
            grants = f.grants })
        if f.lifecycle then rec.lifecycle = f.lifecycle end
        if not f.noNative then
            local hs = MSH.Native.build(rec, {})[1]
            rec.rects[1].created = hs:getDatetimeCreated()
        end
        R.put(rec)
        return rec
    end
    -- 塞滿 tombstone 軟上限（released 只留在 md.tombs）
    local function fillTombs(y)
        for i = 1, MSH.LIMIT.TOMBSTONE_SOFT do
            R.markReleased(seed("u" .. i, rect(i * 6, y, 5, 5), { noNative = true }), "RELEASED", T.now)
        end
    end
    -- 被拒的建立：結果碼相符，而且原生、紀錄、地契、物品同步、nextClaimId 都沒變
    local function rejects(p, args, code, label, deedType)
        local houses, recs, syncs, nextId = #T.houses, recCount(), #T.itemSyncs, R.md.nextClaimId
        local before = deedType and deeds(p, deedType)
        local res = T.cmd(p, "create", args)
        local same = #T.houses == houses and recCount() == recs and #T.itemSyncs == syncs and R.md.nextClaimId == nextId
            and (deedType == nil or deeds(p, deedType) == before)
        check(res ~= nil and res.code == code and same, label .. "（實際 " .. tostring(res and res.code) .. "）")
        return res
    end
    -- 每人可以建好幾間（測別的規則時用；名額另有一節）
    local function many(extra)
        local t = { Tier1FreeSlots = 5, Tier2FreeSlots = 5 }
        for k, v in pairs(extra or {}) do t[k] = v end
        return t
    end

    T.section("建立：地契模式 happy path、replay、巢狀背包")
    boot()
    local alice = T.player({ name = "alice", x = 105, y = 105, items = { D1 } })
    local lockedAt = {}
    local origBroadcast = MSH.Native.broadcast
    MSH.Native.broadcast = function(h)
        lockedAt[#lockedAt + 1] = MSH.Srv.locked
        return origBroadcast(h)
    end
    local origSendRemove = sendRemoveItemFromContainer
    sendRemoveItemFromContainer = function(c, item)
        lockedAt[#lockedAt + 1] = MSH.Srv.locked
        return origSendRemove(c, item)
    end
    local res = T.cmd(alice, "create", { rects = { rect(100, 100, 10, 10) }, deedType = D1, title = " 我的家 " }, "create-0001")
    sendRemoveItemFromContainer = origSendRemove
    MSH.Native.broadcast = origBroadcast
    check(res.ok and res.claimId == 1 and res.revision == 1 and res.deedTier == 1 and res.title == "我的家",
        "地契建立成功、標題清理")
    check(deeds(alice, D1) == 0, "地契已扣除")
    check(#T.itemSyncs == 1 and T.itemSyncs[1].op == "remove" and T.itemSyncs[1].container == alice.inv,
        "物品移除有同步給客戶端（用移除前的容器）")
    local hs = T.houseOf("@MSH:1")
    check(hs ~= nil and hs.players:contains("alice") and hs.title == "我的家", "原生 owner＝@MSH:1、屋主在名單、標題")
    local rec = R.get(1)
    check(rec.owner == "alice" and rec.source == "deed" and rec.deedTier == 1 and rec.lifecycle == "active"
        and rec.createdAt == T.now and rec.rects[1].created == hs.created and rec.revision == 1, "紀錄欄位")
    check(#T.syncs == 1 and #lockedAt == 2 and lockedAt[1] == false and lockedAt[2] == false,
        "原生廣播與物品同步都在放鎖之後才送")
    alice.inv:AddItem(D1)
    res = T.cmd(alice, "create", { rects = { rect(100, 100, 10, 10) }, deedType = D1, title = " 我的家 " }, "create-0001")
    check(res.ok and res.replay and res.claimId == 1 and deeds(alice, D1) == 1 and #T.houses == 1 and recCount() == 1,
        "同 requestId 重送：回原結果、不再扣第二張地契")
    R.setOverride("alice", 5)
    rejects(alice, { rects = { rect(101, 101, 10, 10) }, deedType = D1 }, "OVERLAP", "第二個重疊的建立被拒、只扣了一張", D1)

    boot({ sandbox = { Tier2FreeSlots = 1 } })
    local bob = T.player({ name = "bob", x = 210, y = 210 })
    local bag = T.bag()
    bag.inner:AddItem(D2)
    bob.inv:AddItem(bag)
    res = T.cmd(bob, "create", { rects = { rect(200, 200, 30, 30) }, deedType = D2 })
    check(res.ok and res.deedTier == 2 and R.get(res.claimId).title == "bob", "巢狀背包裡的 2 級地契；沒給標題用屋主名")
    check(deeds(bob, D2) == 0 and T.itemSyncs[1].container == bag.inner, "從背包內的容器移除並同步")

    T.section("建立：免費模式")
    boot({ sandbox = { CreateMode = 2 } })
    local carol = T.player({ name = "carol", x = 305, y = 305, items = { D1 } })
    rejects(carol, { rects = { rect(300, 300, 10, 10) }, deedType = D1 }, "BAD_DEED", "免費模式帶地契：BAD_DEED", D1)
    local big = rejects(carol, { rects = { rect(300, 300, 49, 10) } }, "TOO_BIG", "免費模式外框超過免費上限（預設 48）")
    check(big.maxSide == 48 and big.maxArea == 576, "TOO_BIG 帶上限")
    res = T.cmd(carol, "create", { rects = { rect(300, 300, 10, 10) } })
    check(res.ok and R.get(res.claimId).source == "free" and res.deedTier == 1 and deeds(carol, D1) == 1
        and #T.itemSyncs == 0, "免費模式建立：source free、不碰地契")
    carol.x = 335
    rejects(carol, { rects = { rect(330, 300, 10, 10) } }, "QUOTA_FULL", "免費模式名額以 tier1 計")

    T.section("建立：逐項拒絕（原生、紀錄、地契都不變）")
    boot()
    local p = T.player({ name = "dave", x = 1005, y = 1005, items = { D1, D4 } })
    local good = rect(1000, 1000, 10, 10)
    p.dead = true
    rejects(p, { rects = { good }, deedType = D1 }, "DEAD", "死亡", D1)
    p.dead = false
    T.serverOptions.SafehouseDaySurvivedToClaim = "7"
    p.hours = 10
    rejects(p, { rects = { good }, deedType = D1 }, "NOT_SURVIVED", "存活天數不足（原生 hasNotSurvivedEnoughToClaim）", D1)
    T.serverOptions.SafehouseDaySurvivedToClaim = "0"
    rejects(p, { rects = { rect(1020, 1000, 10, 10) }, deedType = D1 }, "NOT_ON_SITE", "人不在範圍內", D1)
    p.x, p.y = 1010, 1005
    rejects(p, { rects = { good }, deedType = D1 }, "NOT_ON_SITE", "半開：站在右邊界外一格不算在場", D1)
    p.x, p.y = 1005.7, 1009.9
    rejects(p, { rects = { good } }, "NO_DEED", "地契模式沒帶地契", D1)
    rejects(p, { rects = { good }, deedType = D2 }, "NO_DEED", "背包裡沒有這種地契", D1)
    rejects(p, { rects = { good }, deedType = D4 }, "TIER_DISABLED", "未啟用的等級", D4)
    local tb = rejects(p, { rects = { rect(1000, 1000, 49, 10) }, deedType = D1 }, "TOO_BIG", "超過 1 級外框上限 48", D1)
    check(tb.maxSide == 48 and tb.maxArea == 576, "TOO_BIG 帶該級上限")
    T.sandbox("Tier1Area", 50)
    rejects(p, { rects = { good }, deedType = D1 }, "TOO_BIG", "超過 1 級面積", D1)
    T.sandbox("Tier1Area", 576)
    SafeHouse.addSafeHouse(1000, 1000, 2, 2, "stranger")
    rejects(p, { rects = { good }, deedType = D1 }, "ONLINE_ID_COLLISION", "和 foreign 原生同 onlineId", D1)
    T.houses = {}
    rejects(p, { rects = { good }, deedType = D1, title = "a[b]" }, "BAD_TITLE", "標題含 []", D1)
    rejects(p, { rects = { good }, deedType = D1, title = "   " }, "BAD_TITLE", "空白標題", D1)
    local eve = T.player({ name = "eve", x = 1002, y = 1002, z = 1 })
    local occ = rejects(p, { rects = { good }, deedType = D1 }, "OCCUPIED", "別人站在範圍內（任何 Z）", D1)
    check(occ.name == nil and occ.user == nil, "OCCUPIED 不帶名字")
    eve.x = 999
    local maxBytes, maxNames = MSH.LIMIT.REGISTRY_BYTES, MSH.LIMIT.NATIVE_NAMES
    MSH.LIMIT.REGISTRY_BYTES = 10
    rejects(p, { rects = { good }, deedType = D1 }, "REGISTRY_FULL", "registry 大小上限", D1)
    MSH.LIMIT.REGISTRY_BYTES, MSH.LIMIT.NATIVE_NAMES = maxBytes, 0
    rejects(p, { rects = { good }, deedType = D1 }, "ROSTER_FULL", "原生名單名字總數上限", D1)
    MSH.LIMIT.NATIVE_NAMES = maxNames

    -- Exclusions 結果碼原樣帶回（測試暫時覆寫）
    if MSH.Exclusions == nil then
        MSH.Exclusions = { roads = function() return nil end, resources = function() return nil end,
            status = function() return { resourceApi = false } end }
    end
    local E = MSH.Exclusions
    local origRoads, origRes = E.roads, E.resources
    E.roads = function() return "ROAD", { x = 1003, y = 1004, kind = "main" } end
    local rd = rejects(p, { rects = { good }, deedType = D1 }, "ROAD", "道路結果碼原樣帶回", D1)
    check(rd.x == 1003 and rd.y == 1004 and rd.kind == "main", "ROAD 帶格子與類別")
    E.roads = origRoads
    E.resources = function() return "RESOURCE_PENDING" end
    rejects(p, { rects = { good }, deedType = D1 }, "RESOURCE_PENDING", "資源點結果碼原樣帶回", D1)
    E.resources = origRes

    T.serverOptions.War = "true"
    T.tick(6)
    rejects(p, { rects = { good }, deedType = D1 }, "HEALTH_BLOCKED", "health blocked 時不能建立", D1)
    T.serverOptions.War = "false"
    T.tick(6)

    T.section("建立：交易失敗與反序回滾")
    T.noLocation = true
    local nextId = R.md.nextClaimId
    res = T.cmd(p, "create", { rects = { good }, deedType = D1 })
    check(res.code == "NATIVE_FAILED" and #T.houses == 0 and recCount() == 0 and deeds(p, D1) == 1
        and R.md.nextClaimId == nextId + 1, "location 推不出來：NATIVE_FAILED、地契保留、claimId 用掉")
    T.noLocation = false
    T.failRemove = true
    nextId = R.md.nextClaimId
    res = T.cmd(p, "create", { rects = { good }, deedType = D1 })
    check(res.code == "DEED_REMOVE_FAILED" and #T.houses == 0 and recCount() == 0 and deeds(p, D1) == 1
        and #T.itemSyncs == 0 and R.md.nextClaimId == nextId + 1 and #T.syncs == 0,
        "Remove 靜默失手：DEED_REMOVE_FAILED、原生已移除、claimId 用掉、不送同步")
    T.failRemove = false
    local origPut = R.put
    R.put = function() error("put boom") end
    res = T.cmd(p, "create", { rects = { good }, deedType = D1 })
    R.put = origPut
    check(res.code == "INTERNAL_ERROR" and #T.houses == 0 and recCount() == 0 and deeds(p, D1) == 1
        and p.inv:getFirstTypeRecurse(D1):getContainer() == p.inv and #T.itemSyncs == 0 and #T.syncs == 0
        and MSH.Srv.locked == false, "寫紀錄丟錯：反序回滾（原生移除、地契放回、不送網路）")
    check(T.logged("CREATE_ROLLBACK"), "回滾寫 audit")
    res = T.cmd(p, "create", { rects = { good }, deedType = D1 })
    check(res.ok and deeds(p, D1) == 0, "回滾後同一張地契可以正常建立")

    T.section("名額：每級各自的免費名額、legacy 先佔、個人上限只改 1 級、全服上限（使用者 2026-10-15 選 B）")
    boot({ sandbox = { Tier1FreeSlots = 0, Tier2FreeSlots = 2 } })
    local fay = T.player({ name = "fay", x = 2005, y = 2005, items = { D1, D1, D2, D2, D3 } })
    local older = seed("fay", rect(2100, 2100, 5, 5), { tier = 1, createdAt = T.now - 5000 })
    local newer = seed("fay", rect(2200, 2200, 5, 5), { tier = 2, createdAt = T.now - 1000 })
    local s = MSH.Claims.slots("fay", MSH.Settings.get())
    check(s.tiers[1].n == 0 and s.tiers[1].used == 0 and s.tiers[2].n == 2 and s.tiers[2].used == 1
        and s.ids[newer.claimId] and not s.ids[older.claimId], "1 級免費 0：1 級那間不佔免費名額，2 級那間佔 2 級的")
    rejects(fay, { rects = { rect(2000, 2000, 10, 10) }, deedType = D1 }, "QUOTA_FULL", "1 級沒有免費名額（也沒有付費名額）", D1)
    rejects(fay, { rects = { rect(2000, 2000, 10, 10) }, deedType = D3 }, "QUOTA_FULL", "2 級還有免費名額也不能給 3 級用", D3)
    res = T.cmd(fay, "create", { rects = { rect(2000, 2000, 10, 10) }, deedType = D2 })
    check(res.ok, "2 級用 2 級的第二個免費名額")
    fay.x = 2305
    fay.y = 2305
    local q = rejects(fay, { rects = { rect(2300, 2300, 10, 10) }, deedType = D2 }, "QUOTA_FULL", "2 級免費名額用完", D2)
    check(q.tier == 2 and q.buy == nil and q.rent == nil, "QUOTA_FULL 帶等級；沒有經濟中心就沒有付費選項")
    R.setOverride("fay", 1)
    s = MSH.Claims.slots("fay", MSH.Settings.get())
    check(s.tiers[1].n == 1 and s.tiers[1].used == 1 and s.ids[older.claimId] and s.tiers[2].n == 2,
        "個人上限 1：只改 1 級（舊的 1 級那間補上），2 級還是全服的 2")
    rejects(fay, { rects = { rect(2300, 2300, 10, 10) }, deedType = D1 }, "QUOTA_FULL", "個人上限 1 用完", D1)
    R.setOverride("fay", 2)
    res = T.cmd(fay, "create", { rects = { rect(2300, 2300, 10, 10) }, deedType = D1 })
    check(res.ok, "個人上限 2：1 級可以再建")
    fay.x = 2405
    rejects(fay, { rects = { rect(2400, 2300, 10, 10) }, deedType = D2 }, "QUOTA_FULL", "個人上限不加到 2 級", D2)
    boot({ sandbox = { Tier1FreeSlots = 2 } })
    seed("gus", rect(2400, 2400, 5, 5), { source = MSH.SOURCE.LEGACY, createdAt = T.now })
    seed("gus", rect(2500, 2500, 5, 5), { source = MSH.SOURCE.LEGACY, createdAt = T.now })
    local gus = T.player({ name = "gus", x = 2605, y = 2605, items = { D1 } })
    s = MSH.Claims.slots("gus", MSH.Settings.get())
    check(s.tiers[1].used == 2, "legacy 先佔 1 級的免費名額")
    rejects(gus, { rects = { rect(2600, 2600, 10, 10) }, deedType = D1 }, "QUOTA_FULL", "legacy 佔滿後新建要付費名額", D1)
    boot()
    for i = 1, MSH.LIMIT.MAX_CLAIMS do
        seed("u" .. i, rect(i * 20, 5000, 5, 5), { noNative = true })
    end
    local ivy = T.player({ name = "ivy", x = 9005, y = 9005, items = { D1 } })
    rejects(ivy, { rects = { rect(9000, 9000, 10, 10) }, deedType = D1 }, "SERVER_FULL", "全服間數到頂", D1)
    -- 預檢撞到全服上限：玩家不會再按建立，稽核沒有 DENY；每種原因每小時一行（卡 #484）
    local function fullPreviews(code)
        T.advance(1000)   -- 預檢每人 500 ms 一次
        local r = T.cmd(ivy, "preview", { rects = { rect(9000, 9000, 10, 10) }, deedType = D1 })
        local n, bad = 0, r == nil or r.pass
        for _, line in ipairs(T.logs) do
            if string.find(line, "^PREVIEW_FULL\tivy\t%-\t" .. code) then n = n + 1 end
        end
        return bad and -1 or n
    end
    check(fullPreviews("SERVER_FULL") == 1 and fullPreviews("SERVER_FULL") == 1, "預檢撞到全服間數：連著兩次只記一行")
    T.advance(3600000)
    check(fullPreviews("SERVER_FULL") == 2, "過一小時再記一行")
    local names = MSH.LIMIT.NATIVE_NAMES
    MSH.LIMIT.NATIVE_NAMES = 1
    T.advance(3600000)
    local both = T.cmd(ivy, "preview", { rects = { rect(9000, 9000, 10, 10) }, deedType = D1 })
    local quota, lines = {}, { SERVER_FULL = 0, ROSTER_FULL = 0 }
    for _, c in ipairs(both.checks) do if c.name == "quota" then quota[#quota + 1] = c.code end end
    for _, line in ipairs(T.logs) do
        local c = string.match(line, "^PREVIEW_FULL\tivy\t%-\t([A-Z_]+)")
        if c then lines[c] = lines[c] + 1 end
    end
    check(#quota == 1 and quota[1] == "SERVER_FULL" and lines.SERVER_FULL == 3 and lines.ROSTER_FULL == 1,
        "間數和名單同時滿：玩家看到一個原因，同一次預檢稽核兩個都記")
    MSH.LIMIT.NATIVE_NAMES = names
    boot()
    fillTombs(6000)
    check(R.tombstoneCount() == MSH.LIMIT.TOMBSTONE_SOFT and recCount() == 0, "released 搬到 md.tombs、不留在 claims")
    ivy = T.player({ name = "ivy", x = 9005, y = 9005, items = { D1 } })
    rejects(ivy, { rects = { rect(9000, 9000, 10, 10) }, deedType = D1 }, "RECORDS_FULL", "tombstone 到軟上限：和間數滿不同碼", D1)
    check(fullPreviews("RECORDS_FULL") == 1, "預檢撞到釋出紀錄上限也記一行")

    -- 卡 #484／issue #3：清理只壓回「剛好等於」軟上限時，新建永遠被擋（到頂的判斷是 >=）
    MSH = T.boot({ keepGmd = true, keepFiles = true, keepHouses = true })
    R = MSH.Registry
    ivy = T.player({ name = "ivy", x = 9005, y = 9005, items = { D1 } })
    rejects(ivy, { rects = { rect(9000, 9000, 10, 10) }, deedType = D1 }, "RECORDS_FULL", "重開後、還沒清理：照樣到頂", D1)
    T.advance(61000)
    T.tick(1)
    res = T.cmd(ivy, "create", { rects = { rect(9000, 9000, 10, 10) }, deedType = D1 })
    check(res.ok and deeds(ivy, D1) == 0 and R.tombstoneCount() == MSH.LIMIT.TOMBSTONE_SOFT - 1,
        "tombstone 到頂：跨過重開、每分鐘清理一次之後能新建（實際 " .. tostring(res.code) .. "，剩 " .. R.tombstoneCount() .. " 筆）")

    T.section("重疊與間距")
    boot({ sandbox = many() })
    local jo = T.player({ name = "jo", x = 3005, y = 3002, items = { D1, D1, D1, D1, D1 } })
    SafeHouse.addSafeHouse(3010, 3000, 10, 10, "stranger")
    local ov = rejects(jo, { rects = { rect(3000, 3000, 11, 10) }, deedType = D1 }, "OVERLAP", "和 foreign 原生重疊", D1)
    check(ov.x == 3010 and ov.w == 10, "OVERLAP 帶衝突範圍")
    rejects(jo, { rects = { rect(3000, 3000, 9, 10) }, deedType = D1 }, "TOO_CLOSE", "foreign 也套 claimGap", D1)
    seed("kim", rect(3100, 3000, 10, 10))
    jo.x = 3111
    rejects(jo, { rects = { rect(3111, 3000, 5, 5) }, deedType = D1 }, "TOO_CLOSE", "別的屋主：差 1 格太近", D1)
    jo.x = 3112
    res = T.cmd(jo, "create", { rects = { rect(3112, 3000, 5, 5) }, deedType = D1 })
    check(res.ok, "別的屋主：差 2 格可以")
    jo.x = 3117
    res = T.cmd(jo, "create", { rects = { rect(3117, 3000, 5, 5) }, deedType = D1 })
    check(res.ok, "同一屋主緊鄰可以（不套間距）")
    jo.x = 3121
    rejects(jo, { rects = { rect(3121, 3000, 5, 5) }, deedType = D1 }, "OVERLAP", "同一屋主重疊不行", D1)
    local lapsed = seed("kim", rect(3200, 3000, 10, 10), { lifecycle = "lapsed", noNative = true })
    jo.x = 3205
    rejects(jo, { rects = { rect(3205, 3000, 10, 10) }, deedType = D1 }, "OVERLAP", "lapsed 紀錄照樣佔位", D1)
    jo.x = 3211
    rejects(jo, { rects = { rect(3211, 3000, 5, 5) }, deedType = D1 }, "TOO_CLOSE", "lapsed 紀錄也套間距", D1)
    lapsed.lifecycle = "quarantined"
    jo.x = 3205
    rejects(jo, { rects = { rect(3205, 3000, 10, 10) }, deedType = D1 }, "OVERLAP", "quarantined 紀錄照樣佔位", D1)
    local intersects = SafeHouse.intersects
    SafeHouse.intersects = function() error("不得呼叫原生 intersects") end
    jo.x = 3405
    res = T.cmd(jo, "create", { rects = { rect(3400, 3000, 10, 10) }, deedType = D1 })
    SafeHouse.intersects = intersects
    check(res.ok, "整個建立流程不呼叫原生 intersects")

    T.section("間距 0 與 16（走建立指令）")
    boot({ sandbox = { ClaimGap = 0 } })
    seed("kim", rect(3100, 3000, 10, 10))
    local gp = T.player({ name = "gp", x = 3112, y = 3002, items = { D1 } })
    res = T.cmd(gp, "create", { rects = { rect(3110, 3000, 5, 5) }, deedType = D1 })
    check(res.ok, "ClaimGap 0：別的屋主緊鄰可以")
    boot({ sandbox = { ClaimGap = 16 } })
    seed("kim", rect(3100, 3000, 10, 10))
    gp = T.player({ name = "gp", x = 3127, y = 3002, items = { D1 } })
    rejects(gp, { rects = { rect(3125, 3000, 5, 5) }, deedType = D1 }, "TOO_CLOSE", "ClaimGap 16：差 15 格太近", D1)
    res = T.cmd(gp, "create", { rects = { rect(3126, 3000, 5, 5) }, deedType = D1 })
    check(res.ok, "ClaimGap 16：差 16 格可以")

    T.section("同陣營間距（FactionClaimGap，使用者 2026-10-15，預設 0）")
    boot({ sandbox = many() })
    T.faction("wolves", "kim", { "fx" })
    seed("kim", rect(3100, 3000, 10, 10))
    local fx = T.player({ name = "fx", x = 3112, y = 3002, items = { D1, D1, D1 } })
    res = T.cmd(fx, "create", { rects = { rect(3110, 3000, 5, 5) }, deedType = D1 })
    check(res.ok, "預設 0：屋主是我陣營的領袖，緊鄰可以")
    fx.x, fx.y = 3105, 3012
    rejects(fx, { rects = { rect(3104, 3009, 5, 5) }, deedType = D1 }, "OVERLAP", "同陣營照樣不能重疊", D1)
    local nx = T.player({ name = "nx", x = 3102, y = 2997, items = { D1 } })
    res = rejects(nx, { rects = { rect(3100, 2995, 5, 5) }, deedType = D1 }, "TOO_CLOSE", "不同陣營照 ClaimGap：緊鄰太近", D1)
    check(res.gap == 2, "TOO_CLOSE 帶要隔的格數（ClaimGap 2，實際 " .. tostring(res.gap) .. "）")
    boot({ sandbox = many({ FactionClaimGap = 3 }) })
    T.faction("wolves", "boss", { "kim", "fx" })
    seed("kim", rect(3100, 3000, 10, 10))
    fx = T.player({ name = "fx", x = 3114, y = 3002, items = { D1, D1 } })
    res = rejects(fx, { rects = { rect(3112, 3000, 5, 5) }, deedType = D1 }, "TOO_CLOSE",
        "FactionClaimGap 3：屋主是同陣營的成員，差 2 格太近", D1)
    check(res.gap == 3, "TOO_CLOSE 帶同陣營的格數 3（實際 " .. tostring(res.gap) .. "）")
    local pv = T.cmd(fx, "preview", { rects = { rect(3112, 3000, 5, 5) }, deedType = D1 })
    local row
    for _, c in ipairs(pv.checks or {}) do if c.name == "overlap" then row = c end end
    check(row ~= nil and row.code == "TOO_CLOSE" and row.gap == 3 and row.x == 3100,
        "預檢的間距項目也帶 gap 與對方範圍")
    fx.x = 3115
    res = T.cmd(fx, "create", { rects = { rect(3113, 3000, 5, 5) }, deedType = D1 })
    check(res.ok, "FactionClaimGap 3：差 3 格可以")
    T.disband(Faction.getPlayerFaction("kim"))
    fx.x, fx.y = 3105, 3014
    res = rejects(fx, { rects = { rect(3103, 3011, 5, 5) }, deedType = D1 }, "TOO_CLOSE",
        "陣營解散後照 ClaimGap（差 1 格太近）", D1)
    check(res.gap == 2, "解散後 TOO_CLOSE 帶 ClaimGap 2（實際 " .. tostring(res.gap) .. "）")

    T.section("malformed 紀錄不擋建立、清單、詳細")
    boot()
    R.md.claims[50] = { claimId = 50, lifecycle = "active", owner = "uma" }   -- 缺 rect 等欄位
    R.raiseNextId(50)
    boot({ keepGmd = true, keepFiles = true })
    local mal = R.get(50)
    check(mal ~= nil and mal.malformed and mal.lifecycle == "quarantined" and mal.owner == "uma",
        "重開後轉 malformed quarantined")
    local uma = T.player({ name = "uma", x = 3505, y = 3505, items = { D1 } })
    res = T.cmd(uma, "preview", { rects = { rect(3500, 3500, 10, 10) }, deedType = D1 })
    check(res ~= nil and res.ok and res.pass, "malformed 在時預檢照常")
    res = T.cmd(uma, "create", { rects = { rect(3500, 3500, 10, 10) }, deedType = D1 })
    check(res.ok, "malformed 在時建立照常（實際 " .. tostring(res.code) .. "）")
    res = T.cmd(uma, "list", {})
    check(res.ok and #res.claims == 1 and res.claims[1].claimId ~= 50, "清單不列 malformed")
    res = T.cmd(uma, "detail", { claimId = 50 })
    check(res.code == "NOT_FOUND", "malformed 的詳細：NOT_FOUND（實際 " .. tostring(res.code) .. "）")
    res = T.cmd(uma, "redraw", { claimId = 50, rects = { rect(3500, 3500, 10, 10) }, expectedRevision = mal.revision })
    check(res.code == "REDRAW_CLOSED", "malformed 不能重畫")

    T.section("協定層：超大與無限 rect")
    boot()
    local wy = T.player({ name = "wy", x = 3705, y = 3705, items = { D1 } })
    local hard = MSH.LIMIT.HARD_SIDE
    rejects(wy, { rects = { rect(3700, 3700, hard + 1, 10) }, deedType = D1 }, "BAD_ARGS", "邊長超過 HARD_SIDE：BAD_ARGS", D1)
    -- 防線壞掉時預檢會帶著超大 rect 去掃地圖：先換成只記錄的假 Exclusions，讓測試失敗而不是卡死
    local E0, scanned = MSH.Exclusions, false
    MSH.Exclusions = { roads = function() scanned = true end, resources = function() scanned = true end }
    res = T.cmd(wy, "preview", { rects = { rect(3701, 3701, 900000, 900000) } })
    MSH.Exclusions = E0
    check(res ~= nil and res.code == "BAD_ARGS" and not scanned, "超大 rect 的預檢：BAD_ARGS（不跑地圖掃描）")
    rejects(wy, { rects = { rect(3700, 3700, math.huge, 10) }, deedType = D1 }, "BAD_ARGS", "+Infinity：BAD_ARGS", D1)
    rejects(wy, { rects = { rect(-math.huge, 3700, 10, 10) }, deedType = D1 }, "BAD_ARGS", "-Infinity：BAD_ARGS", D1)

    T.section("名冊與個人上限不在 Global ModData")
    boot({ steam = true })
    local wes = T.player({ name = "wes", x = 3805, y = 3805, sid = 76561198000000123, items = { D1 } })
    res = T.cmd(wes, "create", { rects = { rect(3800, 3800, 10, 10) }, deedType = D1 })
    R.setOverride("wes", 4)
    T.tick(12)
    check(res.ok and R.knownNames.wes and R.override("wes") == 4, "名冊與覆寫已寫入")
    local leaks = {}
    local function scan(t, path)
        for k, v in pairs(t) do
            local at = path .. "." .. tostring(k)
            if k == "knownNames" or k == "overrides" or v == wes.sid then
                leaks[#leaks + 1] = at
            end
            if type(v) == "table" then scan(v, at) end
        end
    end
    scan(T.gmd, "gmd")
    check(#leaks == 0, "Global ModData 沒有 knownNames、overrides、Steam ID（" .. table.concat(leaks, " ") .. "）")

    T.section("預檢：一次回報多項、不寫入")
    boot({ sandbox = { Tier2FreeSlots = 1 } })
    T.steam = true
    local kai = T.player({ name = "kai", x = 0, y = 0, items = { D1 } })
    SafeHouse.addSafeHouse(4000, 4000, 5, 5, "stranger")
    local houses, syncs = #T.houses, #T.syncs
    res = T.cmd(kai, "preview", { rects = { rect(4000, 4000, 81, 10) }, deedType = D2 })
    local byName = {}
    for _, c in ipairs(res.checks) do byName[c.name] = c end
    check(res.ok and res.pass == false, "預檢失敗但指令本身成功")
    check(byName.onsite.code == "NOT_ON_SITE" and byName.deed.code == "NO_DEED" and byName.size.code == "TOO_BIG"
        and byName.overlap.code == "ONLINE_ID_COLLISION" and byName.size.maxSide == 64, "同時回報不在場、沒地契、太大、撞號")
    check(byName.identity.ok and byName.quota.ok and byName.title.ok and byName.occupancy.ok, "其他檢查通過")
    check(byName.roads == nil and byName.resources == nil,
        "超過該級上限：不掃道路與資源點（協定層 HARD_SIDE 比各級上限大，預檢不能拿來放大伺服器的工作量）")
    check(#T.houses == houses and #T.syncs == syncs and recCount() == 0 and deeds(kai, D1) == 1
        and not R.knownNames.kai, "預檢不建原生、不扣地契、不寫名冊")
    res = T.cmd(kai, "preview", { rects = { rect(4000, 4000, 81, 10) }, deedType = D2 })
    check(res == nil, "預檢 500 ms 內重送：丟掉、不回覆")
    T.advance(500)
    kai.x, kai.y = 4105, 4105
    res = T.cmd(kai, "preview", { rects = { rect(4100, 4100, 10, 10) }, deedType = D1 })
    check(res ~= nil and res.ok and res.pass == true and #res.checks == 10, "全部通過：10 組檢查")
    T.advance(500)
    local reads = T.squareReads
    local hard = MSH.LIMIT.HARD_SIDE
    res = T.cmd(kai, "preview", { rects = { rect(4100, 4100, hard, hard) } })
    byName = {}
    for _, c in ipairs(res.checks or {}) do byName[c.name] = c end
    check(res.ok and byName.deed.code == "NO_DEED" and byName.roads == nil and T.squareReads == reads,
        "沒帶地契（等級未知）：HARD_SIDE 見方的範圍也不掃地圖")
    -- 掃地圖前的三道防線各自擋得住（審查第 2 輪：一個情境同時缺兩個條件時，拿掉其中一道測試照樣綠）
    local kib = T.player({ name = "kib", x = 4305, y = 4305, items = { D4 } })
    local function noScan(who, args, code, why)
        T.advance(500)
        local before = T.squareReads
        res = T.cmd(who, "preview", args)
        byName = {}
        for _, c in ipairs(res.checks or {}) do byName[c.name] = c end
        check(res.ok and (byName.deed.code == code or byName.size.code == code) and byName.roads == nil
            and T.squareReads == before, why)
    end
    noScan(kai, { rects = { rect(4100, 4100, 20, 20) }, deedType = D2 }, "NO_DEED",
        "指定身上沒有、但已啟用的 2 級地契：不照 2 級的上限掃地圖")
    noScan(kib, { rects = { rect(4300, 4300, 20, 20) }, deedType = D4 }, "TIER_DISABLED",
        "身上有 4 級地契、但 4 級停用：不掃地圖")
    noScan(kai, { rects = { rect(4100, 4100, 60, 10) }, deedType = D1 }, "TOO_BIG",
        "帶著有效的 1 級地契、範圍超過 1 級上限：不掃地圖")
    T.advance(500)
    T.sandbox("Tier1Side", hard)
    T.sandbox("Tier1Area", hard * hard)
    res = T.cmd(kai, "preview", { rects = { rect(4100, 4100, hard, 10) }, deedType = D1 })
    byName = {}
    for _, c in ipairs(res.checks or {}) do byName[c.name] = c end
    check(res.ok and byName.size.ok and byName.roads ~= nil and T.squareReads > reads,
        "管理員把 1 級外框調到 HARD_SIDE：同樣寬的範圍過了大小、照常掃道路")
    T.advance(500)
    kai.x, kai.y = 4161, 4148
    res = T.cmd(kai, "create", { rects = { rect(4100, 4100, 122, 96) }, deedType = D1 })
    local big = res.ok and R.get(res.claimId)
    local bhs = big and T.houseOf("@MSH:" .. big.claimId)
    check(big and big.rects[1].w == 122 and big.rects[1].h == 96 and bhs and bhs.w == 122 and bhs.h == 96,
        "外框 122 × 96（Coded Gaming 的基地）：建立成功，紀錄與原生都是 122 × 96")
    T.advance(500)
    res = T.cmd(kai, "redraw", { claimId = big and big.claimId, rects = { rect(4100, 4100, hard, hard) },
        expectedRevision = big and big.revision })
    local ghs = res.ok and T.houseOf("@MSH:" .. res.claimId)
    check(ghs and ghs.w == hard and ghs.h == hard, "重新框選放大到 HARD_SIDE 見方：原生跟著放大")

    T.section("放棄")
    boot({ sandbox = many() })
    local lou = T.player({ name = "lou", x = 5005, y = 5005, items = { D1, D1, D1 } })
    local mia = T.player({ name = "mia", x = 0, y = 0 })
    res = T.cmd(lou, "create", { rects = { rect(5000, 5000, 10, 10) }, deedType = D1 })
    local id1 = res.claimId
    res = T.cmd(mia, "release", { claimId = id1, expectedRevision = 1 })
    check(res.code == "NOT_OWNER" and R.get(id1).lifecycle == "active", "不是屋主不能放棄")
    res = T.cmd(lou, "release", { claimId = id1, expectedRevision = 0 })
    check(res.code == "STALE_REVISION" and R.get(id1).lifecycle == "active", "revision 過期")
    res = T.cmd(lou, "release", { claimId = id1, expectedRevision = 1 })
    local tomb = R.tomb(id1)
    check(res.ok and R.get(id1) == nil and tomb ~= nil and tomb.rects[1].x == 5000 and tomb.releasedAt == T.now
        and T.houseOf("@MSH:" .. id1) == nil, "放棄：原生移除、紀錄換成 tombstone")
    check(#T.broadcastsOf("nativeRemove") == 1 and deeds(lou, D1) == 2, "remove delta 已送；地契不退")
    res = T.cmd(lou, "release", { claimId = id1, expectedRevision = 3 })
    check(res.code == "NOT_FOUND", "released 的不能再放棄")
    lou.x = 5105
    res = T.cmd(lou, "create", { rects = { rect(5100, 5000, 10, 10) }, deedType = D1 })
    local id2 = res.claimId
    T.failHouseRemove = true
    res = T.cmd(lou, "release", { claimId = id2, expectedRevision = 1 })
    T.failHouseRemove = false
    check(res.code == "RELEASE_FAILED" and R.get(id2).lifecycle == "quarantined", "原生移除失敗：quarantined、不假成功")
    res = T.cmd(lou, "release", { claimId = id2, expectedRevision = R.get(id2).revision })
    check(res.code == "WRONG_LIFECYCLE", "quarantined 不能再放棄")
    lou.x = 5205
    res = T.cmd(lou, "create", { rects = { rect(5200, 5000, 10, 10) }, deedType = D1 })
    local id3 = res.claimId
    T.serverOptions.War = "true"
    T.tick(6)
    res = T.cmd(lou, "release", { claimId = id3, expectedRevision = 1 })
    check(res.ok, "health blocked 時照樣能放棄")
    T.serverOptions.War = "false"
    T.tick(6)

    T.section("放棄免費那間：下一間最舊的補上免費位（§12.1 #27）；清單標出名額種類")
    boot()
    local first = seed("vic", rect(2900, 2900, 5, 5), { createdAt = T.now - 5000 })
    local second = seed("vic", rect(2910, 2900, 5, 5), { createdAt = T.now - 1000 })
    local old = seed("vic", rect(2920, 2900, 5, 5), { source = MSH.SOURCE.LEGACY, createdAt = T.now })
    s = MSH.Claims.slots("vic", MSH.Settings.get())
    check(s.tiers[1].used == 1 and s.ids[old.claimId] and not s.ids[first.claimId] and not s.ids[second.claimId],
        "legacy 先佔唯一的免費名額")
    R.markReleased(old, "RELEASED", T.now)
    s = MSH.Claims.slots("vic", MSH.Settings.get())
    check(s.tiers[1].used == 1 and s.ids[first.claimId] and not s.ids[second.claimId], "免費位給最舊的")
    local vic = T.player({ name = "vic", x = 2902, y = 2902 })
    local slotOf = {}
    for _, row in ipairs(T.cmd(vic, "list", {}).claims) do slotOf[row.claimId] = row.slot .. "/" .. tostring(row.deedTier) end
    check(slotOf[first.claimId] == "free/1" and slotOf[second.claimId] == "paid/1", "清單：每間帶名額種類與等級")
    res = T.cmd(vic, "release", { claimId = first.claimId, expectedRevision = first.revision })
    s = MSH.Claims.slots("vic", MSH.Settings.get())
    check(res.ok and s.tiers[1].used == 1 and s.ids[second.claimId] and not s.ids[first.claimId], "放棄後下一間補上免費位")

    T.section("重新框選")
    boot({ sandbox = many() })
    local ned = T.player({ name = "ned", x = 6005, y = 6005, items = { D2, D1 } })
    local ole = T.player({ name = "ole", x = 0, y = 0 })
    res = T.cmd(ned, "create", { rects = { rect(6000, 6000, 10, 10) }, deedType = D2, title = "老家" })
    local old = R.get(res.claimId)
    old.grants = { { user = "ole", bits = 3 } }
    R.touch(old)
    local createdAt = old.createdAt
    ole.x, ole.y = 6011, 6011
    T.advance(60000)
    local before = deeds(ned, D2) + deeds(ned, D1)
    res = T.cmd(ned, "redraw", { claimId = old.claimId, rects = { rect(6002, 6002, 12, 12) }, expectedRevision = 0 })
    check(res.code == "STALE_REVISION", "重新框選要對 revision")
    SafeHouse.addSafeHouse(6013, 6013, 3, 3, "stranger")
    res = T.cmd(ned, "redraw", { claimId = old.claimId, rects = { rect(6002, 6002, 12, 12) }, expectedRevision = old.revision })
    check(res.code == "OVERLAP" and old.lifecycle == "active" and T.houseOf("@MSH:" .. old.claimId) ~= nil
        and old.revision == 2, "新範圍驗證失敗：舊屋原封不動")
    T.houses[#T.houses] = nil
    local syncs0, removes0 = #T.syncs, #T.broadcastsOf("nativeRemove")
    res = T.cmd(ned, "redraw", { claimId = old.claimId, rects = { rect(6002, 6002, 12, 12) }, expectedRevision = old.revision })
    local new = res.ok and R.get(res.claimId)
    check(res.ok and res.replaced == old.claimId and new and new.claimId ~= old.claimId,
        "緩衝期內重畫成功（新範圍可與舊範圍重疊；舊屋成員站在新範圍內不算佔用）")
    check(old.lifecycle == "released" and old.releaseReason == "REDRAWN" and R.get(old.claimId) == nil
        and R.tomb(old.claimId) ~= nil and T.houseOf("@MSH:" .. old.claimId) == nil, "舊屋 tombstone、原生移除")
    check(new.redraws == 1, "新紀錄帶重畫次數 1")
    check(new.createdAt == createdAt and new.title == "老家" and new.source == "deed" and new.deedTier == 2
        and #new.grants == 1 and new.grants[1].user == "ole" and new.grants ~= old.grants, "新屋沿用 createdAt、標題、等級、分享")
    local nhs = T.houseOf("@MSH:" .. new.claimId)
    check(nhs and nhs.players:contains("ned") and nhs.players:contains("ole") and nhs.x == 6002,
        "新原生帶屋主與成員")
    check(deeds(ned, D2) + deeds(ned, D1) == before and #T.itemSyncs == 1, "地契數不變、沒有新的物品同步")
    check(#T.syncs == syncs0 + 1 and #T.broadcastsOf("nativeRemove") == removes0 + 1, "新屋廣播＋舊屋 remove delta")
    T.advance(29 * 60000 - 5000)
    res = T.cmd(ned, "redraw", { claimId = new.claimId, rects = { rect(6000, 6000, 12, 12) }, expectedRevision = new.revision })
    check(res.ok, "重畫不延長緩衝期：仍在原本的 30 分內")
    local third = R.get(res.claimId)
    T.advance(60000)
    res = T.cmd(ned, "redraw", { claimId = third.claimId, rects = { rect(6001, 6001, 12, 12) }, expectedRevision = third.revision })
    check(res.code == "REDRAW_CLOSED" and third.lifecycle == "active", "超過 RedrawMinutes：REDRAW_CLOSED")
    boot({ sandbox = many({ RedrawMinutes = 0 }) })
    ned = T.player({ name = "ned", x = 6005, y = 6005, items = { D1 } })
    res = T.cmd(ned, "create", { rects = { rect(6000, 6000, 10, 10) }, deedType = D1 })
    res = T.cmd(ned, "redraw", { claimId = res.claimId, rects = { rect(6001, 6001, 10, 10) }, expectedRevision = 1 })
    check(res.code == "REDRAW_CLOSED", "RedrawMinutes=0：不開放")
    boot({ sandbox = many() })
    ned = T.player({ name = "ned", x = 6005, y = 6005, items = { D1, D1 } })
    local leg = seed("ned", rect(6100, 6100, 10, 10), { source = MSH.SOURCE.LEGACY })
    res = T.cmd(ned, "redraw", { claimId = leg.claimId, rects = { rect(6000, 6000, 10, 10) }, expectedRevision = 1 })
    check(res.code == "REDRAW_CLOSED", "legacy 不能重畫")
    local lap = seed("ned", rect(6200, 6200, 10, 10), { lifecycle = "lapsed", noNative = true })
    res = T.cmd(ned, "redraw", { claimId = lap.claimId, rects = { rect(6000, 6000, 10, 10) }, expectedRevision = 1 })
    check(res.code == "REDRAW_CLOSED", "lapsed 不能重畫")
    res = T.cmd(ned, "create", { rects = { rect(6000, 6000, 10, 10) }, deedType = D1 })
    local cur = R.get(res.claimId)
    SafeHouse.addSafeHouse(6500, 6500, 3, 3, MSH.marker(cur.claimId))   -- 同標記、對不上任何一塊 → 放棄時 MISMATCH
    local count0 = #T.houses
    res = T.cmd(ned, "redraw", { claimId = cur.claimId, rects = { rect(6001, 6001, 10, 10) }, expectedRevision = 1 })
    check(res.code == "RELEASE_FAILED" and #T.houses == count0 and cur.lifecycle == "quarantined",
        "舊屋放棄失敗：新原生移除、RELEASE_FAILED")
    T.houses[#T.houses] = nil
    ned.x, ned.y = 6305, 6305
    res = T.cmd(ned, "create", { rects = { rect(6300, 6300, 10, 10) }, deedType = D1 })
    cur = R.get(res.claimId)
    local origPut2 = R.put
    R.put = function() error("put boom") end
    local removes1 = #T.broadcastsOf("nativeRemove")
    res = T.cmd(ned, "redraw", { claimId = cur.claimId, rects = { rect(6301, 6301, 10, 10) }, expectedRevision = 1 })
    R.put = origPut2
    local back = T.houseOf("@MSH:" .. cur.claimId)
    check(res.code == "INTERNAL_ERROR" and cur.lifecycle == "active" and back ~= nil and back.x == 6300
        and cur.rects[1].created == back.created and R.get(cur.claimId) == cur and R.tomb(cur.claimId) == nil,
        "舊屋放棄後丟錯：tombstone 撤回、舊屋寫回 active、原生重建")
    check(#T.broadcastsOf("nativeRemove") == removes1 and T.houseOf("@MSH:" .. (cur.claimId + 1)) == nil
        and MSH.Srv.locked == false, "回滾：舊屋 remove delta 不送、新原生移除")

    boot({ sandbox = many() })
    ned = T.player({ name = "ned", x = 6005, y = 6005, items = { D1 } })
    res = T.cmd(ned, "create", { rects = { rect(6000, 6000, 10, 10) }, deedType = D1 })
    cur = R.get(res.claimId)
    local lefts = {}
    local function leftNow()
        local d = T.cmd(ned, "detail", { claimId = cur.claimId })
        return d.actions.redrawsLeft, d.actions.redrawRemainingMs
    end
    lefts[1] = leftNow()
    for i = 1, 5 do
        res = T.cmd(ned, "redraw", { claimId = cur.claimId, rects = { rect(6000 + i % 2, 6000, 10, 10) },
            expectedRevision = cur.revision })
        if not res.ok then break end
        cur = R.get(res.claimId)
        lefts[#lefts + 1] = leftNow()
    end
    check(res.ok and cur.redraws == 5, "預設上限 5：連續重畫 5 次都成功、次數沿用＋1")
    check(table.concat(lefts, ",") == "5,4,3,2,1,0", "detail 的 redrawsLeft 隨重畫遞減（實際 " .. table.concat(lefts, ",") .. "）")
    local left0, ms0 = leftNow()
    check(left0 == 0 and ms0 == 0, "次數用完：redrawsLeft 0、redrawRemainingMs 也是 0（按鈕不顯示）")
    local nextR = R.md.nextClaimId
    res = T.cmd(ned, "redraw", { claimId = cur.claimId, rects = { rect(6001, 6000, 10, 10) }, expectedRevision = cur.revision })
    check(res.code == "REDRAW_CLOSED" and cur.lifecycle == "active" and R.md.nextClaimId == nextR,
        "第 6 次：REDRAW_CLOSED（不燒 claimId）")
    res = T.cmd(ned, "preview", { rects = { rect(6001, 6000, 10, 10) }, claimId = cur.claimId })
    check(res ~= nil and res.code == "REDRAW_CLOSED", "重畫預檢也回 REDRAW_CLOSED")

    boot({ sandbox = many({ RedrawLimit = 2 }) })
    ned = T.player({ name = "ned", x = 6005, y = 6005, items = { D1, D1 } })
    res = T.cmd(ned, "create", { rects = { rect(6000, 6000, 10, 10) }, deedType = D1 })
    cur = R.get(res.claimId)
    local okN = 0
    for i = 1, 3 do
        res = T.cmd(ned, "redraw", { claimId = cur.claimId, rects = { rect(6000 + i % 2, 6000, 10, 10) },
            expectedRevision = cur.revision })
        if not res.ok then break end
        okN = okN + 1
        cur = R.get(res.claimId)
    end
    check(okN == 2 and res.code == "REDRAW_CLOSED", "上限改成 2：第 3 次 REDRAW_CLOSED")
    ned.x, ned.y = 6205, 6205
    res = T.cmd(ned, "create", { rects = { rect(6200, 6200, 10, 10) }, deedType = D1 })
    local three = R.get(res.claimId or -1)
    check(three ~= nil, "第二間建立成功（" .. tostring(res.code) .. "）")
    three = three or cur
    three.redraws = 3   -- 上限 5 時已重畫 3 次，之後管理員把上限改成 2
    res = T.cmd(ned, "detail", { claimId = three.claimId })
    local d3 = res.actions
    res = T.cmd(ned, "redraw", { claimId = three.claimId, rects = { rect(6201, 6200, 10, 10) }, expectedRevision = three.revision })
    check(d3.redrawsLeft == 0 and d3.redrawRemainingMs == 0 and res.code == "REDRAW_CLOSED",
        "上限改小：已用掉的次數照算（已 3 次、上限 2 → 不能再重畫）")
    T.sandbox("RedrawLimit", 4)
    res = T.cmd(ned, "detail", { claimId = three.claimId })
    check(res.actions.redrawsLeft == 1 and res.actions.redrawRemainingMs > 0, "上限改回 4：還能重畫 1 次（每次重讀沙盒）")
    boot({ sandbox = many() })
    ned = T.player({ name = "ned", x = 6005, y = 6005, items = { D1 } })
    res = T.cmd(ned, "create", { rects = { rect(6000, 6000, 10, 10) }, deedType = D1 })
    cur = R.get(res.claimId)
    fillTombs(7000)
    nextR = R.md.nextClaimId
    res = T.cmd(ned, "redraw", { claimId = cur.claimId, rects = { rect(6001, 6000, 10, 10) }, expectedRevision = cur.revision })
    check(res.code == "RECORDS_FULL" and cur.lifecycle == "active" and R.md.nextClaimId == nextR,
        "tombstone 到軟上限：重畫也回 RECORDS_FULL")

    T.section("用地契升級（重新框選帶 deedType）：只能換更高級、扣新地契、沿用名單標題與建立時間")
    do
        boot({ sandbox = many({ Tier3FreeSlots = 5 }) })
        local ug = T.player({ name = "ug", x = 6505, y = 6505, items = { D1, D2, D2, D3 } })
        local uf = T.player({ name = "uf", x = 0, y = 0, items = { D3 } })
        res = T.cmd(ug, "create", { rects = { rect(6500, 6500, 10, 10) }, deedType = D2, title = "升級屋" })
        local up = R.get(res.claimId)
        up.grants = { { user = "uf", bits = 3 } }
        R.touch(up)
        local upAt = up.createdAt
        local same = rect(6500, 6500, 10, 10)
        local function counts(p) return deeds(p, D1) .. "," .. deeds(p, D2) .. "," .. deeds(p, D3) .. "," .. deeds(p, D4) end
        -- 被拒的升級：結果碼相符，舊屋原樣（同一筆、active、原生在）、地契與物品同步、nextClaimId 都沒變
        local function upRejects(p, rec, deedType, code, label, rects)
            local houses, recs, syncs, nextId, inv = #T.houses, recCount(), #T.itemSyncs, R.md.nextClaimId, counts(p)
            local lc = rec.lifecycle
            local r = T.cmd(p, "redraw", { claimId = rec.claimId, rects = { rects or same }, expectedRevision = rec.revision,
                deedType = deedType })
            local ok = #T.houses == houses and recCount() == recs and #T.itemSyncs == syncs and R.md.nextClaimId == nextId
                and counts(p) == inv and R.get(rec.claimId) == rec and rec.lifecycle == lc
            check(r ~= nil and r.code == code and ok, label .. "（實際 " .. tostring(r and r.code) .. "）")
            return r
        end
        local r = upRejects(ug, up, D2, "TIER_NOT_HIGHER", "同級地契：TIER_NOT_HIGHER")
        check(r.tier == 2, "TIER_NOT_HIGHER 帶這間目前的等級")
        upRejects(ug, up, D1, "TIER_NOT_HIGHER", "降級：TIER_NOT_HIGHER")
        local d3 = ug.inv:getFirstTypeRecurse(D3)
        ug.inv:Remove(d3)
        upRejects(ug, up, D3, "NO_DEED", "地契不在背包：NO_DEED")
        ug.inv:AddItem(d3)
        ug.inv:AddItem(D4)
        upRejects(ug, up, D4, "TIER_DISABLED", "等級未啟用（預設前 3 級）：TIER_DISABLED")
        upRejects(uf, up, D3, "NOT_OWNER", "不是屋主（成員也一樣）：NOT_OWNER")
        T.sandbox("Tier3FreeSlots", 0)
        r = upRejects(ug, up, D3, "QUOTA_FULL", "新等級沒有名額：QUOTA_FULL")
        check(r.tier == 3, "QUOTA_FULL 帶新等級")
        T.sandbox("Tier3FreeSlots", 5)
        T.sandbox("CreateMode", MSH.Settings.CREATE.FREE)
        upRejects(ug, up, D3, "BAD_DEED", "免費模式帶地契：BAD_DEED")
        T.sandbox("CreateMode", MSH.Settings.CREATE.DEED)
        local pv = T.cmd(ug, "preview", { rects = { same }, claimId = up.claimId, deedType = D2 })
        local row
        for _, c in ipairs(pv.checks or {}) do if c.name == "deed" then row = c end end
        check(pv.ok and not pv.pass and row and row.code == "TIER_NOT_HIGHER", "升級預檢：同級在地契項目回 TIER_NOT_HIGHER")
        T.advance(1000)   -- 預檢每人 500 ms 一次
        pv = T.cmd(ug, "preview", { rects = { same }, claimId = up.claimId, deedType = D3 })
        check(pv.ok and pv.pass and counts(ug) == "1,1,1,1", "升級預檢通過、不扣地契")

        -- 超過 RedrawMinutes：一般重新框選關了（回歸），升級照樣可以
        T.advance(31 * 60000)
        upRejects(ug, up, nil, "REDRAW_CLOSED", "（回歸）沒帶地契的重新框選照舊受 RedrawMinutes 限制")
        -- 全服間數上限：升級不多一間，不擋
        local maxClaims = MSH.LIMIT.MAX_CLAIMS
        MSH.LIMIT.MAX_CLAIMS = R.liveCount()
        local syncs0 = #T.itemSyncs
        res = T.cmd(ug, "redraw", { claimId = up.claimId, rects = { rect(6500, 6500, 12, 12) },
            expectedRevision = up.revision, deedType = D3 })
        MSH.LIMIT.MAX_CLAIMS = maxClaims
        local nu = res.ok and R.get(res.claimId)
        check(res.ok and res.replaced == up.claimId and res.deedTier == 3 and nu,
            "升級成功（過了重新框選時限、全服間數已滿也可以；實際 " .. tostring(res.code) .. "）")
        nu = nu or up
        check(nu.deedTier == 3 and nu.source == "deed" and nu.title == "升級屋" and nu.createdAt == upAt
            and #nu.grants == 1 and nu.grants[1].user == "uf" and nu.redraws == 0, "新屋 3 級、沿用標題、建立時間、分享；不算一次重畫")
        check(counts(ug) == "1,1,0,1" and #T.itemSyncs == syncs0 + 1 and T.itemSyncs[#T.itemSyncs].op == "remove",
            "扣掉一張 3 級地契並同步；舊的 2 級地契不退")
        check(up.lifecycle == "released" and up.releaseReason == "REDRAWN" and T.houseOf("@MSH:" .. up.claimId) == nil
            and T.houseOf("@MSH:" .. nu.claimId).players:contains("uf"), "舊屋 tombstone、新原生帶成員")
        check(T.logged("UPGRADE"), "audit 記 UPGRADE")
        local s = MSH.Claims.slots("ug", MSH.Settings.get())
        check(s.tiers[2].used == 0 and s.tiers[3].used == 1, "名額：2 級空出、3 級佔一間")
        ug.inv:AddItem(D3)
        upRejects(ug, nu, D3, "TIER_NOT_HIGHER", "升級後再用同級（背包有 3 級地契）：TIER_NOT_HIGHER")

        -- legacy 可以升級，升級後成為地契屋
        ug.x, ug.y = 6605, 6605
        local leg = seed("ug", rect(6600, 6600, 10, 10), { source = MSH.SOURCE.LEGACY })
        ug.inv:AddItem(D2)
        res = T.cmd(ug, "redraw", { claimId = leg.claimId, rects = { rect(6600, 6600, 10, 10) },
            expectedRevision = leg.revision, deedType = D2 })
        check(res.ok and R.get(res.claimId).source == "deed" and R.get(res.claimId).deedTier == 2, "legacy 升級：變成 2 級地契屋")
        local lap = seed("ug", rect(6700, 6700, 10, 10), { lifecycle = "lapsed", noNative = true })
        upRejects(ug, lap, D3, "WRONG_LIFECYCLE", "停用中（lapsed）不能升級：WRONG_LIFECYCLE", rect(6700, 6700, 10, 10))

        -- 交易失敗：地契放回、舊屋原樣
        ug.x, ug.y = 6805, 6805
        res = T.cmd(ug, "create", { rects = { rect(6800, 6800, 10, 10) }, deedType = D1 })
        local tx = R.get(res.claimId)
        local function failed(code, label)
            local inv, nextId, houses = counts(ug), R.md.nextClaimId, #T.houses
            local rr = T.cmd(ug, "redraw", { claimId = tx.claimId, rects = { rect(6801, 6800, 10, 10) },
                expectedRevision = tx.revision, deedType = D3 })
            local back = T.houseOf("@MSH:" .. tx.claimId)
            check(rr.code == code and counts(ug) == inv and ug.inv:getFirstTypeRecurse(D3):getContainer() == ug.inv
                and R.get(tx.claimId) == tx and tx.lifecycle == "active" and tx.deedTier == 1 and back ~= nil and back.x == 6800
                and #T.houses == houses and R.md.nextClaimId == nextId + 1 and MSH.Srv.locked == false,
                label .. "（實際 " .. tostring(rr.code) .. "）")
        end
        T.noLocation = true
        failed("NATIVE_FAILED", "新原生建不起來：NATIVE_FAILED、地契保留、舊屋原樣")
        T.noLocation = false
        T.failRemove = true
        local itemSyncs = #T.itemSyncs
        failed("DEED_REMOVE_FAILED", "扣地契失手：DEED_REMOVE_FAILED、新原生移除、舊屋原樣")
        check(#T.itemSyncs == itemSyncs and T.logged("DEED_REMOVE_FAILED"), "扣地契失手：不送物品同步、寫 audit")
        T.failRemove = false
        local origPut = R.put
        R.put = function() error("put boom") end
        failed("INTERNAL_ERROR", "放棄舊屋之後丟錯：地契放回、舊屋寫回 active、原生重建")
        R.put = origPut
        SafeHouse.addSafeHouse(6900, 6900, 3, 3, MSH.marker(tx.claimId))   -- 同標記、對不上任何一塊 → 放棄時 MISMATCH
        local inv0 = counts(ug)
        res = T.cmd(ug, "redraw", { claimId = tx.claimId, rects = { rect(6801, 6800, 10, 10) },
            expectedRevision = tx.revision, deedType = D3 })
        check(res.code == "RELEASE_FAILED" and counts(ug) == inv0 and T.houseOf("@MSH:" .. (R.md.nextClaimId - 1)) == nil,
            "舊屋放棄失敗：RELEASE_FAILED、地契放回、新原生移除")
        T.houses[#T.houses] = nil
    end

    T.section("改名")
    boot()
    local pam = T.player({ name = "pam", x = 7005, y = 7005, items = { D1 } })
    local quinn = T.player({ name = "quinn", x = 0, y = 0 })
    res = T.cmd(pam, "create", { rects = { rect(7000, 7000, 10, 10) }, deedType = D1 })
    local cid = res.claimId
    local syncsR = #T.syncs
    res = T.cmd(pam, "rename", { claimId = cid, title = "  新名字 ", expectedRevision = 1 })
    check(res.ok and res.title == "新名字" and res.revision == 2 and R.get(cid).title == "新名字"
        and T.houseOf("@MSH:" .. cid).title == "新名字" and #T.syncs == syncsR + 1, "改名：紀錄、原生、廣播、revision＋1")
    res = T.cmd(pam, "rename", { claimId = cid, title = "x]", expectedRevision = 2 })
    check(res.code == "BAD_TITLE" and R.get(cid).title == "新名字", "不合法標題")
    res = T.cmd(pam, "rename", { claimId = cid, title = "y", expectedRevision = 1 })
    check(res.code == "STALE_REVISION", "改名 revision 過期")
    res = T.cmd(quinn, "rename", { claimId = cid, title = "y", expectedRevision = 2 })
    check(res.code == "NOT_OWNER", "不是屋主不能改名")

    T.section("清單與詳細：ACL、狀態優先序")
    boot({ sandbox = many() })
    local own = T.player({ name = "rae", x = 8005, y = 8005, items = { D1, D1 } })
    local mem = T.player({ name = "sam", x = 0, y = 0 })
    local out = T.player({ name = "tia", x = 0, y = 0 })
    res = T.cmd(own, "create", { rects = { rect(8000, 8000, 10, 10) }, deedType = D1 })
    local cA = res.claimId
    R.get(cA).grants = { { user = "sam", bits = 1 + 8 }, { user = "tia", bits = 2 } }
    own.x = 8105
    res = T.cmd(own, "create", { rects = { rect(8100, 8000, 10, 10) }, deedType = D1 })
    local cB = res.claimId
    T.cmd(own, "release", { claimId = cB, expectedRevision = 1 })
    res = T.cmd(own, "list", {})
    check(res.ok and #res.claims == 1 and res.claims[1].claimId == cA and res.claims[1].actorRole == "owner"
        and res.claims[1].healthSummary == "PROTECTED", "屋主清單；released 不列")
    res = T.cmd(mem, "list", {})
    check(#res.claims == 1 and res.claims[1].actorRole == "member" and res.claims[1].bits == 9 and res.claims[1].slot == nil,
        "成員清單帶權限位元、不帶屋主的名額種類")
    res = T.cmd(out, "list", {})
    check(#res.claims == 0, "沒有 MEMBER 位元不算成員")
    res = T.cmd(out, "detail", { claimId = cA })
    check(res.code == "NOT_FOUND", "非成員看詳細：NOT_FOUND")
    res = T.cmd(own, "detail", { claimId = cB })
    check(res.code == "NOT_FOUND", "released 的詳細：NOT_FOUND")
    res = T.cmd(mem, "detail", { claimId = cA })
    check(res.ok and res.actorRole == "member" and res.rects[1].x == 8000 and #res.roster == 3 and res.roster[1].user == "rae"
        and res.actions.canRelease == false and res.actions.canRename == false and res.actions.redrawRemainingMs == 0
        and res.actions.redrawsLeft == nil, "成員看詳細：沒有屋主操作（沒有 redrawsLeft）")
    res = T.cmd(own, "detail", { claimId = cA })
    check(res.ok and res.actions.canRelease and res.actions.canRename and res.actions.redrawRemainingMs > 0
        and res.deedTier == 1 and res.source == "deed" and res.createdAt == R.get(cA).createdAt, "屋主看詳細：可放棄、改名、重畫")
    if MSH.Reconcile == nil then MSH.Reconcile = {} end
    MSH.Reconcile.claimFlags = MSH.Reconcile.claimFlags or {}
    local C = MSH.Claims
    local recA = R.get(cA)
    recA.lifecycle = "lapsed"
    check(C.healthSummary(recA) == "LAPSED", "lapsed")
    MSH.Reconcile.claimFlags[cA] = { interference = true }
    check(C.healthSummary(recA) == "INTERFERENCE", "干擾 ＞ lapsed")
    MSH.Reconcile.claimFlags[cA] = { interference = true, missing = true }
    check(C.healthSummary(recA) == "REPAIR_PAUSED", "修復暫停 ＞ 干擾")
    MSH.Health.state.blocked = true
    check(C.healthSummary(recA) == "SERVER_BLOCKED", "伺服器設定 ＞ 全部")
    MSH.Health.state.blocked = false
    MSH.Reconcile.claimFlags[cA] = nil
    recA.lifecycle = "quarantined"
    check(C.healthSummary(recA) == "QUARANTINED", "quarantined")
    recA.lifecycle = "active"
end
