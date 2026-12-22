-- 客戶端 mirror（Mirror.lua）：remove delta 只移除精確標記、tombstone、巢狀事件、校正時機、seq gap、sandboxSync。
return function(T)
    local check = T.check
    local MSH = T.bootClient()
    local M = MSH.Mirror
    T.player({ name = "alice" })

    -- 客戶端 removeSafeHouse 會同步觸發 OnSafehousesChanged（SafeHouse.java:317-319）；假環境只在這個情境模擬，結束還原
    local realRemove, realList = SafeHouse.removeSafeHouse, SafeHouse.getSafehouseList
    local scans = 0
    SafeHouse.removeSafeHouse = function(h)
        realRemove(h)
        T.fire("OnSafehousesChanged")
    end
    SafeHouse.getSafehouseList = function()
        scans = scans + 1
        return realList()
    end

    local function count(owner)
        local n = 0
        for _, h in ipairs(T.houses) do if h.owner == owner then n = n + 1 end end
        return n
    end
    local function serverCmd(command, args) T.fire("OnServerCommand", MSH.MODULE, command, args) end
    local function remove(id, seq, bootId)
        serverCmd("nativeRemove", { claimId = id, x = 10, y = 10, w = 5, h = 5, bootId = bootId or "b1", seq = seq })
    end

    local ok, err = pcall(function()
        T.section("Mirror：remove delta 只移除精確標記")
        SafeHouse.addSafeHouse(10, 10, 5, 5, "@MSH:1")
        SafeHouse.addSafeHouse(10, 10, 5, 5, "@MSH:2")     -- 同 rect 已被新 claim 重建
        SafeHouse.addSafeHouse(10, 10, 5, 5, "bob")        -- foreign
        SafeHouse.addSafeHouse(50, 50, 5, 5, "@MSH:1")     -- 同標記重複（別的 rect）
        SafeHouse.addSafeHouse(60, 60, 5, 5, "@MSH:10")    -- 前綴相同、不同 claim
        scans = 0
        remove(1, 1)
        check(count("@MSH:1") == 0, "owner 恰好等於標記的全部移除（不比 rect）")
        check(count("@MSH:2") == 1 and count("bob") == 1 and count("@MSH:10") == 1 and #T.houses == 3,
            "同 rect 的別的 claim、foreign、前綴相同的標記都留著")
        check(scans == 2, "自己移除觸發的巢狀 OnSafehousesChanged 被擋（找一次、移除完記一次；讀清單 " .. scans .. " 次）")
        SafeHouse.addSafeHouse(70, 70, 5, 5, "@MSH:3")
        serverCmd("nativeRemove", { claimId = 3, bootId = "b1", seq = 2 })   -- malformed 紀錄的 delta：沒有 rect
        check(count("@MSH:3") == 0 and #T.houses == 3 and M.seq == 2, "沒有 rect 的 remove delta 照標記移除、序號照算")

        T.section("Mirror：tombstone")
        T.advance(30000)
        SafeHouse.addSafeHouse(10, 10, 5, 5, "@MSH:1")     -- 晚到的舊 SafehouseSync
        T.fire("OnSafehousesChanged")
        check(count("@MSH:1") == 0 and count("@MSH:2") == 1, "60 秒內晚到的舊屋被再移除")
        T.advance(31000)
        SafeHouse.addSafeHouse(10, 10, 5, 5, "@MSH:1")
        T.fire("OnSafehousesChanged")
        check(count("@MSH:1") == 1 and M.tombs[1] == nil, "tombstone 過期：不再移除、丟掉紀錄")

        T.section("Mirror：sandboxSync")
        serverCmd("sandboxSync", { ClaimGap = 7, Nope = 3, MaxShares = "x", RoadMargin = 1.5, AvoidRoads = false,
            Tier1LootChance = 2.5, RoadKinds = "main" })
        local sb = SandboxVars.MinidoracatSafehouse
        check(sb.ClaimGap == 7 and sb.AvoidRoads == false and sb.Tier1LootChance == 2.5 and sb.RoadKinds == "main",
            "認得、型別相符的鍵寫入 SandboxVars")
        check(sb.MaxShares == 8 and sb.RoadMargin == 1, "型別不符的值略過")
        check(sb.Nope == nil and T.sbox.values["MinidoracatSafehouse.Nope"] == nil, "未知鍵略過")

        T.section("Mirror：校正時機")
        -- Client.lua 開局也會送 list：這段只數校正
        local function calibrates()
            local n, last = 0, nil
            for _, s in ipairs(T.clientSent) do
                if s.command == "calibrate" then n, last = n + 1, s end
            end
            return n, last
        end
        check(#T.clientSent == 0, "OnGameStart 前不送")
        local ticks0 = #(T.handlers.OnTick or {})
        T.fire("OnGameStart")
        check(#T.clientSent == 0, "OnGameStart 當下不送 sendClientCommand")
        serverCmd("foreignRemove", { x = 30, y = 30, w = 5, h = 5, owner = "eve" })
        SafeHouse.addSafeHouse(30, 30, 5, 5, "eve")   -- 登入那份清單在釋出通知之後、第一個 tick 之前到
        T.tick(1)
        check(count("eve") == 0, "第一個 tick 前清單就換過：已釋出的原版屋照樣移除")
        local nCal, sent = calibrates()
        check(nCal == 1 and sent.module == MSH.MODULE, "第一個 OnTick 送校正")
        local want = { n = 0, a = 0, b = 0 }
        MSH.addToSum(want, 10, 60, 60, 5, 5)
        MSH.addToSum(want, 1, 10, 10, 5, 5)
        MSH.addToSum(want, 2, 10, 10, 5, 5)
        check(sent.args.houses == nil and MSH.sameSum(sent.args.sum, want) and want.n == 3 and sent.args.protocol == MSH.PROTOCOL
            and sent.args.requestId ~= nil, "平常只送標記屋的指紋、帶協定與 requestId")
        T.tick(10)
        check(calibrates() == 1 and #(T.handlers.OnTick or {}) == ticks0, "一次性 OnTick 已移除，不重送")

        T.section("Mirror：校正結果與 seq")
        local function answer(fields, rid)
            local _, s = calibrates()
            fields.command, fields.ok, fields.code, fields.requestId = "calibrate", true, "OK", rid or s.args.requestId
            serverCmd("result", fields)
        end
        local function wait(ms)
            T.advance(ms)
            T.tick(1)
            return calibrates()
        end
        local TIMEOUT = MSH.Client.TIMEOUT_MS
        answer({ remove = { 2 }, bootId = "b1", seq = 5 })
        check(count("@MSH:2") == 0 and M.tombs[2] ~= nil and count("bob") == 1, "校正的 remove 清單照標記移除並留 tombstone")
        check(M.seq == 5, "序號基準換成校正當下的值")
        remove(9, 6)
        T.advance(6000)
        T.tick(1)
        check(calibrates() == 1, "序號連續：不校正")
        remove(9, 8)
        T.tick(1)
        nCal, sent = calibrates()
        check(nCal == 2 and sent.args.sum == nil and #sent.args.houses == 2 and M.full == false,
            "序號缺號（已知漏了）：直接送整份，只帶標記屋")
        local lost = sent.args.requestId
        check(wait(TIMEOUT) == 2, "10 秒沒回覆：從逾時那一刻起算間隔")
        nCal, sent = wait(M.RETRY_MS)
        check(nCal == 3 and sent.args.houses ~= nil, "整份沒回覆（例：在伺服器冷卻中被丟）：再送一次整份，不等下一輪")
        answer({ full = true }, lost)
        check(M.busy and M.rejects == 0 and not M.want, "已經逾時的那筆晚到：不動目前等回覆的這一筆")
        wait(TIMEOUT)
        check(wait(M.RETRY_MS) == 3, "補送也沒回覆：這一輪不再送")
        M.bootId = nil
        remove(9, 3, "b2")
        check(wait(6000) == 3 and M.bootId == "b2" and M.seq == 3, "換 bootId：重設基準、不當缺號（這裡是先看到新的 boot）")
        remove(9, 12, "b1")
        check(M.bootId == "b2" and M.seq == 3 and not M.want, "上一個 boot 晚到的 remove：不把基準換回去")
        nCal, sent = wait(M.PERIOD_MS)
        check(nCal == 4 and sent.args.sum ~= nil and sent.args.houses == nil, "每 10 分鐘定期校正：回到只送指紋（上一輪漏了什麼，指紋一樣看得出來）")
        answer({ remove = {}, bootId = "b1", seq = 40 })
        check(M.bootId == "b2" and M.seq == 3, "上一個 boot 的校正結果也不換回去")
        check(wait(M.PERIOD_MS) == 5, "（準備）下一輪")
        -- 伺服器卡頓：校正在伺服器排很久、回覆晚到。從送出算 5.5 秒就再送的話，兩筆在伺服器上可能相隔不到 5 秒、第二筆被丟
        remove(9, 5, "b2")
        check(wait(M.RETRY_MS) == 5, "上一筆校正還沒回覆：缺號也先不送")
        answer({ remove = {}, bootId = "b2", seq = 5 })
        T.tick(1)
        check(calibrates() == 5, "回覆很慢：回覆一到也不馬上送，間隔從回覆算")
        nCal, sent = wait(M.RETRY_MS)
        check(nCal == 6 and sent.args.houses ~= nil, "回覆後滿 RETRY_MS 才補送缺號那次")
        local tail = #T.clientSent
        local player = T.online[1]
        T.online[1], M.want = nil, true
        answer({ remove = {}, bootId = "b2", seq = 5 })
        scans = 0
        T.advance(M.RETRY_MS)
        T.tick(3)
        check(#T.clientSent == tail and scans == 3, "沒有玩家（重生中）：不送，也不先算指紋（每個 tick 只看一眼清單）")
        T.online[1], M.want = player, false
        local function done() answer({ remove = {}, bootId = "b2", seq = M.seq }) end
        local function reject() answer({ full = true }) end
        done()
        wait(M.PERIOD_MS)
        check(wait(TIMEOUT) == 7, "（準備）指紋沒回覆")
        nCal, sent = wait(M.RETRY_MS)
        check(nCal == 8 and sent.args.sum ~= nil, "指紋沒回覆：再送一次指紋，不等下一輪")
        done()
        check(wait(M.RETRY_MS) == 8, "回覆了：這一輪結束")

        T.section("Mirror：指紋被拒")
        nCal = wait(M.PERIOD_MS)
        reject()
        T.tick(1)
        check(nCal == 9 and calibrates() == 9, "被拒：不馬上重送（伺服器冷卻 5 秒會丟掉）")
        nCal, sent = wait(M.RETRY_MS)
        check(nCal == 10 and sent.args.sum == nil and #sent.args.houses == 2, "間隔滿了、清單沒變：送整份")
        wait(TIMEOUT)
        nCal, sent = wait(M.RETRY_MS)
        check(nCal == 11 and sent.args.houses ~= nil, "那份整份沒回覆：再送一次整份，不從指紋重來")
        done()
        check(wait(M.RETRY_MS) == 11, "整份回覆後結束這一輪")
        wait(M.PERIOD_MS)
        reject()
        SafeHouse.addSafeHouse(80, 80, 5, 5, "@MSH:11")   -- 登入那份清單晚到、補送在路上
        nCal, sent = wait(M.RETRY_MS)
        check(nCal == 13 and sent.args.houses == nil and sent.args.sum.n == 3, "被拒後清單變了：再比一次指紋，不送整份")
        done()
        check(wait(M.RETRY_MS) == 13 and M.rejects == 0, "對上了：結束")
        wait(M.PERIOD_MS)
        reject()
        SafeHouse.addSafeHouse(90, 90, 5, 5, "@MSH:12")
        nCal, sent = wait(M.RETRY_MS)
        check(nCal == 15 and sent.args.sum ~= nil, "（準備）第二次比指紋")
        reject()
        SafeHouse.addSafeHouse(100, 90, 5, 5, "@MSH:13")
        nCal, sent = wait(M.RETRY_MS)
        check(nCal == 16 and sent.args.sum == nil and #sent.args.houses == 5, "連拒兩次：清單還在變也送整份，不一直比下去")
        done()
        nCal, sent = wait(M.PERIOD_MS)
        remove(9, M.seq + 2, "b2")
        done()
        check(nCal == 17 and sent.args.sum ~= nil and M.full, "（準備）指紋還在路上時發現缺號；那筆回覆一致")
        nCal, sent = wait(M.RETRY_MS)
        check(nCal == 18 and sent.args.houses ~= nil and not M.full, "缺號不被先前那筆的回覆蓋掉：照樣送整份")
        done()
        local max = MSH.LIMIT.CALIBRATE_MAX
        MSH.LIMIT.CALIBRATE_MAX = 4
        nCal, sent = wait(M.PERIOD_MS)
        MSH.LIMIT.CALIBRATE_MAX = max
        check(nCal == 19 and #sent.args.houses == 4, "標記屋超過整份的上限：送整份（截到上限），不送伺服器不收的指紋")

        T.section("Mirror：被拒、缺號與沒回覆交錯")
        done()
        wait(M.PERIOD_MS)
        reject()
        SafeHouse.addSafeHouse(85, 85, 5, 5, "@MSH:14")
        wait(M.RETRY_MS)
        wait(TIMEOUT)
        nCal, sent = wait(M.RETRY_MS)
        check(nCal == 22 and sent.args.sum ~= nil and sent.args.sum.n == 6,
            "被拒後清單變了、第二次的指紋沒回覆：再送一次指紋（伺服器沒說它不同），不送整份")
        done()
        wait(M.PERIOD_MS)
        remove(9, M.seq + 2, "b2")
        wait(TIMEOUT)
        nCal, sent = wait(M.RETRY_MS)
        check(nCal == 24 and sent.args.houses ~= nil, "（準備）指紋還在路上時缺號，那筆指紋沒回覆：接著送整份")
        wait(TIMEOUT)
        nCal, sent = wait(M.RETRY_MS)
        check(nCal == 25 and sent.args.houses ~= nil, "那份整份也沒回覆：照樣有自己的一次補送")
        wait(TIMEOUT)
        check(wait(M.RETRY_MS) == 25, "再沒回覆就等下一輪")

        T.section("Mirror：清單被引擎整份換掉、沒有事件")
        local fired = 0
        Events.OnSafehousesChanged.Add(function() fired = fired + 1 end)
        T.tick(3)
        check(fired == 0, "清單沒變：不補觸發")
        serverCmd("foreignRemove", { x = 10, y = 10, w = 5, h = 5, owner = "bob" })
        fired = 0
        SafeHouse.addSafeHouse(10, 10, 5, 5, "bob")   -- 登入那份清單是釋出前做的，比釋出通知晚到
        T.tick(1)
        check(fired > 0 and count("bob") == 0, "登入那份清單晚到：補觸發一次，已釋出的原版屋照樣被移除")
        fired = 0
        T.tick(3)
        check(fired == 0, "處理完就不再觸發")
        local old = T.houses[1]
        T.houses[1] = SafeHouse.addSafeHouse(old.x, old.y, old.w, old.h, old.owner)
        T.houses[#T.houses] = nil
        T.tick(3)
        check(fired == 1, "整份換成同樣間數的新物件：補觸發一次")
        T.houses[1] = SafeHouse.addSafeHouse(old.x, old.y, old.w, old.h, old.owner)
        T.houses[#T.houses] = nil
        SafeHouse.addSafeHouse(10, 10, 5, 5, "bob")
        remove(13, M.seq + 1, "b2")   -- 換掉之後、下一個 tick 之前，同一批封包又移除一間
        T.tick(1)
        check(count("@MSH:13") == 0 and count("bob") == 0, "換清單與移除同一個 tick 到：移除不蓋掉換過的清單，已釋出的原版屋照樣移除")
    end)
    SafeHouse.removeSafeHouse, SafeHouse.getSafehouseList = realRemove, realList
    if not ok then error(err, 0) end
end
