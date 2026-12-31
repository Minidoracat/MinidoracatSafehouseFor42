-- MinidoracatSafehouse/Vehicles.lua：車輛保護的伺服器端。擋車本身在駕駛的客戶端（VehiclesClient.lua；車的物理只在那裡算，
-- 伺服器推不動車）。這裡做四件事，「在不在別人的安全屋裡」都看車的中心那一格：
-- 1. 請下車（使用者 2026-10-15、2026-12-30 卡 #826）：每 tick 看坐在車上的人，車中心或他的座位所在格是他不能進的安全屋
--    （SafeHouse.isSafehouseAllowTrepass，和走路同一套）→ 用 kickUserFromSafehouse 請下車：客戶端先下車再傳到那塊的
--    (x−1, y−1)（SafeHouse.java:832-850、TeleportPacket.processClient:60-79），車留在原地；請下的是駕駛就熄火。
--    原版週期趕人跳過車上的人（SafeHouse.checkTrespass:536-537），走路的照原版。
-- 2. 不讓掛拖車（使用者 2026-12-30 卡 #826）：兩台車有一台的中心在別人的安全屋裡，而他不能拿那間的東西
--    （SafeHouse.isSafehouseAllowLoot，原版拿東西的同一個判定）→ 不掛。
-- 3. 不讓裝上或卸下拖車（使用者 2026-12-31 卡 #826）：拖車、要裝的車或貨櫃有一台是上面那種 → 指令在處理器動手之前作廢
--    （shared/…/LoadGate.lua 轉進來）；走 timed action 的裝卸包 complete。
-- 4. 有人的指令讓那種車整台消失 → 稽核 VEHICLE_REMOVED 一行，只記不擋。
-- 被擋的人收到 denied 推送（Permissions.lua P.outbox），畫面寫原因。

if isClient() then return end

require "MinidoracatSafehouse/Contract"
require "MinidoracatSafehouse/Audit"
require "MinidoracatSafehouse/Native"
require "MinidoracatSafehouse/Server"
require "MinidoracatSafehouse/Permissions"

local MSH = MinidoracatSafehouse
local G = MSH.Vehicles or {}
MSH.Vehicles = G

-- 時間用 tick 數算（伺服器每秒 10 次）：不受系統時鐘回撥影響，伺服器卡住時也不會提早重送
G.GAP = 20         -- 同一次上車兩次傳送隔幾 tick：客戶端下車、傳送要 0.2 秒左右，這段時間伺服器還看到他在車上。離座後也盯引擎這麼久
G.LOG_MS = 60000   -- 稽核每人每分鐘最多一行
G.turn = 0
G.sentAt = {}   -- username → 上次傳送在第幾 tick
G.seenAt = {}   -- username → 上次看到他坐在不能進的安全屋裡是第幾 tick
G.seenIn = {}   -- username → 那時坐的車（getId）
G.stops = {}    -- 請過駕駛下車的車 → 盯引擎到第幾 tick
-- 正在處理的指令：第幾層（處理途中伺服器自己又送指令，會當場再跑一輪）→ 模組、指令、誰送的
G.depth, G.cmdModule, G.cmdName, G.cmdBy = 0, {}, {}, {}

-- (x, y) 在安全屋裡而 allow（SafeHouse 的原版判定）不放行他 → 回那間；其餘回 nil
local function blockedHouse(x, y, p, allow)
    local sq = getCell():getGridSquare(math.floor(x), math.floor(y), 0)
    if sq == nil or allow(sq, p) then return nil end
    local house = SafeHouse.getSafeHouse(sq)
    if house == nil then return nil end
    -- 唯讀修復期間不能補原生成員。僅為已驗明的受管屋成員保留其既有通行權。
    local name = p:getUsername()
    local id = MSH.claimIdOf(house:getOwner())
    local rec = id and MSH.Registry.get(id)
    if rec and MSH.GUARDED[rec.lifecycle] and not rec.malformed and MSH.Identity.principal(p) == name
        and MSH.Native.pieceOf(rec, { house = house, rect = MSH.Native.rectOf(house) }) then
        local _, members = MSH.Native.desiredPlayers(rec)
        if members[name] then return nil end
    end
    return house
end

local function notify(p)
    MSH.Permissions.outbox[p] = { code = MSH.CODE.VEHICLE_KEPT }
end

