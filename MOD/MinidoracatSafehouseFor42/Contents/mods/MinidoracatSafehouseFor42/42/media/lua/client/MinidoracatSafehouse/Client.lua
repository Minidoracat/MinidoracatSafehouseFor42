-- MinidoracatSafehouse/Client.lua：客戶端共用核心（M3）。各視窗只透過這裡跟伺服器說話：
--   UI 框架偵測與主題（含 warning 色票退路）、指令送收（一律帶 requestId，照 requestId 配對結果；10 秒沒回覆＝
--   result-pending，可用同一 requestId 重送，伺服器以結果快取回原結果，計畫 §4.3、§10.4）、結果碼的「原因＋動作」文字、
--   自己的安全屋清單快取（manager 投影 list，§6.4）與本地格子的權限位元查詢（客戶端藏選單用，§6.6）。
-- 查詢也帶 requestId：伺服器對冷卻中的請求直接丟、不回覆（Server.lua coolingDown），沒有 requestId 時只能照順序配對，
--   一丟就全部錯位。
-- 出處：反編譯 D:/github/pz-decompiled-reference/snapshots/42.22.2-20261109/pz/zombie/（LuaManager.java＝Lua/LuaManager.java）。

if not isClient() then return end

require "MinidoracatSafehouse/Contract"
require "MinidoracatSafehouse/Settings"

local MSH = MinidoracatSafehouse
local first = MSH.Client == nil
local C = MSH.Client or {}
MSH.Client = C

C.MIN_REV = 16                 -- 計畫 §10.1：ScrollPanel、Text.wrap、Focus、Table、FilterBar、Dock 都在 rev 16 以內
C.TIMEOUT_MS = 10000           -- 送出 10 秒沒有結果（§10.4 result-pending）
C.EXPIRE_MS = 70000            -- 伺服器結果快取 60 秒（LIMIT.CACHE_TTL_MS）＋餘裕；過了就不再等這筆
C.pending = C.pending or {}    -- requestId → { command, args, sentAt, retriedAt, cb, mutation, notified }
C.seq = C.seq or 0
C.listeners = C.listeners or {}
C.claims = C.claims or { mine = {}, shared = {}, byId = {}, at = nil }
C.zones = C.zones or { list = nil, rev = -1 }   -- 禁建區（地面範圍的 zones 類）：list＝nil 是還沒拿到

-- ===== UI 框架（../MinidoracatUIFor42/AGENTS.md「下游 consumer」；docs/ARCHITECTURE.md §2）=====
-- 讀全域、檢查 API_MAJOR 與版本、逐個檢查 capability；不合回 nil，呼叫端退最小直角 fallback（AGENTS.md 鐵則）。
-- PZ 的 require 回傳值不可靠，一律讀全域。
function C.ui(caps, minRev)
    if not (MinidoracatUI and MinidoracatUI.v1) then pcall(require, "MinidoracatUI/V1") end
    local UI = MinidoracatUI and MinidoracatUI.v1
    if UI == nil or UI.API_MAJOR ~= 1 or (UI.API_REVISION or 0) < (minRev or C.MIN_REV) then return nil end
    local have = UI.CAPABILITIES or {}
    for _, cap in ipairs(caps or {}) do
        if have[cap] ~= true then return nil end
    end
    return UI
end

-- UI.Window.new 的參數：框架有不透明視窗（CAPABILITIES.opaqueWindow）時帶 opaque = true，疊在一起不透出底下的字
-- （使用者 2026-10-11）；舊框架沒有這個旗標就不帶，行為照舊。回傳同一張 opts
function C.windowOpts(UI, opts)
    if UI and UI.CAPABILITIES and UI.CAPABILITIES.opaqueWindow == true then opts.opaque = true end
    return opts
end

-- warning 色票：框架 rev 18 起內建（DARK 值與這裡相同，MinidoracatUIFor42 docs/ARCHITECTURE.md §3.2）；舊框架由本 MOD 注入，
-- consumer token 會原樣保留。色相離 accent 18.75°、對深色 surface 9.07:1（計畫 §10.1 的條件；框架 test_rev18.lua 驗）。
C.WARNING = { r = 1.0, g = 0.55, b = 0.2, a = 1 }
function C.theme(UI)
    if C._theme ~= nil and C._themeUI == UI then return C._theme end
    local colors = nil
    local pal = UI.Theme.defaultPalette and UI.Theme.defaultPalette("dark") or nil
    if not (pal and pal.warning) then colors = { warning = C.WARNING } end
    C._theme, C._themeUI = UI.Theme.create({ variant = "dark", colors = colors }), UI
    return C._theme
