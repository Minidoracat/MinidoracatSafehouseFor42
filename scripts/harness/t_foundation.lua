-- 基礎模組：Contract、Settings、Registry（含私有儲存）、Health、Identity、Native、指令分派。
return function(T)
    local check = T.check

    T.section("Contract：矩形、標題、標記、排序")
    local MSH = T.boot()
    local Rect = MSH.Rect
    local r = Rect.fromCorners(10, 20, 5, 22)
    check(r.x == 5 and r.y == 20 and r.w == 6 and r.h == 3, "兩個 inclusive 角格轉成半開矩形")
    local a = { x = 0, y = 0, w = 10, h = 10 }
    check(not Rect.overlaps(a, { x = 10, y = 0, w = 5, h = 5 }, 0), "半開：右邊界相鄰不算重疊")
    check(Rect.overlaps(a, { x = 9, y = 9, w = 5, h = 5 }, 0), "角落一格重疊")
    check(Rect.overlaps(a, { x = 11, y = 0, w = 5, h = 5 }, 2), "間距 2：差 1 格算太近")
    check(not Rect.overlaps(a, { x = 12, y = 0, w = 5, h = 5 }, 2), "間距 2：差 2 格不算")
    check(Rect.containsPoint(a, 9.9, 0.1) and not Rect.containsPoint(a, 10.0, 5), "人在格內以 floor 判斷，右界不含")
    check(not Rect.valid({ x = -1, y = 0, w = 5, h = 5 }), "負座標不合法（onlineId 會撞號）")
    check(not Rect.valid({ x = 0, y = 0, w = 0 / 0, h = 5 }), "NaN 不合法")
    check(MSH.cleanTitle("  我的家  ") == "我的家", "標題去頭尾空白")
    check(MSH.cleanTitle("a[b]") == nil and MSH.cleanTitle("a\nb") == nil, "標題拒絕 [] 與控制字元")
    check(MSH.cleanTitle(string.rep("x", 41)) == nil and MSH.cleanTitle(string.rep("x", 40)) ~= nil, "標題上限 40")
    check(MSH.claimIdOf(MSH.marker(42)) == 42 and MSH.claimIdOf("alice") == nil and MSH.claimIdOf("@MSH:x") == nil,
        "service-owner 標記往返")
    check(MSH.tierOfDeed("MinidoracatSafehouse.Deed3") == 3 and MSH.tierOfDeed("MinidoracatSafehouse.Deed9") == nil,
        "地契等級只由 full type 決定")
    local list = {}
    for i = 1, 300 do list[i] = { k = i % 3, i = i } end
    MSH.sortSafe(list, function(x, y) return x.k < y.k end)
    local stable = true
    for i = 2, #list do
        if list[i - 1].k == list[i].k and list[i - 1].i > list[i].i then stable = false end
    end
    check(stable and list[1].k == 0 and list[300].k == 2, "sortSafe 穩定、300 筆不遞迴")
    check(MSH.hasBit(5, 4) and not MSH.hasBit(5, 2) and MSH.hasBit(MSH.SHARE_LEGACY, MSH.SHARE.FARM), "權限位元測試")

    T.section("Settings：讀取夾值、面板整批驗證")
    local Settings = MSH.Settings
    local cfg, warn = Settings.get()
    check(#warn == 0 and cfg.tiersEnabled == 3, "預設值讀出無警告")
    check(cfg.redrawLimit == 5, "重新框選次數上限預設 5")
    check(cfg.maxPieces == 4, "每間最多塊數預設 4（使用者 2026-10-12）")
    check(cfg.roadKinds.main and cfg.roadKinds.street and not cfg.roadKinds.gravel, "道路類別預設 main;street")
    check(cfg.resourceCats.military and cfg.resourceCats.prison and not cfg.resourceCats.food, "資源類別預設 8 類")
    local sizes, sizesOk = { 576, 1024, 1600, 2304, 3136, 4096, 6400, 9216 }, cfg.freeMaxSide == 48 and cfg.freeMaxArea == 576
    for n, area in ipairs(sizes) do
        sizesOk = sizesOk and cfg.tiers[n].area == area and cfg.tiers[n].side == math.min(2 * math.sqrt(area), 96)
    end
    check(sizesOk, "各級預設大小：邊長 24–96 的正方形格數（576…9,216），外框上限是同面積正方形邊長的 2 倍、最多 96"
        .. "（使用者 2026-10-13 採用建議表）")
    local slotsOk = cfg.tiers[1].freeSlots == 1 and cfg.tiers[1].free and not cfg.tiers[1].buy and not cfg.tiers[1].rent
    for n = 2, MSH.MAX_TIER do
        local t = cfg.tiers[n]
        slotsOk = slotsOk and t.freeSlots == 0 and t.buySlots == 0 and t.rentSlots == 0 and not (t.free or t.buy or t.rent)
    end
    check(cfg.tiers[1].craft == 3 and cfg.tiers[2].craft == 1 and slotsOk,
        "製作與名額預設：只有 1 級免費 1 個，其餘免費、可買、可租都是 0（使用者 2026-10-15）")
    T.sandbox("ClaimGap", 99)
    T.sandbox("Tier1Area", 9000)
    T.sandbox("RoadKinds", "main;lava")
    cfg, warn = Settings.get()
    check(cfg.claimGap == 16 and cfg.tiers[1].area == 48 * 48, "超出範圍夾回、面積不超過外框上限的平方")
    check(#warn == 3, "三個不合法值各記一筆警告（實際 " .. #warn .. "）")
    T.resetSandbox()
    local ok, key, why = Settings.validateChanges({ Tier1Side = 10, Tier1Area = 200 })
    check(not ok and key == "Tier1Area" and why == "AREA_OVER_SIDE", "面板：面積大於邊長平方整批拒絕")
    ok, key = Settings.validateChanges({ Nope = 1 })
    check(not ok and key == "Nope", "面板：未知鍵拒絕")
    ok = Settings.validateChanges({ ClaimGap = 17 })
    check(not ok, "面板：超出範圍不夾值、直接拒絕")
    ok = Settings.validateChanges({ ClaimGap = 4, RoadKinds = "main;gravel", Tier2LootChance = 2.5 })
    check(ok, "面板：合法的多欄變更通過")

    T.section("Registry：建立、壞紀錄隔離、schema 太新唯讀")
    local R = MSH.Registry
    check(R.ready() and R.md.nextClaimId == 1 and R.md.bootSeq == 1, "全新 registry、第一次開服 bootSeq=1")
    local id = R.allocId()
    R.put(R.newRecord({ claimId = id, rects = { { x = 100, y = 100, w = 10, h = 10 } }, title = "A", owner = "alice",
        source = MSH.SOURCE.DEED, deedTier = 1, createdAt = T.now }))
    R.md.claims[7] = { claimId = 7, lifecycle = "active" }   -- 缺欄位
    MSH = T.boot({ keepGmd = true, keepFiles = true })
    R = MSH.Registry
    check(R.get(1) ~= nil and R.get(1).lifecycle == "active", "合法紀錄重開後保留")
    check(R.get(7) ~= nil and R.get(7).lifecycle == "quarantined", "壞紀錄轉 quarantined、不刪")
    check(R.md.nextClaimId == 8, "nextClaimId 抬到現有最大 id＋1（實際 " .. tostring(R.md.nextClaimId) .. "）")
    check(R.md.bootSeq == 2, "第二次乾淨開服 bootSeq=2")
    T.gmd[MSH.TAG].schemaVersion = 99
    MSH = T.boot({ keepGmd = true })
    check(MSH.Registry.readOnly and MSH.Health.blocked(), "schema 比程式新：registry 唯讀、health blocked")
    check(T.gmd[MSH.TAG].schemaVersion == 99, "唯讀時不改寫 schemaVersion")

    T.section("Registry：私有儲存（個人上限、離線名冊）")
    MSH = T.boot()
    R = MSH.Registry
    check(R.setOverride("alice", 3) and R.remember("bob"), "寫入個人上限與名冊")
    check(R.setOverride("alice", nil), "刪除個人上限")
    check(R.setOverride("carol", 0), "個人上限可設 0")
    local path = R.privatePath()
    MSH = T.boot({ keepFiles = true })
    R = MSH.Registry
    check(R.override("alice") == nil and R.override("carol") == 0 and R.knownNames.bob, "重開後個人上限與離線名冊保留")
    T.files[path .. ".state.txt"] = nil   -- 舊檔不帶完成標記
    T.files[path].lines[#T.files[path].lines + 1] = "garbage\tline"
    MSH = T.boot({ keepFiles = true })
    R = MSH.Registry
    check(not R.knownNames.bob and R.override("carol") == nil and R.privateBad == 1, "壞行不套用部分資料")
    check(R.privateUnreadable and not R.setOverride("dave", 2) and R.override("dave") == nil, "壞行拒絕寫入且不改記憶體")
    MSH = T.boot({ keepFiles = true, beforeStart = function(env) env.unreadable[path] = true end })
    check(MSH.Registry.privateUnreadable and MSH.Health.blocked(), "私有檔存在卻讀不開：fail closed、health blocked")

    T.section("Health：設定矩陣")
    MSH = T.boot()
    local H = MSH.Health
    check(not H.blocked(), "預設測試設定通過")
    T.serverOptions.SafehouseAllowTrepass = "true"
    H.evaluate(T.now)
    check(H.blocked() and H.state.blockers[1] == "SafehouseAllowTrepass", "SafehouseAllowTrepass=true 進 blocked")
    T.serverOptions.SafehouseAllowTrepass = "false"
    T.serverOptions.AntiCheatSafeHouse = "4"
    H.evaluate(T.now)
    check(H.blocked(), "AntiCheatSafeHouse=4（關閉閘門）進 blocked")
    T.serverOptions.AntiCheatSafeHouse = "3"
    T.serverOptions.AllowCoop = "true"
    T.serverOptions.SaveWorldEveryMinutes = "0"
    H.evaluate(T.now)
    check(not H.blocked() and #H.state.warnings == 2, "AllowCoop、SaveWorldEveryMinutes=0 只是警告")
    check(T.logged("HEALTH_BLOCKED"), "進 blocked 寫 audit")

    -- 〔修正伺服器設定〕把每個不符的必要設定改成 wants 的值：改完一定要通過檢查（anyOf 的反作弊也一樣）
    local wants = H.wants()
    for _, b in ipairs(H.BLOCKERS) do T.serverOptions[b.option] = b.anyOf and "4" or "x" end
    H.evaluate(T.now)
    local blockedBefore = #H.state.blockers
    for _, b in ipairs(H.BLOCKERS) do T.serverOptions[b.option] = wants[b.option] end
    H.evaluate(T.now)
    check(blockedBefore == #H.BLOCKERS and not H.blocked(), "wants：每個必要設定改成面板給的值後通過檢查")
    -- 建議表逐項〔套用〕：每個建議項目改成 wants 的值後警告消失；ChatStreams 只拿掉 sh、其他串流照原順序。
    -- SafehouseAllowRespawn=true 不是建議項目（本 MOD 重生點的總開關，Respawn.lua）
    T.serverOptions.SafehouseAllowRespawn, T.serverOptions.AllowCoop = "true", "true"
    T.serverOptions.SaveWorldEveryMinutes, T.serverOptions.ChatStreams = "45", "s, r,sh,f"
    H.evaluate(T.now)
    local warned = #H.state.warnings
    local now = H.current()
    wants = H.wants()
    for _, k in ipairs(H.state.warnings) do T.serverOptions[k] = wants[k] end
    H.evaluate(T.now)
    check(warned == 3 and #H.state.warnings == 0 and wants.ChatStreams == "s,r,f" and now.ChatStreams == "s, r,sh,f"
        and now.SaveWorldEveryMinutes == "45" and now.PlayerSafehouse == T.serverOptions.PlayerSafehouse
        and wants.SafehouseAllowRespawn == nil and T.serverOptions.SafehouseAllowRespawn == "true",
        "wants：每個建議項目改成面板給的值後警告消失；current 是各項目前的值；開著重生不算建議項目")

    -- 管理員面板逐項顯示 IGUI_MSH_Admin_Need_<項目>／Suggest_<項目>；缺譯文會直接秀出鍵名（verify 只比各語言鍵集合一致）
    for _, b in ipairs(H.BLOCKERS) do
        T.serverOptions[b.option] = b.anyOf and "4" or (b.want == "0" and "24" or "true")
    end
    T.serverOptions.SafehouseAllowRespawn, T.serverOptions.AllowCoop = "true", "true"
    T.serverOptions.SaveWorldEveryMinutes, T.serverOptions.ChatStreams = "0", "s,sh"
    local sb = SandboxVars.MinidoracatSafehouse
    SandboxVars.MinidoracatSafehouse = nil
    MSH.Registry.readOnly, MSH.Registry.privateUnreadable = true, true
    MSH.Registry.blockedBoth, MSH.Registry.storeFault = true, true
    H.evaluate(T.now)
    MSH.Registry.blockedBoth, MSH.Registry.storeFault = false, false
    SandboxVars.MinidoracatSafehouse = sb
    local missing = {}
    for _, lang in ipairs({ "CH", "EN" }) do
        local fh = io.open(T.MEDIA .. "/shared/Translate/" .. lang .. "/IG_UI.json", "r")
        local text = fh and fh:read("a") or ""
        if fh then fh:close() end
        for kind, list in pairs({ Need = H.state.blockers, Suggest = H.state.warnings }) do
            for _, k in ipairs(list) do
                if not string.find(text, '"IGUI_MSH_Admin_' .. kind .. "_" .. k .. '"', 1, true) then
                    missing[#missing + 1] = lang .. ":" .. kind .. "_" .. k
                end
            end
        end
    end
    check(#H.state.blockers == #H.BLOCKERS + 4 and #H.state.warnings == 3 and #missing == 0,
        "每個必要設定與建議都有逐項說明（缺 " .. table.concat(missing, ",") .. "）")

    T.section("Identity：主玩家原登入名、物件更名與服務名稱")
    MSH = T.boot()
    local I = MSH.Identity
    local alice = T.player({ name = "alice", sid = 76561198000000016 })
    local seat2 = T.player({ name = "guest", num = 1 })
    check(I.principal(alice) == "alice" and I.principal(seat2) == nil, "非 Steam：主玩家回名字、分割畫面次玩家沒有身分")
    T.steam = true
    alice.sid = 76561198000000032
    check(I.principal(alice) == "alice", "更換 Steam 帳號不改權限")
    local mallory = T.player({ name = "mallory", admin = true })
    check(T.cmd(mallory, "list").ok, "先用原名取得清單")
    mallory.name = "victim"
    check(I.principal(mallory) == nil and not MSH.Srv.isAdmin(mallory), "同一物件變更名字：身分與管理員指令都拒絕")
    mallory.name = "mallory"
    check(I.principal(mallory) == nil, "同一物件改回原名仍拒絕")
    local fresh = T.player({ name = "Carol", oid = mallory.oid, sid = mallory.sid })
    check(I.principal(fresh) == "Carol", "新物件重用座位，保留新登入名大小寫，沒有兩分鐘限制")
    local animal = T.player({ name = "cow" })
    animal.__is = { IsoAnimal = true }
    check(not I.principal(animal) and not I.principal(T.player({ name = "   ", offline = true })), "動物與空白登入名都排除")
    T.steam = false
    T.player({ name = "@MSH:1" })
    I.tick(T.now + 5000)
    check(MSH.Health.isHostile(), "在線主玩家名以 @MSH: 開頭 → hostile mode")

    T.section("Native：建立、名單、廣播、remove delta")
    MSH = T.boot()
    local N = MSH.Native
    local rec = { claimId = 5, rects = { { x = 200, y = 200, w = 8, h = 6 } }, title = "家", owner = "alice",
        grants = { { user = "bob", bits = 1 }, { user = "eve", bits = 2 } } }
    local built = N.build(rec, {})
    local hs = built and built[1]
    check(hs ~= nil and hs.owner == "@MSH:5" and hs.title == "家", "以 service-owner 建原生安全屋")
    local names = N.players(hs)
    check(#names == 2 and names[1] == "alice" and names[2] == "bob", "名單＝屋主＋帶 MEMBER 的人（eve 沒有 MEMBER）")
    local idx = N.index()
    check(idx.byClaim[5] ~= nil and #idx.foreign == 0 and idx.count == 1, "索引依標記找到")
    check(N.pieceOf({ rects = { { x = 200, y = 200, w = 8, h = 6, created = hs.created } } }, idx.byClaim[5][1]) == 1,
        "範圍＋建立時間指紋相符：認得是第 1 塊")
    N.broadcast(hs)
    check(#T.syncs == 1 and T.syncs[1].owner == "@MSH:5", "service-owner 廣播")
    T.noLocation = true
    local h2, code = N.build({ claimId = 6, rects = { { x = 300, y = 300, w = 5, h = 5 } }, title = "x", owner = "bob",
        grants = {} }, {})
    check(h2 == nil and code == MSH.CODE.NATIVE_FAILED and #T.houses == 1, "location 推不出來：不建、不留殘骸")
    T.noLocation = false
    check(N.remove(hs) and #T.houses == 0, "移除後重掃確認")
    N.sendRemove(5)
    local rm = T.broadcastsOf("nativeRemove")
    check(#rm == 1 and rm[1].claimId == 5 and rm[1].seq == 1 and rm[1].bootId == N.bootId, "remove delta 廣播帶 bootId 與 seq")

    T.section("分派：協定、快取、鎖、閘門")
    MSH = T.boot()
    local S = MSH.Srv
    local runs = 0
    S.define("testMut", { kind = "mutation", fields = { n = "int", note = "title?" }, run = function(ctx)
        runs = runs + 1
        ctx.defer(function() T.deferLocked = S.locked end)
        return S.ok({ n = ctx.args.n })
    end })
    S.define("testBoom", { kind = "mutation", fields = {}, run = function() error("boom") end })
    S.define("testAdmin", { kind = "mutation", admin = true, whenBlocked = true, fields = {}, run = function()
        return S.ok()
    end })
    S.define("testQuery", { kind = "query", fields = {}, run = function() return S.ok() end })
    local p = T.player({ name = "alice" })
    local res = T.cmd(p, "testMut", { n = 1 }, "abcdefgh1")
    check(res.ok and res.n == 1 and runs == 1 and T.deferLocked == false, "mutation 成功；網路送出在放鎖之後")
    res = T.cmd(p, "testMut", { n = 1 }, "abcdefgh1")
    check(res.ok and res.replay and runs == 1, "同 requestId：回快取、不再執行")
    res = T.cmd(p, "testMut", { n = 1, protocol = 99 }, "abcdefgh2")
    check(not res.ok and res.code == "PROTOCOL_MISMATCH" and res.serverProtocol == MSH.PROTOCOL, "協定版本不同")
    res = T.cmd(p, "testMut", { n = 1 }, false)
    check(res.code == "BAD_REQUEST_ID", "mutation 沒帶 requestId")
    res = T.cmd(p, "testMut", { n = 1, extra = 2 })
    check(res.code == "BAD_ARGS", "未知欄位拒絕")
    res = T.cmd(p, "testMut", { n = 0 / 0 })
    check(res.code == "BAD_ARGS", "NaN 拒絕")
    res = T.cmd(p, "testMut", { n = 1, note = string.rep("x", 200) })
    check(res.code == "BAD_ARGS", "過長字串拒絕")
    res = T.cmd(p, "nope", {})
    check(res.code == "UNKNOWN_COMMAND", "未知指令")
    res = T.cmd(p, "testBoom", {})
    check(res.code == "INTERNAL_ERROR" and S.locked == false, "handler 丟錯：INTERNAL_ERROR、鎖已釋放")
    res = T.cmd(p, "testAdmin", {})
    check(res.code == "NOT_ADMIN", "非管理員不能用管理員指令")
    T.serverOptions.War = "true"
    T.tick(6)
    res = T.cmd(p, "testMut", { n = 2 })
    check(res.code == "HEALTH_BLOCKED", "blocked：一般 mutation 拒絕")
    local admin = T.player({ name = "boss", admin = true })
    res = T.cmd(admin, "testAdmin", {})
    check(res.ok, "blocked：標了 whenBlocked 的指令照常（管理員修設定、放棄、recovery）")
    res = T.cmd(p, "testQuery", {})
    check(res.ok, "blocked：查詢照常")
    T.serverOptions.War = "false"
    T.tick(6)
    T.advance(MSH.Srv.RATE_WINDOW_MS)   -- 從新的限流視窗開始灌
    local spam = 0
    for i = 1, 30 do
        T.fire("OnClientCommand", MSH.MODULE, "testQuery", p, { protocol = MSH.PROTOCOL })
        spam = spam + 1
    end
    res = T.cmd(p, "testMut", { n = 4 })
    check(res.code == "RATE_LIMITED", "5 秒 20 個指令以上限流")
    T.steam = true
    local imp = T.player({ name = "before" })
    MSH.Identity.principal(imp)
    imp.name = "mallory2"
    T.fire("OnClientCommand", MSH.MODULE, "testQuery", imp, { protocol = MSH.PROTOCOL })
    T.fire("OnClientCommand", MSH.MODULE, "testQuery", imp, { protocol = MSH.PROTOCOL })
    local unv = 0
    for _, m in ipairs(T.outbox["mallory2"]) do if m.args.code == "IDENTITY_UNVERIFIED" then unv = unv + 1 end end
    check(unv == 1, "身分不符：回 IDENTITY_UNVERIFIED，每分鐘最多一次")
    -- 未驗證的封包灌 200 個亂取的指令名：audit 只記已知指令或 UNKNOWN_COMMAND、總數受同一個 5 秒 20 個的限流、
    -- 回覆照樣每分鐘一次（2026-10-10 審查：未驗證路徑不限流、把原始指令名當 audit 鍵）
    for i = 1, 200 do
        T.fire("OnClientCommand", MSH.MODULE, "junk" .. i, imp, { protocol = MSH.PROTOCOL })
    end
    local keys, denied = 0, 0
    for key, n in pairs(MSH.Audit.denyAgg) do
        if key:sub(1, #"mallory2|") == "mallory2|" then
            keys = keys + 1
            denied = denied + n
            check(key:find("junk", 1, true) == nil, "未驗證灌包：audit 鍵不含原始指令名（" .. key .. "）")
        end
    end
    check(keys <= 2 and denied <= MSH.Srv.RATE_MAX, "未驗證灌包：audit 鍵 " .. keys .. " 個、計數 " .. denied .. "（上限 "
        .. MSH.Srv.RATE_MAX .. "）")
    unv = 0
    for _, m in ipairs(T.outbox["mallory2"]) do if m.args.code == "IDENTITY_UNVERIFIED" then unv = unv + 1 end end
    check(unv == 1, "未驗證灌包：回覆仍是每分鐘一次")
    local bg = T.player({ name = "before3" })
    MSH.Identity.principal(bg)
    bg.name = "mallory3"
    T.fire("OnClientCommand", MSH.MODULE, "owners", bg, { protocol = MSH.PROTOCOL, requestId = T.newRequestId() })
    T.fire("OnClientCommand", MSH.MODULE, "calibrate", bg, { protocol = MSH.PROTOCOL, requestId = T.newRequestId(), houses = {} })
    check(#(T.outbox["mallory3"] or {}) == 0, "身分不符的背景查詢（屋主名、校正）不回覆")
    T.fire("OnClientCommand", MSH.MODULE, "testQuery", bg, { protocol = MSH.PROTOCOL })
    check(#T.outbox["mallory3"] == 1 and T.outbox["mallory3"][1].args.code == "IDENTITY_UNVERIFIED",
        "接著開清單照樣看得到身分不符的說明")
    T.steam = false
    T.mode = "client"
    MSH.Srv.enabled = MSH.Health.dedicated()
    T.mode = "server"
    check(MSH.Srv.enabled == false, "不是專用伺服器時 dispatcher 停用")

    T.section("Lifecycle：放棄與重建")
    MSH = T.boot()
    local R2, L = MSH.Registry, MSH.Lifecycle
    local function mk(rect, owner)
        local rid = R2.allocId()
        local rr = R2.newRecord({ claimId = rid, rects = { rect }, title = "t", owner = owner, source = MSH.SOURCE.DEED,
            deedTier = 1, createdAt = T.now })
        local house = MSH.Native.build(rr, {})[1]
        rr.rects[1].created = house:getDatetimeCreated()
        R2.put(rr)
        return rr, house
    end
    local rec1 = mk({ x = 50, y = 50, w = 5, h = 5 }, "alice")
    local rev = rec1.revision
    local sent = {}
    local okRel = L.release(rec1, "RELEASED", "op-1", T.now, function(fn) sent[#sent + 1] = fn end)
    check(okRel and rec1.lifecycle == "released" and #T.houses == 0, "放棄：原生移除、寫 tombstone")
    check(#T.broadcastsOf("nativeRemove") == 0 and #sent == 1, "remove delta 排到 defer，不在鎖內送")
    sent[1]()
    check(#T.broadcastsOf("nativeRemove") == 1 and rec1.revision > rev, "defer 送出 remove delta；revision 增加")
    local rec2, house2 = mk({ x = 70, y = 70, w = 5, h = 5 }, "bob")
    T.failHouseRemove = true
    local okRel2, code2 = L.release(rec2, "RELEASED", "op-2", T.now)
    check(not okRel2 and code2 == "RELEASE_FAILED" and rec2.lifecycle == "quarantined", "原生移除失敗：quarantined、不假成功")
    T.failHouseRemove = false
    MSH.Native.remove(house2)
    local rec3, house3 = mk({ x = 90, y = 90, w = 5, h = 5 }, "carol")
    MSH.Native.remove(house3)
    local gen, rev3 = R2.md.generation, rec3.revision
    T.advance(1000)
    local okBuilt = L.rebuild(rec3)
    local rebuilt = T.houseOf(MSH.marker(rec3.claimId))
    check(okBuilt == true and rebuilt ~= nil and rec3.rects[1].created == rebuilt.created and rec3.revision == rev3
        and R2.md.generation > gen, "重建：新的建立時間、generation 增加、revision 不變")
    MSH.Native.remove(rebuilt)
    SafeHouse.addSafeHouse(92, 92, 3, 3, "stranger")
    local none, why3 = L.rebuild(rec3)
    check(none == nil and why3 == "OVERLAP", "和 foreign 原生安全屋重疊：不重建")

    -- §4.2 出貨閘門：M1 schema 每個欄位都填到上限，佔位紀錄差一間到頂＋1,024 筆 tombstone 時，最後一間的大小檢查
    -- （Claims.lua 的 REGISTRY_FULL）不能先擋，該由 SERVER_FULL 收尾。harness 的 #s 是 UTF-8 bytes，中文標題估算比
    -- Kahlua（UTF-16 單位）再高 3 倍，所以這裡過了遊戲裡一定過。grants 只有遷移進來的舊屋才有，M2 分享另算（open-issues）。
    T.section("Registry：最壞情況（不含分享名單）放得進大小上限，也放得進一個連線封包")
    MSH = T.boot()
    local R4, LIM = MSH.Registry, MSH.LIMIT
    local cjk = string.rep("安", LIM.TITLE_CHARS)
    local function worst()
        local id = R4.allocId()
        local name = ("p" .. id .. string.rep("x", LIM.USERNAME_CHARS)):sub(1, LIM.USERNAME_CHARS)
        -- 最壞：每間都是 MAX_PIECES 塊、每塊都有指紋
        local pieces = {}
        for i = 1, LIM.MAX_PIECES do
            pieces[i] = { x = 19999, y = 19999 + (i - 1) * LIM.HARD_SIDE, w = LIM.HARD_SIDE, h = LIM.HARD_SIDE,
                created = 1791635924113 }
        end
        local rr = R4.newRecord({ claimId = id, rects = pieces,
            title = cjk, owner = name, source = MSH.SOURCE.DEED, deedTier = MSH.MAX_TIER,
            createdAt = 1791635924113 })
        rr.redraws = MSH.Settings.BY_KEY.RedrawLimit.max   -- 最壞：沙盒上限
        return rr
    end
    for _ = 1, LIM.TOMBSTONE_SOFT do
        local rr = worst()
        R4.put(rr)
        R4.markReleased(rr, "REDRAWN", 1791635924113)
    end
    for _ = 1, LIM.MAX_CLAIMS - 1 do R4.put(worst()) end
    local bytes = R4.estimateBytes(worst())
    check(R4.tombstoneCount() == LIM.TOMBSTONE_SOFT and R4.liveCount() == LIM.MAX_CLAIMS - 1
        and bytes <= LIM.REGISTRY_BYTES,
        (LIM.MAX_CLAIMS - 1) .. " 間＋" .. LIM.TOMBSTONE_SOFT .. " 筆 tombstone：最後一間不撞 REGISTRY_FULL（估算 " .. bytes
        .. " / " .. LIM.REGISTRY_BYTES .. " bytes）")
    check(LIM.REGISTRY_BYTES < 1000000 and LIM.CALIBRATE_MAX == LIM.MAX_CLAIMS * LIM.MAX_PIECES,
        "大小上限低於連線緩衝 1,000,000 bytes；校正筆數放得下每間都用滿塊數")
end
