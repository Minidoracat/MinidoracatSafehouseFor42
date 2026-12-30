-- Economy：付費名額（計畫 §1.3、§7.1、§10.6 付費頁、§10.7）——偵測、註冊、validatePurchase、名額、停用／恢復／釋出、
-- ABSENT／FAILED、slots、adminPlans／adminSetPlan、Tier<N>Buy／Rent 開關。假 Economy 在 env.lua 的 T.economy。
return function(T)
    local check = T.check
    local D1 = "MinidoracatSafehouse.Deed1"
    local DAY = 86400000
    local HOUR = 3600000
    local MSH, R, E

    -- econ：傳給 T.economy 的 opts；false＝不裝 Economy
    local function boot(opts)
        opts = opts or {}
        local econ, before = opts.econ, opts.beforeStart
        opts.beforeStart = function(env)
            if econ ~= false then T.economy(econ or {}) end
            if before then before(env) end
        end
        MSH = T.boot(opts)
        R, E = MSH.Registry, MSH.Economy
        return MSH
    end
    local function rect(x, y, w, h) return { x = x, y = y, w = w, h = h } end
    local function seed(owner, r, tier)
        local rec = R.newRecord({ claimId = R.allocId(), rects = { r }, title = owner .. r.x, owner = owner,
            source = MSH.SOURCE.DEED, deedTier = tier or 1, createdAt = T.now })
        rec.rects[1].created = MSH.Native.build(rec, {})[1]:getDatetimeCreated()
        R.put(rec)
        T.advance(1000)
        return rec
    end
    -- paid＝paidUntil：一次到期的識別是租約 id＋paidUntil（續租後再到期是新的一次）
    local function lease(id, q, state, untilMs, paid)
        return { id = id, quantity = q, state = state, graceUntil = untilMs, paidUntil = paid }
    end
    local function minute()
        T.advance(60000)
        T.tick(1)
    end
    local function sweepNow() T.tick(math.ceil(MSH.Reconcile.SWEEP_MS / 100)) end   -- 跨過一次收斂全掃週期
    local function create(p, x, y)
        p.x, p.y = x + 5, y + 5
        return T.cmd(p, "create", { rects = { rect(x, y, 10, 10) }, deedType = D1 })
    end
    local function validate(user, product, kind, projected)
        return T.econ.products[product].validatePurchase(user, product, kind, 1, projected)
    end

    T.section("私人上限未知時不把免費屋當成付費屋")
    do
        boot()
        R.setOverride("amy", 2)
        seed("amy", rect(100, 100, 6, 6))
        local id = seed("amy", rect(200, 200, 6, 6)).claimId
        T.files[R.privatePath() .. ".state.txt"] = { lines = { "1\tover\tbob\t3" } }
        boot({ keepFiles = true, keepGmd = true, keepHouses = true, sandbox = { LapseKeepDays = 0 } })
        local unchanged = { permanent = 0, rental = 1, usable = 1 }
        check(validate("amy", "tier1", "rental", unchanged) and validate("amy", "tier2", "rental", unchanged),
            "Economy 正常、私檔未確認：既有兩級原額續租不受影響")
        local allow, reason = validate("amy", "tier1", "rental", { permanent = 0, rental = 2, usable = 1 })
        check(not allow and reason == "ECONOMY_UNAVAILABLE", "不依私檔猜測可新增的付費間數")
        local second = seed("amy", rect(300, 300, 6, 6), 2)
        second.lifecycle, second.lapsedAt = "lapsed", T.now
        T.econSet("amy", 2, 0, { lease("L2", 1, "active", nil, T.now + DAY) })
        T.econSet("amy", 1, 0, { lease("L1", 1, "expired", nil, 123) })
        T.tick(1)
        minute()
        check(R.get(second.claimId) and second.lifecycle == "active", "私檔故障不阻止 2 級有效租約恢復保護")
        check(E.status == "READY" and R.privateUnreadable and R.get(id) and R.get(id).lifecycle == "active" and not R.tomb(id)
            and next((E.spentOf("amy", 1))) == nil, "待確認批次下到期：兩間免費屋仍受保護、不消耗到期事件")
    end

    T.section("偵測：ABSENT／舊版／缺能力／註冊失敗／READY")
    boot({ econ = false })
    check(E.status == "ABSENT", "沒裝 Economy → ABSENT")
    boot({ econ = false, mods = { "MinidoracatSafehouseFor42", "\\MinidoracatEconomyFor42" } })
    check(E.status == "FAILED", "Economy 已啟用卻沒有全域：不是 ABSENT")
    local active = getActivatedMods
    getActivatedMods = function() error("not ready") end
    boot({ econ = false })
    getActivatedMods = active
    check(E.status == "FAILED", "清單暫時不可讀：不猜成 ABSENT")
    boot({ econ = { caps = { entitlements = true, subscriptions = true, rentals = true, setPlan = true } } })
    check(E.status == "UNSUPPORTED" and not T.econ.products.tier1, "舊身分契約：不註冊產品")
    boot({ econ = { failRegister = "tier2" } })
    local partial, why = validate("amy", "tier1", "rental", { usable = 1, rental = 1 })
    check(E.status == "FAILED" and not partial and why == "ECONOMY_UNAVAILABLE", "部分註冊失敗：前一級回呼也不續扣")
    boot()
    local old = MinidoracatEconomy.v1
    local held = seed("amy", rect(400, 400, 6, 6), 2)
    held.lifecycle, held.lapsedAt = "lapsed", T.now - 8 * DAY
    old.CAPABILITIES.loginNameOnly = false
    minute()
    check(R.get(held.claimId) and held.lifecycle == "lapsed" and not R.tomb(held.claimId), "熱故障：已屆保留期限不釋出也不恢復")
    check(not validate("amy", "tier1", "rental", { usable = 1, rental = 1 }) and not E.read("amy", 1),
        "啟動後喪失登入名能力：舊回呼不扣款、不用過期來源")
    local manager = T.player({ name = "manager", admin = true })
    check(T.cmd(manager, "slots").economy == "FAILED" and T.cmd(manager, "adminPlans").economy == "FAILED",
        "玩家名額與管理員方案不回報過期 READY")
    old.CAPABILITIES.loginNameOnly = true
    local replacement = {}
    for k, v in pairs(old) do replacement[k] = v end
    MinidoracatEconomy.v1 = replacement
    T.econSet("amy", 2, 0, { lease("L2", 1, "active", nil, T.now + DAY) })
    minute()
    check(T.cmd(manager, "slots").economy == "FAILED" and T.cmd(manager, "adminPlans").economy == "FAILED"
        and not validate("amy", "tier1", "rental", { usable = 1, rental = 1 })
        and R.get(held.claimId) and held.lifecycle == "lapsed", "相同能力的新 API 未註冊：停用續扣、不恢復也不釋出")
    MinidoracatEconomy.v1 = old
    minute()
    check(T.cmd(manager, "slots").economy == "READY" and held.lifecycle == "active", "原 API 恢復後重新回報可用並恢復保護")
    boot({ econ = { revision = 1 } })
    check(E.status == "UNSUPPORTED", "API_REVISION < 2 → UNSUPPORTED")
    boot({ econ = { caps = { loginNameOnly = true, entitlements = true, subscriptions = false, rentals = true, setPlan = true } } })
    check(E.status == "UNSUPPORTED", "缺 subscriptions 能力 → UNSUPPORTED")
    boot({ econ = { caps = { loginNameOnly = true, entitlements = true, subscriptions = true, rentals = true } } })
    check(E.status == "UNSUPPORTED", "缺 setPlan 能力 → UNSUPPORTED")
    boot({ econ = { failSource = true } })
    check(E.status == "FAILED" and E.src == nil, "registerSource 丟錯 → FAILED")
    boot({ econ = { failRegister = true } })
    check(E.status == "FAILED" and E.src == nil, "registerProduct 回 ok=false → FAILED")
    boot({ econ = { revision = 3, caps = { loginNameOnly = true, entitlements = true, subscriptions = true, rentals = true, setPlan = true } } })
    check(E.status == "READY" and T.econ.products.tier1.freezeWhenAbsent == nil, "rev 3 沒有 freeze：READY、不帶 freezeWhenAbsent")
    boot()
    check(E.status == "READY", "rev 4 全部能力 → READY")
    local src = T.econ.source
    check(src.modId == "MinidoracatSafehouseFor42" and #src.reasonCodes == 3 and #src.currencies == 2,
        "registerSource：modId、3 個標準 reasonCode、全部幣別")
    local n, okDefaults = 0, true
    local rents = { 100, 300, 700, 700, 700, 700, 700, 700 }
    for t = 1, 8 do
        local spec, plan = T.econ.products["tier" .. t], T.econ.plans["tier" .. t]
        if spec then n = n + 1 end
        local v = plan and plan.values
        okDefaults = okDefaults and spec ~= nil and spec.instant == true and spec.freezeWhenAbsent == true
            and type(spec.validatePurchase) == "function" and v.permanentEnabled == false and v.rentalEnabled == false
            and v.rentalPrice == rents[t] and v.permanentPrice == rents[t] * 12 and v.rentalDays == 30 and v.graceHours == 72
            and v.permanentCurrency == "survivor" and v.rentalCurrency == "survivor"
    end
    check(n == 8 and okDefaults, "8 個產品：instant、freezeWhenAbsent、販售都關、月租 100/300/700…、買斷＝月租×12、30 天")
    local listeners = 0
    for _ in pairs(T.econ.listeners) do listeners = listeners + 1 end
    check(listeners == 1, "onEntitlementChanged 監聽一個")

    T.section("名額：免費名額 → 付費名額（寬限中不能建新的）；可買可租都到上限 TIER_FULL，QUOTA_FULL 只帶還能買的價格")
    boot()
    local a1 = seed("alice", rect(100, 100, 5, 5), 1)
    local alice = T.player({ name = "alice", items = { D1, D1, D1, D1 } })
    local q = create(alice, 200, 200)
    check(q.code == "TIER_FULL" and q.tier == 1 and q.limit == 1,
        "預設只有免費 1 個：用完就 TIER_FULL（付錢也沒用，不顯示〔前往付費〕）")
    T.sandbox("Tier1BuySlots", 5)
    T.sandbox("Tier1RentSlots", 2)
    minute()
    local p1 = T.econ.plans.tier1
    local last = T.econ.setPlans[#T.econ.setPlans]
    check(p1.values.permanentEnabled == true and p1.values.rentalEnabled == true and last.opts.origin == "source"
        and p1.values.permanentLimit == E.PERMANENT_CEIL and p1.values.rentalLimit == E.RENTAL_CEIL,
        "可買、可租大於 0：每分鐘檢查以 setPlan 打開兩種販售、方案上限拉到天花板（origin＝source）")
    q = create(alice, 200, 200)
    check(q.code == "QUOTA_FULL" and q.buy and q.buy.amount == 1200 and q.buy.currency == "survivor"
        and q.rent and q.rent.amount == 100 and q.rent.days == 30, "QUOTA_FULL 帶該級買斷與月租價格")
    T.sandbox("Tier1RentSlots", 0)
    q = create(alice, 200, 200)
    check(q.code == "QUOTA_FULL" and q.buy ~= nil and q.rent == nil, "可租改成 0：只帶買斷價")
    minute()
    check(T.econ.plans.tier1.values.rentalEnabled == true, "可租改成 0 不把方案改回 false")
    T.econSet("alice", 1, 0, { lease("L1", 1, "grace", T.now + HOUR) })
    q = create(alice, 200, 200)
    check(q.code == "QUOTA_FULL", "寬限中的租用名額不能拿來建新的")
    T.econSet("alice", 1, 0, { lease("L1", 1, "active") })
    local res = create(alice, 200, 200)
    check(res and res.ok, "有 1 個可用名額：建立第一間付費屋")
    local a2 = R.get(res.claimId)
    q = create(alice, 300, 300)
    check(q.code == "QUOTA_FULL", "付費名額用完：QUOTA_FULL")
    T.econSet("alice", 1, 0, { lease("L1", 1, "active"), lease("L2", 1, "active") })
    res = create(alice, 300, 300)
    check(res and res.ok, "第二個租約：建立第二間付費屋")
    local a3 = R.get(res.claimId)
    local a4 = seed("alice", rect(400, 400, 5, 5), 2)
    T.econSet("alice", 2, 1, {})

    T.section("validatePurchase：照每級上限；續租與恢復停用的屋不受上限；停用等級只到既有付費間數")
    check(validate("bob", "tier1", "permanent", { permanent = 5, rental = 0 }) == true, "可買 5：買到第 5 個放行")
    local ok, why = validate("bob", "tier1", "permanent", { permanent = 6, rental = 0 })
    check(ok == false and why == "TIER_FULL", "可買 5：第 6 個 → TIER_FULL")
    ok, why = validate("alice", "tier1", "rental", { permanent = 0, rental = 2 })
    check(ok == true, "可租 0：付款後總數 ≤ 既有付費間數（續租）放行")
    ok, why = validate("alice", "tier1", "rental", { permanent = 0, rental = 3 })
    check(ok == false and why == "KIND_CLOSED", "可租 0：超過既有付費間數 → KIND_CLOSED")
    ok, why = validate("alice", "tier4", "permanent", { permanent = 1, rental = 0 })
    check(ok == false and why == "TIER_DISABLED", "等級未啟用（TiersEnabled＝3）→ TIER_DISABLED")
    local a5 = seed("alice", rect(500, 500, 5, 5), 4)   -- 停用等級的既有付費屋（例：管理員調低 TiersEnabled 之前建的）
    ok = validate("alice", "tier4", "rental", { permanent = 0, rental = 1 })
    check(ok == true, "停用等級：既有付費屋可以續租")
    ok, why = validate("alice", "tier4", "rental", { permanent = 0, rental = 2 })
    check(ok == false and why == "TIER_DISABLED", "停用等級：不能多買")

    T.section("slots：每一級的免費、可買、可租與價格；關閉的等級有付費屋才列出")
    T.advance(1000)
    local sl = T.cmd(alice, "slots", {})
    local row1, row2, row4 = sl.tiers[1], sl.tiers[2], sl.tiers[4]
    check(sl.ok and sl.economy == "READY" and sl.blocked == nil and #sl.tiers == 4,
        "slots：3 個啟用等級，加上 alice 還有付費屋的關閉等級（5–8 級不列）")
    check(row1.tier == 1 and row1.enabled == true and row1.free.n == 1 and row1.free.used == 1 and row1.paid == 2
        and row1.usable == 2 and row1.grace == 0 and row1.buy.n == 5 and row1.buy.have == 0 and row1.buy.open == true
        and row1.rent.n == 0 and row1.rent.have == 2 and row1.rent.open == false and row1.full == false
        and row1.owned == 3 and row1.max == 1 + 5 + 2 and row1.buyPrice.amount == 1200 and row1.rentPrice == nil,
        "tier1：免費 1／1、買斷 0（上限 5）、租用 2（上限 0，調低前租的照算）、已有 3 間／最多 8 間、只有買斷價")
    check(row2.free.n == 0 and row2.paid == 1 and row2.usable == 1 and row2.buy.have == 1 and row2.owned == 1 and row2.max == 1
        and row2.full == true and row2.buyPrice == nil and row2.rentPrice == nil,
        "tier2：不賣、沒有價格；之前買的 1 個照算（最多 1 間）")
    check(row4.tier == 4 and row4.enabled == false and row4.paid == 1 and row4.buyPrice == nil and row4.rentPrice == nil
        and row4.owned == 1 and row4.max == 1,
        "關閉的 4 級：列出來讓玩家續租既有付費屋，沒有價格（不能買新的），最多＝已有的間數")
    local cara = T.player({ name = "cara" })
    check(#T.cmd(cara, "slots", {}).tiers == 3, "沒有關閉等級付費屋的玩家：只列 3 個啟用等級")

    T.section("每級上限（使用者 2026-10-15）：到上限不能再買或租；上限調低前多租的照用、照續租")
    T.sandbox("Tier1BuySlots", 0)
    T.sandbox("Tier1RentSlots", 1)
    local tsu = T.player({ name = "tsu", items = { D1, D1 } })
    seed("tsu", rect(600, 600, 5, 5), 1)   -- 免費那間
    T.econSet("tsu", 1, 0, { lease("T1", 1, "active") })
    check(create(tsu, 700, 700).ok == true, "租約那間")
    ok, why = validate("tsu", "tier1", "rental", { permanent = 0, rental = 2, usable = 1 })
    check(ok == false and why == "TIER_FULL", "可租 1、已租 1：再租一張 → TIER_FULL")
    ok = validate("tsu", "tier1", "rental", { permanent = 0, rental = 1, usable = 1 })
    check(ok == true, "續租那張（張數不變）：放行")
    ok, why = validate("tsu", "tier1", "permanent", { permanent = 1, rental = 1, usable = 1 })
    check(ok == false and why == "KIND_CLOSED", "可買 0：買斷 → KIND_CLOSED")
    T.advance(1000)
    local r1 = T.cmd(tsu, "slots", {}).tiers[1]
    check(r1.owned == 2 and r1.max == 2 and r1.rent.have == 1 and r1.rent.open == false and r1.full == true
        and r1.rentPrice ~= nil and r1.buyPrice == nil,
        "slots：已有 2 間／最多 2 間、租用 1（上限 1）；到上限仍帶租金（名額視窗畫停用的按鈕）")
    q = create(tsu, 800, 800)
    check(q.code == "TIER_FULL" and q.tier == 1 and q.limit == 2, "免費與租約都用完、可買可租都到上限：TIER_FULL")
    -- 上限 1 之前多租的第二張（2026-10-15 帳本的情況）
    T.econSet("tsu", 1, 0, { lease("T1", 1, "active"), lease("T2", 1, "active") })
    ok = validate("tsu", "tier1", "rental", { permanent = 0, rental = 2, usable = 2 })
    check(ok == true, "多租的那張續租：放行")
    T.advance(1000)
    r1 = T.cmd(tsu, "slots", {}).tiers[1]
    check(r1.max == 3 and r1.rent.have == 2 and r1.usable - r1.paid == 1, "slots：最多 3 間、付費名額還能再建 1 間")
    check(create(tsu, 800, 800).ok == true, "多租的那張可以建第三間")
    T.sandbox("Tier1BuySlots", 5)
    T.sandbox("Tier1RentSlots", 0)

    T.section("停用：只有寬限結束造成的超額，停該級最新一間；保留期內照樣保護")
    local function removesOf(id)
        local n = 0
        for _, a in ipairs(T.broadcastsOf("nativeRemove")) do if a.claimId == id then n = n + 1 end end
        return n
    end
    local mal = T.player({ name = "mallory" })
    local inside = T.gridSquare(302, 302)
    T.econSet("alice", 1, 0, { lease("L1", 1, "active"), lease("L2", 1, "grace", T.now + HOUR) })
    T.tick(1)
    check(a2.lifecycle == "active" and a3.lifecycle == "active", "寬限中仍算 usable：不停用")
    T.advance(HOUR)
    T.econSet("alice", 1, 0, { lease("L1", 1, "active"), lease("L2", 1, "expired", nil, 1001) })
    T.tick(1)
    check(a3.lifecycle == "lapsed" and a3.lapsedAt == T.now and a2.lifecycle == "active" and a1.lifecycle == "active"
        and a4.lifecycle == "active" and a5.lifecycle == "active", "寬限結束仍超額：停 tier1 最新一間；免費位與別級不動")
    sweepNow()
    local h3 = T.houseOf(MSH.marker(a3.claimId))
    check(h3 ~= nil and removesOf(a3.claimId) == 0, "保留期內：原生留著、不送 remove delta")
    check(SafeHouse.isSafehouseAllowTrepass(inside, mal) == false and SafeHouse.isSafehouseAllowTrepass(inside, alice) == true,
        "保留期內：外人不能進、屋主可以")
    -- 2026-11-15 起因：停用後外人進到停車場開走車。車上的外人照樣被伺服器保底傳出去（Vehicles.check）
    mal.x, mal.y = 302.5, 302.5
    local tp0 = #T.teleports
    T.car({ x = 302.5, y = 302.5, driver = mal })
    MSH.Vehicles.check(mal)
    mal.vehicle = nil
    check(#T.teleports == tp0 + 1 and T.teleports[#T.teleports].name == "mallory",
        "保留期內：外人開車進來，伺服器保底把他傳到屋外")
    mal.x, mal.y = 0, 0
    minute()
    check(a2.lifecycle == "active" and a3.lifecycle == "lapsed", "再評估：不多停")
    local info = E.claimInfo(a3)
    check(info.paid == true and info.tier == 1 and info.lapsedAt == a3.lapsedAt and info.releaseAt == a3.lapsedAt + 7 * DAY,
        "claimInfo：付費、等級、停用時間與釋出時間")
    check(E.claimInfo(a1).paid == false and E.claimInfo(a1).lapsedAt == nil, "claimInfo：免費位不是付費")

    T.section("續租恢復：原生原封不動、不重建、不廣播")
    local syncs0 = #T.syncs
    T.econSet("alice", 1, 0, { lease("L1", 1, "active"), lease("L2", 1, "active") })
    T.tick(1)
    check(a3.lifecycle == "active" and a3.lapsedAt == nil, "續租：恢復 active")
    sweepNow()
    check(T.houseOf(MSH.marker(a3.claimId)) == h3 and #T.syncs == syncs0 and removesOf(a3.claimId) == 0,
        "續租：同一個原生、不重建、不廣播")

    T.section("期滿釋出（只在 READY）")
    T.econSet("alice", 1, 0, { lease("L1", 1, "active"), lease("L2", 1, "expired", nil, 1002) })
    T.tick(1)
    check(a3.lifecycle == "lapsed", "再次到期：停用")
    T.advance(6 * DAY)
    minute()
    check(a3.lifecycle == "lapsed" and R.get(a3.claimId) == a3, "保留期內不釋出")
    T.advance(DAY)
    minute()
    check(a3.lifecycle == "released" and a3.releaseReason == "LAPSE_EXPIRED" and R.get(a3.claimId) == nil
        and R.tomb(a3.claimId) ~= nil and a2.lifecycle == "active", "lapseKeepDays 期滿 → released（只剩 tombstone）")
    sweepNow()
    check(T.houseOf(MSH.marker(a3.claimId)) == nil and removesOf(a3.claimId) == 1
        and SafeHouse.isSafehouseAllowTrepass(inside, mal) == true, "期滿：原生移除、remove delta 恰好一次、外人可以進")

    T.section("寬限結束後租約直接被移除也算；寬限截止前移除（退款）與管理員調低不停用")
    local bob = T.player({ name = "bob", items = { D1 } })
    seed("bob", rect(1000, 1000, 5, 5), 1)
    T.econSet("bob", 1, 0, { lease("M1", 1, "active") })
    local b2 = R.get(create(bob, 1100, 1100).claimId)
    T.econSet("bob", 1, 0, { lease("M1", 1, "grace", T.now + HOUR) })
    T.tick(1)
    T.advance(HOUR)
    T.econSet("bob", 1, 0, {})
    T.tick(1)
    check(b2.lifecycle == "lapsed", "看過寬限、截止後租約消失 → 停用")
    local carol = T.player({ name = "carol", items = { D1 } })
    seed("carol", rect(1300, 1300, 5, 5), 1)
    T.econSet("carol", 1, 0, { lease("N1", 1, "active") })
    local c2 = R.get(create(carol, 1400, 1400).claimId)
    T.econSet("carol", 1, 0, { lease("N1", 1, "grace", T.now + HOUR) })
    T.tick(1)
    T.econSet("carol", 1, 0, {})   -- 寬限截止前退款
    T.tick(1)
    minute()
    check(c2.lifecycle == "active", "寬限截止前租約消失（退款）：不停用")
    local dave = T.player({ name = "dave", items = { D1, D1 } })
    seed("dave", rect(1600, 1600, 5, 5), 1)
    T.econSet("dave", 1, 1, {})
    local d2 = R.get(create(dave, 1700, 1700).claimId)
    T.econSet("dave", 1, 0, {})    -- 買斷被退款
    R.setOverride("dave", 0)       -- 管理員調低免費位
    T.tick(1)
    minute()
    check(d2.lifecycle == "active", "退款與管理員調低造成的超額：不停用")
    check(create(dave, 1800, 1800).code == "QUOTA_FULL", "…只擋新增")

    T.section("通知快照裡的到期也算：寬限 0 同一次走訪就到期又移除")
    -- Economy 同一次走訪先通知 expired、再移除（ECEntitlements visitLease），本 MOD 下個 tick 才讀權益，讀到時已經不在
    local hank = T.player({ name = "hank", items = { D1 } })
    seed("hank", rect(4000, 4000, 5, 5), 1)
    T.econSet("hank", 1, 0, { lease("S1", 1, "active") })
    local h2 = R.get(create(hank, 4100, 4100).claimId)
    T.econSet("hank", 1, 0, { lease("S1", 1, "expired", T.now, 6001) })
    T.econSet("hank", 1, 0, {})
    T.tick(1)
    check(h2.lifecycle == "lapsed", "寬限 0：快照看過 expired、讀的時候已移除 → 停用")
    local ida = T.player({ name = "ida", items = { D1 } })
    seed("ida", rect(4300, 4300, 5, 5), 1)
    T.econSet("ida", 1, 0, { lease("S2", 1, "active", nil, 6002) })
    local i2 = R.get(create(ida, 4400, 4400).claimId)
    T.econSet("ida", 1, 0, { lease("S2", 1, "expired", nil, 6002) })
    T.econSet("ida", 1, 0, { lease("S2", 1, "active", nil, 6002 + DAY) })   -- 移除前手動續租
    T.tick(1)
    minute()
    check(i2.lifecycle == "active", "快照看過 expired、讀的時候已續租：不停用")
    -- 超額 2（調低免費位）才看得出多算：同一次到期讀到一次、快照又通知一次，仍只停 1 間
    local lena = T.player({ name = "lena", items = { D1, D1 } })
    local l0 = seed("lena", rect(4600, 4600, 5, 5), 1)
    T.econSet("lena", 1, 0, { lease("S3", 1, "active"), lease("S4", 1, "active") })
    local lA = R.get(create(lena, 4700, 4700).claimId)
    local lB = R.get(create(lena, 4800, 4800).claimId)
    R.setOverride("lena", 0)
    T.econSet("lena", 1, 0, { lease("S3", 1, "active"), lease("S4", 1, "expired", nil, 6004) })
    T.tick(1)
    check(lB.lifecycle == "lapsed" and lA.lifecycle == "active", "lena：讀到 expired，停最新的一間")
    T.econSet("lena", 1, 0, { lease("S3", 1, "active"), lease("S4", 1, "expired", nil, 6004) })
    T.econSet("lena", 1, 0, { lease("S3", 1, "active") })
    T.tick(1)
    minute()
    check(lA.lifecycle == "active" and l0.lifecycle == "active", "同一次到期：讀到過、快照又通知、之後移除，不多停")
    local mike = T.player({ name = "mike", items = { D1 } })
    seed("mike", rect(4900, 4900, 5, 5), 1)
    T.econSet("mike", 1, 0, { lease("S5", 1, "active") })
    local m2 = R.get(create(mike, 5000, 5000).claimId)
    T.econSet("mike", 1, 0, { lease("S5", 1, "grace", T.now + HOUR, 6005) })
    T.econSet("mike", 1, 0, {})    -- 任何 tick 之前就退款
    T.tick(1)
    T.advance(HOUR)
    minute()
    check(m2.lifecycle == "active", "快照看過寬限、截止前退款：不停用")
    -- 截止前退款，之後讀取失敗或 hold 一直拖過截止：退款當下的快照就丟掉觀察，不會被當成自然到期
    local nina = T.player({ name = "nina", items = { D1 } })
    seed("nina", rect(5100, 5100, 5, 5), 1)
    T.econSet("nina", 1, 0, { lease("S6", 1, "active") })
    local n2 = R.get(create(nina, 5200, 5200).claimId)
    T.econSet("nina", 1, 0, { lease("S6", 1, "grace", T.now + HOUR, 6006) })
    T.tick(1)
    T.econ.failRead.nina = true
    T.econSet("nina", 1, 0, {})
    T.tick(1)
    T.advance(HOUR)
    T.econ.failRead.nina = nil
    minute()
    check(n2.lifecycle == "active", "截止前退款、讀取失敗拖過截止：不停用")
    local olga = T.player({ name = "olga", items = { D1 } })
    seed("olga", rect(5300, 5300, 5, 5), 1)
    T.econSet("olga", 1, 0, { lease("S7", 1, "active") })
    local o2 = R.get(create(olga, 5400, 5400).claimId)
    T.econSet("olga", 1, 0, { lease("S7", 1, "grace", T.now + HOUR, 6007), lease("S8", 1, "pending") })
    T.tick(1)
    T.econSet("olga", 1, 0, { lease("S8", 1, "pending") })   -- S7 截止前退款，S8 還在待確認（hold）
    T.tick(1)
    T.advance(HOUR)
    T.econSet("olga", 1, 0, {})                             -- S8 沒成，hold 結束
    T.tick(1)
    minute()
    check(o2.lifecycle == "active", "截止前退款、hold 拖過截止：不停用")
    -- 對照組：截止那一刻、讀取失敗期間的自然到期照樣停用（只丟截止前就不在的）
    local pia = T.player({ name = "pia", items = { D1 } })
    seed("pia", rect(5500, 5500, 5, 5), 1)
    T.econSet("pia", 1, 0, { lease("S9", 1, "active") })
    local p2 = R.get(create(pia, 5600, 5600).claimId)
    T.econSet("pia", 1, 0, { lease("S9", 1, "grace", T.now + HOUR, 6009) })
    T.tick(1)
    T.advance(HOUR - 100)          -- T.tick 推進 100 ms：現在剛好是截止時間
    T.econSet("pia", 1, 0, {})
    T.tick(1)
    check(p2.lifecycle == "lapsed", "截止那一刻移除：照樣停用")
    local quin = T.player({ name = "quin", items = { D1 } })
    seed("quin", rect(5700, 5700, 5, 5), 1)
    T.econSet("quin", 1, 0, { lease("S10", 1, "active") })
    local q2 = R.get(create(quin, 5800, 5800).claimId)
    T.econSet("quin", 1, 0, { lease("S10", 1, "grace", T.now + HOUR, 6010) })
    T.tick(1)
    T.econ.failRead.quin = true
    T.advance(HOUR)
    T.econSet("quin", 1, 0, { lease("S10", 1, "expired", nil, 6010) })
    T.econSet("quin", 1, 0, {})
    T.tick(1)
    T.econ.failRead.quin = nil
    minute()
    check(q2.lifecycle == "lapsed", "讀取失敗期間自然到期又移除：恢復讀取後停用")

    T.section("ABSENT：全部恢復、不釋出；FAILED：不動")
    local bobId = b2.claimId
    boot({ econ = false, keepGmd = true, keepFiles = true, keepHouses = true })
    check(R.get(bobId).lifecycle == "active", "ABSENT 開服：停用的恢復 active")
    R.get(bobId).lifecycle, R.get(bobId).lapsedAt = "lapsed", T.now
    minute()
    check(R.get(bobId).lifecycle == "active", "ABSENT 每分鐘：停用的恢復")
    R.get(bobId).lifecycle, R.get(bobId).lapsedAt = "lapsed", T.now
    boot({ econ = { keep = true, failRegister = true }, keepGmd = true, keepFiles = true, keepHouses = true })
    check(E.status == "FAILED" and R.get(bobId).lifecycle == "lapsed", "FAILED 開服：不恢復")
    T.advance(8 * DAY)
    minute()
    check(R.get(bobId) ~= nil and R.get(bobId).lifecycle == "lapsed", "FAILED：期滿也不釋出")
    T.advance(1000)
    sl = T.cmd(bob, "slots", {})
    check(sl.ok and sl.economy == "FAILED" and sl.tiers[1].usable == 0 and sl.tiers[1].buyPrice == nil,
        "不是 READY：slots 照列等級但 usable＝0、沒有價格")
    for _, config in ipairs({ { econ = { revision = 1 } },
        { econ = false, mods = { "MinidoracatSafehouseFor42", "MinidoracatEconomyFor42" } } }) do
        config.keepGmd, config.keepFiles, config.keepHouses = true, true, true
        boot(config)
        minute()
        check(R.get(bobId) and R.get(bobId).lifecycle == "lapsed" and not R.tomb(bobId), "混版或未就緒：期滿不恢復也不釋出")
    end

    T.section("adminPlans／adminSetPlan")
    boot()
    local root = T.player({ name = "root", admin = true })
    local plans = T.cmd(root, "adminPlans", {})
    check(plans.ok and plans.economy == "READY" and #plans.tiers == 8 and plans.tiers[2].revision == 1
        and plans.tiers[2].plan.rentalPrice == 300 and #plans.currencies == 2, "adminPlans：8 級方案、revision、幣別")
    local values = plans.tiers[2].plan
    values.rentalPrice, values.permanentLimit, values.rentalLimit = 350, 1, 1   -- 舊客戶端還會送每人上限
    res = T.cmd(root, "adminSetPlan", { tier = 2, values = values, expectedRevision = 1, reason = "調價" })
    local saved = T.econ.plans.tier2.values
    check(res.ok and res.tier == 2 and res.revision == 2 and #res.changed == 1 and res.changed[1] == "rentalPrice"
        and saved.permanentLimit == E.PERMANENT_CEIL and saved.rentalLimit == E.RENTAL_CEIL
        and T.econ.setPlans[#T.econ.setPlans].opts.origin == "admin",
        "adminSetPlan：改價、revision＋1、changed；送來的每人上限拉回天花板（上限由本 MOD 每級判）")
    values.rentalPrice = 400
    res = T.cmd(root, "adminSetPlan", { tier = 2, values = values, expectedRevision = 1 })
    check(res.code == "STALE_REVISION", "舊 revision → STALE_REVISION")
    values.rentalPrice = 0
    res = T.cmd(root, "adminSetPlan", { tier = 2, values = values, expectedRevision = 2 })
    check(res.code == "INVALID_PLAN" and res.field == "rentalPrice", "不合法 → INVALID_PLAN＋field")
    values.rentalPrice, values.bogus = 400, 1
    res = T.cmd(root, "adminSetPlan", { tier = 2, values = values, expectedRevision = 2 })
    check(res.code == "BAD_ARGS", "未知欄位在協定層就拒絕")
    values.bogus = nil
    res = T.cmd(T.player({ name = "eve" }), "adminSetPlan", { tier = 2, values = values, expectedRevision = 2 })
    check(res.code == "NOT_ADMIN", "非管理員 → NOT_ADMIN")
    -- 付費頁只列 Economy 啟用中的幣別（使用者 2026-10-11）；停用的付款會被拒（currency_disabled）
    T.econ.currencyList = { { id = "survivor", enabled = false }, { id = "gold", enabled = true } }
    local cp = T.cmd(root, "adminPlans", {})
    check(cp.ok and #cp.currencies == 1 and cp.currencies[1] == "gold", "adminPlans：只回 Economy 啟用中的幣別")
    T.econ.currencyList = { { id = "gold", enabled = true }, { id = "survivor", enabled = true } }
    cp = T.cmd(root, "adminPlans", {})
    check(#cp.currencies == 2 and cp.currencies[1] == "gold" and cp.currencies[2] == "survivor", "照 Economy 的排序")
    T.econ.currencyList = {}
    cp = T.cmd(root, "adminPlans", {})
    check(cp.ok and #cp.currencies == 2, "Economy 資料還沒載入（回空表）：退回開服時的全部幣別")
    T.econ.currencyList = "error"
    cp = T.cmd(root, "adminPlans", {})
    check(cp.ok and #cp.currencies == 2 and #cp.tiers == 8, "currencies 丟錯：退回全部幣別，付費頁照常")
    T.econ.currencyList = { { id = "survivor", enabled = false }, { id = "gold", enabled = false } }
    cp = T.cmd(root, "adminPlans", {})
    check(cp.ok and #cp.currencies == 0 and #cp.tiers == 8, "全部停用：回空清單，方案照回")
    T.econ.currencyList = nil
    boot({ econ = false })
    root = T.player({ name = "root", admin = true })
    res = T.cmd(root, "adminSetPlan", { tier = 2, values = values, expectedRevision = 2 })
    plans = T.cmd(root, "adminPlans", {})
    check(res.code == "ECONOMY_UNAVAILABLE" and plans.ok and plans.economy == "ABSENT" and #plans.tiers == 0,
        "ABSENT：adminSetPlan → ECONOMY_UNAVAILABLE、adminPlans 沒有方案")

    T.section("Tier 開關：開服就打開方案、免費建立模式只有 1 級")
    boot({ sandbox = { Tier2RentSlots = 1 } })
    check(T.econ.plans.tier2.values.rentalEnabled == true and T.econ.plans.tier2.values.permanentEnabled == false,
        "開服：2 級可租 1 → 方案 rentalEnabled 打開，買斷不動")
    boot({ sandbox = { CreateMode = 2, Tier2BuySlots = 1 } })
    ok, why = validate("zed", "tier2", "permanent", { permanent = 1, rental = 0 })
    check(ok == false and why == "TIER_DISABLED", "免費建立模式：2 級以上算未啟用")

    boot()

    T.section("兩次到期分別停用；同一次到期只算一次（連續列著、重開、之後退款）；續租恢復最舊的")
    local erin = T.player({ name = "erin", items = { D1, D1, D1 } })
    seed("erin", rect(2000, 2000, 5, 5), 1)
    T.econSet("erin", 1, 0, { lease("P1", 1, "active"), lease("P2", 1, "active"), lease("P3", 1, "active") })
    local eA = R.get(create(erin, 2100, 2100).claimId)
    local eB = R.get(create(erin, 2200, 2200).claimId)
    local eC = R.get(create(erin, 2300, 2300).claimId)
    T.econSet("erin", 1, 0, { lease("P1", 1, "active"), lease("P2", 1, "active"), lease("P3", 1, "expired", nil, 3003) })
    T.tick(1)
    check(eC.lifecycle == "lapsed" and eB.lifecycle == "active" and eA.lifecycle == "active", "第一次到期：停最新的 C")
    T.advance(3 * DAY)
    T.econSet("erin", 1, 0, { lease("P1", 1, "active"), lease("P2", 1, "expired", nil, 3002), lease("P3", 1, "expired", nil, 3003) })
    T.tick(1)
    check(eB.lifecycle == "lapsed" and eC.lifecycle == "lapsed" and eA.lifecycle == "active", "第二次到期：B 也停用")
    minute()
    check(eA.lifecycle == "active", "兩張 expired 租約下一輪仍列著：不多停")
    T.advance(4 * DAY)
    minute()
    check(eC.lifecycle == "released" and eB.lifecycle == "lapsed" and eA.lifecycle == "active",
        "C 期滿釋出後 B 仍停用、A 不受影響")
    T.advance(3 * DAY)
    minute()
    check(eB.lifecycle == "released" and eA.lifecycle == "active", "B 期滿釋出；A 不因舊的到期被停")
    local fred = T.player({ name = "fred", items = { D1, D1, D1 } })
    -- 先讓超額大於停用數（管理員調低免費位：只擋新增），連續列著的同一張 expired 租約才看得出有沒有重算
    local gail = T.player({ name = "gail", items = { D1, D1 } })
    local g0 = seed("gail", rect(3200, 3200, 5, 5), 1)
    T.econSet("gail", 1, 0, { lease("R1", 1, "active"), lease("R2", 1, "active") })
    local gA = R.get(create(gail, 3300, 3300).claimId)
    local gB = R.get(create(gail, 3400, 3400).claimId)
    R.setOverride("gail", 0)
    minute()
    check(g0.lifecycle == "active" and gA.lifecycle == "active" and gB.lifecycle == "active", "gail：調低免費位只擋新增")
    T.econSet("gail", 1, 0, { lease("R1", 1, "active"), lease("R2", 1, "expired", nil, 5002) })
    T.tick(1)
    check(gB.lifecycle == "lapsed" and gA.lifecycle == "active", "gail：到期停最新的一間")
    for _ = 1, 3 do
        T.econSet("gail", 1, 0, { lease("R1", 1, "active"), lease("R2", 1, "expired", nil, 5002) })
        T.tick(1)
    end
    minute()
    check(gA.lifecycle == "active" and g0.lifecycle == "active", "同一張 expired 租約連續通知三輪、超額仍大：不多停")
    seed("fred", rect(2600, 2600, 5, 5), 1)
    T.econSet("fred", 1, 0, { lease("Q1", 1, "active"), lease("Q2", 1, "active"), lease("Q3", 1, "active") })
    local fA = R.get(create(fred, 2700, 2700).claimId)
    local fB = R.get(create(fred, 2800, 2800).claimId)
    local fC = R.get(create(fred, 2900, 2900).claimId)
    T.econSet("fred", 1, 0, { lease("Q1", 1, "active"), lease("Q2", 1, "active"), lease("Q3", 1, "expired", nil, 4003) })
    T.tick(1)
    check(fC.lifecycle == "lapsed" and fB.lifecycle == "active", "fred：到期停最新的 C")
    T.econSet("fred", 1, 0, { lease("Q1", 1, "active"), lease("Q3", 1, "expired", nil, 4003) })   -- Q2 寬限前退款
    T.tick(1)
    minute()
    check(fB.lifecycle == "active" and fA.lifecycle == "active", "停用之後再退款：不多停（只擋新增）")
    local fredIds = { fA.claimId, fB.claimId, fC.claimId }
    boot({ keepGmd = true, keepFiles = true, keepHouses = true, econ = { keep = true } })
    T.tick(1)
    minute()
    local fA2, fB2, fC2 = R.get(fredIds[1]), R.get(fredIds[2]), R.get(fredIds[3])
    check(E.status == "READY" and fA2.lifecycle == "active" and fB2.lifecycle == "active" and fC2.lifecycle == "lapsed",
        "重開（RAM 清空）後同一張 expired 租約：不多停")
    T.econSet("fred", 1, 0, { lease("Q1", 1, "active"), lease("Q2", 1, "expired", nil, 4002), lease("Q3", 1, "expired", nil, 4003) })
    T.tick(1)
    check(fB2.lifecycle == "lapsed" and fC2.lifecycle == "lapsed", "重開後新的一次到期：再停 B")
    T.econSet("fred", 1, 0, { lease("Q1", 1, "active"), lease("Q2", 1, "expired", nil, 4002), lease("Q3", 1, "active") })
    T.tick(1)
    check(fB2.lifecycle == "active" and fC2.lifecycle == "lapsed", "續租一張：恢復最舊的 B、C 仍停用")
    MinidoracatEconomy = nil
end