-- 直接進到熄火後的狀態（VehicleEngine.doIdle:340-346）。不用原版熄火 shutOff：它會讓坐在駕駛座的人的遊戲把鑰匙孔上的鑰匙
-- 收進他身上（BaseVehicle.java:7572、8678-8736）
local function stopEngine(v)
    if v:isEngineRunning() or v:isEngineStarted() then v:engineDoIdle() end
end

-- 坐在車上的人（呼叫端確認過 getVehicle 不是 nil）
function G.check(p)
    local v = p:getVehicle()
    local x, y = v:getX(), v:getY()
    local house = blockedHouse(x, y, p, SafeHouse.isSafehouseAllowTrepass)
    if house == nil then
        -- 腳本裡座位的位置，不用 getPassengerWorldPos：它是上車動畫當下的位置，會先是車門外（VehicleEnterPacket.java:92-115）
        local inside = v:getPassengerPosition(v:getSeat(p), "inside")
        if inside == nil then return end
        G.pos = G.pos or Vector3f.new()
        local seat = v:getPassengerPositionWorldPos(inside, G.pos)
        x, y = seat:x(), seat:y()
        house = blockedHouse(x, y, p, SafeHouse.isSafehouseAllowTrepass)
        if house == nil then return end
    end
    if v:isDriver(p) then   -- 每 tick 都看：下車之前他可能又發動
        stopEngine(v)
        G.stops[v] = G.turn + G.GAP
    end
    local name = p:getUsername()
    local same = G.seenAt[name] == G.turn - 1 and G.seenIn[name] == v:getId()
    G.seenAt[name], G.seenIn[name] = G.turn, v:getId()
    -- 上一 tick 也坐在這台車上＝同一次上車，等傳送生效；中間沒看到他或換了車＝又上車了，馬上再請下車
    if same and G.turn - G.sentAt[name] < G.GAP then return end
    G.sentAt[name] = G.turn
    -- kickUserFromSafehouse 只傳座標在屋裡的人（SafeHouse.java:838），而伺服器上車上的人的座標有時是座位、有時是車中心
    -- （每台車不一定，IsoPlayer.java:6660 與 BaseVehicle.java:3538-3541 都在寫）：先設成判定的那一點，下一幀會被引擎蓋回去
    p:setX(x)
    p:setY(y)
    MSH.Native.revoke(house, name)
    notify(p)
    MSH.Audit.throttled("VEHICLE|" .. MSH.logSafe(name), G.LOG_MS, "VEHICLE_TRESPASS",
        { actor = name, claimId = MSH.claimIdOf(house:getOwner()), detail = math.floor(x) .. "," .. math.floor(y) }, getTimestampMs())
end

function G.tick()
    if not MSH.Srv.netUp then return end   -- 開服前 getOnlinePlayers 會 NPE（Server.lua S.netUp）
    G.turn = G.turn + 1
    if not G.closing then   -- 第一個 tick 才註冊：有的處理器到 OnServerStarted 才註冊，這時都在前面了
        G.closing = true
        Events.OnClientCommand.Add(function() MSH.Vehicles.forget() end)
    end
    G.depth = 0
    local list = getOnlinePlayers()
    for i = 0, list:size() - 1 do
        local p = list:get(i)
        if p:getVehicle() ~= nil then G.check(p) end
    end
    -- 離座前送出的發動可能晚一步才生效：座位空著就再熄。有人坐著而這一 tick 沒被擋＝能開的人接手，不再管
    for v, till in pairs(G.stops) do
        local empty = v:getDriver() == nil
        if G.turn >= till or (not empty and till ~= G.turn + G.GAP) then
            G.stops[v] = nil
        elseif empty then
            stopEngine(v)
        end
    end
end

-- 他能不能對 cars 裡的每一台做 what（attachTrailer 掛在一起、loadTrailer 裝上、unloadTrailer 卸下）；不能就記稽核、通知他
function G.mayTow(p, what, cars)
    for _, v in ipairs(cars) do
        local house = blockedHouse(v:getX(), v:getY(), p, SafeHouse.isSafehouseAllowLoot)
        if house ~= nil then
            MSH.Audit.deny(p:getUsername(), what .. "@" .. tostring(MSH.claimIdOf(house:getOwner()) or "foreign"),
                MSH.CODE.VEHICLE_KEPT)
            notify(p)
            return false
        end
    end
    return true
