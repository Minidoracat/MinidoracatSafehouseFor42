-- 伺服器只認主玩家物件第一次出現的原登入名。離線名冊供分享選人，不是授權依據。
if isClient() then return end

require "MinidoracatSafehouse/Contract"
require "MinidoracatSafehouse/Audit"
require "MinidoracatSafehouse/Registry"
require "MinidoracatSafehouse/Health"

local MSH = MinidoracatSafehouse
local I = MSH.Identity or {}
MSH.Identity = I

I.SCAN_MS = 1000
I.observed = I.observed or {}

local function primary(player)
    -- IsoAnimal 也是 IsoPlayer（42.23 IsoAnimal.java:121）。
    return player ~= nil and instanceof(player, "IsoPlayer") and not instanceof(player, "IsoAnimal")
        and player:getPlayerNum() == 0
end

-- getUsername() 不取角色名或偽裝名（IsoPlayer.java:6427）。改回原名也不解鎖同一物件。
local function observe(player, name)
    local original = I.observed[player]
    if original == nil then
        if type(name) == "string" and string.find(name, "%S") and not MSH.hasControl(name)
            and string.sub(name, 1, #MSH.SERVICE_PREFIX) ~= MSH.SERVICE_PREFIX then
            I.observed[player] = name
            return name
        end
    elseif original == name and original ~= false then
        return name
    end
    I.observed[player] = false
    return nil
end

function I.principal(player)
    if not primary(player) then return nil end
    return observe(player, player:getUsername())
end

-- 只用於 log 與節流鍵，不是身分
function I.claimedName(player)
    local ok, name = pcall(function() return player:getUsername() end)
    if ok and type(name) == "string" then return name end
    return "?"
end

-- Kahlua 的表會持有玩家物件；每輪只保留在線者，不按座位或帳號搬移觀察結果。
function I.tick(now)
    if not MSH.Srv.netUp or (I.lastScan and now - I.lastScan < I.SCAN_MS) then return end
    I.lastScan = now
    local online, hostile = {}, {}
    local list = getOnlinePlayers()
    local R = MSH.Registry
    for i = 0, list:size() - 1 do
        local player = list:get(i)
        if primary(player) then
            local raw = player:getUsername()
            local name = observe(player, raw)
            online[player] = I.observed[player]
            if not MSH.validUsername(raw) or string.sub(raw, 1, #MSH.SERVICE_PREFIX) == MSH.SERVICE_PREFIX then
                hostile[#hostile + 1] = MSH.logSafe(raw)
            elseif name and not R.knownNames[name] and not player:isDead() and not R.privateUnreadable and R.ready()
                and (not I.retryAt or now >= I.retryAt) then
                if not R.remember(name) then
                    I.retryAt = now + 60000
                    MSH.Audit.write("ROSTER_WRITE_FAILED", { actor = name })
                end
            end
        end
    end
    I.observed = online
    MSH.Health.setHostile(hostile, now)
end
