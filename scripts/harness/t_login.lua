-- 登入名遷移：使用合成舊檔，走實際啟動、分享、名額、接管與重讀。
return function(T)
    local check = T.check
    local path = "MinidoracatSafehouse/servertest/private.txt"
    local history = {
        "1\tbind\tRin\t76561198000000016\tLOGIN\t1234",
        "1\tover\tRin\t3",
        "2\tinit\tTheo\t76561198000000032\tLOGIN\t1235",
        "1\tspawn\tRin\t101\t102\t0",
        "2\tmove\tTheo\t76561198000000032\t76561198000000048\told-case\t\t1236\tgm\trecord",
        "1\tbind\tRin\t76561198000000064\tCLAIM\t1237",
        "1\tbind\tOlive\t76561198000000080\tLOGIN\t1238",
        "1\tover\tRin\t4",
    }
    local function load()
        T.files[path] = { lines = T.deepcopy(history) }
        local house = SafeHouse.addSafeHouse(100, 100, 6, 6, "Rin")
        house:addPlayer("Lou")
    end
    for _, steam in ipairs({ false, true }) do
        T.section("混合私檔、離線分享、接管與原名字大小寫 steam=" .. tostring(steam))
        local M = T.boot({ steam = steam, beforeStart = load })
        local R = M.Registry
        local p = T.player({ name = "Rin", sid = 76561198000000096 })
        local function forbidden() error("unexpected Steam lookup") end
        p.getSteamID = forbidden
        local rec = R.get(1)
        local house = T.houseOf(M.marker(1))
        check(house and house.players:contains("Rin") and house.players:contains("Lou"), "未綁定離線成員也隨屋接管")
        check(not R.privateUnreadable and R.spawn("Rin").x == 101 and T.cmd(p, "slots").tiers[1].free.n == 4,
            "同名舊值不同不影響重生與名額，保留後寫的上限")
        check(T.cmd(p, "detail", { claimId = 1 }).actorRole == "owner", "原名擁有管理權")
        check(T.cmd(T.player({ name = "rin", sid = p.sid }), "detail", { claimId = 1 }).code == "NOT_FOUND",
            "同 Steam 帳號、登入名只差大小寫也不是屋主")
        for _, target in ipairs({ "Olive", "Theo" }) do
            check(T.cmd(p, "share", { claimId = 1, expectedRevision = rec.revision, targetUsername = target,
                bits = M.SHARE.MEMBER }).ok and house.players:contains(target), "舊檔離線對象可分享並投影 " .. target)
        end
        T.tick(25)
        local rows = T.files[path].lines
        check(#rows == #history + 1 and rows[#rows] == "1\tseen\trin", "只為新名加一筆純名字，不重寫舊值")
        T.disconnect(p)
        M = T.boot({ keepGmd = true, keepFiles = true, keepHouses = true, steam = not steam })
        T.tick(25)
        house = T.houseOf(M.marker(1))
        check(M.Registry.knownNames.rin and M.Registry.override("Rin") == 4 and M.Registry.spawn("Rin").y == 102
            and house.players:contains("Theo") and house.players:contains("Lou"), "切換模式並重開，名額、點和離線名單仍在")
        for i, line in ipairs(history) do check(T.files[path].lines[i] == line, "私檔原行保留 #" .. i) end
    end

    T.section("壞行與未知歸屬")
    for _, bad in ipairs({ "2\tmove\tRin\t1234", "2\tinit\tRin\tbroken\tLOGIN\t1234", "3\tunknown\tRin", "1\tseen\t@MSH:8" }) do
        local M = T.boot({ beforeStart = function()
            load()
            T.files[path].lines[#history + 1] = bad
        end })
        T.player({ name = "Nell" })
        T.tick(12)
        local R = M.Registry
        check(R.privateUnreadable and not R.knownNames.Theo and R.override("Rin") == nil and not R.spawn("Rin")
            and R.liveCount() == 0 and #T.files[path].lines == #history + 1, "壞行不採半份、不接管、不覆寫：" .. bad)
    end

    T.section("舊 IDENTITY 略過行只重試原本那間")
    local M = T.boot()
    local R = M.Registry
    R.md.migration = { state = "done", identityGen = "g1", skipped = { IDENTITY = 2 } }
    local a = SafeHouse.addSafeHouse(100, 100, 6, 6, "Rin")
    local b = SafeHouse.addSafeHouse(200, 200, 6, 6, "Theo")
    local generation = M.Migration.manifestPath()
    T.files[generation] = { lines = {
        "skip\tg1\tIDENTITY\t100,100,6,6\tRin\t" .. string.format("%.0f", a.created),
        "skip\tg1\tIDENTITY\t200,200,6,6\tTheo\t" .. string.format("%.0f", b.created - 1),
    } }
    M = T.boot({ keepGmd = true, keepFiles = true, keepHouses = true })
    check(M.Registry.liveCount() == 1 and M.Registry.get(1).owner == "Rin" and b:getOwner() == "Theo",
        "建立時間不同的同名屋不接管")
end