end

-- 每個指令的處理器之前。裝卸指令都用 trailer 帶拖車編號，要裝的在 vehicle 或 container；沒有 trailer 的一律不碰。
-- 編號原樣交給 getVehicleById，和處理器找到同一台；不是數字的處理器也找不到車。
function G.onCommand(module, command, p, args)
    local d = G.depth + 1
    G.depth, G.cmdModule[d], G.cmdName[d], G.cmdBy[d] = d, module, command, p
    if type(args) ~= "table" or type(args.trailer) ~= "number" then return end
    local trailer, vehicle, container = args.trailer, args.vehicle, args.container
    -- 先拿掉編號，准了才放回：沒有編號處理器就不動手，判斷途中出錯也一樣
    args.trailer, args.vehicle, args.container = nil, nil, nil
    local cars = {}
    for _, id in pairs({ trailer, vehicle, container }) do
        local v = type(id) == "number" and getVehicleById(id)
        if v then cars[#cars + 1] = v end
    end
    local what = (vehicle ~= nil or container ~= nil) and "loadTrailer" or "unloadTrailer"
    if G.mayTow(p, what, cars) then args.trailer, args.vehicle, args.container = trailer, vehicle, container end
end

-- 指令的處理器都跑完了：忘掉是誰送的，之後才移除的車不算他的
function G.forget()
    if G.depth == 0 then return end
    G.cmdBy[G.depth] = nil
    G.depth = G.depth - 1
end

-- 車要整台移除之前：正在處理的指令是誰送的，他不能動這台車就記一行
function G.noteRemoved(v)
    local d = G.depth
    local p = G.cmdBy[d]
    if p == nil then return end
    local x, y = v:getX(), v:getY()
    local house = blockedHouse(x, y, p, SafeHouse.isSafehouseAllowLoot)
    if house == nil then return end
    MSH.Audit.write("VEHICLE_REMOVED", { actor = p:getUsername(), claimId = MSH.claimIdOf(house:getOwner()),
        detail = tostring(G.cmdModule[d]) .. "." .. tostring(G.cmdName[d]) .. " " .. math.floor(x) .. "," .. math.floor(y) })
end

-- 裝、卸用的 timed action（選裝模組的類別，沒裝就沒有）：伺服器只跑 complete
local function wrapCarry(name, what)
    local cls = _G[name]
    if type(cls) ~= "table" or type(cls.complete) ~= "function" then return end
    local orig = cls.complete
    cls.complete = function(self)
        local cars = { self.trailer }
        cars[#cars + 1] = self.vehicle   -- 有一台是 nil 也照查另一台
        if not MSH.Vehicles.mayTow(self.character, what, cars) then return false end
        return orig(self)
    end
end

-- 掛鉤與移除包在車輛類別的方法表（__classmetatables[類別].__index，KahluaUtil.java:132-134）：原版指令（VehicleCommands.lua:341）與
-- 其他 MOD 的伺服器 Lua 都經過這裡；引擎載入存檔時接回原本掛著的車走 Java，不經過。沒有玩家的呼叫照原版（SafeHouse.java:255-256 對 nil 放行）。
function G.install()
    if G.installed then return end
    G.installed = true
    wrapCarry("ATAISLoadVehicle", "loadTrailer")
    wrapCarry("ATAISLaunchVehicle", "unloadTrailer")
    local mt = __classmetatables[BaseVehicle.class]
    local methods = mt and mt.__index
    local orig = methods and methods.addPointConstraint
    if orig == nil then
        MSH.log("vehicles: BaseVehicle.addPointConstraint missing, not wrapped")
        return
    end
    methods.addPointConstraint = function(self, player, other, ...)
        if not MSH.Vehicles.mayTow(player, "attachTrailer", { self, other }) then return end
        return orig(self, player, other, ...)
    end
    local remove = methods.permanentlyRemove
    methods.permanentlyRemove = function(self)
        local ok, err = pcall(MSH.Vehicles.noteRemoved, self)   -- 記錄出錯也要照常移除，不然會多出一台車
        if not ok then MSH.log("vehicles: removal not recorded: " .. tostring(err)) end
        return remove(self)
    end
end

MSH.Srv.hook("startup", "vehicles", function() MSH.Vehicles.install() end, nil)
MSH.Srv.hook("tick", "vehicles", function() MSH.Vehicles.tick() end)
