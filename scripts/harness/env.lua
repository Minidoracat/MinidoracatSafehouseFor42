--[[
假的 PZ 環境：載入**真正的** MOD Lua，讓情境檔斷言行為（scripts/smoke_harness.lua 逐一執行 t_*.lua）。
這是標準 Lua，不是 Kahlua：next／xpcall／table.sort 的誤用由 verify_mod.py 靜態掃描負責；
Lua 5.4 的 tostring(5.0) 是 "5.0"、Kahlua 是 "5"——情境斷言不要比對由浮點數組出的字串。

假物件只做 MOD 用到的方法，形狀照引擎（出處見各段註解）；新情境缺什麼就在這裡補，不在情境檔各自另做一份。
]]

local T = {}
T.MEDIA = "MOD/MinidoracatSafehouseFor42/Contents/mods/MinidoracatSafehouseFor42/42/media/lua"

-- ===== 結果統計 =====
T.failures, T.passes = 0, 0
function T.check(ok, label)
    if ok then
        T.passes = T.passes + 1
        io.write("  PASS  " .. label .. "\n")
    else
        T.failures = T.failures + 1
        io.write("  FAIL  " .. label .. "\n")
    end
    return ok
end
function T.section(title) io.write(title .. "\n") end

-- ===== 時間、模式、log =====
T.now = 1700000000000
function getTimestampMs() return T.now end
function T.advance(ms) T.now = T.now + ms end

T.mode = "server"
function isServer() return T.mode == "server" end
function isClient() return T.mode == "client" end

