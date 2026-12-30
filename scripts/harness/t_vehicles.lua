-- 擋車（VehiclesClient.lua、Vehicles.lua；使用者 2026-10-15）：客戶端預測煞停、穿進去拉回、本來就在裡面只准往外、
-- 乘客與拖車、成員與管理員放行、提示節流；伺服器保底只傳車上不能進的人（座位與車中心都看）、駕駛熄火、間隔、
-- 開服前不碰連線；不讓名單外的人掛走屋裡的車（使用者 2026-12-30，卡 #826）。
return function(T)
    local check = T.check
    local function frame(p, ms)
        T.advance(ms or 16)
        T.fire("OnPlayerUpdate", p)
    end

    -- H：x 100–113、y 100–113。車頭朝 +x 從西邊開過去：車長 4.5 → 半長 2.25，加 PAD 0.1，車心 x > 97.65 就碰到；
    -- 16 ms 一幀時預測 0.05 秒（LOOK_MIN），時速 36 公里（10 公尺／秒）往前看 0.5 公尺
    T.section("擋車：客戶端")
    local MSH = T.bootClient()
    local V = MSH.VehiclesClient
    local halo = {}
    HaloTextHelper = { addBadText = function(_, text) halo[#halo + 1] = text end }
    local H = SafeHouse.addSafeHouse(100, 100, 14, 14, "carol")
    local me = T.player({ name = "me" })
    local car = T.car({ x = 97.0, y = 107, fx = 1, fy = 0, vx = 10, driver = me })
    frame(me)
    check(car.brakes == 0 and #car.impulses == 0 and V.state[0].hasGood, "預測還碰不到：不擋，記下合法位置")
    car.x = 97.2
    frame(me)
    check(car.brakes == 1 and #car.impulses == 1 and math.abs(car.impulses[1] - 1000 / 300) < 1e-9 and car.snaps == 0,
        "再兩幀就碰到：強制煞車＋速度一次歸零（mul＝質量 ÷ (0.3 × fudgedMass)），不拉回")
    check(#halo == 1 and halo[1] == "IGUI_MSH_Vehicle_Blocked", "沒有框架：頭上紅字說你不能進")
    frame(me)
    check(car.brakes == 2 and #car.impulses == 1, "速度和上次一樣（物理還沒走）：照樣煞車，不重送歸零（疊兩次會反彈）")
    car.vx = 0.4
    frame(me)
    check(car.brakes == 2, "物理走了一步、速度剩 0.4 公尺／秒：預測碰不到，不擋")
    car.x, car.vx = 98.5, 10
    frame(me, 500)
    check(car.snaps == 1 and car.x == 97.2 and car.brakes == 3 and #car.impulses == 2,
        "卡頓時穿進去 0.85 公尺：拉回上一個合法位置＋煞車＋歸零")
    check(#halo == 1, "提示 5 秒內不重複")
    T.serverOptions.SafehouseAllowTrepass = "true"
    frame(me, V.CACHE_MS)
    car.x = 97.2
    frame(me)
    check(car.brakes == 3, "伺服器 SafehouseAllowTrepass=true：照原版放行")
    T.serverOptions.SafehouseAllowTrepass = "false"
    H:addPlayer("me")
    frame(me, V.CACHE_MS)
    check(car.brakes == 3, "加進名單：最多 CACHE_MS 後放行")
    car.x = 105
    frame(me)
    check(car.brakes == 3 and car.snaps == 1, "成員開進屋裡：不擋也不拉回")

    -- 乘客：車上任何一人不能進就擋（使用者 2026-10-15）
    local guest = T.player({ name = "guest" })
    car = T.car({ x = 97.2, y = 107, fx = 1, fy = 0, vx = 10, driver = me, riders = { guest } })
    T.advance(V.NOTICE_MS)
    frame(me)
    check(car.brakes == 1 and halo[#halo] == "IGUI_MSH_Vehicle_BlockedRider", "駕駛是成員、乘客不是：照樣擋，提示寫車上有人不能進")
    local boss = T.player({ name = "boss", admin = true })
    car = T.car({ x = 97.2, y = 107, fx = 1, fy = 0, vx = 10, driver = boss })
    frame(boss)
    check(car.brakes == 0, "管理員（CanGoInsideSafehouses）自己開：放行")
    car = T.car({ x = 97.2, y = 107, fx = 1, fy = 0, vx = 10, driver = boss, riders = { guest } })
    frame(boss)
    check(car.brakes == 1, "管理員載著不能進的人：擋")
    local other = T.player({ name = "other" })
    car = T.car({ x = 97.2, y = 107, fx = 1, fy = 0, vx = 10, driver = other, riders = { guest } })
    frame(guest)
    check(car.brakes == 0 and V.state[0] == nil, "自己坐乘客座：不動（車由駕駛的客戶端算）")

    -- 本來就壓在裡面（建屋前就停在那、改分享）：記住最淺的位置，只准變淺；不強制煞車（會掛空檔 1 秒，倒車出不去）
    local stranger = T.player({ name = "stranger" })
    car = T.car({ x = 101, y = 107, fx = 1, fy = 0, vx = 5, driver = stranger })
    frame(stranger)
    check(car.brakes == 0 and car.snaps == 0 and V.state[0].inside, "本來就在裡面：記下目前的位置，不擋也不拉回")
    car.x = 101.03
    frame(stranger)
    check(car.snaps == 0, "往裡面晃一點（不到 DEEPER）：不算")
    car.x = 101.2
    frame(stranger)
    check(car.snaps == 1 and car.x == 101 and car.brakes == 0 and #car.impulses == 1,
        "往裡面開超過 DEEPER：拉回最淺的位置＋歸零，不強制煞車")
    local erin = SafeHouse.addSafeHouse(96, 100, 4, 14, "erin")
    frame(stranger, V.CACHE_MS)
    check(car.snaps == 1 and V.state[0].inside, "清單變了、車身多壓到一塊：深度變大不算往裡面走，重記目前的位置")
    SafeHouse.removeSafeHouse(erin)
    frame(stranger, V.CACHE_MS)
    car.vx, car.x = -5, 100.5
    frame(stranger)
    check(car.snaps == 1 and car.brakes == 0, "倒車往外：照常")
    car.x = 100.6
    frame(stranger)
    check(car.snaps == 2 and car.x == 100.5, "最淺的位置跟著往外移：再往裡面就拉回到新的位置")
    car.x = 97.0
    frame(stranger)
    check(car.snaps == 2 and not V.state[0].inside and V.state[0].hasGood, "整台開出來：回到一般擋法，記合法位置")
    -- 合法位置之後被新蓋的安全屋包住：拉回去也還在裡面，改記目前的位置
    local dave = SafeHouse.addSafeHouse(90, 100, 10, 14, "dave")
    frame(stranger, V.CACHE_MS)
    check(car.snaps == 2 and car.brakes == 0 and V.state[0].inside, "合法位置後來被別人的安全屋包住：不拉回，改記目前的位置")
    car.x = 96.8
    frame(stranger)
    check(car.snaps == 3 and car.x == 97.0, "往那間裡面開：拉回剛記下的位置")
    SafeHouse.removeSafeHouse(dave)

    -- 貼著邊界平行開：車身離邊界 0.45 公尺（E2E 實測 0.55 公尺不誤擋）
    car = T.car({ x = 98.45, y = 90, fx = 0, fy = 1, vy = 20, driver = stranger })
    for i = 1, 60 do
        car.y = 90 + i * 0.32
        frame(stranger)
    end
    check(car.brakes == 0 and car.snaps == 0, "貼著邊界平行開：不擋")

    -- 拖車（使用者 2026-10-15：拖車也擋）：車頭朝西倒車，拖車在車後朝 H；拖車長 3 → 車心 x > 98.4 就碰到
    local hauler = T.car({ x = 93, y = 107, fx = -1, fy = 0, vx = 10, driver = stranger })
    local trailer = T.car({ x = 97.6, y = 107, fx = -1, fy = 0, vx = 10, len = 3 })
    hauler.towing = trailer
    frame(stranger)
    check(hauler.brakes == 0, "拖車預測還碰不到：不擋")
    hauler.x, trailer.x = 93.4, 98.0
    frame(stranger)
    check(hauler.brakes == 1 and #hauler.impulses == 1 and #trailer.impulses == 1,
        "倒車、拖車快碰到：車煞車，車和拖車都歸零")
    hauler.x, trailer.x, hauler.vx, trailer.vx = 94.6, 99.2, 11, 11
    frame(stranger, 500)
    check(hauler.snaps == 1 and trailer.snaps == 1 and hauler.x == 93 and trailer.x == 97.6,
        "拖車穿進去：車和拖車一起拉回同一幀存的位置")
    HaloTextHelper = nil

    T.section("擋車：伺服器保底")
    MSH = T.boot()
    local G = MSH.Vehicles
    H = SafeHouse.addSafeHouse(100, 100, 14, 14, "carol")
    H:addPlayer("member")
    local intruder = T.player({ name = "intruder", x = 105.5, y = 107.5 })
    local member = T.player({ name = "member", x = 105.5, y = 108.5 })
    local admin = T.player({ name = "boss", x = 106.5, y = 106.5, admin = true })
    local walker = T.player({ name = "walker", x = 103.5, y = 103.5 })
    T.car({ x = 105.5, y = 108, driver = member, riders = { intruder, admin } })
    T.tick()
    check(#T.teleports == 1 and T.teleports[1].name == "intruder" and intruder.x == 99 and intruder.y == 99,
        "車上不能進的人：傳到屋外 (x−1, y−1)")
    check(member.x == 105.5 and admin.x == 106.5 and walker.x == 103.5, "成員、管理員與走路進來的人（照原版週期趕人）都不動")
    check(T.logged("VEHICLE_TRESPASS\tintruder\t-\t-\t105,108"), "稽核 VEHICLE_TRESPASS：誰、車停在哪一格")
    intruder.x, intruder.y = 105.5, 107.5
    T.tick()
    check(#T.teleports == 1, "伺服器還看到他在裡面（下車、傳送要 0.2 秒）：間隔內不重送")
    T.tick(G.GAP)
    local lines = 0
    for _, l in ipairs(T.logs) do
        if string.find(l, "VEHICLE_TRESPASS", 1, true) then lines = lines + 1 end
    end
    check(#T.teleports == 2 and lines == 1, "過了間隔還在裡面：再傳一次；稽核每人每分鐘一行")
    local kept = T.lastOf(intruder, "denied")
    check(kept ~= nil and kept.code == MSH.CODE.VEHICLE_KEPT and T.lastOf(member, "denied") == nil,
        "請下車的人收到原因，車上的成員沒有")

    -- 座位與車中心（卡 #826）：伺服器上車上的人的座標有時是座位、有時是車中心，兩點都要自己算
    T.online = {}
    local edge = T.player({ name = "edge", x = 99.6, y = 107 })
    local car = T.car({ x = 100.3, y = 107, seatDx = -0.7, driver = edge, engine = true })
    T.teleports = {}
    T.tick()
    check(#T.teleports == 1 and edge.x == 99 and car.x == 100.3, "車中心在屋裡、座位在外面：照樣請下車，車留在原地")
    check(not car.engine and car.keyTaken == nil, "請下的是駕駛：熄火，鑰匙孔上的鑰匙不會進他的背包")
    car.starting = true
    T.tick()
    check(#T.teleports == 1 and not car.starting and car.stops == 2, "還沒下車又發動：再熄，不重送傳送")
    T.tick()
    check(car.stops == 2, "沒在運轉：不重複熄火")
    car.engine = true
    car:leave(edge)
    T.online = {}   -- 下車後馬上斷線
    T.tick()
    check(not car.engine, "離座前送出的發動晚一步才生效：座位空了也再熄")
    car.seats[0], car.engine = member, true
    T.tick()
    car.seats[0] = nil
    T.tick()
    check(car.engine, "換了有權限的人開過：之後不再管這台車")
    T.online, edge.x = { edge }, 99.6
    local other = T.car({ x = 101.5, y = 107, driver = edge })
    T.tick()
    other:leave(edge)
    T.car({ x = 101.5, y = 107.5, riders = { edge } })
    edge.x = 101.5
    T.tick()
    check(#T.teleports == 3, "一個 tick 內換到另一台車：馬上再請下車")
    H:addPlayer("edge")
    other.seats[0], edge.vehicle, other.engine = edge, other, true
    T.tick()
    other:leave(edge)
    T.tick()
    check(#T.teleports == 3 and other.engine, "同一個人剛被加進名單：照常發動，下車後不熄他的火")
    H:removePlayer("edge")
    car = T.car({ x = 100.3, y = 107, seatDx = -0.7, driver = edge })
    edge.x = 99.6
    T.tick()
    car:leave(edge)
    T.tick()
    T.teleports, edge.x = { T.teleports[1] }, 99.6
    car.seats[0], edge.vehicle = edge, car
    T.tick()
    check(#T.teleports == 2, "下車後又上車：不等間隔，馬上再請下車")
    car:leave(edge)
    T.tick(G.GAP)
    car.engine = true
    T.tick()
    check(car.engine, "離座超過盯引擎的時間：不再管這台車")
    -- 傳送晚到：伺服器時鐘往回撥、卡一下都照 tick 數重送
    edge.x = 99.8
    car = T.car({ x = 99.8, y = 107, seatDx = 0.5, driver = edge })
    T.tick()
    check(#T.teleports == 3 and edge.x == 99, "座位在屋裡、車中心在外面：一樣請下車")
    T.advance(5000)
    T.tick()
    check(#T.teleports == 3, "伺服器卡住 5 秒：同一次上車不提早重送（每次都會全服同步）")
    T.advance(-3600000)
    edge.x = 99.8
    T.tick(G.GAP)
    check(#T.teleports == 4, "時鐘往回撥：過了間隔還坐著照樣再送一次")
    T.advance(3600000)
    -- 乘客被請下車之前換到駕駛座
    local slider = T.player({ name = "slider", x = 100.3, y = 107 })
    car = T.car({ x = 100.3, y = 107, riders = { slider }, engine = true })
    T.tick()
    check(car.engine, "請下的是乘客：不熄火")
    car.seats[0], car.seats[1] = slider, nil
    T.tick()
    check(not car.engine, "下車前換到駕駛座：熄火")
    car:leave(slider)
    edge.x = 99.2
    car = T.car({ x = 99.2, y = 107, seatDx = 0.3, driver = edge, engine = true })
    local n = #T.teleports
    T.tick()
    check(#T.teleports == n and car.engine, "座位與車中心都在外面、只有車身壓到：不動")
    edge.vehicle = nil
    T.teleports = {}
    local host = T.player({ name = "member", x = 105.5, y = 108.5 })
    local guest = T.player({ name = "guest", x = 105.5, y = 108.5 })
    car = T.car({ x = 105.5, y = 108, driver = host, riders = { guest }, engine = true })
    T.tick()
    car:leave(guest)
    T.tick()
    check(#T.teleports == 1 and T.teleports[1].name == "guest" and car.engine, "成員載著不能進的人：只請乘客下車，不熄火")
    car:leave(host)
    T.tick()
    check(car.engine, "接著成員自己下車、引擎開著：照原版不熄")

    -- 名單上的朋友、分享的陣營：原生名單裡都是玩家名稱（Native.desiredPlayers），判定相同
    T.section("車輛：名單外的人掛不走屋裡的車")
    local inside = T.car({ x = 101, y = 107 })
    local outside = T.car({ x = 96, y = 107 })
    local thief = T.player({ name = "thief", x = 98, y = 107 })
    local function hitch(p, a, b)
        local n = #T.hitches
        a:addPointConstraint(p, b, "trailer", "trailerfront")
        return #T.hitches == n + 1
    end
    check(not hitch(thief, outside, inside) and not hitch(thief, inside, outside), "被拖的或拖的那台在屋裡：都不掛")
    T.tick()
    local why = T.lastOf(thief, "denied")
    check(why ~= nil and why.code == MSH.CODE.VEHICLE_KEPT, "被擋的人收到原因")
    MSH.Audit.flush()
    check(T.logged("DENY\tthief\t-\tVEHICLE_KEPT\tattachTrailer@foreign x2"), "稽核：誰、哪一間、幾次")
    local boss2, carol = T.player({ name = "boss2", admin = true }), T.player({ name = "carol" })
    check(hitch(carol, outside, inside) and hitch(host, outside, inside) and hitch(boss2, outside, inside),
        "屋主、名單上的人、管理員：照常")
    local last = T.hitches[#T.hitches]
    check(last.a == outside and last.b == inside and last.attA == "trailer" and last.attB == "trailerfront",
        "放行時參數原樣交給原版")
    local methods = __classmetatables[BaseVehicle.class].__index
    local wrapped = methods.addPointConstraint
    G.install()
    check(methods.addPointConstraint == wrapped, "重複啟動不會包兩層")
    inside.x = 99.9
    check(hitch(thief, outside, inside), "車中心在外面、只有車身壓到：照常")
    inside.x = 101
    check(hitch(nil, outside, inside), "沒有玩家的呼叫（伺服器自己接）：照原版")
    T.serverOptions.SafehouseAllowTrepass = "true"
    check(not hitch(thief, outside, inside), "伺服器只開放進出、沒開放拿東西：還是掛不走")
    local free = #T.teleports
    T.car({ x = 101, y = 107, driver = thief })
    G.check(thief)
    check(#T.teleports == free, "伺服器只開放進出：開得走")
    thief.vehicle = nil
    T.serverOptions.SafehouseAllowLoot = "true"
    check(hitch(thief, outside, inside), "伺服器開放拿別人安全屋的東西：照原版")
    T.serverOptions.SafehouseAllowTrepass, T.serverOptions.SafehouseAllowLoot = "false", "false"

    -- 唯讀修復期間原生名單補不進成員：已驗明的成員照紀錄放行
    local rec = MSH.Registry.newRecord({ claimId = MSH.Registry.allocId(), rects = { { x = 200, y = 200, w = 10, h = 10 } },
        title = "t", owner = "olga", source = MSH.SOURCE.DEED, deedTier = 1, createdAt = T.now })
    local hs = MSH.Native.build(rec, {})[1]
    rec.rects[1].created = hs:getDatetimeCreated()
    MSH.Registry.put(rec)
    local olga = T.player({ name = "olga", x = 205, y = 205 })
    hs:removePlayer("olga")
    inside.x, inside.y = 205, 205
    outside.x, outside.y = 205, 195
    local before = #T.teleports
    T.car({ x = 206, y = 206, driver = olga })
    G.check(olga)
    check(hitch(olga, outside, inside) and #T.teleports == before, "原生名單暫時少了屋主：掛鉤、開車都照紀錄放行")
    check(not hitch(thief, outside, inside), "同一間，名單外的人照擋")
    MSH.Srv.netUp, T.netUp = false, false
    local early = #T.netEarly
    check(pcall(G.tick) and #T.netEarly == early, "開服前：不碰 getOnlinePlayers（會 NPE）")
end
