-- 客戶端公開 API（PublicApi.lua；契約 docs/public-api.md）：MinidoracatSafehouse.v1.ownerName 把
-- @MSH:<claimId> 換成真正屋主；資料來自伺服器查詢 owners 的回覆，查詢只登記、由 OnTick 送。request 同時一個；沒看過的 owner
-- 查不到隔 30 秒，清單變過、只為了更新的隔 5 分鐘；回覆只判送出當下要的 owner。v1.denies：游標預覽用的權限查詢（本機清單）。
return function(T)
    local check = T.check
    local MSH = T.bootClient()
    local SH = MinidoracatSafehouse.v1
    T.player({ name = "alice" })
    local function requests()
        local n, last = 0, nil
        for _, m in ipairs(T.clientSent) do
            if m.command == "owners" then n, last = n + 1, m end
        end
        return n, last
    end
    local function ask(owner)
        local name = SH.ownerName(owner)
        T.fire("OnTick")
        return name
    end
    local function reply(owners, code)
        local _, m = requests()
        T.fire("OnServerCommand", MSH.MODULE, "result", { command = "owners", requestId = m.args.requestId,
            ok = code == nil, code = code or "OK", owners = owners })
    end
    local events = 0
    MSH.Client.on("owners", "test", function() events = events + 1 end)

    T.section("PublicApi：查詢與回覆")
    check(SH.ownerName("@MSH:1") == nil and requests() == 0, "沒資料：回 nil，查詢當下不送（OnGameStart 時送會走錯路徑）")
    T.fire("OnTick")
    local n, m = requests()
    check(n == 1 and m.module == MSH.MODULE and m.args.protocol == MSH.PROTOCOL and m.args.requestId ~= nil,
        "下一個 tick 向伺服器要一次屋主名")
    check(ask("@MSH:1") == nil and requests() == 1, "回覆還沒到：不再送")
    local data = { [1] = "alice", [2] = "bob" }
    reply(data)
    check(SH.ownerName("@MSH:1") == "alice" and SH.ownerName("@MSH:2") == "bob" and events == 1 and MSH.PublicApi.rev == 1,
        "回覆後回真正屋主，並通知各畫面")
    data[1], data[3] = "mallory", "eve"
    check(SH.ownerName("@MSH:1") == "alice", "不保留回覆表的參照：事後改那張表不影響快取")
    check(SH.ownerName("bob") == nil and SH.ownerName("@MSH:x") == nil and SH.ownerName("@MSH:") == nil
        and SH.ownerName(nil) == nil and SH.ownerName(12) == nil, "不是 @MSH:<數字>（含 nil、非字串）回 nil")

    T.section("PublicApi：節流")
    T.advance(1000)
    check(ask("@MSH:3") == nil and requests() == 1, "上次送出 30 秒內沒命中：不再送")
    T.advance(29000)
    T.fire("OnTick")
    check(requests() == 2, "滿 30 秒：再送一次（沒人再查也送）")
    reply({ [1] = "alice", [2] = "bob" })
    check(SH.ownerName("@MSH:2") == "bob", "整份換新：還在的照樣查得到")
    T.advance(60000)
    check(ask("@MSH:3") == nil and requests() == 2, "回覆後仍查不到的記成已知查不到：清單沒變就不再送")

    -- 成員同步被干擾時伺服器每 500 ms 廣播一次原生清單：每個客戶端最多 5 分鐘抓一次
    T.section("PublicApi：清單一直在變")
    for _ = 1, 10 do
        T.advance(1000)
        T.fire("OnSafehousesChanged")
        ask("@MSH:1")
        ask("@MSH:3")
    end
    check(requests() == 2, "上次送出 5 分鐘內：清單變動加上每幀查詢（命中與已知查不到）都不送")
    T.advance(230000)   -- 距上次送出 300 秒
    check(ask("@MSH:1") == "alice" and requests() == 3, "滿 5 分鐘：命中的查詢觸發一次更新，回覆前照舊回快取的名字")
    reply({ [1] = "bob", [3] = "carol" })
    check(SH.ownerName("@MSH:1") == "bob" and SH.ownerName("@MSH:3") == "carol" and SH.ownerName("@MSH:2") == nil,
        "更新後：屋主換人、已知查不到的補上、已放棄的不留名字")
    T.advance(400000)
    T.fire("OnTick")
    check(requests() == 4, "放棄的那間剛才查過、回覆裡沒有，又不是送出當下要的：OnTick 補送一次")
    reply({ [1] = "bob", [3] = "carol" })
    T.advance(400000)
    ask("@MSH:1")
    ask("@MSH:2")
    check(requests() == 4, "補送的回覆裡也沒有：記成已知查不到；清單沒再變，命中、已知查不到、OnTick 都不再送")

    -- 回覆可能比新屋的原生同步晚到：送出之後才查的 owner 不在這次回覆裡也不算查不到
    T.section("PublicApi：回覆前才查的新屋")
    ask("@MSH:20")
    check(requests() == 5, "沒看過的 owner：送出")
    SH.ownerName("@MSH:21")
    reply({ [1] = "bob", [3] = "carol" })
    T.advance(30000)
    T.fire("OnTick")
    check(requests() == 6, "送出後才查的 owner 沒被判成查不到：沒人再查，OnTick 也在 30 秒滿時自己再要一次（地面範圍只在重算時查）")
    check(ask("@MSH:21") == nil and requests() == 6, "補送後、回覆前：照舊回 nil，不重複送")
    reply({ [1] = "bob", [3] = "carol", [21] = "dave" })
    check(SH.ownerName("@MSH:21") == "dave", "下一次回覆查得到")
    T.advance(30000)
    check(ask("@MSH:20") == nil and requests() == 6, "送出當下要的、回覆裡沒有的：記成已知查不到")
    ask("@MSH:22")
    check(requests() == 7, "（準備）又一間沒看過的：送出")
    ask("@MSH:22")
    ask("@MSH:23")
    reply({ [1] = "bob", [21] = "dave", [22] = "erin", [23] = "frank" })
    T.advance(60000)
    T.fire("OnTick")
    check(SH.ownerName("@MSH:22") == "erin" and SH.ownerName("@MSH:23") == "frank" and requests() == 7,
        "等回覆時又查同一間、或查的那間這份回覆就有：不會在 30 秒後多要一次")

    T.section("PublicApi：沒有回覆與伺服器拒絕")
    local function after(ms)
        T.advance(ms)
        T.fire("OnTick")
        return (requests())
    end
    ask("@MSH:9")
    check(requests() == 8, "（準備）送出")
    reply(nil, "NOT_READY")
    check(SH.ownerName("@MSH:1") == "bob" and SH.ownerName("@MSH:9") == nil, "伺服器拒絕：留著舊名字、不把要的那間當成查不到")
    check(after(29000) == 8, "離上次送出不到 30 秒：還不補送")
    check(after(1000) == 9, "滿 30 秒：沒人再查也補送")
    check(after(60000) == 9 and SH.ownerName("@MSH:1") == "bob", "60 秒沒回覆：留著舊名字、不馬上重送")
    check(after(239000) == 9, "連兩次沒要到（例：身分不符、伺服器不認得）：改成 5 分鐘一次，不每 30 秒送")
    check(after(1000) == 10, "滿 5 分鐘再試")
    T.advance(12000)
    T.fire("OnTick")
    reply({ [1] = "bob", [9] = "ivy" })
    check(SH.ownerName("@MSH:9") == "ivy", "12 秒才到的回覆照樣用")
    ask("@MSH:10")
    check(requests() == 10 and after(18000) == 11, "要到之後回到 30 秒一次")
    after(59000)
    check(MSH.PublicApi.inflight, "59 秒還在等")
    check(after(1000) == 11 and after(5000) == 11, "逾時當下已離上次送出 30 秒以上：伺服器冷卻還沒過，先不送")
    check(after(500) == 12, "冷卻過了才補送")
    reply({ [1] = "bob", [9] = "ivy" })
    T.fire("OnSafehousesChanged")
    T.advance(300000)
    ask("@MSH:1")
    check(requests() == 13, "（準備）只為了更新的一次")
    check(after(60000) == 13 and after(239000) == 13, "只為了更新的那次沒回覆：5 分鐘內不重送")
    check(after(1000) == 14, "滿 5 分鐘自己補送（例：管理員換了屋主，不會一直停在舊名字）")
    T.fire("OnSafehousesChanged")   -- 這次更新送出之後清單又變了
    reply({ [1] = "kim" })
    check(ask("@MSH:1") == "kim" and requests() == 14, "更新到手")
    check(after(300000) == 15, "等回覆時清單又變過：這份回覆不算數，5 分鐘後再更新一次")
    reply({})
    check(SH.ownerName("@MSH:1") == nil, "伺服器回空表（沒有任何安全屋）：名字清掉")

    T.section("PublicApi：還沒有玩家、不是 managed")
    MSH = T.bootClient()
    SH = MinidoracatSafehouse.v1
    SH.ownerName("@MSH:77")
    T.fire("OnTick")
    check(requests() == 0, "還沒有玩家：不送、不丟錯")
    T.player({ name = "alice" })
    T.fire("OnTick")
    check(requests() == 1, "有玩家後的下一個 tick 送出，不必等 30 秒")
    reply({ [77] = "zoe" })
    T.advance(60000)
    ask("bob")
    ask("@MSH:x")
    check(requests() == 1, "節流已過也不為不是 @MSH:<數字> 的查詢送 request")
    ask("@MSH:78")
    check(requests() == 2, "（對照）同一時間點 managed 的查詢會送")

    MSH = T.bootClient()
    SH = MinidoracatSafehouse.v1
    T.section("PublicApi：客戶端 denies（游標預覽）")
    check(SH.API_REVISION >= 2 and SH.CAPABILITIES.denies == true and SH.CAPABILITIES.ownerName == true
        and SH.BITS.BUILD == MSH.SHARE.BUILD and SH.BITS.USE == MSH.SHARE.USE, "v1：rev ≥ 2、denies 與 ownerName、BITS")
    SafeHouse.addSafeHouse(100, 100, 10, 10, MSH.marker(1))   -- 我的（清單裡 bits 全部）
    SafeHouse.addSafeHouse(200, 100, 10, 10, MSH.marker(2))   -- 分享給我、只有成員
    SafeHouse.addSafeHouse(300, 100, 10, 10, MSH.marker(3))   -- 別人的、不在我的清單
    SafeHouse.addSafeHouse(400, 100, 10, 10, "carol")         -- 原版安全屋
    MSH.Client.claims = { mine = {}, shared = {}, at = T.now, byId = {
        [1] = { claimId = 1, bits = MSH.SHARE_ALL }, [2] = { claimId = 2, bits = MSH.SHARE.MEMBER } } }
    local me, coop = T.player({ name = "me" }), T.player({ name = "me2", num = 1 })
    local B = SH.BITS
    local d3, c3 = SH.denies(me, 305.5, 105, 3, B.BUILD)
    check(SH.denies(me, 50, 50, 0, B.BUILD) == false and SH.denies(me, 405, 105, 0, B.BUILD) == false,
        "無主地、原版安全屋：false（原版的照原版查）")
    check(SH.denies(me, 105, 105, 0, B.BUILD) == false and SH.denies(me, 205, 105, 0, B.USE) == true
        and d3 == true and c3 == "PERM_DENIED", "自己的 false；只有成員缺 USE、別人的（樓上、小數座標）true")
    check(SH.denies(coop, 105, 105, 0, B.BUILD) == true and SH.denies(coop, 50, 50, 0, B.BUILD) == false,
        "分割畫面次玩家沒有清單：本 MOD 的範圍裡一律 true、範圍外 false（同伺服器）")
    local _, cb = SH.denies(me, 105, 105, 0, MSH.SHARE.TAKE)
    check(cb == "BAD_ARGS" and select(2, SH.denies(nil, 1, 1, 0, B.BUILD)) == "BAD_ARGS", "參數不對：true, BAD_ARGS")
    MSH.Client.claims.byId[2].bits = MSH.SHARE.MEMBER + MSH.SHARE.USE
    check(SH.denies(me, 205, 105, 0, B.USE) == false, "清單更新後（屋主給了 USE）：下一次查就是 false")
end