end

-- 一句提示：框架 Toast（toast capability）；框架缺席退回角色頭上的紅字（HaloTextHelper.java:139，ISWorldObjectContextMenu.lua:1038）。
-- 單行會截掉長字（2026-10-11 法文實機「Vous n'avez pas la permission « Cu…」）；maxLines 自 rev 5（框架 ARCHITECTURE §3.4）。
-- title、lines 可省略（框架 Toast.show 的 title 與 maxLines；頭上紅字不帶標題）
function C.toast(text, player, title, lines)
    local UI = C.ui({ "toast" }, 1)
    if UI ~= nil then
        UI.Toast.show({ message = text, maxLines = lines or 3, title = title })
        return
    end
    player = player or getSpecificPlayer(0)
    if player ~= nil then HaloTextHelper.addBadText(player, text) end
end

-- ===== 事件（視窗之間互相通知；同一 key 重複登記會覆蓋，熱重載不會疊加）=====
function C.on(event, key, fn)
    local l = C.listeners[event]
    if l == nil then
        l = {}
        C.listeners[event] = l
    end
    l[key] = fn
end

function C.off(event, key)
    if C.listeners[event] then C.listeners[event][key] = nil end
end

function C.emit(event, payload)
    local l = C.listeners[event]
    if l == nil then return end
    local fns = {}
    for _, fn in pairs(l) do fns[#fns + 1] = fn end
    for _, fn in ipairs(fns) do
        local ok, err = pcall(fn, payload)
        if not ok then MSH.log("listener " .. tostring(event) .. " failed: " .. tostring(err)) end
    end
end

-- ===== 指令送收 =====
-- requestId 8–64 字元 [%w-_]（Contract validRequestId）；時間取後 8 位並補零（不補零時餘數小就短於 8 字元、整筆被拒）。
-- Kahlua string.format 支援 0 旗標補位（pz/se/krka/kahlua/stdlib/StringLib.java:151-152、275-278）。
local function newRequestId()
    C.seq = C.seq + 1
    return string.format("msh-%08d-%d", math.floor(getTimestampMs() % 100000000), C.seq)
end

-- 分割畫面次玩家沒有身分（principal 回 nil），一律用 0 號玩家送。getSpecificPlayer LuaManager.java:4180-4184；
-- sendClientCommand(player, module, command, args) :8868-8872。
-- opts.mutation：結果待定時保留這筆、可重送；opts.requestId：重送同一筆；opts.timeoutMs：查詢等多久（預設 10 秒）。
-- 回傳 requestId（沒有玩家回 nil、不呼叫 cb）。
-- cb(result)：result 是伺服器的 { command, requestId, ok, code, ... }；10 秒（或 timeoutMs）沒回覆時先呼叫一次
--   { ok = false, code = "NO_REPLY", pending = <是否 mutation> }，mutation 之後收到真結果會再呼叫一次。
function C.send(command, args, cb, opts)
    local player = getSpecificPlayer(0)
    if player == nil then return nil end
    args = args or {}
    args.protocol = MSH.PROTOCOL
    local rid = (opts and opts.requestId) or newRequestId()
    args.requestId = rid
    C.pending[rid] = { command = command, args = args, sentAt = getTimestampMs(), cb = cb,
        mutation = opts ~= nil and opts.mutation == true, timeoutMs = opts and opts.timeoutMs }
    sendClientCommand(player, MSH.MODULE, command, args)
    return rid
end

-- 結果待定時「查詢結果」：同一 requestId、同一份參數重送；伺服器 60 秒內回快取的原結果，不會再扣一次地契
function C.retry(rid)
    local p = C.pending[rid]
    local player = getSpecificPlayer(0)
    if p == nil or player == nil then return false end
    p.retriedAt, p.notified = getTimestampMs(), false
    sendClientCommand(player, MSH.MODULE, p.command, p.args)
    return true
end

function C.isPending(rid)
    return rid ~= nil and C.pending[rid] ~= nil
end

-- 放棄等待（只關畫面，不取消伺服器上的動作）
function C.forget(rid)
    if rid ~= nil then C.pending[rid] = nil end
end

local function deliver(p, result)
    if p.cb == nil then return end
    local ok, err = pcall(p.cb, result)
    if not ok then MSH.log("callback " .. tostring(p.command) .. " failed: " .. tostring(err)) end
end

function C.onResult(args)
    local rid = args.requestId
    local p = rid ~= nil and C.pending[rid] or nil
    if p == nil or p.command ~= args.command then return end
    C.pending[rid] = nil
    if args.code == MSH.CODE.IDENTITY_UNVERIFIED and C.claims.at ~= nil then
        C.claims = { mine = {}, shared = {}, byId = {} }
        C.emit("claims", C.claims)
    end
    deliver(p, args)
    C.emit("result", args)
end

-- 每 500 ms 檢查逾時；先收集再改表（走訪中不改正在走訪的表）
function C.checkTimeouts(now)
    if C.lastCheck ~= nil and now - C.lastCheck < 500 then return end
    C.lastCheck = now
    local late, gone = {}, {}
    for rid, p in pairs(C.pending) do
        local age = now - (p.retriedAt or p.sentAt)
        if p.mutation and now - p.sentAt >= C.EXPIRE_MS and age >= C.TIMEOUT_MS then
            gone[#gone + 1] = rid
        elseif not p.notified and age >= (p.timeoutMs or C.TIMEOUT_MS) then
            late[#late + 1] = rid
        end
    end
    for _, rid in ipairs(late) do
        local p = C.pending[rid]
        p.notified = true
        if not p.mutation then C.pending[rid] = nil end
        deliver(p, { ok = false, code = "NO_REPLY", command = p.command, requestId = rid, pending = p.mutation })
    end
    for _, rid in ipairs(gone) do
        local p = C.pending[rid]
        C.pending[rid] = nil
        deliver(p, { ok = false, code = "NO_REPLY", command = p.command, requestId = rid, pending = true, expired = true })
    end
end

-- ===== 結果碼文字（§10.4：每個原因碼都有一句原因加一句動作，12 語同步）=====
-- 鍵：IGUI_MSH_Code_<CODE>（原因）、IGUI_MSH_CodeAction_<CODE>（動作，可沒有）；沒有原因鍵就用 IGUI_MSH_Code_Generic（%1＝碼）。
-- getText 找不到鍵時回傳鍵本身（原版 Translator 行為）。
-- 間距太近（TOO_CLOSE）寫出至少要隔幾格（使用者 2026-10-12：「可以增加顯示要格多少嗎? 可能要抓伺服器設定動態顯示」）：
-- 伺服器在 detail 帶這次要隔的格數 gap（對方和你同陣營時是 FactionClaimGap，2026-10-15）；沒帶時讀伺服器同步來的
-- ClaimGap（Settings.get；管理員面板改了會 sandboxSync）。
-- 禁建區（NO_BUILD）寫出壓到的是哪一個：detail 的 zone（名稱；預檢把 detail 攤進檢查項，name 是組名所以叫 zone），
-- 沒有名稱時寫編號
function C.codeText(code, detail)
    local c = tostring(code)
    local key = "IGUI_MSH_Code_" .. c
    local d = type(detail) == "table" and detail or {}
    local reason
    if c == MSH.CODE.TOO_CLOSE then
        local gap = MSH.isInt(d.gap) and d.gap or MSH.Settings.get().claimGap
        reason = getText(key, tostring(gap))
    elseif c == MSH.CODE.NO_BUILD then
        local zone = type(d.zone) == "string" and d.zone ~= "" and d.zone
            or (MSH.isInt(d.zoneId) and ("#" .. tostring(d.zoneId))) or "-"
        reason = getText(key, zone)
    else
        reason = getText(key)
    end
    if reason == key then reason = getText("IGUI_MSH_Code_Generic", c) end
    local akey = "IGUI_MSH_CodeAction_" .. c
    local action = getText(akey)
    if action == akey then action = nil end
    return reason, action
end

-- 面積換成「幾乘幾」放在格數旁邊（使用者 2026-10-12：「旁邊可以括號是以幾乘幾計算的」）：剛好是平方數寫「24 × 24」，
-- 管理員設了別的數就寫最接近的「約 32 × 32」。只在排版時呼叫
function C.areaSquare(area)
    local n = math.max(1, math.floor(math.sqrt(area) + 0.5))
    if n * n == area then return getText("IGUI_MSH_AreaSquare", tostring(n)) end
    return getText("IGUI_MSH_AreaSquareAbout", tostring(n))
end

-- ===== 自己的安全屋（manager 投影 list：claimId, revision, title, actorRole, bits, lifecycle, healthSummary）=====
-- 同時只送一筆 list：送出中再被叫（陣營解散一次推來多則 changed）就記下，回覆到了只補送一次；
-- 送出中才給的 cb 等補送那筆的結果（2026-10-11 審查：每則 changed 各送一次 list，佔掉限流額度）
C.listCbs = {}

function C.refreshList(cb)
    if cb then C.listCbs[#C.listCbs + 1] = cb end
    if C.listRid ~= nil and C.pending[C.listRid] ~= nil then
        C.listAgain = true
        return C.listRid
    end
    local cbs = C.listCbs
    C.listCbs, C.listAgain = {}, false
    C.listRid = C.send("list", {}, function(res)
        if res.ok then
            C.loginRetryAt = nil
            local mine, shared, byId = {}, {}, {}
            for _, row in ipairs(res.claims or {}) do
                byId[row.claimId] = row
                local old = C.claims and C.claims.byId and C.claims.byId[row.claimId]
                if old ~= nil and row.actorRole == "owner" then C.lifecycleToast(old.lifecycle, row) end
                if row.actorRole == "owner" then mine[#mine + 1] = row else shared[#shared + 1] = row end
            end
            C.claims = { mine = mine, shared = shared, byId = byId, at = getTimestampMs() }
            C.emit("claims", C.claims)
            if not C.loginSent then
                C.loginSent = true
                C.emit("login", true)
            end
        end
        C.listRid = nil
        if C.listAgain then
            if res.code == MSH.CODE.IDENTITY_UNVERIFIED then
                for _, f in ipairs(C.listCbs) do cbs[#cbs + 1] = f end
                C.listCbs, C.listAgain = {}, false
            else
                C.refreshList()
            end
        end
        for _, f in ipairs(cbs) do
            local ok, err = pcall(f, res)
            if not ok then MSH.log("callback list failed: " .. tostring(err)) end
        end
    end)
    return C.listRid
end

-- 租約到期進保留期、續租恢復：清單由伺服器推送觸發重抓，比對前後兩份才知道是剛變的（第一份清單不比，登入摘要另講）
function C.lifecycleToast(before, row)
    local L = MSH.LIFECYCLE
    local key = (before == L.ACTIVE and row.lifecycle == L.LAPSED and "IGUI_MSH_Lease_Lapsed")
        or (before == L.LAPSED and row.lifecycle == L.ACTIVE and "IGUI_MSH_Lease_Restored") or nil
    -- 5 行：德文的保留期提示 3 行放不完（2026-11-22 實機被截）
    if key then C.toast(getText(key, row.title or ("#" .. tostring(row.claimId))), nil, getText("IGUI_MSH_Lease_Title"), 5) end
end

-- ===== 名額摘要（slots）=====
-- 伺服器同一人 500 ms 內重送 slots 就丟、不回覆（Economy.lua slots 的 cooldownMs、Server.lua coolingDown）：太近的那次
-- 10 秒後才 NO_REPLY，畫面停在舊值。付款時報價與付款的 Economy 推送相隔不到 500 ms，名額視窗各重抓一次，第二次（付款後的）
-- 被丟，視窗停在 0（2026-10-13 使用者截圖：租了名額要重開視窗才有）。所以名額視窗與建立面板都從這裡抓：同時只送一筆，
-- 上一筆回覆（或逾時）之後滿 SLOTS_GAP_MS 才送下一筆；送出中或間隔內又被叫就記下、時間到了補送一次（onTick）；每個結果
-- 都發 "slots" 事件。間隔從回覆算、不從送出算：伺服器卡頓或上行延遲時，兩筆可能在同一個 tick 才被處理，從送出算的間隔
-- 擋不住（伺服器冷卻比的是處理時間）；回覆到了表示上一筆已經處理過，再等 SLOTS_GAP_MS 就一定超過冷卻
C.SLOTS_GAP_MS = 650   -- 伺服器冷卻 500 ms＋餘裕（同 Economy 客戶端的 ReadGate）

function C.refreshSlots()
    C.slotsWanted = true
    C.pumpSlots(getTimestampMs())
end

function C.pumpSlots(now)
    if not C.slotsWanted or C.slotsBusy then return end
    if C.slotsAt ~= nil and now - C.slotsAt < C.SLOTS_GAP_MS then return end
    C.slotsWanted, C.slotsBusy = false, true   -- 先標記：回覆在送出當下就到也不會卡住
    local rid = C.send("slots", {}, function(res)
        C.slotsBusy, C.slotsAt = false, getTimestampMs()
        C.emit("slots", res)
    end)
    if rid == nil then C.slotsWanted, C.slotsBusy, C.slotsAt = true, false, now end   -- 還沒有玩家：間隔滿了再試
end

-- ===== 禁建區（公開查詢 zones 與推送 zonesSync，伺服器 Zones.lua）=====
-- 地面範圍要畫禁建區時才抓一次（Ranges.rebuild）：還沒拿到、沒有送出中、離上次失敗滿 ZONES_RETRY_MS 才送；之後的變更
-- 由伺服器推 zonesSync（Mirror.lua 收），不再查。伺服器 1 秒冷卻，同時一筆、失敗（含 10 秒沒回覆）後從那時起算間隔
-- （client-ui.md「冷卻間隔從回覆算」）。回覆與推送沒有順序保證：rev 比手上舊的丟掉
C.ZONES_RETRY_MS = 10000

-- 回覆或推送 { zones, rev }：格式不對回 false；rev 舊的忽略（回 true）；否則換掉清單、發 "zones" 事件。
-- 只留形狀合法的（Rect.shapeError：塊數、各塊合法、不重疊、連成一片）：地面範圍照 rects 算外緣、逐格走各塊。
-- kind 只認道路豁免區，其餘（含舊伺服器沒帶 kind）都當禁建區
function C.takeZones(args)
    if type(args.zones) ~= "table" or not MSH.isInt(args.rev) then return false end
    local z = C.zones
    if args.rev < z.rev then return true end
    local list = {}
    for _, e in ipairs(args.zones) do
        if type(e) == "table" and MSH.isInt(e.id) and MSH.Rect.shapeError(e.rects) == nil then
            local kind = e.kind == MSH.ZONE_KIND.ROADEXEMPT and e.kind or MSH.ZONE_KIND.NOBUILD
            list[#list + 1] = { id = e.id, kind = kind, name = type(e.name) == "string" and e.name or "",
                rects = MSH.Rect.copyList(e.rects) }
        end
    end
    z.list, z.rev = list, args.rev
    C.emit("zones", z)
    return true
end

-- 回目前的清單（還沒拿到回 nil，必要時送出查詢）
function C.ensureZones()
    local z = C.zones
    if z.list ~= nil or z.busy then return z.list end
    local now = getTimestampMs()
    if z.failedAt ~= nil and now - z.failedAt < C.ZONES_RETRY_MS then return nil end
    z.busy = true   -- 先標記：回覆在送出當下就到也不會卡住
    local rid = C.send("zones", {}, function(res)
        z.busy = false
        if not (res.ok and C.takeZones(res)) then z.failedAt = getTimestampMs() end
    end)
    if rid == nil then z.busy, z.failedAt = false, now end   -- 還沒有玩家：間隔滿了再試
    return z.list
end

-- 這格屬於哪間 managed 安全屋（本地原生清單裡 owner 是 @MSH:<id> 的；SafeHouse.getSafehouseList SafeHouse.java:652、
-- getOwner :656、getX/getY/getW/getH :596-626），回 claimId 或 nil
function C.claimAt(x, y)
    local list = SafeHouse.getSafehouseList()
    for i = 0, list:size() - 1 do
        local h = list:get(i)
        local id = MSH.claimIdOf(h:getOwner())
        if id ~= nil and x >= h:getX() and x < h:getX() + h:getW() and y >= h:getY() and y < h:getY() + h:getH() then
            return id
        end
    end
    return nil
end

-- 自己在 (x, y) 那間的權限位元：不是 managed 回 nil；managed 但清單沒有自己＝0
function C.bitsAt(x, y)
    local id = C.claimAt(x, y)
    if id == nil then return nil end
    local row = C.claims.byId[id]
    return row and row.bits or 0, id
end

-- 伺服器給在線管理員的提示（Audit.alertAdmins：code、detail）：每個碼一句「發生什麼、到哪裡處理」，不認得的碼寫通用句。
-- 區域設定檔的兩個碼 detail 是逗號分隔的數字：ZONES_FILE＝"錯誤碼" 或 "錯誤碼,行號"（有行號才寫第幾行；
-- MISSING＝檔案被刪，不算錯；MIGRATE＝zones.json 是遷移 zones.txt 失敗留下的說明：各有專屬的句子），ZONES_RELOADED＝"新增,刪除,修改"；
-- CAPACITY_<項目>＝"目前,上限"
function C.alertText(code, detail)
    local key = "IGUI_MSH_Alert_" .. tostring(code)
    local text
    if code == "ZONES_FILE" or code == "ZONES_RELOADED" or string.find(tostring(code), "^CAPACITY_") then
        local parts = {}
        for s in string.gmatch(tostring(detail or ""), "[^,]+") do parts[#parts + 1] = s end
        if code == "ZONES_FILE" and (parts[1] == "MISSING" or parts[1] == "MIGRATE") then
            key = key .. "_" .. parts[1]
            text = getText(key)
        elseif code == "ZONES_FILE" and parts[2] ~= nil then
            key = key .. "_LINE"
            text = getText(key, parts[2])
        else
            text = getText(key, parts[1] or "0", parts[2] or "0", parts[3] or "0")
        end
    else
        text = getText(key, tostring(detail or "-"))
    end
    if text == key then text = getText("IGUI_MSH_Alert_Generic", tostring(code)) end
    return text
end

-- 伺服器推送：changed（自己相關的安全屋變了，重抓清單）、denied（細分權限拒絕，各視窗或提示自行顯示）、
-- alert（只送給在線管理員；開著的管理員面板聽 "alert" 事件重抓）
function C.onServerCommand(module, command, args)
    if module ~= MSH.MODULE or type(args) ~= "table" then return end
    if command == "result" then
        C.onResult(args)
    elseif command == "changed" then
        C.emit("changed", args)
        C.refreshList()
    elseif command == "denied" then
        C.emit("denied", args)
    elseif command == "alert" then
        -- 管理員提示是兩句（發生什麼、到哪裡處理），ES、DE 等語言 3 行放不下（Toast 寬 300，i18n_width 量過）
        C.toast(C.alertText(args.code, args.detail), nil, getText("IGUI_MSH_Alert_Title"), 5)
        C.emit("alert", args)
    end
end

function C.onTick()
    local now = getTimestampMs()
    C.checkTimeouts(now)
    if C.slotsWanted then C.pumpSlots(now) end
    if C.loginRetryAt ~= nil and now >= C.loginRetryAt then
        C.loginRetryAt = nil
        C.refreshList(C.onFirstList)
    end
end

-- 開局第一個 tick 抓一次清單（OnGameStart 當下送會走錯路徑，pitfalls.md「MP client 不可在 OnGameStart 直接送」）。
-- 第一份成功的清單發 "login"(true)（登入摘要要算保留期的屋）；失敗（NO_REPLY、限流）隔 LOGIN_RETRY_MS 再抓，
-- LOGIN_TRIES 次都失敗發 "login"(false)，等它的通知才不會整局沒開
C.LOGIN_TRIES, C.LOGIN_RETRY_MS = 3, 5000

function C.onFirstList(res)
    if C.loginSent or res.ok then return end
    C.loginTries = (C.loginTries or 0) + 1
    if C.loginTries < C.LOGIN_TRIES then
        C.loginRetryAt = getTimestampMs() + C.LOGIN_RETRY_MS
        return
    end
    C.loginSent = true
    C.emit("login", false)
end

local function firstTick()
    Events.OnTick.Remove(firstTick)
    C.refreshList(C.onFirstList)
end

function C.onGameStart()
    Events.OnTick.Add(firstTick)
end

if first then
    Events.OnServerCommand.Add(function(module, command, args) MSH.Client.onServerCommand(module, command, args) end)
    Events.OnTick.Add(function() MSH.Client.onTick() end)
    Events.OnGameStart.Add(function() MSH.Client.onGameStart() end)
end
