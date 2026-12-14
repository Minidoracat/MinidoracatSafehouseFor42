-- 42.23：讀現 ID，再讀 Lua；寫入絕不跟著回讀路徑。兩份實體檔分開斷言。
return function(T)
    local check = T.check
    local savedStorage, savedFolder, savedExists = getModStorage, getMyDocumentFolder, fileExists
    local dir, root = "MinidoracatSafehouse/servertest/", "mod_storage/minidoracatsafehousefor42/"
    local private, manifest = dir .. "private.txt", dir .. "migration-completion.txt"
    local journal, roads = dir .. "crash-journal.txt", dir .. "roads-servertest.txt"
    local old, failRead, failWrite, noReturn, unknown, truncate
    local inputFail, doneFail
    local function file(...) return { lines = { ... } } end
    local function seed()
        old = {
            [private] = file("1\tbind\tamy\t76561198000000016\tLOGIN\t1234", "1\tover\tamy\t3", "1\tspawn\tamy\t10\t20\t0", "1\tspawn\tbob\t-"),
            [manifest] = file("imp\tg1\t40\t100,100,5,5\t1\tamy\t\tOld", "skip\tg1\tBAD_OWNER\t20,20,5,5\tx.y\tOld shed"),
            [journal] = file("H\t5", "C\t7\t7\tamy\t1\tdeed\t1700000000000\t900,900,10,10,-\tAmy"),
            [roads] = file("R\t100\t100\t-", "R\t101\t100\tblends_street_01_80", "R\t101\t100\t-"),
        }
        failRead, failWrite, noReturn, unknown, truncate = nil, nil, nil, nil, nil
        inputFail, doneFail = nil, nil
    end
    local function visible(path) return T.files[path] or old[path] end
    local store = {}
    function store:exists(path)
        if unknown == path then return end
        return visible(path) ~= nil
    end
    function store:reader(path)
        local f = visible(path)
        if not f or failRead == path or unknown == path then return nil end
        local i = 0
        return { readLine = function()
            i = i + 1
            if noReturn == path and i == 2 then return end
            return f.lines[i]
        end, close = function() end }
    end
    function store:dataInput(path)
        if inputFail == path then return nil end
        return T.input(visible(path))
    end
    local function writer(path, append)
        local w = getFileWriter(path, true, append)
        if not w then return nil end
        local put, n = w.writeln, 0
        w.writeln = function(self, line)
            n = n + 1
            if doneFail == path and line:sub(1, 3) == "ok:" then return end
            if failWrite ~= path and (truncate ~= path or n == 1) then put(self, line) end
        end
        return w
    end
    function store:writer(path) return writer(path, false) end
    function store:appender(path) return writer(path, true) end
    getModStorage = function() return store end
    getMyDocumentFolder = function() return "cache" end
    fileExists = function(path)
        if path:sub(1, 10) == "cache/Lua/" then return old[path:sub(11)] ~= nil end
        assert(path:sub(1, #root + 6) == "cache/" .. root)
        return T.files[path:sub(#root + 7)] ~= nil
    end
    local function run()
        T.section("舊根非空：正常消費端、首筆寫入與兩次重啟")
        seed()
        -- 舊引擎也可能已有完成標記；另一半檔案模擬更新前無標記的格式。
        for _, key in ipairs({ private, journal }) do
            old[key .. ".state.txt"] = file("ok:" .. T.input(old[key]):available())
        end
        local before = T.deepcopy(old)
        local M = T.boot({ beforeStart = function()
            SafeHouse.addSafeHouse(400, 400, 6, 6, "carol")
            SafeHouse.addSafeHouse(500, 500, 6, 6, "bad.name")
        end })
        local R, J, E = M.Registry, M.Journal, M.Exclusions
        check(R.get(41) and R.get(41).owner == "carol" and M.Migration.status().state == "done"
            and M.Migration.status().file == root .. manifest and #T.files[manifest].lines == 4
            and M.Foreign.skipped()["20,20,5,5\tx.y"] == "BAD_OWNER", "舊接管抬號、保留舊 skip、接管及略過各一間")
        check(J.status().unconfirmed == 1 and not T.files[journal] and R.get(7).quarantineReason == "CRASH_UNCONFIRMED",
            "未確認串未因開服被清除")
        local guest = T.player({ name = "guest" })
        local boss = T.player({ name = "boss", admin = true })
        check(T.cmd(guest, "adminSetOverride", { targetUsername = "bob", n = 5 }).code == "NOT_ADMIN" and not T.files[private],
            "沒有權限不能觸發首寫")
        check(T.cmd(boss, "adminSetOverride", { targetUsername = "bob", n = 5 }).ok and R.setSpawn("amy", nil)
            and R.setBinding("bob", 76561198000000032, "LOGIN", T.now) and R.fileSpawns().amy == false,
            "管理員個別上限、刪點和新綁定按序提交")
        check(T.cmd(boss, "adminZones", {}).file.path == root .. dir .. "zones.json", "區域視窗收到新根路徑")
        E.keepRoads({ 102, 100, "blends_street_01_96" })
        local rec = R.newRecord({ claimId = R.allocId(), owner = "dave", source = "deed", createdAt = T.now,
            rects = { { x = 750, y = 750, w = 6, h = 6 } } })
        J.created(rec, T.now)
        J.tick(T.now + J.INV_DELAY_MS)
        J.released(rec, "RELEASED")
        check(T.files[journal].lines[4] == "I\t42" and T.files[journal].lines[5] == "X\t42", "未確認串後追加 C、I、X")
        for path, f in pairs(before) do
            if not path:find(".state.txt", 1, true) then
                for i, line in ipairs(f.lines) do check(T.files[path].lines[i] == line, "完整前綴 " .. path .. " #" .. i) end
            end
            check(table.concat(old[path].lines, "\n") == table.concat(f.lines, "\n"), "舊根不動 " .. path)
        end
        for i = 1, 2 do
            M = T.boot({ keepFiles = true })
            R, E = M.Registry, M.Exclusions
            E.keepRoads({ 101, 100, "blends_street_01_96" })
            check(R.override("amy") == 3 and R.override("bob") == 5 and R.binding("amy").sid == 76561198000000016
                and R.binding("bob") and not R.spawn("amy") and R.spawnKnown("amy") and R.spawnKnown("bob")
                and not R.md.bindings and not R.md.spawns and not R.md.overrides, "重播個別上限、綁定、刪除行，不進公開資料 #" .. i)
            check(E.roadRecs[100][100] == false and E.roadRecs[101][100] == "blends_street_01_80"
                and E.roadRecs[102][100] == "blends_street_01_96" and #T.files[roads].lines == 4, "道路首筆優先 #" .. i)
            check(R.get(7) and not R.get(42) and R.md.nextClaimId > 42 and M.Journal.status().unconfirmed == 1, "重播待確認、不復活 X #" .. i)
        end
        M = T.boot({ keepFiles = true, keepGmd = true })
        check(#T.files[journal].lines == 1 and T.files[journal].lines[1] == "H\t42" and #T.files[journal .. ".before.txt"].lines == 5,
            "世界已涵蓋才縮成 H，清前保全")
        local snapshot = T.deepcopy(T.files)
        check(M.Registry.setOverride("bob", 9), "備份後追加")
        T.files = snapshot
        M = T.boot({ keepFiles = true, keepGmd = true })
        check(M.Registry.override("bob") == 5 and M.Registry.md.nextClaimId > 42, "成套回滾不混入較新交易")
        T.files[private] = nil
        M = T.boot({ keepFiles = true })
        check(M.Registry.privateUnreadable and not M.Registry.setOverride("bob", 1), "完成標記還在，刪新不能復活舊檔")
        -- 正式服 12-14 的形狀（只取形狀）：舊根 5 行（1 H、2 C、2 行雙欄），舊版 MOD 在 42.23 清檔後新根只剩一行 H。
        T.section("舊版 MOD 先在 42.23 開過：兩根都有日誌，擋下直到管理員離線只留一份")
        -- 世界沒重播過舊根那份（舊版清檔後的世界又回滾）：選哪一份，結果看得出來
        local function conflictState()
            seed()
            old[journal] = nil
            local high = "H\t" .. (T.boot().Registry.md.nextClaimId - 1)
            old[journal] = file("H\t3", "C\t4\t4\tamy\t1\tdeed\t1700000000000\t900,900,10,10,-\tAmy",
                "C\t5\t5\tbob\t1\tfree\t1700000000000\t950,950,6,6,-\tBob", "I\t4", "X\t5")
            T.files[journal], T.files[journal .. ".state.txt"], T.files[journal .. ".before.txt"] = file(high), nil, nil
            return T.deepcopy(old[journal]), high
        end
        local function blockers(m)
            local set = {}
            for _, b in ipairs(m.Health.state.blockers) do set[b] = true end
            return set
        end
        -- 同一筆稽核：事件名、代碼、點名的檔
        local function conflictLogged(path)
            for _, line in ipairs(T.logs) do
                if string.find(line, "STORAGE_CONFLICT", 1, true) and string.find(line, "BOTH_ROOTS", 1, true)
                    and string.find(line, path, 1, true) then return true end
            end
            return false
        end
        local function printed(text)
            for _, line in ipairs(T.prints) do
                if string.find(line, text, 1, true) then return true end
            end
            return false
        end
        local legacyJournal, high = conflictState()
        for n = 1, 2 do
            M = T.boot({ keepFiles = true, keepGmd = true })
            local b = blockers(M)
            check(not M.Registry.ready() and M.Registry.recoveryBlocked and b.BothRoots and not b.PrivateStore
                and conflictLogged(journal) and printed(root .. journal .. " and Lua/" .. journal) and not M.Registry.get(4)
                and #T.files[journal].lines == 1 and T.files[journal].lines[1] == high and not T.files[journal .. ".state.txt"]
                and table.concat(old[journal].lines, "\n") == table.concat(legacyJournal.lines, "\n"),
                "雙根不猜：停寫、只列 BothRoots、不重播、兩份都不動、不補提交記號 #" .. n)
        end
        old[journal] = nil   -- 管理員核對後採用新根：舊根那份移到備份
        for n = 1, 2 do
            M = T.boot({ keepFiles = true, keepGmd = true })
            check(M.Registry.ready() and not M.Registry.recoveryBlocked and not M.Registry.get(4) and T.files[journal].lines[1] == high
                and #T.files[journal].lines == 1, "移走舊根後採用新根：舊根獨有的屋不回來、重開照常 #" .. n)
        end
        local fresh = M.Registry.newRecord({ claimId = M.Registry.allocId(), owner = "erin", source = "free", createdAt = T.now,
            rects = { { x = 760, y = 760, w = 6, h = 6 } } })
        M.Journal.created(fresh, T.now)
        check(string.find(T.files[journal].lines[2] or "", "C\t" .. fresh.claimId .. "\t", 1, true) == 1, "採用後照常記帳")
        M = T.boot({ keepFiles = true, keepGmd = true })
        check(M.Registry.ready() and T.files[journal .. ".state.txt"] ~= nil, "採用後記帳有提交記號、重開照常")
        legacyJournal, high = conflictState()
        T.files[journal] = nil   -- 另一種決定：採用舊根，新根那份移到備份
        for n = 1, 2 do
            M = T.boot({ keepFiles = true, keepGmd = true })
            local four = M.Registry.get(4)
            check(M.Registry.ready() and not M.Registry.recoveryBlocked and four ~= nil and four.owner == "amy" and not M.Registry.get(5)
                and M.Registry.md.nextClaimId > 40 and table.concat(old[journal].lines, "\n") == table.concat(legacyJournal.lines, "\n"),
                "移走新根後照舊根重播：已確認的 4 補回、放棄的 5 不復活、配號不退、舊根不動 #" .. n)
        end
        -- 新根是舊版寫到一半的空檔或半行：照樣報兩根衝突；同時另有私檔損壞就兩項都列
        for _, shape in ipairs({ "empty", "noLF", "mixed" }) do
            conflictState()
            if shape == "empty" then T.files[journal] = file()
            elseif shape == "noLF" then T.files[journal].noLF = true
            else old[private].lines[2] = "1\tover\tamy\tx" end
            M = T.boot({ keepFiles = true, keepGmd = true })
            local b = blockers(M)
            check(not M.Registry.ready() and conflictLogged(journal) and b.BothRoots
                and (shape == "mixed") == (b.PrivateStore == true), "兩根衝突 " .. shape)
        end
        -- 兩根都有主檔、但有標記（只在舊根，或新根的批次沒寫完）：是寫入中斷不是 BOTH_ROOTS，照中斷保全
        for _, shape in ipairs({ "oldmark", "pending" }) do
            seed()
            M = T.boot({ beforeStart = function()
                T.files[private] = file("1\tover\tamy\t9")
                if shape == "oldmark" then
                    old[private .. ".state.txt"] = file("ok:" .. #(table.concat(old[private].lines, "\n") .. "\n"))
                else T.files[private .. ".state.txt"] = file("pending") end
            end })
            local b = blockers(M)
            check(not M.Registry.setOverride("bob", 7) and b.PrivateStore and not b.BothRoots and not conflictLogged(private)
                and T.files[private].lines[1] == "1\tover\tamy\t9", "有標記的雙主檔走中斷保全 " .. shape)
        end
        -- 正式服 12-15 的形狀（只取形狀）：舊版在 42.23 把升級後新增的行追加到新根 private.txt，舊根留完整歷史，兩邊互不為前綴
        T.section("Steam 模式 private.txt 兩根都有：停用、不覆蓋；核對後把新增行接在舊檔後面才恢復")
        seed()
        local added = { "1\tbind\tcid\t76561198000000077\tLOGIN\t1765800000000", "1\tover\tamy\t6" }
        local amy = T.player({ name = "amy", sid = 76561198000000016, admin = true })
        local oldPrivate = table.concat(old[private].lines, "\n")
        for n = 1, 2 do
            M = T.boot({ steam = true, keepFiles = n > 1, keepGmd = n > 1,
                beforeStart = function() if n == 1 then T.files[private] = file(added[1], added[2]) end end })
            local res, b = T.cmd(amy, "adminOptions"), blockers(M)
            check(M.Registry.privateUnreadable and b.BothRoots and conflictLogged(private)
                and res ~= nil and res.code == "IDENTITY_UNVERIFIED" and not M.Registry.setOverride("amy", 9)
                and table.concat(T.files[private].lines, "\n") == table.concat(added, "\n") and not T.files[private .. ".state.txt"]
                and table.concat(old[private].lines, "\n") == oldPrivate,
                "Steam 雙根：身分不核對就拒絕、不寫、兩份都不動 #" .. n)
        end
        local merged = T.deepcopy(old[private].lines)
        for _, line in ipairs(added) do merged[#merged + 1] = line end
        T.files[private], old[private] = { lines = merged }, nil   -- 管理員核對後：舊檔接上新增行存成新位置那份，舊位置移到備份
        for n = 1, 2 do
            M = T.boot({ steam = true, keepFiles = true, keepGmd = true })
            local res = T.cmd(amy, "adminOptions")
            check(not M.Registry.privateUnreadable and res ~= nil and res.ok and M.Registry.binding("cid") ~= nil
                and M.Registry.binding("amy") ~= nil and M.Registry.override("amy") == (n == 1 and 6 or 8)
                and (n > 1 or M.Registry.setOverride("amy", 8)), "接成一份後：兩邊的綁定都在、後寫的覆寫為準、照常寫入 #" .. n)
        end
        check(T.files[private .. ".state.txt"] ~= nil, "接成一份後的寫入有提交記號")
        T.section("未知來源、損毀、靜默失敗與中斷")
        for _, fault in ipairs({ "conflict", "empty", "bad", "read", "exception", "unknown", "pending", "short", "silent" }) do
            seed()
            M = T.boot({ beforeStart = function()
                if fault == "conflict" then T.files[private] = file("1\tover\tamy\t9")
                elseif fault == "empty" then T.files[private] = file()
                elseif fault == "bad" then old[private].lines[2] = "1\tover\tamy\tx"
                elseif fault == "read" then failRead = private
                elseif fault == "exception" then noReturn = private
                elseif fault == "unknown" then unknown = private; old[private] = nil
                elseif fault == "pending" then T.files[private .. ".state.txt"] = file("1\tover\tbob\t7")
                elseif fault == "short" then truncate = private
                elseif fault == "silent" then failWrite = private .. ".state.txt" end
            end })
            local f = T.files[private]
            check(not M.Registry.setOverride("bob", 7) and not M.Registry.override("bob") and
                (fault == "short" or f == T.files[private]), fault .. "：不確認就不更新、既有檔不動")
            if fault == "conflict" then
                local b = blockers(M)
                check(conflictLogged(private) and b.BothRoots and not b.PrivateStore, "private 兩根衝突：列 BothRoots")
            end
            if fault == "short" or fault == "silent" then
                M = T.boot({ keepFiles = true })
                check(M.Registry.privateUnreadable and not M.Registry.setOverride("bob", 8), fault .. "：重啟保留中斷現場")
            end
        end
        seed()
        old[private] = nil
        M = T.boot({ beforeStart = function() T.files[private] = file("1\tover\tamy\t6") end })
        failWrite = private
        check(not M.Registry.setOverride("amy", 8) and M.Registry.override("amy") == 6, "新根獨有、追加吞錯：不更新記憶體")
        failWrite = nil
        check(T.boot({ keepFiles = true }).Registry.privateUnreadable, "未提交批次不能當成功")
        for _, path in ipairs({ journal, manifest, roads }) do
            for _, fault in ipairs({ "empty", "conflict", "bad", "pending", "short", "exception" }) do
                seed()
                M = T.boot({ beforeStart = function()
                    if fault == "empty" then T.files[path] = file()
                    elseif fault == "conflict" then T.files[path] = file("other")
                    elseif fault == "bad" then old[path].lines[1] = "bad"
                    elseif fault == "pending" then T.files[path .. ".state.txt"] = file("pending")
                    elseif fault == "short" then old[path].noLF = true
                    else noReturn = path end
                end })
                if path == roads then
                    M.Exclusions.keepRoads({ 202, 203, "blends_street_01_80" })
                    check(not M.Exclusions.roadWritable, "道路檔保護 " .. fault)
                    -- 道路檔只停道路紀錄（ROAD_FILE 提示），不讓整個 MOD 停用
                    if fault == "conflict" then
                        M.Health.evaluate(T.now)
                        check(conflictLogged(roads) and not M.Health.blocked(), "道路檔兩根衝突：只停道路紀錄")
                        seed()
                        M = T.boot({ beforeStart = function()
                            T.files[roads] = file("other")
                            old[private].lines[2] = "1\tover\tamy\tx"
                        end })
                        M.Exclusions.keepRoads({ 202, 203, "blends_street_01_80" })
                        M.Health.evaluate(T.now)
                        local b = blockers(M)
                        check(conflictLogged(roads) and b.PrivateStore and not b.BothRoots and not M.Exclusions.roadWritable,
                            "道路檔雙根不蓋掉別的檔的故障")
                    end
                else
                    check(not M.Registry.ready() and not M.Registry.get(7), "復原前封鎖 " .. path .. " " .. fault)
                    if fault == "conflict" then
                        local b = blockers(M)
                        check(conflictLogged(path) and b.BothRoots and not b.PrivateStore, "兩根衝突列 BothRoots " .. path)
                    end
                end
            end
            seed()
            failRead = path
            M = T.boot({ beforeStart = function() SafeHouse.addSafeHouse(300, 300, 6, 6, "legacy") end })
            if path == roads then
                M.Exclusions.keepRoads({ 202, 203, "blends_street_01_80" })
                check(M.Exclusions.roadRecs[202][203] and not T.files[path] and T.logged("WRITE_FAILED"), "讀不到道路：本輪仍保護、不遮蔽")
            else
                check(not M.Registry.ready() and M.Health.blocked() and not T.files[path] and not M.Registry.get(7)
                    and T.houseOf("legacy") ~= nil, "高水位不可信：不接管、不重播、不配號 " .. path)
            end
        end
        seed()
        failWrite = manifest
        M = T.boot({ beforeStart = function() SafeHouse.addSafeHouse(300, 300, 6, 6, "legacy") end })
        check(T.houseOf("legacy") and not M.Registry.get(41) and M.Migration.status().reason == "IMPORT_FAILED", "imp 靜默失敗不換屋主")
        seed()
        failWrite = manifest
        M = T.boot({ beforeStart = function() SafeHouse.addSafeHouse(300, 300, 6, 6, "x.y") end })
        check(M.Migration.status().reason == "IMPORT_FAILED" and M.Migration.status().state == "waiting", "skip 寫失敗不可報完成")
        seed()
        old[journal] = file("H\t71", "C\t72\t72\tamy\t1\tdeed\t1700000000000\t900,900,10,10,-\tAmy", "X\t72")
        failWrite = journal
        M = T.boot()
        check(not M.Registry.ready() and old[journal].lines[1] == "H\t71" and T.logged("TRUNCATE"), "清 H 失敗停配號、舊根仍在")
        seed()
        M = T.boot()
        local j = M.Journal
        j.created(rec, T.now)
        failWrite = journal
        j.tick(T.now + j.INV_DELAY_MS)
        check(not j.chains[42].inv and T.logged("INVENTORY"), "I 未寫成不宣稱背包已存")
        check(not M.Registry.ready() and M.Health.blocked(), "主檔部分寫入後不能繼續接受釋出交易")
        seed()
        M = T.boot()
        j = M.Journal
        j.created(rec, T.now)
        inputFail = journal
        j.tick(T.now + j.INV_DELAY_MS)
        check(not j.chains[42].inv and M.Registry.ready(), "尚未碰檔的讀取故障允許重試")
        inputFail = nil
        j.tick(T.now + j.INV_DELAY_MS + j.TICK_MS)
        check(j.chains[42].inv and j.released(rec, "RELEASED"), "再次驗證後可記 I、X")
        for n = 1, 2 do
            M = T.boot({ keepFiles = true })
            check(not M.Registry.get(42) and M.Registry.get(7), "跨重啟不復活已確認釋出 #" .. n)
        end
        seed()
        M = T.boot()
        inputFail = private
        check(not M.Registry.setBinding("amy", 76561198000000032, "LOGIN", T.now), "首寫前暫時開不了私有檔")
        inputFail = nil
        check(M.Registry.setBinding("amy", 76561198000000032, "LOGIN", T.now), "可重新確認私有檔與綁定")
        doneFail = private .. ".state.txt"
        check(not M.Registry.setOverride("amy", 5) and M.Registry.privateUnreadable, "提交標記寫敗即停用")
        M = T.boot({ keepFiles = true })
        check(M.Registry.privateUnreadable and not M.Registry.setOverride("amy", 6), "主檔成功標記失敗不能重送")
        seed()
        old[roads] = file("R\t105\t105\tblends_street_01_80")
        M = T.boot({ beforeStart = function() T.files[roads] = file("R\t105\t105\t-") end })
        T.floor(105, 105, "carpentry_02_57")
        local p = T.player({ name = "dave", x = 105, y = 105, items = { "MinidoracatSafehouse.Deed1" } })
        local r = T.cmd(p, "create", { rects = { { x = 100, y = 100, w = 10, h = 10 } }, deedType = "MinidoracatSafehouse.Deed1" })
        check(r.code == "ROAD_FILE" and not M.Registry.get(41), "相反的道路紀錄：木地板不能規避限制")
        seed()
        local valid = isValidUserName
        isValidUserName = function(name) return name ~= "amy" and valid(name) end
        M = T.boot({ beforeStart = function()
            local h = SafeHouse.addSafeHouse(100, 100, 5, 5, MinidoracatSafehouse.marker(40))
            h.created = 1
        end })
        check(M.Registry.ready() and not M.Registry.privateUnreadable and M.Registry.md.nextClaimId > 40
            and M.Registry.get(7).quarantineReason == "CRASH_UNCONFIRMED" and M.Registry.get(40).owner == "amy"
            and M.Migration.status().restored == 1 and not M.Registry.setOverride("amy", 5),
            "禁詞變更：照樣補回未確認串及有原生指紋的接管屋，現行授權仍檢查")
        isValidUserName = valid
        seed()
        old[roads] = file("R\t101\t101\t-")   -- 區內不另放已知的主幹道，以免 ROAD 先於 ROAD_FILE
        failRead = journal
        M = T.boot()
        check(M.Registry.recoveryBlocked, "記路前先進入日誌復原唯讀")
        failRead = nil
        T.failWrites = true
        M.Exclusions.keepRoads({ 105, 105, "blends_street_01_80" })
        T.failWrites = false
        check(not M.Exclusions.roadWritable and M.Registry.md.roadWriteLost and not T.files[roads],
            "執行中道路預寫失敗：本輪告警、世界只記有漏寫")
        M = T.boot({ keepFiles = true, keepGmd = true })
        T.floor(105, 105, "carpentry_02_57")
        p = T.player({ name = "dave", x = 105, y = 105, items = { "MinidoracatSafehouse.Deed1" } })
        r = T.cmd(p, "create", { rects = { { x = 100, y = 100, w = 10, h = 10 } }, deedType = "MinidoracatSafehouse.Deed1" })
        check(r.code == "ROAD_FILE" and T.logged("WRITE_LOST"), "重開仍擋漏記的路並給出還原原因：" .. tostring(r.code))
        seed()
        old[roads .. ".state.txt"] = file("ok:" .. #table.concat(old[roads].lines, "\n") + 1)
        M = T.boot()
        T.failWrites = true
        M.Exclusions.keepRoads({ 105, 105, "blends_street_01_80" })
        T.failWrites = false
        T.tick(1)
        check(M.Exclusions.roadWritable and T.files[roads] and #T.files[roads].lines == 4,
            "無人再次建造也要在下一輪補存可安全重送的原路")
        M.Exclusions.keepRoads({ 106, 106, "blends_street_01_96" })
        check(M.Exclusions.roadWritable and not M.Registry.md.roadWriteLost and #T.files[roads].lines == 5
            and T.files[roads].lines[4] == "R\t105\t105\tblends_street_01_80", "預寫未開始且舊標記仍完整：先補存上一批再記新路")
        seed()
        M = T.boot()
        failWrite = roads
        local boss = T.player({ name = "chief", admin = true })
        M.Exclusions.keepRoads({ 105, 105, "blends_street_01_80" })
        failWrite = nil
        M.Exclusions.keepRoads({ 106, 106, "blends_street_01_96" })
        check(M.Registry.md.roadWriteLost and T.lastOf(boss, "alert").code == "ROAD_LOST" and #T.files[roads].lines == 0,
            "主檔疑似寫到一半：不重送、只提示管理員整套還原")
    end
    local ok, err = pcall(run)
    getModStorage, getMyDocumentFolder, fileExists = savedStorage, savedFolder, savedExists
    if not ok then error(err) end
end