T.logs, T.prints = {}, {}
function writeLog(_, text) T.logs[#T.logs + 1] = text end
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
    T.prints[#T.prints + 1] = table.concat(parts, " ")
    if T.verbose then io.write("    | " .. T.prints[#T.prints] .. "\n") end
end
function getText(key) return key end
function T.logged(fragment)
    for _, line in ipairs(T.logs) do
        if string.find(line, fragment, 1, true) then return true end
    end
    return false
end

-- ===== java 風格清單（size()/get(i) 0-based；add／remove／contains／addAll／equals 照 ArrayList）=====
function T.javaList(items)
    items = items or {}
    local l = { _raw = items }
    function l:size() return #items end
    function l:get(i) return items[i + 1] end
    function l:add(v) items[#items + 1] = v return true end
    function l:contains(v)
        for _, x in ipairs(items) do if x == v then return true end end
        return false
    end
    function l:remove(v)
        for i, x in ipairs(items) do
            if x == v then table.remove(items, i) return true end
        end
        return false
    end
    function l:addAll(other)
        for i = 0, other:size() - 1 do items[#items + 1] = other:get(i) end
        return other:size() > 0
    end
    -- AbstractList.equals：同樣多、逐個 equals（字串比值、物件比同一個）
    function l:equals(other)
        if type(other) ~= "table" or type(other.size) ~= "function" or other:size() ~= #items then return false end
        for i, x in ipairs(items) do
            if other:get(i - 1) ~= x then return false end
        end
        return true
    end
    function l:isEmpty() return #items == 0 end
    return l
end
ArrayList = { new = function() return T.javaList({}) end }

-- instanceof（LuaManager.java:2948-2952 是 Java isInstance，不經 __index）：假物件以 rawget 的 __class 判斷；
-- 要同時算其他類別或介面（IsoDoor 也是 IsoObject、IForceablePortal）就列在 __is
function instanceof(obj, cls)
    if type(obj) ~= "table" then return false end
    if rawget(obj, "__class") == cls then return true end
    local also = rawget(obj, "__is")
    return also ~= nil and also[cls] == true
end

-- 圖塊屬性與型別（只列測試用到的；值就是名字）
IsoFlagType = { cutN = "cutN", cutW = "cutW", collideN = "collideN", collideW = "collideW", WindowN = "WindowN", WindowW = "WindowW",
    TallHoppableN = "TallHoppableN", TallHoppableW = "TallHoppableW", WallSE = "WallSE" }
IsoPropertyType = { LADDER_N = "ladderN", LADDER_S = "ladderS", LADDER_W = "ladderW", LADDER_E = "ladderE" }
IsoObjectType = { doorFrN = "doorFrN", doorFrW = "doorFrW", stairsTN = "stairsTN", stairsTW = "stairsTW" }
-- 全域 getSprite(名字)（LuaManager.java:8811-8813）：T.sprites[名字] = 圖塊型別（字串），或直接放一個假 sprite（表）
T.sprites = {}
function getSprite(name)
    local t = T.sprites[name]
    if t == nil or type(t) == "table" then return t end
    return { getTileType = function() return t end }
end
-- 雙開門（IsoDoor.java:2756-2856）：物件的 ddIndex＝第幾扇（沒有＝-1）、ddParts[i]＝第 i 扇
IsoDoor = {
    getDoubleDoorIndex = function(o) return o.ddIndex or -1 end,
    getDoubleDoorObject = function(o, i) return o.ddParts and o.ddParts[i] or nil end,
    getDoubleDoorPartnerIndex = function(i) return ({ 2, 1, 4, 3 })[i] or -1 end,
}

-- ===== 事件 =====
T.handlers = {}
Events = setmetatable({}, {
    __index = function(_, name)
        return {
            Add = function(fn)
                local l = T.handlers[name] or {}
                l[#l + 1] = fn
                T.handlers[name] = l
            end,
            Remove = function(fn)
                local l = T.handlers[name] or {}
                for i, f in ipairs(l) do if f == fn then table.remove(l, i) break end end
            end,
        }
    end,
})
-- 引擎在 OnServerStarted 之前才建好網路層（GameServer.java:1509 udpEngine、:1533 觸發）：之前伺服器端碰連線記進 T.netEarly
function T.fire(name, ...)
    if name == "OnServerStarted" then T.netUp = true end
    local l = T.handlers[name] or {}
    local copy = {}
    for i, f in ipairs(l) do copy[i] = f end
    for _, fn in ipairs(copy) do fn(...) end
end
function triggerEvent(name, ...) T.fire(name, ...) end   -- LuaManager.java:5391

-- ===== Global ModData（GlobalModData.java；只做 getOrCreate／get／exists／remove）=====
T.gmd = {}
ModData = {
    getOrCreate = function(tag)
        if T.gmd[tag] == nil then T.gmd[tag] = {} end
        return T.gmd[tag]
    end,
    get = function(tag) return T.gmd[tag] end,
    exists = function(tag) return T.gmd[tag] ~= nil end,
    remove = function(tag) T.gmd[tag] = nil end,
}

-- 深複製（模擬存檔後重開：Global ModData 與檔案留著、Lua 物件全部重建）
function T.deepcopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[T.deepcopy(k)] = T.deepcopy(x) end
    return out
end

-- ===== 檔案（42.23 getModStorage() 的新根 <cachedir>/mod_storage/<id>/；底下仍用舊名的 getFile* 當注入點，
-- 測項可換掉 getFileWriter 等製造故障。Lua/ 舊根只有 t_rc4files 模擬）=====
T.files = {}          -- path → { lines }
T.failWrites = false
T.silentWrites = false   -- 開得了、writeln／close 不丟錯，但什麼都沒寫進去（PrintWriter 吞掉 IOException，LuaManager.java:12834）
T.unreadable = {}     -- path → true：檔案存在但讀不開
T.readFails = {}      -- path → n：開得了，讀到第 n 行時 readLine 丟錯（BufferedReader 的 IOException）
function getFileWriter(path, createIfNull, append)
    if T.failWrites then return nil end
    local f = T.files[path]
    if f == nil or not append then
        f = { lines = {} }
        T.files[path] = f
    end
    if T.silentWrites then
        return { writeln = function() end, write = function() end, close = function() end }
    end
    return {
        writeln = function(_, s) f.lines[#f.lines + 1] = s end,
        write = function(_, s) f.lines[#f.lines + 1] = s end,
        close = function() end,
    }
end
function getFileReader(path, createIfNull)
    local f = T.files[path]
    if f == nil or T.unreadable[path] then return nil end
    local i, failAt = 0, T.readFails[path]
    return {
        readLine = function()
            i = i + 1
            if failAt ~= nil and i >= failAt then error("java.io.IOException: read failed (harness)") end
            return f.lines[i]
        end,
        close = function() end,
    }
end
function cacheFileExists(path) return T.files[path] ~= nil end

function T.input(f)
    if not f then return nil end
    local s = table.concat(f.lines, "\n") .. (#f.lines > 0 and not f.noLF and "\n" or "")
    local pos = 1
    return { available = function() return #s end,
        skipBytes = function(_, n) pos = pos + n; return n end,
        read = function() return string.byte(s, pos) or -1 end, close = function() end }
end
function getFileInput(path) return T.input(T.files[path]) end

local storage = {}
function storage:writer(path) return getFileWriter(path, true, false) end
function storage:appender(path) return getFileWriter(path, true, true) end
function storage:reader(path) return getFileReader(path, false) end
function storage:exists(path) return cacheFileExists(path) end
function storage:dataInput(path) return getFileInput(path) end
function getModStorage() return storage end
function getMyDocumentFolder() return "cache" end
local NEW_ROOT = "cache/mod_storage/minidoracatsafehousefor42/"
function fileExists(path)
    if path:sub(1, #NEW_ROOT) == NEW_ROOT then return T.files[path:sub(#NEW_ROOT + 1)] ~= nil end
    return false
end

-- ===== 伺服器設定（ServerOptions.java；getOption 回字串）=====
T.DEFAULT_OPTIONS = {
    PlayerSafehouse = "false", AdminSafehouse = "false", SafeHouseRemovalTime = "0", War = "false",
    SafehouseAllowTrepass = "false", SafehouseAllowLoot = "false", SafehouseAllowFire = "false",
    DisableSafehouseWhenOwnerConnected = "false", AntiCheatSafeHouse = "3",
    SafehouseAllowRespawn = "false", AllowCoop = "false", SaveWorldEveryMinutes = "10",
    ChatStreams = "s,r,a,w,y,f,all", SafehousePreventsLootRespawn = "false",
    SledgehammerOnlyInSafehouse = "false", SafehouseDaySurvivedToClaim = "0",
    SpawnPoint = "0,0,0",   -- ServerOptions.spawnPoint 預設（Spawns.iniBox）
}
function getServerOptions()
    return { getOption = function(_, name) return T.serverOptions[name] end }
end
function getServerName() return "servertest" end
T.steam = false
function getSteamModeActive() return T.steam end
-- 已載入的 MOD id（LuaManager.java:7458-7462 → ZomboidFileSystem.getModIDs :873）；opts.mods 覆寫，預設只有本 MOD
T.activeMods = { "MinidoracatSafehouseFor42" }
function getActivatedMods() return T.javaList(T.activeMods) end

-- ServerWorldDatabase.java:766-788（不含髒話過濾）
function isValidUserName(user)
    if type(user) ~= "string" then return false end
    local trimmed = string.gsub(string.gsub(user, "^%s+", ""), "%s+$", "")
    if trimmed == "" or string.find(user, "[;@%$,\\/%.'%?\"]") or #trimmed < 2 or #user > 32 then return false end
    if string.find(user, "%z") then return false end
    if trimmed == "admin" then return true end
    return string.sub(string.lower(trimmed), 1, 5) ~= "admin"
end

Capability = { CanSetupSafehouses = "CanSetupSafehouses", ChangeAndReloadServerOptions = "ChangeAndReloadServerOptions",
    CanGoInsideSafehouses = "CanGoInsideSafehouses" }

-- ===== 沙盒（SandboxOptions.java:572-582 set、279-285 toLua、683-685 saveServerLuaFile）=====
T.sbox = { values = {}, saveOk = true, saves = 0, sets = 0 }
function getSandboxOptions()
    return {
        set = function(_, name, value)
            T.sbox.values[name] = value
            T.sbox.sets = T.sbox.sets + 1
        end,
        toLua = function()
            for name, value in pairs(T.sbox.values) do
                local page, key = string.match(name, "^(.-)%.(.+)$")
                SandboxVars[page] = SandboxVars[page] or {}
                SandboxVars[page][key] = value
            end
        end,
        saveServerLuaFile = function()
            T.sbox.saves = T.sbox.saves + 1
            return T.sbox.saveOk
        end,
    }
end

-- 沙盒填回 Settings 定義的預設值（Settings 要先載入）
function T.resetSandbox()
    SandboxVars = { MinidoracatSafehouse = {} }
    T.sbox = { values = {}, saveOk = true, saves = 0, sets = 0 }
    for _, o in ipairs(MinidoracatSafehouse.Settings.OPTIONS) do
        SandboxVars.MinidoracatSafehouse[o.key] = o.default
    end
end
function T.sandbox(key, value) SandboxVars.MinidoracatSafehouse[key] = value end

-- ===== 物品與容器（ItemContainer.java：AddItem :462、contains :634、getFirstTypeRecurse :1551、Remove :2036）=====
T.failRemove = false   -- Remove 靜默失手（void、miss 不報錯）
function T.item(fullType)
    local it = { __class = "InventoryItem", fullType = fullType, container = nil, inner = nil }
    function it:getFullType() return self.fullType end
    function it:getType() return string.match(self.fullType, "%.(.+)$") end
    function it:getContainer() return self.container end
    function it:getInventory() return self.inner end   -- 只有背包類物品有
    return it
end
function T.container(kind)
    local c = { __class = "ItemContainer", kind = kind or "none", items = {} }
    function c:getType() return self.kind end
    function c:getItems() return T.javaList(self.items) end
    function c:contains(item)
        for _, x in ipairs(self.items) do if x == item then return true end end
        return false
    end
    function c:containsType(t)
        for _, x in ipairs(self.items) do if x:getType() == t or x:getFullType() == t then return true end end
        return false
    end
    function c:AddItem(v)
        local item = type(v) == "string" and T.item(v) or v
        self.items[#self.items + 1] = item
        item.container = self
        return item
    end
    function c:Remove(item)
        if T.failRemove then return end
        for i, x in ipairs(self.items) do
            if x == item then
                table.remove(self.items, i)
                item.container = nil
                return
            end
        end
    end
    -- 照 id 找：只看這一層，不往背包裡找（ItemContainer.java:3112-3144）
    function c:getItemWithID(id)
        for _, x in ipairs(self.items) do if x.id == id then return x end end
        return nil
    end
    function c:containsID(id) return self:getItemWithID(id) ~= nil end
    function c:getVehiclePart() return self.vpart end   -- 車的零件容器才有（家具、背包是 nil）
    -- 深度優先：先自己，再巢狀背包（ItemContainer.java:1551）
    function c:getFirstTypeRecurse(t)
        for _, x in ipairs(self.items) do
            if x:getFullType() == t or x:getType() == t then return x end
        end
        for _, x in ipairs(self.items) do
            if x.inner then
                local hit = x.inner:getFirstTypeRecurse(t)
                if hit then return hit end
            end
        end
        return nil
    end
    function c:getAllTypeRecurse(t)
        local out = T.javaList({})
        local function walk(cc)
            for _, x in ipairs(cc.items) do
                if x:getFullType() == t or x:getType() == t then out:add(x) end
                if x.inner then walk(x.inner) end
            end
        end
        walk(self)
        return out
    end
    return c
end
-- 伺服器改玩家背包後要自己同步給客戶端（LuaManager.java:12370、12418；原版伺服器用例 ISBuildUtil.lua:147-152）
T.itemSyncs = {}
function sendRemoveItemFromContainer(container, item)
    T.itemSyncs[#T.itemSyncs + 1] = { op = "remove", container = container, item = item }
end
function sendAddItemToContainer(container, item)
    T.itemSyncs[#T.itemSyncs + 1] = { op = "add", container = container, item = item }
end
-- 背包：本身是物品，裡面另有容器
function T.bag(fullType)
    local b = T.item(fullType or "Base.Bag_Schoolbag")
    b.inner = T.container("bag")
    return b
end

-- ===== 玩家（IsoPlayer）=====
T.online, T.outbox, T.broadcasts = {}, {}, {}
T.nextOnlineId = 0
function T.player(o)
    o = o or {}
    local p = {
        __class = "IsoPlayer",
        name = o.name or "alice", x = o.x or 0, y = o.y or 0, z = o.z or 0,
        sid = o.sid or 76561198000000000, admin = o.admin or false, dead = o.dead or false,
        num = o.num or 0, hours = o.hours or 1000, asleep = false,
    }
    if o.oid ~= nil then p.oid = o.oid else p.oid = T.nextOnlineId; T.nextOnlineId = T.nextOnlineId + 4 end
    p.inv = T.container("none")
    for _, t in ipairs(o.items or {}) do p.inv:AddItem(t) end
    function p:getUsername() return self.name end
    function p:getPlayerNum() return self.num end
    function p:getSteamID() return self.sid end
    function p:getOnlineID() return self.oid end
    function p:getX() return self.x end
    function p:getY() return self.y end
    function p:getZ() return self.z end
    -- IsoMovingObject.java:495-535、1408-1430（setX 也設 next；setZ 也設 lastZ）
    function p:setX(v) self.x = v end
    function p:setY(v) self.y = v end
    function p:setZ(v) self.z = v; self.lz = v end
    function p:setLastX(v) self.lx = v end
    function p:setLastY(v) self.ly = v end
    function p:setLastZ(v) self.lz = v end
    function p:isDead() return self.dead end
    function p:getHoursSurvived() return self.hours end
    function p:getInventory() return self.inv end
    function p:isAsleep() return self.asleep end
    function p:getVehicle() return self.vehicle end   -- T.car 讓人上車
    -- 管理員有安全屋權限（建立、進出別人的）；canOptions＝也能改伺服器設定（原版 /changeoption 要的權限）
    function p:getRole()
        local admin, canOptions = self.admin, self.canOptions
        return { hasCapability = function(_, cap)
            return admin and (cap == Capability.CanSetupSafehouses or cap == Capability.CanGoInsideSafehouses
                or (canOptions and cap == Capability.ChangeAndReloadServerOptions))
        end }
    end
    if not o.offline then T.online[#T.online + 1] = p end
    T.outbox[p.name] = T.outbox[p.name] or {}
    return p
end
function T.disconnect(p)
    for i, x in ipairs(T.online) do if x == p then table.remove(T.online, i) break end end
end
local function early(what)
    if T.mode ~= "server" or T.netUp then return false end
    T.netEarly[#T.netEarly + 1] = what
    return true
end
T.netEarly = {}
-- 開服前：引擎印 NPE（GameServer.getPlayers:3600 udpEngine 是 null）並回 nil（2026-10-11 migration-mp boot2）
function getOnlinePlayers()
    if early("getOnlinePlayers") then return nil end
    return T.javaList(T.online)
end
function getSpecificPlayer(i) return T.online[i + 1] end
function getPlayer() return T.online[1] end   -- IsoPlayer.getInstance：本機 0 號玩家

-- 伺服器：sendServerCommand(player, module, command, args)；不帶 player＝廣播給全部客戶端
function sendServerCommand(a, b, c, d)
    if early("sendServerCommand") then return end
    if type(a) == "string" then
        T.broadcasts[#T.broadcasts + 1] = { module = a, command = b, args = c }
    else
        local box = T.outbox[a.name] or {}
        T.outbox[a.name] = box
        box[#box + 1] = { module = b, command = c, args = d }
    end
end
T.clientSent = {}
function sendClientCommand(player, module, command, args)
    T.clientSent[#T.clientSent + 1] = { player = player, module = module, command = command, args = args }
end

-- ===== 原生 SafeHouse（SafeHouse.java，42.21.0）=====
T.houses = {}
T.syncs = {}          -- kickUserFromSafehouse 觸發的 SafehouseSync 廣播
T.teleports = {}
T.failAdd = false     -- addSafeHouse 回 nil
T.noLocation = false  -- setLocation(null) 推不出 location
T.failHouseRemove = false
local function int32(v)
    v = v % 4294967296
    if v >= 2147483648 then v = v - 4294967296 end
    return v
end
function T.onlineId(x, y)
    local s = int32(x + y)
    local p = int32(s * int32(s + 1))
    local q = p / 2
    q = q >= 0 and math.floor(q) or math.ceil(q)
    return int32(q + x)
end
function T.house(x, y, w, h, owner)
    local hs = { __class = "SafeHouse", x = x, y = y, w = w, h = h, owner = owner, title = "Safehouse",
        players = T.javaList({}), created = T.now, location = "Muldraugh, KY", lastVisited = T.now }
    if T.noLocation then hs.location = nil end
    hs.onlineId = T.onlineId(x, y)
    function hs:getX() return self.x end
    function hs:getY() return self.y end
    function hs:getW() return self.w end
    function hs:getH() return self.h end
    function hs:getOwner() return self.owner end
    -- 座標＋建立時間，不保證每間不同（SafeHouse.java:588-594）
    function hs:getId() return self.x .. "," .. self.y .. " at " .. tostring(self.created) end
    -- setOwner 會把新 owner 從 players 移除（SafeHouse.java:660-662）
    function hs:setOwner(o) self.players:remove(o) self.owner = o end
    function hs:getPlayers() return self.players end
    function hs:setPlayers(l) self.players = l end   -- SafeHouse.java:644-646：換掉整份 list
    function hs:addPlayer(u) if not self.players:contains(u) then self.players:add(u) end end
    -- removePlayer 同時清原版重生旗標（SafeHouse.java:299-303）
    function hs:removePlayer(u) self.players:remove(u) self.respawn:remove(u) end
    function hs:getTitle() return self.title end
    function hs:setTitle(t) self.title = t end
    function hs:getDatetimeCreated() return self.created end
    -- 建立時記當下；名單上的人站在屋內時引擎刷新（SafeHouse.java:71、IsoPlayer.java:2177-2185）；測試用 T.visit 模擬
    function hs:getLastVisited() return self.lastVisited end
    function hs:setLastVisited(t) self.lastVisited = t end
    function hs:getLocation() return self.location end
    function hs:getOnlineID() return self.onlineId end
    -- 兩個多載（SafeHouse.java:282-290）：傳 IsoPlayer 的含管理員能力，傳名字的只看名單與 owner
    function hs:playerAllowed(u)
        if type(u) == "table" then
            return self:playerAllowed(u:getUsername()) or u:getRole():hasCapability(Capability.CanGoInsideSafehouses)
        end
        return self.players:contains(u) or self.owner == u
    end
    -- 原版重生旗標（SafeHouse.java:648-650、759-771）
    hs.respawn = T.javaList({})
    function hs:getPlayersRespawn() return self.respawn end
    function hs:isRespawnInSafehouse(u) return self.respawn:contains(u) end
    function hs:setRespawnInSafehouse(b, u)
        if b then
            if not self.respawn:contains(u) then self.respawn:add(u) end
        else
            self.respawn:remove(u)
        end
    end
    return hs
end
-- 清單裡第一間包住那格的（SafeHouse.findSafeHouse，SafeHouse.java:144-155）
local function findHouse(sq)
    local x, y = sq:getX(), sq:getY()
    for _, hs in ipairs(T.houses) do
        if x >= hs.x and x < hs.x + hs.w and y >= hs.y and y < hs.y + hs.h then return hs end
    end
    return nil
end
SafeHouse = {
    getSafehouseList = function() return T.javaList(T.houses) end,
    -- 照清單順序第一個名單有他或屋主是他的（SafeHouse.java:97-103）
    hasSafehouse = function(u)
        for _, hs in ipairs(T.houses) do
            if hs.players:contains(u) or hs.owner == u then return hs end
        end
        return nil
    end,
    -- 建構子把 owner 放進 players，接著 setOwner 又移掉（SafeHouse.java:68-85、581-590）
    addSafeHouse = function(x, y, w, h, owner)
        if T.failAdd then return nil end
        local hs = T.house(x, y, w, h, owner)
        T.houses[#T.houses + 1] = hs
        return hs
    end,
    removeSafeHouse = function(hs)
        if T.failHouseRemove then return end
        for i, x in ipairs(T.houses) do if x == hs then table.remove(T.houses, i) return end end
    end,
    -- 先移除名單、廣播；SafehouseAllowTrepass=false 時把站在屋內的那個人傳到 (x-1, y-1)（SafeHouse.java:832-850）
    kickUserFromSafehouse = function(hs, username)
        hs:removePlayer(username)
        if early("kickUserFromSafehouse") then error("NullPointerException: GameServer.udpEngine is null") end
        local roster = {}
        for _, u in ipairs(hs.players._raw) do roster[#roster + 1] = u end
        T.syncs[#T.syncs + 1] = { house = hs, owner = hs.owner, title = hs.title, players = roster }
        if T.serverOptions.SafehouseAllowTrepass == "false" then
            for _, p in ipairs(T.online) do
                if p.name == username and math.floor(p.x) >= hs.x and math.floor(p.x) < hs.x + hs.w
                    and math.floor(p.y) >= hs.y and math.floor(p.y) < hs.y + hs.h then
                    p.x, p.y = hs.x - 1, hs.y - 1
                    T.teleports[#T.teleports + 1] = { name = username, house = hs }
                end
            end
        end
    end,
    -- getSafeHouse(格子)＝包住那格的（:157-159、201-217，username nil）；getSafeHouse(x, y, w, h)＝範圍完全相同的（:171-179）
    getSafeHouse = function(x, y, w, h)
        if type(x) == "table" then return findHouse(x) end
        for _, hs in ipairs(T.houses) do
            if hs.x == x and hs.y == y and hs.w == w and hs.h == h then return hs end
        end
        return nil
    end,
    -- 和矩形 [x1, x2) × [y1, y2) 有重疊的第一間（SafeHouse.java:181-189）
    getSafehouseOverlapping = function(x1, y1, x2, y2)
        for _, hs in ipairs(T.houses) do
            if x1 < hs.x + hs.w and x2 > hs.x and y1 < hs.y + hs.h and y2 > hs.y then return hs end
        end
        return nil
    end,
    -- 走路與擋車共用的判定（SafeHouse.java:224-243；戰爭不模擬，hs.connected＝在線成員數）
    isSafehouseAllowTrepass = function(sq, p)
        if sq == nil or p == nil then return true end
        local hs = findHouse(sq)
        if hs == nil or p:getRole():hasCapability(Capability.CanGoInsideSafehouses) then return true end
        if T.serverOptions.SafehouseAllowTrepass == "true" then return true end
        if T.serverOptions.DisableSafehouseWhenOwnerConnected == "true" and (hs.connected or 0) > 0 then return true end
        return hs:playerAllowed(p:getUsername())
    end,
    -- 拿東西的判定（SafeHouse.java:245-264）：不看 SafehouseAllowTrepass 與 DisableSafehouseWhenOwnerConnected
    isSafehouseAllowLoot = function(sq, p)
        if T.serverOptions.SafehouseAllowLoot == "true" or sq == nil or p == nil then return true end
        local hs = findHouse(sq)
        if hs == nil or p:getRole():hasCapability(Capability.CanGoInsideSafehouses) then return true end
        return hs:playerAllowed(p:getUsername())
    end,
    getOnlineID = function(x, y) return T.onlineId(x, y) end,
    -- SafeHouse.java:852-859
    hasNotSurvivedEnoughToClaim = function(p)
        if p.admin then return false end
        local days = tonumber(T.serverOptions.SafehouseDaySurvivedToClaim) or 0
        return days > 0 and p.hours < days * 24
    end,
}

-- ===== 載具（vehicles/BaseVehicle.java，42.21.0）=====
-- Vector3f／Transform 只模擬用到的方法。Bullet 座標 (x, 高, z) 的 z＝世界 y：getLinearVelocity 回 (vx, 0, vy)
-- （:4326-4328）；getWorldPos 回世界 (x, y, 高)（:1874-1893），車身座標 z＝往前、x＝往右。
Vector3f = { new = function(x, y, z)
    local v = { _x = x or 0, _y = y or 0, _z = z or 0 }
    function v:x() return self._x end
    function v:y() return self._y end
    function v:z() return self._z end
    function v:set(a, b, c) self._x, self._y, self._z = a, b, c return self end
    return v
end }
Transform = { new = function() return {} end }
-- 平地上的車：中心 (x, y)、朝向單位向量 (fx, fy)、長 len、寬 wid、速度 (vx, vy) 公尺／秒。o.driver 坐 0 號座位、
-- o.riders 依序坐後面（getCharacter:1851-1854）；上車的人 getVehicle 回這台。記下呼叫：brakes＝setForceBrake 次數、
-- impulses＝applyImpulseFromHitPlant 的 mul（物件是車自己，:5556-5565）、snaps＝setWorldTransform 次數。
-- 物理不模擬：位置與速度由測試直接設。o.seatDx／seatDy＝座位離車中心多遠；o.engine＝引擎在運轉、starting＝發動中，
-- stops＝熄火次數，keyTaken＝鑰匙被收進誰的背包。
-- 掛鉤走類別方法表（__classmetatables[BaseVehicle.class].__index，MOD 包在那裡）：T.hitches 記原版真的掛上的。
T.nextVehicleId = 0
BaseVehicle = { class = "zombie.vehicles.BaseVehicle" }
-- T.vehicles：編號 → 還在世界上的車；permanentlyRemove 走同一張方法表（BaseVehicle.java:8135-8155），移掉後 getVehicleById 找不到。
T.hitches = {}
T.vehicles = {}
function getVehicleById(id) return T.vehicles[id] end   -- LuaManager.java:10140
local function resetVehicleClass()
    T.hitches, T.vehicles = {}, {}
    __classmetatables = { [BaseVehicle.class] = { __index = {
        addPointConstraint = function(self, player, other, a, b)   -- BaseVehicle.java:10079-10083
            T.hitches[#T.hitches + 1] = { a = self, player = player, b = other, attA = a, attB = b }
        end,
        permanentlyRemove = function(self) T.vehicles[self.id] = nil end,
    } } }
end
resetVehicleClass()
function T.car(o)
    local c = { __class = "BaseVehicle", x = o.x, y = o.y, fx = o.fx or 0, fy = o.fy or 1, len = o.len or 4.5,
        wid = o.wid or 2, vx = o.vx or 0, vy = o.vy or 0, mass = 1000, seats = {}, brakes = 0, impulses = {}, snaps = 0,
        seatDx = o.seatDx or 0, seatDy = o.seatDy or 0, engine = o.engine or false, stops = 0 }
    T.nextVehicleId = T.nextVehicleId + 1
    c.id = T.nextVehicleId
    T.vehicles[c.id] = c
    if o.driver then
        c.seats[0] = o.driver
        o.driver.vehicle = c
    end
    for i, p in ipairs(o.riders or {}) do
        c.seats[i] = p
        p.vehicle = c
    end
    local script = { getExtents = function() return Vector3f.new(c.wid, 1.5, c.len) end,
        getCenterOfMassOffset = function() return Vector3f.new(0, 0, 0) end }
    function c:getScript() return script end
    function c:getId() return self.id end
    function c:getX() return self.x end
    function c:getY() return self.y end
    function c:getWorldPos(lx, _, lz, out)
        return out:set(self.x + lz * self.fx - lx * self.fy, self.y + lz * self.fy + lx * self.fx, 0)
    end
    function c:getLinearVelocity(out) return out:set(self.vx, 0, self.vy) end
    function c:getMaxPassengers() return 4 end
    function c:getCharacter(i) return self.seats[i] end
    function c:isDriver(p) return self.seats[0] == p end
    function c:getSeat(p)
        for i = 0, 3 do if self.seats[i] == p then return i end end
        return -1
    end
    function c:getDriver() return self.seats[0] end
    function c:getPassengerPosition(i, id)
        if i < 0 or i > 3 or id ~= "inside" then return nil end
        return { dx = self.seatDx, dy = self.seatDy }
    end
    function c:getPassengerPositionWorldPos(pos, out) return out:set(self.x + pos.dx, self.y + pos.dy, 0) end
    function c:isEngineRunning() return self.engine end
    function c:isEngineStarted() return self.starting or false end   -- 運轉中不算（VehicleEngine.java:365-370）
    function c:engineDoIdle() self.engine, self.starting, self.stops = false, false, self.stops + 1 end
    function c:shutOff() self:engineDoIdle(); self.keyTaken = self.seats[0] end   -- 駕駛座有人時鑰匙會進他的背包
    function c:leave(p)
        for i = 0, 3 do if self.seats[i] == p then self.seats[i] = nil end end
        p.vehicle = nil
    end
    function c:addPointConstraint(...)
        return __classmetatables[BaseVehicle.class].__index.addPointConstraint(self, ...)
    end
    function c:permanentlyRemove() return __classmetatables[BaseVehicle.class].__index.permanentlyRemove(self) end
    function c:getVehicleTowing() return self.towing end
    function c:getMass() return self.mass end
    function c:getFudgedMass() return self.mass end
    function c:setForceBrake() self.brakes = self.brakes + 1 end
    function c:applyImpulseFromHitPlant(obj, mul)
        assert(obj == self, "applyImpulseFromHitPlant 的物件要是車自己（relPos 0）")
        self.impulses[#self.impulses + 1] = mul
    end
    function c:getWorldTransform(out) out.x, out.y, out.fx, out.fy = self.x, self.y, self.fx, self.fy return out end
    function c:setWorldTransform(t) self.x, self.y, self.fx, self.fy = t.x, t.y, t.fx, t.fy self.snaps = self.snaps + 1 end
    return c
end

-- ===== 陣營（characters/Faction.java，42.21.0）=====
-- 每次 T.faction 都是新物件：同名重建時物件不同（照真的 Faction；VM factionRefs 靠這點判斷同進程重建）
T.factions = {}
function T.faction(name, owner, members)
    local f = { __class = "Faction", name = name, owner = owner, players = T.javaList(members or {}) }
    function f:getName() return self.name end                     -- :273
    function f:setName(n) self.name = n end
    function f:getOwner() return self.owner end                   -- :281
    function f:isOwner(u) return self.owner == u end              -- :150
    function f:isMember(u) return self.players:contains(u) end    -- :154
    function f:getPlayers() return self.players end               -- :241
    -- :285-295：舊領袖不在 players 時才加回並移除新領袖（否則新領袖照樣留在 players）
    function f:setOwner(u)
        if not self:isMember(self.owner) then
            self.players:add(self.owner)
            self.players:remove(u)
        end
        self.owner = u
    end
    T.factions[#T.factions + 1] = f
    return f
end
-- 解散：只從清單移除（FactionDisbandPacket.java:34-41）
function T.disband(f)
    for i, x in ipairs(T.factions) do if x == f then table.remove(T.factions, i) return end end
end
Faction = {
    getFactions = function() return T.javaList(T.factions) end,    -- :33
    getFaction = function(name)                                    -- :140-148 第一個同名
        for _, f in ipairs(T.factions) do if f.name == name then return f end end
        return nil
    end,
    getPlayerFaction = function(user)                              -- :123-138
        for _, f in ipairs(T.factions) do if f:isOwner(user) or f:isMember(user) then return f end end
        return nil
    end,
}

-- ===== 世界：地板與房間 =====
T.floors = {}            -- "x,y" → 地板 sprite 名
T.floorMods = {}         -- "x,y" → 地板物件的 modData（IsoObject:hasModData／getModData）
T.unloaded = {}          -- "x,y"（每一層）或 "x,y,z"（只有那一層）→ true：該格未載入（getGridSquare 回 nil，IsoCell.java:3190-3192）
T.solid = {}             -- "x,y,z" → true：那格可站（IsoGridSquare.TreatAsSolidFloor，IsoGridSquare.java:7704）
function T.floor(x, y, name) T.floors[x .. "," .. y] = name end
function T.fillFloor(x0, y0, w, h, name)
    for x = x0, x0 + w - 1 do for y = y0, y0 + h - 1 do T.floors[x .. "," .. y] = name end end
end
-- 倒土／沙（ISNaturalFloor:create）：地板換成 name，原地板圖塊記在新地板 modData 的 shovelledSprites（ISNaturalFloor.lua:7-13）
function T.pour(x, y, name, original)
    T.floors[x .. "," .. y] = name
    T.floorMods[x .. "," .. y] = { shovelledSprites = { original } }
end
T.squareReads = 0
-- IsoCell.getGridSquare(double, double, double)：PZMath.fastfloor，NaN 當 0（IsoCell.java:3120-3124、PZMath.java:272-275）
local function fastfloor(v)
    if type(v) ~= "number" then return v end
    if v ~= v then return 0 end
    return math.floor(v)
end
function getCell()
    return {
        getGridSquare = function(_, x, y, z)
            T.squareReads = T.squareReads + 1
            x, y, z = fastfloor(x), fastfloor(y), fastfloor(z)
            local key = x .. "," .. y
            if T.unloaded[key] or T.unloaded[key .. "," .. tostring(z or 0)] then return nil end
            local name = T.floors[key]
            return {
                getX = function() return x end,
                getY = function() return y end,
                TreatAsSolidFloor = function() return T.solid[key .. "," .. tostring(z or 0)] == true end,
                getFloor = function()
                    if name == nil then return nil end
                    -- getModData 沒有就建一張（IsoObject.java:1042-1048）
                    return { getSprite = function() return { getName = function() return name end } end,
                        hasModData = function() return T.floorMods[key] ~= nil and next(T.floorMods[key]) ~= nil end,
                        getModData = function()
                            T.floorMods[key] = T.floorMods[key] or {}
                            return T.floorMods[key]
                        end }
                end,
            }
        end,
        getZombieList = function() return T.javaList(T.zombies) end,
    }
end
-- 地面標示的假世界（FloorTint、Ranges、建立面板）：每格一個常駐的地板物件，記住 setHighlightColor 的顏色（"r/g/b"）、
-- 強度與 setHighlighted 的狀態（IsoObject:isHighlighted／setHighlighted／setHighlightColor）。w.reads＝讀格子次數、
-- w.sets＝setHighlightColor 次數；w.unloaded["x,y"]＝true 時那格沒載入；w.air["x,y,z"]＝true 時那格沒有格子（樓上的
-- 空中）、w.nofloor["x,y,z"]＝true 時有格子沒地板；w.buildings["x,y,z"] 有值時那格是房子的一部分
-- （isOutside 回 false）：true＝房間、最高就是這層（一層樓），數字＝房間、那棟最高那層的 z（BuildingDef:getMaxLevel），
-- "roof"＝沒有房間的屋簷下（getBuilding 回 nil）。
-- 疊色：IsoSprite.new():RenderGhostTileColor 記進 w.ghost（"x,y,z" → { color="r/g/b", a }），
-- w.overlay(z) 觸發一次 RenderOpaqueObjectsInWorld(0) 回那一層疊的格子與顏色、透明度；w.ghostCalls＝畫了幾格。
-- 假鏡頭：1280×720 的畫面以 0 號玩家為中心、一格 w.px 畫素（FloorTint.window 用四個螢幕角算看得到的範圍：
-- x ±1280/2/w.px、y ±720/2/w.px）。換掉 getCell、getCore、screenToIsoX/Y、IsoSprite，w.restore() 還原
function T.tintWorld()
    local w = { floors = {}, reads = 0, sets = 0, unloaded = {}, air = {}, nofloor = {}, buildings = {}, ghost = {},
        ghostCalls = 0, textures = {} }
    -- 疊色的貼圖物件與「被房子擋住」的快取跟著假世界走：換一個假世界就重來
    local FT = MinidoracatSafehouse and MinidoracatSafehouse.FloorTint
    if FT then FT.sprite, FT.occ, FT.occN = nil, {}, 0 end
    function w.floorAt(x, y, z)
        local k = x .. "," .. y .. "," .. z
        local f = w.floors[k]
        if f == nil then
            f = { x = x, y = y, z = z, on = false }
            function f:isHighlighted() return self.on end
            function f:setHighlighted(pn, on) self.on = on end
            function f:setHighlightColor(pn, r, g, b, a)
                w.sets = w.sets + 1
                self.color = r .. "/" .. g .. "/" .. b
                self.alpha = a
            end
            w.floors[k] = f
        end
        return f
    end
    -- z 這層染著的格子："x,y" → true、"x,y" → "r/g/b"、"x,y" → a
    function w.lit(z)
        local cells, colors, alphas = {}, {}, {}
        for _, f in pairs(w.floors) do
            if f.on and f.z == z then
                local k = f.x .. "," .. f.y
                cells[k], colors[k], alphas[k] = true, f.color, f.alpha
            end
        end
        return cells, colors, alphas
    end
    -- 畫一幀疊色，回 z 這層疊的格子（同 lit 的格式）
    function w.overlay(z)
        w.ghost = {}
        T.fire("RenderOpaqueObjectsInWorld", 0, 0, 0, 0, nil)
        local cells, colors, alphas = {}, {}, {}
        for k, g in pairs(w.ghost) do
            local x, y, gz = string.match(k, "^(-?%d+),(-?%d+),(-?%d+)$")
            if tonumber(gz) == z then
                local kk = x .. "," .. y
                cells[kk], colors[kk], alphas[kk] = true, g.color, g.a
            end
        end
        return cells, colors, alphas
    end
    local real = { getCell = getCell, getCore = getCore, sx = screenToIsoX, sy = screenToIsoY, IsoSprite = IsoSprite }
    getCell = function()
        return { getGridSquare = function(_, x, y, z)
            w.reads = w.reads + 1
            if w.unloaded[x .. "," .. y] then return nil end
            local k = x .. "," .. y .. "," .. z
            if w.air[k] then return nil end
            local f = not w.nofloor[k] and w.floorAt(x, y, z) or nil
            local b = w.buildings[k]
            local top = b == true and z or b
            local inside = b ~= nil and b ~= "roof"
                and { getDef = function() return { getMaxLevel = function() return top end } end } or nil
            return { getFloor = function() return f end, getBuilding = function() return inside end,
                isOutside = function() return b == nil end }
        end }
    end
    w.px = 8
    local core = { getScreenWidth = function() return 1280 end, getScreenHeight = function() return 720 end }
    getCore = function() return core end   -- 引擎的 getCore() 回同一個物件，每幀呼叫不配置
    screenToIsoX = function(pn, sx) return getSpecificPlayer(pn):getX() + (sx - 640) / w.px end
    screenToIsoY = function(pn, _, sy) return getSpecificPlayer(pn):getY() + (sy - 360) / w.px end
    IsoSprite = { new = function()
        local s = {}
        function s:LoadSingleTexture(path) w.textures[#w.textures + 1] = path end
        function s:RenderGhostTileColor(x, y, z, r, g, b, a)
            w.ghostCalls = w.ghostCalls + 1
            w.ghost[x .. "," .. y .. "," .. z] = { color = r .. "/" .. g .. "/" .. b, a = a }
        end
        return s
    end }
    function w.restore()
        getCell, getCore, screenToIsoX, screenToIsoY = real.getCell, real.getCore, real.sx, real.sy
        IsoSprite = real.IsoSprite
    end
    return w
end
-- RoomDef／BuildingDef（RoomDef.java:207-217、BuildingDef.java:98-100,186-204）
T.rooms = {}
function T.building(x, y, w, h, roomNames)
    local b = { __class = "BuildingDef", x = x, y = y, w = w, h = h, rooms = {} }
    function b:getX() return self.x end
    function b:getY() return self.y end
    function b:getW() return self.w end
    function b:getH() return self.h end
    function b:getRooms() return T.javaList(self.rooms) end
    for _, name in ipairs(roomNames or { "bedroom" }) do
        local r = { __class = "RoomDef", name = name, z = 0, building = b, x = x, y = y, w = w, h = h }
        function r:getName() return self.name end
        function r:getZ() return self.z end
        function r:getBuilding() return self.building end
        function r:getX() return self.x end
        function r:getY() return self.y end
        function r:getW() return self.w end
        function r:getH() return self.h end
        -- RoomDef.java:83-91（半開）、355-357（不分大小寫比 "emptyoutside"）、474-476（玩家圍出來的房間）
        function r:contains(px, py) return px >= self.x and py >= self.y and px < self.x + self.w and py < self.y + self.h end
        function r:isEmptyOutside() return string.lower(self.name) == "emptyoutside" end
        function r:isUserDefined() return self.userDefined == true end
        -- RoomDef.java:225（RoomRect getX/getY/getW/getH :523-545）；r.rects 可覆寫成多塊，預設一塊＝房間本身
        function r:getRects()
            local out = {}
            for i, q in ipairs(self.rects or { { x = self.x, y = self.y, w = self.w, h = self.h } }) do
                out[i] = { getX = function() return q.x end, getY = function() return q.y end,
                    getW = function() return q.w end, getH = function() return q.h end }
            end
            return T.javaList(out)
        end
        b.rooms[#b.rooms + 1] = r
        T.rooms[#T.rooms + 1] = r
    end
    return b
end
function getWorld()
    return {
        getMetaGrid = function()
            return {
                -- IsoMetaGrid.java:430-441：回所有樓層、與矩形相交的房間
                getRoomsIntersecting = function(_, x, y, w, h, list)
                    for _, r in ipairs(T.rooms) do
                        if r.x < x + w and x < r.x + r.w and r.y < y + h and y < r.y + r.h then list:add(r) end
                    end
                    return list
                end,
                -- IsoMetaGrid.java:1369 → IsoMetaChunk：getRoomsIntersecting(:346-359，所有樓層）、getEmptyOutsideAt(:301-310）。
                -- 假的整張地圖當一個 chunk（Spawns.buildingOf 只查 1×1）
                getChunkDataFromTile = function(_, tx, ty)
                    T.chunkReads = (T.chunkReads or 0) + 1
                    return {
                        -- RoomDef.intersects 逐塊比（RoomDef.java:94-103）：L 形房間缺角的格子不算在房間裡
                        getRoomsIntersecting = function(_, x, y, w, h, list)
                            for _, r in ipairs(T.rooms) do
                                for _, q in ipairs(r.rects or { r }) do
                                    if q.x < x + w and x < q.x + q.w and q.y < y + h and y < q.y + q.h then
                                        list:add(r)
                                        break
                                    end
                                end
                            end
                        end,
                        getEmptyOutsideAt = function(_, x, y, z)
                            for _, r in ipairs(T.rooms) do
                                if r:isEmptyOutside() and r.z == z and r:contains(x, y) then return r end
                            end
                            return nil
                        end,
                    }
                end,
            }
        end,
        -- IsoWorld.java:3220（Core.gameSaveWorld；專用伺服器＝伺服器名）
        getWorld = function() return "servertest" end,
    }
end

-- ===== 亂數 =====
T.randQueue = {}
function ZombRand(n)
    local v = table.remove(T.randQueue, 1)
    if v == nil then return 0 end
    return v % n
end

-- ===== 原版 timed action 與伺服器處理器（Permissions 包裝的對象；每次開機重建，包裝不會疊加）=====
-- 原函式被呼叫就在 T.ran["類別.函式"] 加一；實例用 T.action(類別名, 欄位)，metatable 就是類別（ISBaseTimedAction.lua:173-176）。
T.TIMED_ACTIONS = { "ISToggleLightAction", "ISLightActions", "ISToggleStoveAction", "ISRadioAction", "ISPlugGenerator",
    "ISActivateGenerator",
    "ISAddFuel", "ISFixGenerator", "ISTakeGenerator",
    "ISFluidTransferAction", "ISMoveablesAction", "ISDestroyStuffAction", "ISDismantleAction", "ISBarricadeAction",
    "ISUnbarricadeAction", "ISPlowAction", "ISSeedActionNew", "ISHarvestPlantAction", "ISCurePlantAction",
    "ISWaterPlantAction", "ISShovelAction", "ISFertilizeAction", "ISScything", "ISTakeWaterAction", "ISShovelGround" }
T.ran = {}
local function ran(key) T.ran[key] = (T.ran[key] or 0) + 1 end
function T.resetTimedActions()
    T.ran = {}
    for _, name in ipairs(T.TIMED_ACTIONS) do
        local cls = { Type = name }
        cls.__index = cls
        cls.complete = function() ran(name .. ".complete"); return true end
        _G[name] = cls
    end
    -- 鏟土：T.onShovel(self) 換掉原版 shovelGround 對世界的改動（同 T.onBuild）
    ISShovelGround.complete = function(self)
        ran("ISShovelGround.complete"); if T.onShovel then T.onShovel(self) end; return true
    end
    -- 取水：serverStart 排 takeFluid，animEvent 以 updateUse 分段把水轉進 item（ISTakeWaterAction.lua:31-48, 151-161），
    -- complete 補到滿（:130-133）；item.water 是已轉入的量
    local W = ISTakeWaterAction
    W.serverStart = function(self) ran("ISTakeWaterAction.serverStart"); self:updateUse(0.5) end
    W.updateUse = function(self, delta)
        if self.item then self.item.water = math.max(self.item.water or 0, self.waterUnit * delta) end
    end
    W.complete = function(self) ran("ISTakeWaterAction.complete"); self:updateUse(1); return true end
    -- 撬棍（42.22）：伺服器 animEvent 收到 ForceOpenAttempt 就呼叫 attempt，回 "success" 時 forceOpen＋sync（ISForceOpen.lua:48-103）
    ISForceOpen = { Type = "ISForceOpen" }
    ISForceOpen.__index = ISForceOpen
    ISForceOpen.attempt = function() ran("ISForceOpen.attempt"); return "success" end
    -- 作物：getLuaObjectOnSquare（割草，ISScything.lua:80）查 T.plants["x,y"]（欄位 state）。getLuaObjectAt（作物動作與農務指令）
    -- 只模擬這幾種 Java int 參數的收法：Lua 數字往 0 截斷、NaN 是 0（不模擬超出 int 範圍的夾值）；T.boxed(n) 代表巢狀表裡的
    -- java.lang.Integer（Lua 看不是數字、Java 照收）；nil 回 nil（Java 呼叫失敗只記錄，MethodCaller.java:34-43）；其他型別丟錯
    -- （轉不成 int，LuaJavaInvoker.java:75-89）。每個座標有一株、重複查回同一個物件：globalObject 是查表的位置，
    -- x, y, z 是可以被改掉的 Lua 欄位（SGlobalObject.lua:70-77）。T.noPlant＝true 時回 nil
    T.plants, T.noPlant, T.plantObjs = {}, false, {}
    local function jint(v)
        if type(v) == "table" and v.__boxed ~= nil then return v.__boxed end
        if type(v) ~= "number" then error("expected argument of type int, got " .. type(v)) end
        if v ~= v then return 0 end
        return v >= 0 and math.floor(v) or math.ceil(v)
    end
    SFarmingSystem = { instance = {
        getLuaObjectOnSquare = function(_, sq) return T.plants[sq:getX() .. "," .. sq:getY()] end,
        getLuaObjectAt = function(_, x, y, z)
            if x == nil or y == nil or z == nil or T.noPlant then return nil end
            x, y, z = jint(x), jint(y), jint(z)
            local key = x .. "," .. y .. "," .. z
            local plant = T.plantObjs[key]
            if plant == nil then
                plant = { x = x, y = y, z = z,
                    globalObject = { getX = function() return x end, getY = function() return y end } }
                T.plantObjs[key] = plant
            end
            return plant
        end,
    } }
    -- T.onBuild(character, args)：測試換掉原版 create 對世界的改動（例如換掉地板）；它的回傳值當原函式的回傳值
    Actions = { build = function(c, a) ran("Actions.build"); if T.onBuild then return T.onBuild(c, a) end end }  -- ActionManager.lua:26
    SFarmingSystemCommands = {}                                               -- farmingCommands.lua:141
    for _, name in ipairs({ "seed", "plow", "harvest", "water", "destroy", "cheat" }) do
        SFarmingSystemCommands[name] = function() ran("farm." .. name) end
    end
    -- 大鎚、拆除會一起拆的物件（ISBuildUtil.lua:495-590）：預設沒有；測試改 T.group[函式名] = function(obj) return {…} end。
    -- 補進現有的 buildUtil（其他測試自己放了別的欄位）
    T.group = {}
    buildUtil = buildUtil or {}
    for _, name in ipairs({ "getStairObjects", "getDoubleDoorObjects", "getGarageDoorObjects", "getGraveObjects" }) do
        buildUtil[name] = function(obj, ...) return T.group[name] and T.group[name](obj, ...) or {} end
    end
end
function T.boxed(n) return { __boxed = n } end
-- 全域 getSquare（LuaManager.java:7247-7249）：同 getCell():getGridSquare
function getSquare(x, y, z) return getCell():getGridSquare(x, y, z) end
function T.action(className, fields)
    return setmetatable(fields or {}, _G[className])
end
-- 世界格子與物件（instanceof 以 __class／__is 判斷，不模擬 Java 繼承）
function T.gridSquare(x, y, z)
    return { __class = "IsoGridSquare", getX = function() return x end, getY = function() return y end,
        getZ = function() return z or 0 end }
end
-- flags＝圖塊屬性名的清單（PropertyContainer.has）
function T.props(flags)
    local set = {}
    for _, f in ipairs(flags or {}) do set[f] = true end
    return { has = function(_, f) return set[f] == true end }
end
-- 物件的欄位（測試直接改）：tileType＝圖塊型別（IsoObject:getType）、sprite（getSprite；多格家具用 T.gridSprite）、
-- spriteConfig（getSpriteConfig；多格 entity 用 T.multiConfig）
function T.worldObject(x, y, z, flags)
    local sq, props = T.gridSquare(x, y, z), T.props(flags)
    local o = { __class = "IsoObject", getSquare = function() return sq end, getProperties = function() return props end }
    o.getType = function() return o.tileType end
    o.getSprite = function() return o.sprite end
    o.getSpriteConfig = function() return o.spriteConfig end
    return o
end
-- 多格家具的一塊：sprite grid 寬 w、高 h，這一塊在 (px, py)（IsoSpriteGrid.getSpriteGridPosX／Y(sprite)：傳進來的不是這一塊
-- 回 -1，IsoSpriteGrid.java:63-80；getWidth／getHeight）；pieces["gx,gy"]＝那一格的 sprite（IsoSpriteGrid.getSprite(x, y)），沒給回 nil
function T.gridSprite(w, h, px, py, pieces)
    local sprite = {}
    local grid = { getSpriteGridPosX = function(_, s) return s == sprite and px or -1 end,
        getSpriteGridPosY = function(_, s) return s == sprite and py or -1 end,
        getWidth = function() return w end, getHeight = function() return h end,
        getSprite = function(_, gx, gy) return pieces and pieces[gx .. "," .. gy] or nil end }
    sprite.getSpriteGrid = function() return grid end
    return sprite
end
-- 多格 entity 的 SpriteConfig：getAllMultiSquareObjects 把每一塊加進清單（SpriteConfig.java:169-181）
function T.multiConfig(parts)
    return { isValidMultiSquare = function() return true end,
        getAllMultiSquareObjects = function(_, list)
            for _, p in ipairs(parts) do list:add(p) end
            return true
        end }
end
-- 門、窗、窗框（cls＝IsoDoor／IsoWindow／IsoWindowFrame；門窗也是 IForceablePortal）：在所在格的北邊（north）或西邊
function T.edgeObject(cls, x, y, north)
    local o = T.worldObject(x, y)
    o.__class, o.__is = cls, { IsoObject = true, IForceablePortal = cls ~= "IsoWindowFrame" }
    o.getNorth = function() return north end
    return o
end

-- ===== 載入 MOD =====
local loaded = {}
function require(name)
    if loaded[name] then return true end
    for _, dir in ipairs({ "shared", "server", "client" }) do
        local path = T.MEDIA .. "/" .. dir .. "/" .. name .. ".lua"
        local chunk = loadfile(path)
        if chunk then
            loaded[name] = true
            chunk()
            return true
        end
    end
    error("require 找不到: " .. name)
end

T.MODULES = dofile("scripts/harness/modules.lua")

local function loadModules(dirs)
    for _, entry in ipairs(T.MODULES) do
        if dirs[entry.dir] then
            local path = T.MEDIA .. "/" .. entry.dir .. "/" .. entry.name .. ".lua"
            local f = io.open(path, "r")
            if f then
                f:close()
                require(entry.name)
            end
        end
    end
end

local function resetWorld(opts)
    opts = opts or {}
    T.handlers = {}
    T.houses = opts.keepHouses and T.houses or {}
    -- 重開時 SafeHouse.load 會把 owner 也放進 players（建構子 :586，load 沒有 setOwner；計畫 §2.1）
    if opts.keepHouses then
        for _, hs in ipairs(T.houses) do hs:addPlayer(hs.owner) end
    end
    T.online, T.outbox, T.broadcasts, T.syncs, T.teleports, T.clientSent = {}, {}, {}, {}, {}, {}
    T.netUp, T.netEarly = false, {}
    T.itemSyncs = {}
    T.logs, T.prints = {}, {}
    T.serverOptions = {}
    for k, v in pairs(T.DEFAULT_OPTIONS) do T.serverOptions[k] = v end
    if not opts.keepGmd then T.gmd = {} end
    if not opts.keepFiles then T.files = {} end
    T.unreadable, T.readFails = {}, {}
    T.failWrites, T.failRemove, T.failAdd, T.noLocation, T.failHouseRemove = false, false, false, false, false
    T.silentWrites = false
    T.floors, T.floorMods, T.unloaded, T.rooms, T.solid = {}, {}, {}, {}, {}
    T.onBuild, T.onShovel = nil, nil
    T.randQueue = {}
    T.factions = {}
    T.steam = opts.steam or false
    T.activeMods = opts.mods or { "MinidoracatSafehouseFor42" }
    T.squareReads = 0
    T.nextOnlineId = 0
    T.zombies, T.zombieSeq = {}, 0
    resetVehicleClass()
    MinidoracatMiniMapResourceAPI = nil
    MinidoracatEconomy = nil   -- 假 Economy 由 T.economy 在 beforeStart 裝上
    MinidoracatSafehouse = nil
    MSH_Recipe = nil
    T.resetTimedActions()
    for k in pairs(loaded) do loaded[k] = nil end
end

-- 伺服器開機：載入 shared＋server、填沙盒、OnInitGlobalModData → OnLoadedMapZones（§6 開服時序）。
-- opts.keepGmd／keepFiles／keepHouses：模擬重開（存檔留著、Lua 狀態重建）；opts.sandbox：開機前覆寫的沙盒值；
-- opts.beforeStart(T)：在 OnLoadedMapZones 之前執行（例如擺好原生安全屋）；opts.noStart：只載入不開服。
function T.boot(opts)
    opts = opts or {}
    resetWorld(opts)
    T.mode = "server"
    loadModules({ shared = true, server = true })
    T.resetSandbox()
    for k, v in pairs(opts.sandbox or {}) do SandboxVars.MinidoracatSafehouse[k] = v end
    if opts.beforeStart then opts.beforeStart(T) end
    if not opts.noStart then
        T.fire("OnInitGlobalModData", false)
        T.fire("OnLoadedMapZones")
        T.fire("OnServerStarted")
    end
    return MinidoracatSafehouse
end

-- 客戶端開機：載入 shared＋client（獨立的一份全域，和伺服器不同程序）
function T.bootClient(opts)
    opts = opts or {}
    resetWorld(opts)
    T.mode = "client"
    loadModules({ shared = true, client = true })
    T.resetSandbox()
    return MinidoracatSafehouse
end

function T.tick(n)
    for _ = 1, n or 1 do
        T.advance(100)
        T.fire("OnTick")
    end
end

-- ===== 指令 =====
T.reqSeq = 0
function T.newRequestId()
    T.reqSeq = T.reqSeq + 1
    return string.format("req-%08d", T.reqSeq)
end

-- 送一個指令並回傳這次的 result；mutation 自動補 requestId（requestId=false 表示不帶）
function T.cmd(player, command, args, requestId)
    args = args or {}
    if args.protocol == nil then args.protocol = MinidoracatSafehouse.PROTOCOL end
    if requestId == nil then
        local spec = MinidoracatSafehouse.Srv.commands[command]
        if spec == nil or spec.kind == "mutation" then args.requestId = T.newRequestId() end
    elseif requestId ~= false then
        args.requestId = requestId
    end
    T.advance(300)
    local box = T.outbox[player.name] or {}
    T.outbox[player.name] = box
    local before = #box
    T.fire("OnClientCommand", MinidoracatSafehouse.MODULE, command, player, args)
    for i = #box, before + 1, -1 do
        if box[i].command == "result" then return box[i].args end
    end
    return nil
end

function T.lastOf(player, command)
    local box = T.outbox[player.name] or {}
    for i = #box, 1, -1 do
        if box[i].command == command then return box[i].args end
    end
    return nil
end

function T.broadcastsOf(command)
    local out = {}
    for _, b in ipairs(T.broadcasts) do if b.command == command then out[#out + 1] = b.args end end
    return out
end

-- 找 owner 是某個字串的原生安全屋
function T.houseOf(owner)
    for _, hs in ipairs(T.houses) do if hs.owner == owner then return hs end end
    return nil
end

-- ===== 假 Economy 權益 facade（MinidoracatEconomy.v1，只做 Safehouse 用到的方法；形狀照 local economy-api 摘要：
-- registerSource ECI:174-212、registerProduct ECP:180-224、getEntitlement ECE:688-763、setPlan／getPlan ECP:253）=====
-- opts：revision（預設 4）、caps（整份覆寫能力表）、failSource（registerSource 丟錯）、failRegister（registerProduct 回 ok=false）、
--       keep（沿用上一個假 Economy 的方案與權益：模擬重開）。回傳狀態表 e：products、plans、ents、listeners、failRead、setPlans
T.econ = nil
local PLAN_ORDER = { "permanentEnabled", "permanentCurrency", "permanentPrice", "permanentLimit", "rentalEnabled",
    "rentalCurrency", "rentalPrice", "rentalLimit", "rentalDays", "graceHours", "reminderHours", "autoRenewAllowed" }
local PLAN_RULES = {
    permanentEnabled = "bool", permanentCurrency = "cur", permanentPrice = { 1, 1e9 }, permanentLimit = { 0, 1000 },
    rentalEnabled = "bool", rentalCurrency = "cur", rentalPrice = { 1, 1e9 }, rentalLimit = { 1, 1000 },
    rentalDays = { 1, 365 }, graceHours = { 0, 168 }, reminderHours = { 0, 168 }, autoRenewAllowed = "bool",
}
local ECON_CURRENCIES = { survivor = {}, gold = {} }
local function shallow(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end
local function planError(values)
    for k in pairs(values) do if PLAN_RULES[k] == nil then return "unknown_fields", k end end
    for _, k in ipairs(PLAN_ORDER) do
        local rule, v = PLAN_RULES[k], values[k]
        local ok
        if rule == "bool" then ok = type(v) == "boolean"
        elseif rule == "cur" then ok = ECON_CURRENCIES[v] ~= nil
        else ok = type(v) == "number" and v == math.floor(v) and v >= rule[1] and v <= rule[2] end
        if not ok then return "invalid_plan", k end
    end
    return nil
end
function T.economy(opts)
    opts = opts or {}
    local old = opts.keep and T.econ or nil
    local e = { products = {}, plans = old and old.plans or {}, ents = old and old.ents or {}, listeners = {},
        failRead = {}, setPlans = {}, source = nil }
    T.econ = e
    local h = {}
    function h.registerProduct(spec)
        if opts.failRegister == true or opts.failRegister == spec.id then return { ok = false, error = "invalid_args", field = "instant" } end
        e.products[spec.id] = spec
        if e.plans[spec.id] == nil then
            e.plans[spec.id] = { values = shallow(spec.defaults), revision = 1,
                lastChange = { actor = "source", origin = "defaults", at = T.now, revision = 1 } }
        end
        return { ok = true, product = { sourceMod = e.source.modId, id = spec.id, nameKey = spec.nameKey } }
    end
    -- 權益快照（ECE:688-763）；onEntitlementChanged 也帶同一形狀（ECE:775-779），那份不會讀失敗，所以 failRead 只管 getEntitlement
    function e.snapshot(user, product)
        local pl = e.plans[product]
        local ent = e.ents[user .. "|" .. product] or { permanent = 0, rental = 0, usable = 0, rentals = {}, state = "none" }
        return { ok = true, productId = product, plan = pl and shallow(pl.values), entitlement = ent }
    end
    function h.getEntitlement(user, product)
        if e.failRead[user] then return { ok = false, error = "exception" } end
        return e.snapshot(user, product)
    end
    function h.getPlan(product)
        local pl = e.plans[product]
        if pl == nil then return { ok = false, error = "unknown_product" } end
        local plan = shallow(pl.values)
        plan.revision = pl.revision
        return { ok = true, plan = plan, lastChange = shallow(pl.lastChange) }
    end
    function h.setPlan(product, values, o)
        e.setPlans[#e.setPlans + 1] = { product = product, values = values, opts = o }
        local pl = e.plans[product]
        if pl == nil then return { ok = false, error = "unknown_product" } end
        local err, field = planError(values)
        if err then return { ok = false, error = err, field = field } end
        local changed = {}
        for _, k in ipairs(PLAN_ORDER) do if values[k] ~= pl.values[k] then changed[#changed + 1] = k end end
        if #changed == 0 then return { ok = true, updated = false, revision = pl.revision, changed = {} } end
        if o and o.expectedRevision ~= nil and o.expectedRevision ~= pl.revision then
            return { ok = false, error = "stale_revision" }
        end
        pl.values = shallow(values)
        pl.revision = pl.revision + 1
        pl.lastChange = { actor = o and o.actor, origin = o and o.origin, at = T.now, reason = o and o.reason,
            revision = pl.revision }
        return { ok = true, updated = true, revision = pl.revision, changed = changed }
    end
    function h.setPlanSource() return { ok = true } end
    function h.onEntitlementChanged(fn) e.listeners[fn] = true end
    MinidoracatEconomy = {
        CURRENCIES = ECON_CURRENCIES,
        v1 = {
            API_MAJOR = 1,
            API_REVISION = opts.revision or 4,
            CAPABILITIES = opts.caps or { loginNameOnly = true, entitlements = true, subscriptions = true, rentals = true, setPlan = true, freeze = true },
            registerSource = function(spec)
                if opts.failSource then error("registerSource boom") end
                e.source = spec
                return h
            end,
            -- ECIntegration.lua:451-454：照 Economy 的排序回 { id, enabled, ... }；資料還沒載入時回空表。
            -- 測試可設 e.currencyList（"error"＝丟錯）
            currencies = function()
                if e.currencyList == "error" then error("currencies boom") end
                return e.currencyList or { { id = "survivor", enabled = true }, { id = "gold", enabled = true } }
            end,
        },
    }
    return e
end

-- 設定一位玩家某級的權益並通知監聽者（Economy 在 commit 後才通知）。
-- leases = { { id, quantity, state, graceUntil? } }；usable＝permanent＋active／grace 租約（ECE:707）
function T.econSet(user, tier, permanent, leases)
    local e = T.econ
    local rental = 0
    for _, x in ipairs(leases or {}) do
        if x.state == "active" or x.state == "grace" then rental = rental + x.quantity end
    end
    local product = "tier" .. tier
    e.ents[user .. "|" .. product] = { permanent = permanent or 0, rental = rental, usable = (permanent or 0) + rental,
        rentals = leases or {}, state = "active" }
    for fn in pairs(e.listeners) do fn(user, product, e.snapshot(user, product)) end
end

-- 保險（insure<N>）：rentalLimit 1，最多一張租約 { id, quantity = 1, state, paidUntil }；leases＝nil 表示沒有租約（到期移除或退款）
function T.econInsure(user, tier, leases)
    local e = T.econ
    local rental = 0
    for _, x in ipairs(leases or {}) do
        if x.state == "active" or x.state == "grace" then rental = rental + x.quantity end
    end
    local product = "insure" .. tier
    e.ents[user .. "|" .. product] = { permanent = 0, rental = rental, usable = rental, rentals = leases or {},
        state = rental > 0 and "active" or "none" }
    for fn in pairs(e.listeners) do fn(user, product, e.snapshot(user, product)) end
end

-- 名單上的人站進某塊：引擎約每 20 秒把那塊的 lastVisited 設成當下（IsoPlayer.java:2177-2185）
function T.visit(hs) hs.lastVisited = T.now end

-- 殭屍（IsoZombie）：只做 Zombies.lua／ZombieSync.lua 用到的方法，建立時放進 getCell():getZombieList()。
-- x＝nil 表示 getSquare() 回 nil；o.reanimated＝isReanimatedPlayer；o.id＝指定 onlineID（-1＝建立失敗、回到物件池）。
-- o.x／o.y＝實際座標（預設在所在格中央；伺服器上有 owner 的殭屍，所在格可能不是實際位置）；o.dead＝isDead。
-- removed／unsquared／unregistered 記下 removeFromWorld、removeFromSquare、getEmitter():unregister 的次數。
-- removeFromWorld 從清單拿掉；伺服器上同時把 onlineID 清成 -1（IsoZombie.java:4313-4352）
function T.zombie(x, y, o)
    o = o or {}
    T.zombieSeq = T.zombieSeq + 1
    local z = { removed = 0, unsquared = 0, unregistered = 0, reanimated = o.reanimated or false,
        id = o.id or T.zombieSeq, x = o.x or (x or 0) + 0.5, y = o.y or (y or 0) + 0.5, dead = o.dead or false }
    local sq = x ~= nil and T.gridSquare(x, y, 0) or nil
    local emitter = { unregister = function() z.unregistered = z.unregistered + 1 end }
    function z:getSquare() return sq end
    function z:getOnlineID() return self.id end
    function z:getEmitter() return emitter end
    function z:isReanimatedPlayer() return self.reanimated end
    function z:getX() return self.x end
    function z:getY() return self.y end
    function z:isDead() return self.dead end
    function z:removeFromWorld()
        self.removed = self.removed + 1
        for i = #T.zombies, 1, -1 do
            if T.zombies[i] == self then table.remove(T.zombies, i) end
        end
        if T.mode == "server" then self.id = -1 end
    end
    function z:removeFromSquare() self.unsquared = self.unsquared + 1 end
    T.zombies[#T.zombies + 1] = z
    return z
end

return T
