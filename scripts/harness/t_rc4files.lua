-- 42.23：讀現 ID，再讀 Lua；寫入絕不跟著回讀路徑。兩份實體檔分開斷言。
return function(T)
    local check = T.check
    local savedStorage, savedFolder, savedExists = getModStorage, getMyDocumentFolder, fileExists
    local dir, root = "MinidoracatSafehouse/servertest/", "mod_storage/minidoracatsafehousefor42/"
    local private, manifest = dir .. "private.txt", dir .. "migration-completion.txt"
    local journal, roads = dir .. "crash-journal.txt", dir .. "roads-servertest.txt"
    local old, failRead, failWrite, noReturn, unknown, truncate
    local inputFail, doneFail, failOld, failDelete, killAt
    local function file(...) return { lines = { ... } } end
    local function seed()
        old = {
            [private] = file("1\tbind\tamy\t76561198000000016\tLOGIN\t1234", "1\tover\tamy\t3", "1\tspawn\tamy\t10\t20\t0", "1\tspawn\tbob\t-"),
            [manifest] = file("imp\tg1\t40\t100,100,5,5\t1\tamy\t\tOld", "skip\tg1\tBAD_OWNER\t20,20,5,5\tx.y\tOld shed"),
            [journal] = file("H\t5", "C\t7\t7\tamy\t1\tdeed\t1700000000000\t900,900,10,10,-\tAmy"),
            [roads] = file("R\t100\t100\t-", "R\t101\t100\tblends_street_01_80", "R\t101\t100\t-"),
        }
        failRead, failWrite, noReturn, unknown, truncate = nil, nil, nil, nil, nil
        inputFail, doneFail, failOld, failDelete, killAt = nil, nil, nil, nil, nil
    end
    local function visible(path) return T.files[path] or old[path] end
    local store = {}
    function store:exists(path)
        if unknown == path then return end
        return visible(path) ~= nil
    end
    function store:reader(path)
        local f = visible(path)
        if not f or failRead == path or unknown == path or (failOld == path and not T.files[path]) then return nil end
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
    -- 只刪得到新根（ModStorage.java delete）；failDelete＝這個檔刪不掉，killAt＝刪完它那一刻伺服器死掉
    function store:delete(path)
        if failDelete == path then return false end
        T.files[path] = nil
        if killAt == path then error("server killed (harness)") end
        return true
    end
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
            and R.remember("bob") and R.fileSpawns().amy == false,
            "管理員個別上限、刪點和新名冊按序提交")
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
            check(R.override("amy") == 3 and R.override("bob") == 5 and R.knownNames.amy
                and R.knownNames.bob and not R.spawn("amy") and R.spawnKnown("amy") and R.spawnKnown("bob")
                and not R.md.knownNames and not R.md.spawns and not R.md.overrides, "重播個別上限、舊名、新名、刪除行，不進公開資料 #" .. i)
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
        local function text(f) return f and table.concat(f.lines, "\n") end
        local function reboot(opts)
            opts = opts or {}
            opts.keepFiles, opts.keepGmd, opts.keepHouses = true, true, true
            return T.boot(opts)
        end
        -- 合好了：主檔＝want、提交記號對得上、新根原樣留了備份、舊根沒動
        local function mergedTo(path, want, newer, older)
            return text(T.files[path]) == text(want) and text(T.files[path .. ".state.txt"]) == "ok:" .. T.input(want):available()
                and text(T.files[path .. ".premerge.txt"]) == text(newer) and text(old[path]) == text(older)
        end
        local function joined(a, b)
            local out = T.deepcopy(a)
            for _, line in ipairs(b.lines) do out.lines[#out.lines + 1] = line end
            return out
        end
        -- 正式服 12-15 的形狀（只取形狀）：舊版在 42.23 把升級後新增的行追加到新根 private.txt，舊根留完整歷史，兩邊互不為前綴
        T.section("Steam 模式 private.txt 兩根都有：舊檔接上新增行，合成一份")
        seed()
        local added = file("1\tbind\tcid\t76561198000000077\tLOGIN\t1765800000000", "1\tover\tamy\t6", "1\tspawn\tamy\t-")
        local amy = T.player({ name = "amy", sid = 76561198000000016, admin = true })
        local before2, whole = T.deepcopy(old[private]), joined(old[private], added)
        for n = 1, 3 do
            M = T.boot({ steam = true, keepFiles = n > 1, keepGmd = n > 1,
                beforeStart = function() if n == 1 then T.files[private] = T.deepcopy(added) end end })
            local res, R2 = T.cmd(amy, "adminOptions"), M.Registry
            check(not R2.privateUnreadable and not M.Health.blocked() and not blockers(M).BothRoots and not conflictLogged(private)
                and (n == 1) == T.logged("STORAGE_MERGED") and mergedTo(private, whole, added, before2),
                "Steam 雙根：合成一份、兩邊原檔都留著、重開不再接一次 #" .. n)
            check(res ~= nil and res.ok and R2.knownNames.amy and R2.knownNames.cid and R2.override("amy") == 6
                and not R2.spawn("amy") and R2.spawnKnown("amy") and not R2.md.knownNames and not R2.md.spawns and not R2.md.overrides,
                "兩邊的名字都在、後寫的名額與刪掉的重生點為準、不進公開資料 #" .. n)
        end
        check(M.Registry.setOverride("amy", 8) and reboot({ steam = true }).Registry.override("amy") == 8, "合成一份之後照常寫入")
        T.section("兩根都有：先後看得出來才接、有人手動複製過就不接第二次")
        for _, at in ipairs({ 1233, 1234 }) do
            seed()
            M = T.boot({ beforeStart = function() T.files[private] = file("1\tbind\tcid\t76561198000000077\tLOGIN\t" .. at) end })
            check((at == 1234) == (M.Registry.knownNames.cid == true) and (at == 1233) == (blockers(M).BothRoots == true)
                and (at == 1233) == conflictLogged(private), "舊檔有更晚的紀錄就停下，同一時刻照接 " .. at)
        end
        seed()
        M = T.boot({ beforeStart = function() T.files[private] = file(old[private].lines[1], old[private].lines[2]) end })
        check(blockers(M).BothRoots and #T.files[private].lines == 2, "新檔只是舊檔的前段：不當成後來新增的，停下")
        seed()
        whole = joined(old[private], added)
        M = T.boot({ beforeStart = function() T.files[private] = T.deepcopy(whole) end })
        check(mergedTo(private, whole, whole, before2) and M.Registry.override("amy") == 6, "新檔開頭就是整份舊檔：直接用新檔")
        for _, two in ipairs({ { 40, 41 }, { 41, 40 } }) do
            seed()
            old[manifest] = file("imp\t1700000000000-40\t" .. two[1] .. "\t100,100,5,5\t1\tamy\t\tOld",
                "skip\t1700000000000-40\tBAD_OWNER\t20,20,5,5\tx.y\tOld shed")
            local late = file("imp\t" .. (two[1] == 40 and "1700000001000" or "1699999999999") .. "-41\t" .. two[2] .. "\t200,200,5,5\t1\tbob\t\tNew")
            local first = T.deepcopy(old[manifest])
            M = T.boot({ beforeStart = function() T.files[manifest] = T.deepcopy(late) end })
            if two[1] == 40 then
                check(M.Registry.ready() and mergedTo(manifest, joined(first, late), late, first) and M.Registry.md.nextClaimId > 41
                    and M.Foreign.skipped()["20,20,5,5\tx.y"] == "BAD_OWNER", "接管紀錄：接成一份、略過原因留著、編號接在兩邊之後")
            else
                check(not M.Registry.ready() and blockers(M).BothRoots and text(T.files[manifest]) == text(late), "接管紀錄先後顛倒就停下")
            end
        end
        T.section("當機補回日誌兩根都有：舊檔每一間都有著落才採用新的")
        local C4 = "C\t4\t4\tamy\t1\tdeed\t1700000000000\t900,900,10,10,-\tAmy"
        local C5 = "C\t5\t5\tbob\t1\tfree\t1700000000000\t950,950,6,6,-\tBob"
        -- 世界存檔裡 4 活著、5 放棄過；舊根是 42.22 那份，新根由 newer(最大編號) 給
        local function played(newer, older)
            seed()
            old[journal] = file("H\t3", C4, C5, "I\t4", "X\t5")
            local m = T.boot()
            assert(m.Registry.get(4) and not m.Registry.get(5) and not T.files[journal])
            local n = m.Registry.md.nextClaimId - 1
            if older then old[journal] = older(n) end
            T.files[journal] = newer(n)
            return n
        end
        local n = played(function(high) return file("H\t" .. high) end)
        local oldJournal = T.deepcopy(old[journal])
        for i = 1, 3 do
            M = reboot()
            check(M.Registry.ready() and not M.Health.blocked() and M.Registry.get(4).owner == "amy" and not M.Registry.get(5)
                and mergedTo(journal, file("H\t" .. n), file("H\t" .. n), oldJournal) and (i == 1) == T.logged("STORAGE_MERGED")
                and not T.logged("CRASH_RESTORED"), "清過的新檔取代舊檔：4 照舊、5 不復活、不重播 #" .. i)
        end
        -- 新根清檔後又記了兩間：一間有效、一間放棄；世界還沒存到它們就當機，再當機一次結果一樣
        local function later(high)
            return file("H\t" .. high, "C\t" .. high + 1 .. "\t" .. high + 1 .. "\tdave\t1\tdeed\t1700000001000\t800,800,6,6,-\tDave",
                "I\t" .. high + 1, "C\t" .. high + 2 .. "\t" .. high + 2 .. "\terin\t1\tfree\t1700000002000\t820,820,6,6,-\tErin", "X\t" .. high + 2)
        end
        n = played(later)
        local gmd, houses = T.deepcopy(T.gmd), { table.unpack(T.houses) }
        for i = 1, 2 do
            T.gmd, T.houses = T.deepcopy(gmd), { table.unpack(houses) }
            M = reboot()
            check(M.Registry.ready() and M.Registry.get(4) and M.Registry.get(n + 1).owner == "dave" and not M.Registry.get(n + 2)
                and M.Registry.allocId() > n + 2 and mergedTo(journal, later(n), later(n), oldJournal),
                "清檔之後才建的照樣補回、放棄的不補、編號不重用 #" .. i)
        end
        -- 重新框選過舊檔裡的屋：新檔會再記一次那間
        local function redraw(high)
            return file("H\t" .. high, C4, "I\t4", "C\t" .. high + 1 .. "\t4\tamy\t1\tdeed\t1700000000000\t900,900,12,10,-\tAmy\t1")
        end
        played(redraw)
        M = reboot()
        check(M.Registry.ready() and M.Registry.get(4) and text(T.files[journal]) == "H\t" .. n + 1
            and text(T.files[journal .. ".premerge.txt"]) == text(redraw(n)) and text(old[journal]) == text(oldJournal),
            "清檔之後才重新框選的照收；世界停在重新框選之前，留舊屋")
        -- 改綁過的屋重新框選、世界也存到了：前後屋主不同照收
        local function rebound(high)
            return file("H\t" .. high, C4, "I\t4", "C\t" .. high + 1 .. "\t4\tbob\t2\tdeed\t1700000000000\t900,900,12,10,-\tBob\t1", "I\t4")
        end
        n = played(rebound)
        old[journal] = nil
        M = reboot()
        assert(M.Registry.get(n + 1).owner == "bob" and not M.Registry.get(4))
        T.files[journal], T.files[journal .. ".state.txt"], old[journal] = rebound(n), nil, T.deepcopy(oldJournal)
        M = reboot()
        check(M.Registry.ready() and M.Registry.get(n + 1).owner == "bob" and not M.Registry.get(4)
            and text(T.files[journal .. ".premerge.txt"]) == text(rebound(n)), "改綁後重新框選、已存進世界：照收")
        T.gmd[MinidoracatSafehouse.TAG].claims[n + 1].owner = "carol"
        T.files[journal], T.files[journal .. ".state.txt"], T.files[journal .. ".premerge.txt"] = rebound(n), nil, nil
        M = reboot()
        check(M.Registry.ready() and M.Registry.get(n + 1), "補回後又改綁、已存進世界：照收")
        played(function(high)
            return file("H\t" .. high, C4, "I\t4", "C\t" .. high + 1 .. "\t4\tbob\t1\tdeed\t1700000000000\t900,900,12,10,-\tBob\t1")
        end)
        M = reboot()
        check(M.Registry.ready() and M.Registry.get(4).owner == "amy", "改綁後同級重新框選、世界停在改綁前：照收，原屋不動")
        for name, case in pairs({
            ["舊檔的編號比新檔大"] = { function(high) return file("H\t" .. high) end, function(high) return file("H\t" .. high + 1) end },
            ["舊檔有比新檔更新的屋"] = { function(high) return file("H\t" .. high) end,
                function(high) return file("H\t3", "C\t" .. high + 1 .. "\t" .. high + 1 .. "\tamy\t1\tfree\t1700000000000\t700,700,6,6,-\tA", "X\t" .. high + 1) end },
            ["新檔的編號比世界大"] = { function(high) return file("H\t" .. high + 1) end },
            ["新檔有第二個最大編號"] = { function(high) return file("H\t" .. high, "H\t999999999") end },
            ["新檔不是清過的"] = { function(high) return file("C\t" .. high + 1 .. "\t" .. high + 1 .. "\tdave\t1\tfree\t1700000001000\t800,800,6,6,-\tD") end },
            ["新檔有孤立的放棄行"] = { function(high) return file("H\t" .. high, "X\t" .. high + 1) end },
            ["新檔把舊屋當成新建"] = { function(high) return file("H\t" .. high, C4, "I\t4") end },
            ["新檔放棄了清檔前的屋"] = { function(high) return file("H\t" .. high, C4, "I\t4", "X\t4") end },
            ["重新框選前後不是同一間屋"] = { function(high)
                return file("H\t" .. high, C4, "I\t4", "C\t" .. high + 1 .. "\t4\tbob\t2\tdeed\t1700000000001\t900,900,12,10,-\tBob\t1", "I\t4")
            end },
            ["補回時會換掉別人的屋"] = { rebound },
            ["重新框選的串夾了另一間舊屋"] = { function(high)
                local f = redraw(high)
                table.insert(f.lines, 4, (C4:gsub("^C\t4", "C\t3")))
                return f
            end },
            ["重新框選的來源世界裡沒有"] = { function(high)
                return file("H\t" .. high, "C\t2\t2\tamy\t1\tdeed\t1600000000000\t600,600,6,6,-\tA", "I\t2",
                    "C\t" .. high + 1 .. "\t2\tamy\t1\tdeed\t1600000000000\t600,600,8,6,-\tA\t1")
            end },
            ["同號不同屋"] = { function(high) return file("H\t" .. high) end, function() return file("H\t3", (C4:gsub("1700000000000", "1690000000000")), "I\t4") end },
            ["重新框選的來源和世界不同"] = { function(high)
                local f = redraw(high)
                f.lines[2] = f.lines[2]:gsub("1700000000000", "1690000000000")
                return f
            end },
            ["新檔的屋和世界同號不同屋"] = { function() return file("H\t3", (C4:gsub("1700000000000", "1690000000000")), "I\t4") end,
                function() return file("H\t3") end },
            ["舊檔已放棄的屋在新檔又出現"] = { redraw, function() return file("H\t3", C4, "I\t4", "X\t4") end },
            ["舊檔有世界裡找不到的屋"] = { function(high) return file("H\t" .. high) end,
                function() return file("H\t3", C4, "I\t4", "C\t6\t6\tzoe\t1\tfree\t1700000000000\t700,700,6,6,-\tZ") end },
            ["舊檔有確認過、世界還沒升級的屋"] = { function(high) return file("H\t" .. high) end,
                function() return file("H\t3", C4, "I\t4", "C\t6\t4\tamy\t2\tdeed\t1700000000000\t900,900,12,10,-\tAmy\t1", "I\t4") end },
            ["舊檔壞行"] = { function(high) return file("H\t" .. high) end, function() return file("H\t3", "junk") end },
        }) do
            played(case[1], case[2])
            local newer, older = text(T.files[journal]), text(old[journal])
            for i = 1, 2 do
                M = reboot()
                check(not M.Registry.ready() and blockers(M).BothRoots and not M.Registry.get(6) and M.Registry.md.nextClaimId == n + 1
                    and text(T.files[journal]) == newer and text(old[journal]) == older and not T.files[journal .. ".state.txt"],
                    name .. "：停下、兩份不動、不抬編號 #" .. i)
            end
        end
        -- 舊檔已放棄、存檔裡卻還留著它的標記原生
        played(function(high) return file("H\t" .. high) end, function() return file("H\t3", "C\t6\t6\tzoe\t1\tfree\t1700000000000\t700,700,6,6,-\tZ", "X\t6") end)
        M = reboot({ beforeStart = function() SafeHouse.addSafeHouse(700, 700, 6, 6, MinidoracatSafehouse.marker(6)) end })
        check(not M.Registry.ready() and blockers(M).BothRoots and not M.Registry.get(6), "放棄過的屋還有殘留原生：停下，不轉成孤屋")
        -- 規則本身出錯：放回新檔，後面的接管與補回都不能拿編號
        played(function(high) return file("H\t" .. high) end)
        M = reboot({ beforeStart = function()
            SafeHouse.addSafeHouse(300, 300, 6, 6, "legacy")
            local N = MinidoracatSafehouse.Native
            local real = N.index
            N.index = function()
                N.index = real
                error("rule failed (harness)")
            end
        end })
        check(printed("storage merge failed: " .. journal) and not T.files[journal .. ".premerge.txt"], "合併規則丟錯：console 寫出原因、不留備份")
        check(not M.Registry.ready() and blockers(M).BothRoots and text(T.files[journal]) == "H\t" .. n and not T.files[journal .. ".state.txt"]
            and T.houseOf("legacy") ~= nil and M.Registry.md.nextClaimId == n + 1, "合併規則丟錯：放回新檔、停下、不接管")
        T.section("合併途中失敗或當機：不讀半份、不只讀舊檔")
        for _, path in ipairs({ private, journal }) do
            for _, step in ipairs({ "backup", "marker", "delete", "old", "merged", "ok", "crash", "restore" }) do
                n = played(later)
                if path == private then
                    old[journal], T.files[journal] = nil, nil
                    T.files[private] = T.deepcopy(added)
                end
                local newer, older = T.deepcopy(T.files[path]), text(old[path])
                if step == "backup" then failWrite = path .. ".premerge.txt"
                elseif step == "marker" then failWrite = path .. ".state.txt"
                elseif step == "delete" then failDelete = path
                elseif step == "old" then failOld = path
                elseif step == "merged" then truncate = path
                elseif step == "ok" then doneFail = path .. ".state.txt"
                elseif step == "crash" then killAt = path
                else failOld, truncate = path, path end
                local intact = step == "backup" or step == "marker" or step == "delete" or step == "old"
                M = reboot()
                local b = blockers(M)
                check((path == private and M.Registry.privateUnreadable or path == journal and not M.Registry.ready())
                    and (b.BothRoots == true) == intact and (b.PrivateStore == true) == not intact and text(old[path]) == older
                    and (not intact or (text(T.files[path]) == text(newer) and not T.files[path .. ".state.txt"]
                        and not T.files[path .. ".premerge.txt"]))
                    and (intact or text(T.files[path .. ".premerge.txt"]) == text(newer)),
                    path:match("[^/]+$") .. " 斷在 " .. step .. "：停寫、" .. (intact and "兩份都是原樣" or "新檔原樣在備份裡"))
                failWrite, failDelete, failOld, truncate, doneFail, killAt = nil, nil, nil, nil, nil, nil
                M = reboot()
                b = blockers(M)
                if intact then
                    check(not M.Health.blocked() and T.files[path .. ".state.txt"] and text(old[path]) == older,
                        path:match("[^/]+$") .. " 斷在 " .. step .. "：故障排除後重開就合好")
                else
                    check(M.Health.blocked() and b.PrivateStore and not M.Registry.get(n + 1) and not M.Registry.knownNames.cid,
                        path:match("[^/]+$") .. " 斷在 " .. step .. "：重開仍停寫，不當成合好")
                end
            end
        end
        -- 行數上限：採用新檔的只看新檔，接起來的看總和；斷在刪掉新根之後，讀到的超長舊根不能放行
        for _, case in ipairs({ "fits", "replace", "over", "crash" }) do
            n = played(function(high) return file("H\t" .. high) end, case == "crash" and function()
                return file("H\t3", "C\t999\t999\tzoe\t1\tfree\t1700000000000\t700,700,6,6,-\tZ", C4, "I\t4", "X\t999")
            end or nil)
            local path = (case == "fits" or case == "over") and roads or journal
            if path == roads then T.files[roads] = file("R\t106\t106\t-") else old[roads] = nil end
            if case == "crash" then killAt = journal end
            local limit = function()
                local X = MinidoracatSafehouse
                X.Exclusions.ROADS_MAX_LINES = case == "fits" and 4 or 3
                X.Journal.MAX_LINES = case == "crash" and 4 or 5
            end
            M = reboot({ beforeStart = limit })
            local ok = case == "fits" or case == "replace"
            check((T.files[path .. ".state.txt"] ~= nil and text(T.files[path .. ".state.txt"]):sub(1, 3) == "ok:") == ok, "行數上限 " .. case)
            if case == "over" then check(M.Registry.bothUnmarked(roads) and text(T.files[roads]) == "R\t106\t106\t-", "接起來超過上限：兩份不動") end
            if case == "crash" then
                killAt = nil
                M = reboot({ beforeStart = limit })
                check(not M.Registry.ready() and M.Registry.md.nextClaimId == n + 1 and text(T.files[journal .. ".state.txt"]) == "merge-pending",
                    "斷在刪掉新根之後、舊根超長：不讀前段、不抬編號")
                failRead = journal .. ".state.txt"
                M = reboot({ beforeStart = limit })
                failRead = nil
                check(not M.Registry.ready() and M.Registry.md.nextClaimId == n + 1, "同上、記號又讀不開：一樣不放行")
            end
        end
        n = played(function(high) return file("H\t" .. high) end, function() return file("H\t3", "junk") end)
        failDelete = journal .. ".state.txt"
        M = reboot()
        failDelete = nil
        check(not M.Registry.ready() and text(T.files[journal]) == "H\t" .. n and text(T.files[journal .. ".state.txt"]) == "merge-pending"
            and text(T.files[journal .. ".premerge.txt"]) == "H\t" .. n, "放回新檔後記號刪不掉：備份留著")
        -- 名冊看得出退回過 42.22：日誌就算自己合得起來也先不合、不補屋
        n = played(later)
        old[private] = file("1\tbind\tamy\t76561198000000016\tLOGIN\t2000")
        T.files[private] = file("1\tbind\tcid\t76561198000000077\tLOGIN\t1000")
        for _, stuck in ipairs({ false, true }) do
            failDelete = stuck and private .. ".state.txt" or nil
            for i = 1, 2 do
                M = reboot()
                failDelete = nil
                check(not M.Registry.ready() and blockers(M).BothRoots and not M.Registry.get(n + 1) and text(T.files[journal]) == text(later(n))
                    and not T.files[journal .. ".state.txt"], "名冊先後顛倒：日誌也停下、不補屋 " .. tostring(stuck) .. i)
            end
        end
        -- 逐檔提交：名冊合好、日誌合不起來，重開不再接一次名冊
        played(function(high) return file("H\t" .. high) end, function() return file("H\t3", C4, "I\t4", "C\t6\t6\tzoe\t1\tfree\t1700000000000\t700,700,6,6,-\tZ") end)
        T.files[private] = T.deepcopy(added)
        for i = 1, 2 do
            M = reboot()
            check(not M.Registry.ready() and blockers(M).BothRoots and not M.Registry.privateUnreadable
                and mergedTo(private, joined(before2, added), added, before2) and not T.files[journal .. ".state.txt"], "名冊合好、日誌停下，重開不重接 #" .. i)
        end
        seed()
        M = T.boot({ beforeStart = function()
            T.files[private], T.files[private .. ".premerge.txt"] = T.deepcopy(added), file("other")
        end })
        check(printed("storage merge skipped"), "已有別的備份：console 說要移走哪個檔")
        check(blockers(M).BothRoots and text(T.files[private .. ".premerge.txt"]) == "other" and text(T.files[private]) == text(added),
            "已有別的備份：不覆蓋、停下")
        seed()
        M = T.boot({ beforeStart = function()
            T.gmd[MinidoracatSafehouse.TAG] = { schemaVersion = 999, claims = {} }
            T.files[private] = T.deepcopy(added)
        end })
        check(not M.Registry.ready() and text(T.files[private]) == text(added) and not T.files[private .. ".premerge.txt"], "世界格式不支援：不動檔")
        T.section("道路檔兩根都有：開服就接好")
        local function rollback()   -- 世界退回合併之前的存檔
            T.gmd[MinidoracatSafehouse.TAG].roadWriteLost, T.gmd[MinidoracatSafehouse.TAG].roadMerged = true, nil
        end
        for _, case in ipairs({ "road", "plain", "lost", "guard", "tile" }) do
            seed()
            old[roads] = file("R\t105\t105\t" .. (case == "road" and "blends_street_01_80" or case == "tile" and "blends_street_01_8" or "-"))
            local late = file("R\t105\t105\t" .. (case == "road" and "-" or "blends_street_01_80"), "R\t106\t106\t-")
            local first, stays = T.deepcopy(old[roads]), case == "guard" or case == "tile"
            T.boot()
            M = reboot({ beforeStart = function()
                T.files[roads] = T.deepcopy(late)
                if case == "lost" or stays then T.gmd[MinidoracatSafehouse.TAG].roadWriteLost = true end
                if case == "guard" then T.files[roads .. ".guard.txt"] = file("pending") end
            end })
            check(not M.Exclusions.roadRecs and (stays and text(T.files[roads]) == text(late) and not T.files[roads .. ".state.txt"]
                or not stays and mergedTo(roads, joined(first, late), late, first)), "開服就合好、寫到一半或圖塊認不得的不動 " .. case)
            T.floor(105, 105, "carpentry_02_57")
            local who = T.player({ name = "dave", x = 105, y = 105, items = { "MinidoracatSafehouse.Deed1" } })
            local res = T.cmd(who, "create", { rects = { { x = 100, y = 100, w = 10, h = 10 } }, deedType = "MinidoracatSafehouse.Deed1" })
            if case == "plain" or case == "lost" then check(res.ok, "先記的是「原本不是路」、漏記已解除：建得起來 " .. case)
            else check(res.code == (case == "road" and "ROAD" or "ROAD_FILE"), "照擋 " .. case .. "：" .. tostring(res.code)) end
            check((M.Registry.md.roadWriteLost == true) == stays, "漏記旗標 " .. case)
            if case == "road" then
                -- 主檔與記號都寫好、還沒來得及做別的就當機
                rollback()
                T.files[roads], T.files[roads .. ".state.txt"], T.files[roads .. ".premerge.txt"] = T.deepcopy(late), nil, nil
                M = reboot({ beforeStart = function()
                    local R2 = MinidoracatSafehouse.Registry
                    local open = R2.openLog
                    R2.openLog = function(path, max, combine)
                        local lines = open(path, max, combine)
                        if path == roads then error("server killed (harness)") end
                        return lines
                    end
                end })
                check(T.files[roads .. ".state.txt"] and M.Registry.md.roadWriteLost and not reboot().Registry.md.roadWriteLost,
                    "合好的當下就當機：重開照樣解除")
            end
            if case == "lost" then
                -- 世界還沒存到解除就當機：旗標回來，重開照樣解除；之後真的漏記就不再解除
                rollback()
                M = reboot()
                check(not M.Registry.md.roadWriteLost, "存檔前當機：重開照樣解除")
                local function pave(x)
                    T.floor(x, x, "blends_street_01_80")
                    local tiles = M.Exclusions.roadTiles({ x, x })
                    T.floor(x, x, "carpentry_02_57")
                    M.Exclusions.keepRoads(tiles)
                end
                pave(121)
                rollback()
                M = reboot()
                check(not M.Registry.md.roadWriteLost and text(T.files[roads]):find("R\t121\t121\tblends_street_01_80", 1, true),
                    "合好後照常蓋過一格路、存檔前當機：重開照樣解除")
                local state, backup = roads .. ".state.txt", roads .. ".premerge.txt"
                local ok, kept = T.files[state], T.files[backup]
                rollback()
                T.files[backup] = nil
                check(reboot().Registry.md.roadWriteLost, "沒合併過的不解除")
                T.files[backup] = kept
                for i, line in ipairs({ "merge-pending", "ok:", "ok:1", ok.lines[1] }) do
                    T.files[state] = file(line)
                    T.files[state].noLF = i == 4
                    local md = reboot().Registry.md
                    check(md.roadWriteLost and not md.roadMerged, "合到一半、記號沒寫完或對不上的不解除 " .. i)
                end
                T.files[state] = ok
                reboot()
                T.gmd[MinidoracatSafehouse.TAG].roadWriteLost = true
                check(reboot().Registry.md.roadWriteLost, "解除已存進世界，之後才漏記的不再解除")
                rollback()
                M = reboot()
                failWrite = roads
                pave(120)
                failWrite = nil
                check(M.Registry.md.roadWriteLost and text(T.files[roads .. ".guard.txt"]) == "pending", "合好之後真的漏記")
                rollback()
                check(reboot().Registry.md.roadWriteLost, "真的漏記：世界退回合併前也不解除")
            end
        end
        T.section("未知來源、損毀、靜默失敗與中斷")
        for _, fault in ipairs({ "conflict", "empty", "bad", "read", "exception", "unknown", "pending", "short", "silent" }) do
            seed()
            M = T.boot({ beforeStart = function()
                if fault == "conflict" then T.files[private] = file("1\tbind\tcid\t76561198000000077\tLOGIN\t1000", "1\tover\tamy\t9")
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
        check(not M.Registry.remember("beck"), "首寫前暫時開不了私有檔")
        inputFail = nil
        check(M.Registry.remember("beck"), "可重新確認私有檔與名冊")
        doneFail = private .. ".state.txt"
        check(not M.Registry.setOverride("amy", 5) and M.Registry.privateUnreadable, "提交標記寫敗即停用")
        M = T.boot({ keepFiles = true })
        check(M.Registry.privateUnreadable and not M.Registry.setOverride("amy", 6), "主檔成功標記失敗不能重送")
        seed()
        old[roads] = file("R\t105\t105\tblends_street_01_80")
        M = T.boot({ beforeStart = function() T.files[roads] = file("other") end })
        T.floor(105, 105, "carpentry_02_57")
        local p = T.player({ name = "dave", x = 105, y = 105, items = { "MinidoracatSafehouse.Deed1" } })
        local r = T.cmd(p, "create", { rects = { { x = 100, y = 100, w = 10, h = 10 } }, deedType = "MinidoracatSafehouse.Deed1" })
        check(r.code == "ROAD_FILE" and not M.Registry.get(41), "合不起來的道路紀錄：木地板不能規避限制")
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
