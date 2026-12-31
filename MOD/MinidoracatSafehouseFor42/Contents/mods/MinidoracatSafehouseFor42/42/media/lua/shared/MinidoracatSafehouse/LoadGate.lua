-- MinidoracatSafehouse/LoadGate.lua：伺服器收到的每個指令先經過 Vehicles.lua 的 G.onCommand，再到各 MOD 的處理器。
-- 放在 shared：專用伺服器先跑完全部 shared 才跑 server（GameServer.java:1476-1478），同一事件照註冊順序呼叫、
-- 共用同一張 args（Event.java:52-63），所以一定排在 server 檔的處理器前面。

if not isServer() then return end

require "MinidoracatSafehouse/Contract"

local MSH = MinidoracatSafehouse
if MSH.loadGate then return end   -- /reloadlua 不重複註冊
MSH.loadGate = true

Events.OnClientCommand.Add(function(module, command, player, args)
    MSH.Vehicles.onCommand(module, command, player, args)   -- server 檔比本檔晚載入，收到指令時才取
end)
