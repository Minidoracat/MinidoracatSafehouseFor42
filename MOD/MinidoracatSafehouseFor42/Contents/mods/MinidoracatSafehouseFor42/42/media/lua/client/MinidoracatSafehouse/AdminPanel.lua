-- MinidoracatSafehouse/AdminPanel.lua：管理員面板（計畫 §10.6）。UI.Tabs 七頁：狀態（伺服器狀態、遷移狀態與
--   targeted recovery）、規則、地契、排除（含禁建區個數與〔管理禁建區〕→ ZoneList.lua）、玩家、原版安全屋（Foreign.lua）、付費。設定頁〔套用變更〕只送有改動的鍵（adminSetOptions），伺服器整批驗證、
--   存檔後回快照；本機先逐欄檢查（Settings.validateChanges 同一套規則）並把錯誤標在欄位上，伺服器回的 BAD_OPTION
--   { key, reason } 也標回該欄。付費頁照等級各送一次 adminSetPlan（帶該級 expectedRevision），逐級回錯、不互相連帶。
-- 玩家頁照 Economy 身分清單（ECAdminIdentity.lua:71 QUERY_DEBOUNCE_MS、:205 loginsKey、:230 pump、:243-247 debounce）：
--   輸入停 650 ms 才送、一次只有一筆在路上、上一筆回覆（或逾時）後至少隔 650 ms 才送下一筆（伺服器 500 ms 內重送就丟、
--   不回覆：Server.lua coolingDown；從回覆算，同 Client.refreshSlots：伺服器卡頓時從送出算擋不住）、
--   回覆的 (query, filter, page) 不是目前要的就丟掉，頁碼採用伺服器夾過的值。
-- 只在 Capability.CanSetupSafehouses 時開（客戶端只是體驗，伺服器每個 admin 指令都再檢查，契約「客戶端模組」）。
-- 伺服器狀態把不符的伺服器設定排成「設定｜改成｜原因」表；〔修正伺服器設定〕＝管理員自己按、確認後送原版
--   /changeoption＋/reloadoptions（MOD 不暗改伺服器設定，§5；要 Capability.ChangeAndReloadServerOptions）。視窗可拉右下角改大小。
-- 原版：ISCraftRecipeTooltip.activateToolTipFor／deactivateToolTipFor（client/Entity/ISUI/CraftRecipe/
--   ISCraftRecipeTooltip.lua:214、258）、ISWidgetTitleHeader 沒傳 player 的繞法（計畫 §7.7「預覽」，
--   deeds-ui-sp/E2EScenario.lua:30-43 實測）、getScriptManager():getCraftRecipe（同情境 :154）、
--   getPlayer():getRole():hasCapability(Capability.CanSetupSafehouses)（契約「客戶端模組」）、
--   SendCommandToServer（LuaManager.java:8961-8966；原版 ISServerOptions.lua:184、220 同用法）。
-- 他 MOD：MinidoracatEconomy.v1.Client.openAdminShop（Economy ECClient.lua:1339-1364，rev 4、CAPABILITIES.shopAdd）、
--   MinidoracatMiniMapResourceAPI.categories()（MiniMap docs/addon-api.md:863）。

if not isClient() then return end

require "MinidoracatSafehouse/Contract"
require "MinidoracatSafehouse/Settings"
require "MinidoracatSafehouse/Client"
require "MinidoracatSafehouse/SlotsWindow"

local MSH = MinidoracatSafehouse
local first = MSH.AdminPanel == nil
local AP = MSH.AdminPanel or {}
MSH.AdminPanel = AP
local K = MSH.SlotsWindow.kit
local Settings = MSH.Settings

-- 伺服器健檢在自己的〔狀態〕頁（設計稿 admin-v1，2026-12-12）：健檢按鈕立刻生效，和要〔套用變更〕的規則分開
AP.TABS = { "status", "rules", "deeds", "exclusions", "players", "foreign", "paid" }
-- 有〔套用變更〕的頁：有未套用的變更時分頁標籤加 TabDirty（狀態頁健檢擋住時加 TabWarn）
AP.APPLY = { rules = true, deeds = true, exclusions = true, paid = true }
AP.QUERY_DEBOUNCE_MS = 650   -- Economy QUERY_DEBOUNCE_MS
AP.GAP_MS = 650              -- 兩次 adminPlayers 至少隔這麼久（伺服器 cooldownMs = 500）
AP.FILTERS = { "all", "owners", "overrides" }
-- 規則頁的表單卡（設計稿 admin-v1）：標題、欄位、排在哪一欄（固定，打字時多出警告行卡片也不換欄）。
-- 地面顯示範圍：玩家看得到哪些別人的安全屋（使用者 2026-10-12：預設自己的與同陣營的；Ranges.lua）。
-- 物品搜尋（使用者 2026-10-20）：關閉／只指引／可以遠距拿。殭屍（兩個都預設關）：範圍內不生成（2026-11-22）、
-- 有人在家時清掉範圍內的（2026-11-23）
AP.RULE_CARDS = {
    { id = "area", col = 1, head = "IGUI_MSH_Admin_CardArea", keys = { "CreateMode", "FreeMaxArea", "FreeMaxSide", "ClaimGap",
        "FactionClaimGap", "RedrawMinutes", "RedrawLimit", "MaxPieces" } },
    { id = "share", col = 2, head = "IGUI_MSH_Admin_CardShare", keys = { "MaxShares", "AllowFactionShare", "LapseKeepDays" } },
    { id = "idle", col = 2, head = "IGUI_MSH_Admin_CardIdle", keys = { "IdleDays", "IdleBuyDays", "IdleInsure" } },
    { id = "ranges", col = 2, head = "IGUI_MSH_Admin_RangesHead", keys = { "RangesFaction", "RangesOthers" } },
    { id = "storage", col = 1, head = "IGUI_MSH_Admin_StorageHead", keys = { "StorageMode", "StorageReach" } },
    { id = "zombies", col = 2, head = "IGUI_MSH_Admin_ZombiesHead", keys = { "NoZombieSpawn", "ClearZombiesAtHome",
        "ClearZombiesAfterHours" } },
}
AP.RULE_KEYS = {}
for _, c in ipairs(AP.RULE_CARDS) do
    for _, k in ipairs(c.keys) do AP.RULE_KEYS[#AP.RULE_KEYS + 1] = k end
end
-- 寫在那一列底下的說明：調高每間塊數有代價（使用者 2026-10-12：「寫清楚注意事項」）；物品搜尋、殭屍的說明就是沙盒 tooltip。
-- 不只放滑鼠提示
AP.RULE_HELP = { MaxPieces = { "piecesHelp", "Sandbox_MinidoracatSafehouse_MaxPieces_tooltip" },
    RangesOthers = { "rangesHelp", "IGUI_MSH_Admin_RangesHelp" },
    StorageReach = { "storageHelp", "Sandbox_MinidoracatSafehouse_StorageMode_tooltip" },
    NoZombieSpawn = { "zombiesHelp", "Sandbox_MinidoracatSafehouse_NoZombieSpawn_tooltip" },
    ClearZombiesAfterHours = { "zombiesHomeHelp", "Sandbox_MinidoracatSafehouse_ClearZombiesAtHome_tooltip" } }
-- 改了就重排整頁：面積旁的「（24 × 24）」與外框警告跟著字變；物品搜尋方式、在家清除開關決定下一列反灰
AP.RULE_RELAYOUT = { FreeMaxArea = true, FreeMaxSide = true, StorageMode = true, ClearZombiesAtHome = true }
AP.CARD_CTRL_W = 160   -- 一欄要放得下最長的選項名＋這麼寬的控制項（數字框＋「（約 150 × 150）」）才分兩欄
AP.CRAFT_LEVELS = { [2] = "Easy", [3] = "Standard", [4] = "Strict" }
-- Economy 方案 12 欄（entitlements-api.md；ECEntitlementPlans.lua:3-61）與付費頁可改欄位的範圍。每人買斷／租用上限不在這裡：
-- 改在地契頁逐級設（沙盒 Tier<N>BuySlots／RentSlots，使用者 2026-10-15），方案的上限由伺服器固定拉到天花板
AP.PLAN_FIELDS = { "permanentEnabled", "permanentCurrency", "permanentPrice", "permanentLimit", "rentalEnabled",
    "rentalCurrency", "rentalPrice", "rentalLimit", "rentalDays", "graceHours", "reminderHours", "autoRenewAllowed" }
AP.PLAN_SHARED = { "rentalDays", "graceHours", "reminderHours" }
AP.PLAN_RANGE = { permanentPrice = { 1, 1e9 }, rentalPrice = { 1, 1e9 }, rentalDays = { 1, 365 }, graceHours = { 0, 168 },
    reminderHours = { 0, 168 }, insurePrice = { 1, 1e9 } }

-- ===== 純邏輯（harness 測） =====

-- 顯示值：伺服器原值；缺或型別不符用預設（不夾範圍：管理員要看到真正存的值）
function AP.effective(values, key)
    local o = Settings.BY_KEY[key]
    local v = values and values[key]
    local want = (o.type == "bool" and "boolean") or (o.type == "string" and "string") or "number"
    if type(v) ~= want then return o.default end
    return v
end

-- 分號清單 → 集合；空字串＝預設清單（Settings.get 同一規則）
function AP.listSet(text, default)
    if text == nil or text == "" then text = default end
    local set = {}
    for token in string.gmatch(text, "[^;]+") do
        local t = MSH.trim(token)
        if t ~= "" then set[t] = true end
    end
    return set
end

-- 集合 → 規範字串：照 order，order 以外的項目（extras，伺服器上有、面板沒有 chip 的）原樣保留在後面
function AP.listText(set, order, extras)
    local out = {}
    for _, k in ipairs(order) do
        if set[k] then out[#out + 1] = k end
    end
    for _, k in ipairs(extras or {}) do
        if set[k] then out[#out + 1] = k end
    end
    return table.concat(out, ";")
end

-- 有改動的鍵：current 與 base 都是 { key = 值 }，回 changes, 數量
function AP.changedKeys(current, base)
    local changes, n = {}, 0
    for k, v in pairs(current) do
        if v ~= base[k] then
            changes[k] = v
            n = n + 1
        end
    end
    return changes, n
end

-- 本機逐欄檢查：單鍵型別／範圍用 Settings.validateChanges（同伺服器），跨欄位（面積 ≤ 邊長²）用面板讀到的伺服器值合併
-- （客戶端 SandboxVars 可能舊）；回 { key = reason }, 數量
function AP.localErrors(changes, values)
    local errs, n = {}, 0
    for k, v in pairs(changes) do
        local ok, key, reason = Settings.validateChanges({ [k] = v })
        if not ok and reason ~= "AREA_OVER_SIDE" then
            errs[key or k] = reason
            n = n + 1
        end
    end
    if n > 0 then return errs, n end
    local function merged(key)
        local v = changes[key]
        if v == nil then v = AP.effective(values, key) end
        return v
    end
    if merged("FreeMaxArea") > merged("FreeMaxSide") * merged("FreeMaxSide") then
        errs.FreeMaxArea, n = "AREA_OVER_SIDE", n + 1
    end
    for t = 1, MSH.MAX_TIER do
        local side = merged("Tier" .. t .. "Side")
        if merged("Tier" .. t .. "Area") > side * side then
            errs["Tier" .. t .. "Area"], n = "AREA_OVER_SIDE", n + 1
        end
    end
    return errs, n
end

-- 伺服器回的欄位錯誤（adminSetOptions 的 BAD_OPTION { key, reason }）；不是欄位錯誤回 nil
function AP.serverErrors(res)
    if res.code == "BAD_OPTION" and type(res.key) == "string" then return { [res.key] = res.reason or "OUT_OF_RANGE" } end
    return nil
end

-- 這一級有沒有人建得了：免費 0，而可買、可租都是 0，或 Economy 不可用（§10.6 地契頁警告）。三個參數是數字
function AP.nobodyCanBuild(free, buy, rent, economyReady)
    return free <= 0 and (buy + rent <= 0 or not economyReady)
end

-- 地契頁、規則頁一格數字（名額三欄、外框）：輸入框目前的字，不是非負整數就當 0（只拿來算「每人最多」與警告，送出仍照原字檢查）
function AP.slotNum(pg, key)
    local v = tonumber(MSH.trim(pg.fields[key].el:getText()))
    return (v ~= nil and v >= 0 and v == math.floor(v)) and v or 0
end

-- 玩家分頁狀態（伺服器分頁；Economy ECAdminIdentity 的做法）
function AP.pager()
    return { query = "", filter = "all", page = 1, typed = "", typedAt = nil, inflight = nil, doneAt = nil,
        shown = nil, failed = nil, error = nil, rows = {}, pages = 1, total = 0 }
end

function AP.pagerKey(p) return p.query .. "\1" .. p.filter .. "\1" .. p.page end

function AP.pagerType(p, text, now)
    if text ~= p.typed then p.typed, p.typedAt = text, now end
end

-- 改篩選或頁碼；換篩選回第 1 頁
function AP.pagerSet(p, field, value)
    p[field] = value
    if field ~= "page" then p.page = 1 end
end

-- 讓目前這組條件重抓（改了上限、代為放棄之後）
function AP.pagerInvalidate(p) p.shown, p.failed = nil, nil end

-- 該送就回 { query?, filter, page }, key；輸入還沒停 650 ms、有一筆在路上、離上一筆回覆不到 650 ms、目前條件已有結果
-- （或剛失敗過，要按重新整理）都回 nil
function AP.pagerPump(p, now)
    if p.typedAt ~= nil then
        if now - p.typedAt < AP.QUERY_DEBOUNCE_MS then return nil end
        p.typedAt = nil
        -- 伺服器 query 上限 USERNAME_CHARS、不收控制字元（Server.lua TYPES.query）
        local q = string.sub(string.gsub(MSH.trim(p.typed), "%c", ""), 1, MSH.LIMIT.USERNAME_CHARS)
        if q ~= p.query then p.query, p.page = q, 1 end
    end
    if p.inflight ~= nil or (p.doneAt ~= nil and now - p.doneAt < AP.GAP_MS) then return nil end
    local key = AP.pagerKey(p)
    if key == p.shown or key == p.failed then return nil end
    p.inflight = key
    return { query = p.query ~= "" and p.query or nil, filter = p.filter, page = p.page }, key
end

-- 回覆（含 10 秒沒回覆）：送出後條件變了（過期）就丟掉、回 false；採用時頁碼用伺服器夾過的值
function AP.pagerReply(p, key, res, now)
    if p.inflight == key then p.inflight, p.doneAt = nil, now end
    if key ~= AP.pagerKey(p) then return false end
    if not res.ok then
        p.failed, p.error = key, res.code
        return true
    end
    p.page = res.page or p.page
    p.rows, p.pages, p.total = res.rows or {}, res.pages or 1, res.total or 0
    p.error, p.failed = nil, nil
    p.shown = AP.pagerKey(p)
    return true
end

-- 整數輸入：空字串或不是整數回 nil
function AP.parseInt(text)
    local n = tonumber(MSH.trim(text or ""))
    if n == nil or n ~= math.floor(n) then return nil end
    return n
end

-- 付費頁：shared＝管理員改過的共用欄位，prices[tier]＝該級改過的價格；只回有改動的等級
-- { { tier, values = 完整 12 欄, expectedRevision } }（Economy setPlan 要求剛好 12 欄）
function AP.planChanges(tiers, shared, prices)
    local out = {}
    for _, t in ipairs(tiers or {}) do
        local plan = type(t.plan) == "table" and t.plan or {}
        local values, changed = {}, false
        for _, f in ipairs(AP.PLAN_FIELDS) do values[f] = plan[f] end
        for f, v in pairs(shared) do
            if values[f] ~= v then values[f], changed = v, true end
        end
        for f, v in pairs(prices[t.tier] or {}) do
            if values[f] ~= v then values[f], changed = v, true end
        end
        if changed then out[#out + 1] = { tier = t.tier, values = values, expectedRevision = t.revision } end
    end
    return out
end

function AP.planFieldError(field, v)
    local r = AP.PLAN_RANGE[field]
    if r and (type(v) ~= "number" or v ~= math.floor(v) or v < r[1] or v > r[2]) then return "OUT_OF_RANGE" end
    return nil
end

-- 閒置保險方案（insure<N>；固定欄位由伺服器強制）：只改每日價格（prices[tier]）與幣別（付費頁共用的幣別 chip），
-- 回 planChanges 同形、多帶 product = "insure"（adminSetPlan）
function AP.insureChanges(tiers, currency, prices)
    local rows, per = {}, {}
    for _, t in ipairs(tiers or {}) do
        if type(t.insure) == "table" then
            rows[#rows + 1] = { tier = t.tier, plan = t.insure.plan, revision = t.insure.revision }
            per[t.tier] = { rentalPrice = prices[t.tier] }
        end
    end
    local out = AP.planChanges(rows, { rentalCurrency = currency }, per)
    for _, item in ipairs(out) do item.product = "insure" end
    return out
end

-- ===== 文字 =====

function AP.optionLabel(key) return getText("Sandbox_MinidoracatSafehouse_" .. key) end

function AP.codeText(code)
    local reason, action = MSH.Client.codeText(code)
    return action and (reason .. " " .. action) or reason
end

function AP.errorText(key, reason)
    local o = Settings.BY_KEY[key]
    local r = AP.PLAN_RANGE[key]
    if reason == "OUT_OF_RANGE" and (r or (o and o.min)) then
        return getText("IGUI_MSH_Admin_Err_Range", r and r[1] or o.min, r and r[2] or o.max)
    end
    local k = "IGUI_MSH_Admin_Err_" .. tostring(reason)
    local t = getText(k)
    if t ~= k then return t end
    return getText("IGUI_MSH_Admin_Err_OUT_OF_RANGE")
end

function AP.timeText(at)
    if type(at) ~= "number" then return "-" end
    return getText("IGUI_MSH_Admin_MinutesAgo", math.max(0, math.floor((getTimestampMs() - at) / 60000)))
end

-- ===== 開窗 =====

function AP.isAdmin()
    local p = getPlayer()
    local role = p and p:getRole()
    return role ~= nil and role:hasCapability(Capability.CanSetupSafehouses) == true
end

function AP.open(opts)
    opts = opts or {}
    if not AP.isAdmin() then return nil end
    local UI = MSH.Client.ui(MSH.SlotsWindow.CAPS)
    if UI == nil then return K.fallback(getText("IGUI_MSH_Admin_Title"), getText("IGUI_MSH_Admin_NeedFramework")) end
    local P = AP.instance
    if P == nil or P.UI ~= UI then
        P = AP.build(UI)
        AP.instance = P
    end
    P.win:setVisible(true)
    P.win:bringToTop()
    AP.select(P, opts.tab or P.current)
    if opts.player ~= nil then AP.showPlayer(P, opts.player) end
    AP.reload(P)
    return P
end

-- 從原版清單〔檢視〕別人的屋（Entry.safehouseUIAdd）：玩家頁搜尋那位屋主並展開。篩選回「全部玩家」（停在「有自訂上限」時
-- 搜不到沒設上限的屋主，2026-10-23 審查）；先記成已經打完字（不等 650 ms 停頓），搜尋框的 onChange 再送同一個字時
-- pagerType 不重算時間
function AP.showPlayer(P, name)
    AP.pagerSet(P.pager, "filter", "all")
    AP.pagerType(P.pager, name, getTimestampMs() - AP.QUERY_DEBOUNCE_MS)
    P.selected = name
    local search = P.pages.players.flow.pool.search
    if search ~= nil then search:setText(name) end
    AP.layoutPage(P, "players")
end

function AP.build(UI)
    local theme = MSH.Client.theme(UI)
    local P = { UI = UI, theme = theme, pages = {}, pager = AP.pager(), current = "rules", tips = {} }
    local items = {}
    for i, id in ipairs(AP.TABS) do
        items[i] = { id = id, label = AP.tabLabel(id, id == "status" and "IGUI_MSH_Admin_TabWarn"
            or (AP.APPLY[id] and "IGUI_MSH_Admin_TabDirty" or nil)) }
    end
    -- 不給寬度：框架照字寬排出整列（Tabs 不縮字，放不下就畫出框外），面板至少這麼寬（西語六頁實測右緣 752，預設面板的分頁列只有 756，2026-10-23）。
    -- 先用每頁最寬的標籤（帶記號）量，之後加上記號不會超出面板，再換回不帶記號的
    P.tabs = UI.Tabs.new({ items = items, selected = "rules", theme = theme,
        target = P, onSelect = function(target, id) AP.select(target, id) end })
    local x, y, W, H = K.center(math.max(AP.panelWidth(), P.tabs:getWidth() + 2 * K.PAD), AP.PANEL_H)
    for _, id in ipairs(AP.TABS) do P.tabs:setItemLabel(id, AP.tabLabel(id, nil)) end
    -- 可拉右下角改大小（使用者 2026-10-11）：寬不小於開窗時的寬（地契表格、分頁列要這麼寬），高到 AP.MIN_H
    P.win = UI.Window.new(MSH.Client.windowOpts(UI, { x = x, y = y, width = W, height = H,
        title = getText("IGUI_MSH_Admin_Title"), theme = theme, resizable = true, minWidth = W, minHeight = AP.MIN_H,
        onResize = function() AP.resize(P) end, onClose = function() AP.hideTips(P) end }))
    local top = P.win:contentTop()
    P.tabs:setX(K.PAD)
    P.tabs:setY(top + 4)
    P.tabs:setWidth(W - 2 * K.PAD)
    P.win:addChild(P.tabs)
    local barH = 2 * K.fontH(UIFont.Small) + 44
    local bodyY = P.tabs:getY() + P.tabs:getHeight() + 4
    P.barH, P.bodyY = barH, bodyY
    for _, id in ipairs(AP.TABS) do
        local sp = UI.ScrollPanel.new({ x = 0, y = bodyY, width = W, height = H - bodyY - barH, theme = theme })
        P.win:addChild(sp)
        P.pages[id] = { id = id, sp = sp, flow = K.flow(sp, UI, theme, id == "rules"), fields = {}, errors = {}, version = 0,
            pending = 0 }
    end
    P.bar = ISPanel:new(0, H - barH, W, barH)
    P.bar:initialise()
    P.bar.background = false
    P.win:addChild(P.bar)
    P.barFlow = K.flow(P.bar, UI, theme)
    P.win:addToUIManager()
    return P
end

-- 拉動右下角：分頁列、各頁捲動區、底列跟著視窗；只重排目前這頁，其他頁切過去時（AP.select）才重排
function AP.resize(P)
    local W, H = P.win.width, P.win.height
    P.tabs:setWidth(W - 2 * K.PAD)
    for _, pg in pairs(P.pages) do
        pg.sp:setWidth(W)
        pg.sp:setHeight(H - P.bodyY - P.barH)
    end
    P.bar:setY(H - P.barH)
    P.bar:setWidth(W)
    AP.layoutPage(P, P.current)
end

function AP.visible(P) return P ~= nil and P.win:isVisible() end

-- 換分頁時清掉底列上一頁的結果訊息（等候中的不清）：「伺服器設定已修正」留在付費頁會看不懂（2026-10-13 standalone-mp）
function AP.select(P, id)
    if P.pages[id] == nil then id = "rules" end
    if id ~= P.current and not P.busy then P.message = nil end
    P.current = id
    P.tabs:setSelected(id, true)
    AP.hideTips(P)
    for pid, pg in pairs(P.pages) do pg.sp:setVisible(pid == id) end
    AP.layoutPage(P, id)
end

-- 全部重抓：選項（含 health）、付費方案、非 active 的紀錄、遷移狀態、原版安全屋、禁建區；玩家頁重抓目前那一頁
function AP.reload(P)
    MSH.Client.send("adminOptions", {}, function(res)
        if res.ok then
            P.options, P.values, P.loadError = res, res.values or {}, nil
            for _, id in ipairs({ "rules", "deeds", "exclusions" }) do AP.resync(P, id) end
        else
            P.loadError = res.code
        end
        AP.layoutAll(P)
    end)
    MSH.Client.send("adminPlans", {}, function(res)
        P.plans = res.ok and res or { economy = res.code }
        AP.resync(P, "paid")
        AP.layoutAll(P)
    end)
    AP.loadClaims(P)
    AP.loadZones(P)
    MSH.Client.send("adminMigration", {}, function(res)
        P.migration = res.ok and res.migration or nil
        AP.layoutPage(P, "status")
    end)
    AP.loadForeign(P)
    AP.loadSpawns(P)
    AP.pagerInvalidate(P.pager)
end

-- 需要處理的安全屋與全服用量（狀態頁）。只收最後一次送出的回覆（用量提示、代為放棄都會重抓，先送的可能晚到或逾時）
function AP.loadClaims(P)
    local seq = (P.claimsSeq or 0) + 1
    P.claimsSeq = seq
    MSH.Client.send("adminClaims", {}, function(res)
        if P.claimsSeq ~= seq then return end
        P.claimsError = not res.ok and res.code or nil
        P.claims = res.ok and res.claims or nil
        P.crash = res.ok and res.crash or nil
        P.usage = res.ok and res.usage or nil
        AP.layoutPage(P, "status")
    end)
end

-- 原版安全屋（Foreign.lua adminForeign）：讀不到時寫原因碼
function AP.loadForeign(P)
    MSH.Client.send("adminForeign", {}, function(res)
        P.foreign = res.ok and res or { error = res.code }
        AP.layoutPage(P, "foreign")
    end)
end

-- 出生點保護區的資料與壓到的屋（Spawns.lua adminSpawns）：讀不到時寫原因碼。只收最後一次送出的回覆（連按重新載入、
-- 套用後重抓時，晚到的舊回覆不蓋掉新的）。P.spawnKey：送出時的開關與邊界（AP.onSandbox 比對）
function AP.spawnKey()
    local cfg = MSH.Settings.get()
    return tostring(cfg.avoidSpawnPoints) .. "," .. tostring(cfg.spawnPointMargin)
end

function AP.loadSpawns(P)
    local seq = (P.spawnsSeq or 0) + 1
    P.spawnsSeq, P.spawnKey = seq, AP.spawnKey()
    MSH.Client.send("adminSpawns", {}, function(res)
        if P.spawnsSeq ~= seq then return end
        P.spawns = res.ok and res or { error = res.code }
        AP.layoutPage(P, "exclusions")
    end, nil)
end

-- 沙盒同步（Client 事件 "sandbox"：任一位管理員套用、或伺服器檔被改）：開著的面板在出生點的開關或邊界變了時清掉舊清單
-- 重抓，不能拿舊判定釋出（別的管理員改的也算）
function AP.onSandbox()
    local P = AP.instance
    if not AP.visible(P) or P.spawnKey == nil or P.spawnKey == AP.spawnKey() then return end
    P.spawns = nil
    AP.loadSpawns(P)
    AP.layoutPage(P, "exclusions")
end

-- 伺服器提示（Client 事件 "alert"）：多了原版屋就重抓原版安全屋頁；全服用量到門檻就重抓狀態頁的用量（提示叫人去看那一頁）；
-- zones.json 套用了就重抓排除頁的區域個數。
-- 清單有變時伺服器先推 zonesSync（AP.onZonesSync 已經重抓）才發 ZONES_RELOADED（Zones.lua take）：
-- 正在抓、或手上已是公開清單那一版就不再送（只有錯誤解除、內容沒變時個數也沒變）
function AP.onAlert(a)
    local P = AP.instance
    if type(a) ~= "table" or not AP.visible(P) then return end
    if a.code == "FOREIGN_APPEARED" then
        AP.loadForeign(P)
        AP.loadSpawns(P)
    elseif string.find(tostring(a.code), "^CAPACITY_") then
        AP.loadClaims(P)
    elseif a.code == "ZONES_RELOADED" then
        if P.zonesLoading or (P.zones ~= nil and P.zonesError == nil and P.zonesRev == MSH.Client.zones.rev) then return end
        AP.loadZones(P)
    end
end

-- 公開清單換了版本（Client 事件 "zones"：zonesSync 推播或 zones 回覆）：面板開著、和手上那一版不同才重抓
function AP.onZonesSync(z)
    local P = AP.instance
    if type(z) ~= "table" or not MSH.isInt(z.rev) or not AP.visible(P) or z.rev == P.zonesRev then return end
    AP.loadZones(P, z.rev)
end

-- 登入時安全屋變更已經暫停：補一則管理員提示。伺服器只在變成暫停的當下通知在線的管理員（Health.evaluate），
-- 開服就不符（原版預設值就不符）時沒有人在線，之後上線的管理員收不到
function AP.onLogin()
    if not AP.isAdmin() then return end
    MSH.Client.send("adminOptions", {}, function(res)
        local h = res.ok and res.health
        if type(h) ~= "table" or not h.blocked then return end
        local C = MSH.Client
        C.toast(C.alertText("HEALTH_BLOCKED", table.concat(h.blockers or {}, ",")), nil, getText("IGUI_MSH_Alert_Title"), 5)
    end)
end

-- 禁建區清單（adminZones：zones、max、rev）：排除頁只寫個數；讀不到時留著上一次的個數、另寫原因。
-- 同時只送一筆：送出中又要抓就記下來（帶 rev＝要的版本，不帶＝無條件），回覆後還不夠新才再抓一次
function AP.loadZones(P, ...)
    local want = ...
    if P.zonesLoading then
        if want == nil or P.zonesAgain == true then
            P.zonesAgain = true
        else
            P.zonesAgain = math.max(want, P.zonesAgain or want)
        end
        return
    end
    P.zonesLoading = true
    local rid = MSH.Client.send("adminZones", {}, function(res) AP.onZonesLoaded(P, res) end)
    if rid == nil then P.zonesLoading = nil end
end

function AP.onZonesLoaded(P, res)
    local again = P.zonesAgain
    P.zonesLoading, P.zonesAgain = nil, nil
    AP.onZones(P, res)
    if again ~= nil and not (again ~= true and res.ok and MSH.isInt(res.rev) and res.rev >= again) then AP.loadZones(P) end
end

-- adminZones 的回覆
function AP.onZones(P, res)
    if res.ok then
        P.zones, P.zonesMax, P.zonesError = res.zones or {}, res.max or MSH.LIMIT.MAX_ZONES, nil
        P.zonesRev = MSH.isInt(res.rev) and res.rev or nil
    else
        P.zonesError = res.code
    end
    AP.layoutPage(P, "exclusions")
end

-- 這一頁的欄位下次排版時改回伺服器值（放棄未套用的編輯）
function AP.resync(P, id)
    local pg = P.pages[id]
    pg.version, pg.errors = pg.version + 1, {}
end

function AP.layoutAll(P)
    for _, id in ipairs(AP.TABS) do AP.layoutPage(P, id) end
end

function AP.layoutPage(P, id)
    local pg = P.pages[id]
    local F = pg.flow
    F:begin(pg.sp:contentWidth())
    if id == "players" then
        AP.layoutPlayers(P, pg)
    elseif id == "paid" then
        AP.layoutPaid(P, pg)
    elseif id == "foreign" then
        AP.layoutForeign(P, pg)
    elseif P.values == nil then
        F:text("load", P.loadError and AP.codeText(P.loadError) or getText("IGUI_MSH_Admin_Loading"),
            P.loadError and "errorText" or "textMuted")
    elseif id == "status" then
        AP.layoutStatus(P, pg)
    elseif id == "rules" then
        AP.layoutHealthLine(P, pg)
        AP.layoutRules(P, pg)
    elseif id == "deeds" then
        AP.layoutDeeds(P, pg)
    else
        AP.layoutExclusions(P, pg)
    end
    F:finish()
    -- 欄位改回伺服器值、套用、增減等級都會重排：下一個 tick 重算未套用的數量（AP.updatePending）
    if AP.APPLY[id] then P.dirty = true end
    if id == P.current then AP.layoutBar(P) end
end

-- 分頁標籤；mark＝TabDirty／TabWarn（"%1 ·"／"%1 (!)"），nil＝不加記號
function AP.tabLabel(id, mark)
    local label = getText("IGUI_MSH_Admin_Tab_" .. id)
    return mark ~= nil and getText(mark, label) or label
end

-- 開窗後換分頁標籤：沒給寬度的框架 Tabs 換字會縮回字寬（Controls.lua layoutTabs），補回整列寬；AP.build 量寬時已含記號，不超出面板
function AP.markTab(P, id, mark)
    P.tabs:setItemLabel(id, AP.tabLabel(id, mark))
    P.tabs:setWidth(P.win.width - 2 * K.PAD)
end

-- 這一頁還沒套用的變更（changes, 數量）：〔套用變更〕送的與分頁記號、底列計數算的是同一批——這一輪排到、看得見的欄位
-- （反灰的照樣收，open-issues「反灰欄位」）
function AP.pending(P, pg)
    local current, base = {}, {}
    for key, f in pairs(pg.fields) do
        if f.gen == pg.flow.gen and (f.el == nil or f.el:isVisible()) then
            current[key], base[key] = AP.fieldValue(f), AP.baseValue(P, f)
        end
    end
    return AP.changedKeys(current, base)
end

-- 付費頁還沒套用的欄位數：共用欄位、幣別（一組 chip 算一項）、自動續租、各級價格；填錯的也算
function AP.pendingPlans(P, pg)
    if P.plans == nil or P.plans.economy ~= "READY" or pg.plan == nil then return 0 end
    local shared, prices, _, n = AP.gatherPlans(P, pg)
    for _ in pairs(shared) do n = n + 1 end
    local currency = shared.permanentCurrency ~= nil or shared.rentalCurrency ~= nil
    if shared.permanentCurrency ~= nil and shared.rentalCurrency ~= nil then n = n - 1 end
    for _, t in ipairs(P.plans.tiers or {}) do
        local plan = type(t.plan) == "table" and t.plan or {}
        local insure = type(t.insure) == "table" and type(t.insure.plan) == "table" and t.insure.plan or {}
        -- 〔套用變更〕也把各級保險的幣別對齊付費頁的幣別（AP.insureChanges）：上次只改成一部分時，那幾級也算這一項
        if not currency and type(t.insure) == "table" and pg.plan.currency ~= nil and insure.rentalCurrency ~= pg.plan.currency then
            currency, n = true, n + 1
        end
        for f, v in pairs(prices[t.tier] or {}) do
            if v ~= (f == "insurePrice" and insure.rentalPrice or plan[f]) then n = n + 1 end
        end
    end
    return n
end

-- 欄位改了只設 P.dirty，AP.onTick 見旗標才重算一次（不在每次按鍵重算）：數量變了才換分頁標籤、重排底列
function AP.updatePending(P)
    P.dirty = nil
    for id in pairs(AP.APPLY) do
        local pg, n = P.pages[id], nil
        if id == "paid" then
            n = AP.pendingPlans(P, pg)
        else
            local _, k = AP.pending(P, pg)
            n = k
        end
        if n ~= pg.pending then
            pg.pending = n
            AP.markTab(P, id, n > 0 and "IGUI_MSH_Admin_TabDirty" or nil)
            if id == P.current then AP.layoutBar(P) end
        end
    end
end

function AP.say(P, text, token)
    P.message, P.messageToken = text, token or "text"
    AP.layoutBar(P)
end

-- 底列：〔套用變更〕（設定頁與付費頁）、〔重新載入〕、狀態訊息
function AP.layoutBar(P)
    local F = P.barFlow
    F:begin(P.bar:getWidth())
    local ctrls = {}
    if AP.APPLY[P.current] then
        local apply = F:button("apply", getText("IGUI_MSH_Admin_Apply"), P, AP.onApply, "primary")
        apply:setEnabled(P.busy == nil and (P.current ~= "paid" or (P.plans ~= nil and P.plans.economy == "READY")))
        ctrls[1] = apply
    end
    ctrls[#ctrls + 1] = F:button("reload", getText("IGUI_MSH_Admin_Reload"), P, AP.onReload)
    local n = P.pages[P.current].pending
    if n > 0 then ctrls[#ctrls + 1] = F:label("pending", getText("IGUI_MSH_Admin_Pending", n), "warning", nil) end
    F:row(ctrls)
    if P.busy then
        F:text("msg", P.message or getText("IGUI_MSH_Admin_Busy"), P.message and P.messageToken or "textMuted")
    elseif P.message then
        F:text("msg", P.message, P.messageToken)
    end
    F:finish()
end

function AP.doReload(P)
    if P.busy then return end
    AP.say(P, nil)
    AP.reload(P)
end

-- 重抓會把有〔套用變更〕的各頁改回伺服器值（AP.resync）：還有沒套用的先問（2026-12-12 使用者照建議）
function AP.onReload(P)
    if P.busy then return end
    if P.dirty then AP.updatePending(P) end
    local n = 0
    for id in pairs(AP.APPLY) do n = n + (P.pages[id].pending or 0) end
    if n == 0 then return AP.doReload(P) end
    P.UI.Dialog.show(MSH.Client.windowOpts(P.UI, { title = getText("IGUI_MSH_Admin_ReloadConfirm"), theme = P.theme,
        danger = true,
        text = getText("IGUI_MSH_Admin_ReloadDiscard", n),
        confirmText = getText("IGUI_MSH_Admin_Reload"), cancelText = getText("UI_Cancel"),
        onResult = function(ok) if ok then AP.doReload(P) end end }))
end

-- mutation：一次一筆；10 秒沒回覆先說「等候中」，伺服器結果快取過期還沒回就說結果未知、請重新載入確認
function AP.mutate(P, command, args, done)
    if P.busy then return false end
    P.busy, P.message = command, nil
    AP.layoutBar(P)
    MSH.Client.send(command, args, function(res)
        if res.code == "NO_REPLY" and res.pending and not res.expired then
            return AP.say(P, getText("IGUI_MSH_Admin_Waiting"), "warning")
        end
        P.busy = nil
        if res.code == "NO_REPLY" then return AP.say(P, getText("IGUI_MSH_Admin_Unknown"), "warning") end
        done(res)
        AP.layoutBar(P)
    end, { mutation = true })
    return true
end

-- ===== 欄位（設定頁） =====
-- field = { key, kind = num|bool|enum|list, el | chips, value, set, order, extras, at（同步到的版本）, gen }

local function field(pg, key, kind)
    local f = pg.fields[key]
    if f == nil then
        f = { key = key, kind = kind }
        pg.fields[key] = f
    end
    f.gen = pg.flow.gen
    return f
end

-- 欄位值改回伺服器值（版本不同時；面板開啟、重新載入、該頁套用成功）
function AP.syncField(P, pg, f)
    if f.at == pg.version then return end
    f.at = pg.version
    local v = AP.effective(P.values, f.key)
    if f.kind == "num" then
        f.el:setText(tostring(v))
    elseif f.kind == "bool" then
        f.el:setChecked(v, true)
    elseif f.kind == "enum" then
        f.value = v
    else
        f.set = AP.listSet(v, f.default)
        f.extras = {}
        local known = {}
        for _, k in ipairs(f.order) do known[k] = true end
        for k in string.gmatch(v == "" and f.default or v, "[^;]+") do
            local t = MSH.trim(k)
            if t ~= "" and not known[t] then f.extras[#f.extras + 1] = t end
        end
    end
end

function AP.numField(P, pg, key, width, onEdit)
    local f = field(pg, key, "num")
    local UI, theme = P.UI, P.theme
    f.el = pg.flow:get("f:" .. key, function()
        local tf = UI.TextField.new({ x = 0, y = 0, width = width or 70, theme = theme,
            onChange = function()
                P.dirty = true
                if onEdit then onEdit(P, pg) end
            end })
        tf:setTooltip(getText("Sandbox_MinidoracatSafehouse_" .. key .. "_tooltip"))
        return tf
    end)
    if width ~= nil and f.el.width ~= width then f.el:setWidth(width) end
    AP.syncField(P, pg, f)
    AP.markError(P, f.el, pg.errors[key] and AP.errorText(key, pg.errors[key]) or nil)
    return f.el
end

function AP.boolField(P, pg, key, label, onEdit)
    local f = field(pg, key, "bool")
    f.el = pg.flow:checkbox("f:" .. key, label or "", P, function()
        P.dirty = true
        if onEdit then onEdit(P, pg) end
    end)
    if f.el.setTooltip then f.el:setTooltip(getText("Sandbox_MinidoracatSafehouse_" .. key .. "_tooltip")) end
    AP.syncField(P, pg, f)
    return f.el
end

-- 單選 chips；labels[i]＝第 i 個值的文字
function AP.enumField(P, pg, key, labels, onEdit)
    local f = field(pg, key, "enum")
    AP.syncField(P, pg, f)
    f.chips = f.chips or {}
    for i, label in ipairs(labels) do
        local b = pg.flow:button("f:" .. key .. ":" .. i, label, P, AP.onEnumChip, "chip")
        b.internal, b.field, b.page, b.onEdit = i, f, pg, onEdit
        b:setActive(f.value == i)
        f.chips[i] = b
    end
    return f.chips
end

function AP.onEnumChip(P, b)
    local f = b.field
    f.value, P.dirty = b.internal, true
    for _, c in ipairs(f.chips) do c:setActive(c.internal == f.value) end
    if b.onEdit then b.onEdit(P, b.page) end
end

-- 多選 chips；options = { { key, label } }
function AP.listField(P, pg, key, options, default)
    local f = field(pg, key, "list")
    f.default, f.order = default, {}
    for i, o in ipairs(options) do f.order[i] = o.key end
    AP.syncField(P, pg, f)
    local chips = {}
    for _, o in ipairs(options) do
        local b = pg.flow:button("f:" .. key .. ":" .. o.key, o.label, P, AP.onListChip, "chip")
        b.internal, b.field = o.key, f
        b:setActive(f.set[o.key] == true)
        chips[#chips + 1] = b
    end
    return chips
end

function AP.onListChip(P, b)
    local f = b.field
    f.set[b.internal], P.dirty = not f.set[b.internal] or nil, true
    b:setActive(f.set[b.internal] == true)
end

-- 欄位錯誤：rev 16 setInvalid（textFieldInvalid）；沒有就放進 tooltip
function AP.markError(P, el, message)
    if el.setInvalid and P.UI.CAPABILITIES.textFieldInvalid then
        el:setInvalid(message ~= nil, message)
    elseif message ~= nil then
        el:setTooltip(message)
    end
end

function AP.fieldValue(f)
    if f.kind == "num" then
        local t = MSH.trim(f.el:getText())
        return tonumber(t) or t   -- 不是數字原樣送進檢查，回 OUT_OF_RANGE
    elseif f.kind == "bool" then
        return f.el:getChecked()
    elseif f.kind == "enum" then
        return f.value
    end
    return AP.listText(f.set, f.order, f.extras)
end

function AP.baseValue(P, f)
    local v = AP.effective(P.values, f.key)
    if f.kind == "list" then return AP.listText(AP.listSet(v, f.default), f.order, f.extras) end
    return v
end

-- 表單一列：左邊選項名（固定欄寬），右邊控制項
function AP.formRow(pg, key, labelW, ctrls)
    local l = pg.flow:label("l:" .. key, AP.optionLabel(key))
    l:setWidth(labelW)
    local row = { l }
    for _, c in ipairs(ctrls) do row[#row + 1] = c end
    pg.flow:row(row)
end

function AP.labelWidth(keys)
    local w = 0
    for _, k in ipairs(keys) do w = math.max(w, K.textW(UIFont.Small, AP.optionLabel(k))) end
    return w + K.GAP
end

-- ===== 規則頁 =====

-- 規則頁頂只留一行健檢結果與〔查看狀態〕（設計稿 admin-v1）：表格與立刻生效的按鈕在狀態頁
function AP.layoutHealthLine(P, pg)
    local h = P.options and P.options.health or {}
    local F = pg.flow
    local line = F:label("health", getText(h.blocked and "IGUI_MSH_Admin_HealthLineBlocked" or "IGUI_MSH_Admin_Healthy"),
        h.blocked and "warning" or "textMuted", nil)
    F:row({ line, F:button("viewStatus", getText("IGUI_MSH_Admin_ViewStatus"), P, AP.onViewStatus, nil) })
end

function AP.onViewStatus(P) AP.select(P, "status") end

-- 卡片兩欄（欄寬不夠退單欄，照 AP.RULE_CARDS 的順序往下排）：分欄時直接設 flow 的左右縮排（K.flow 的 x、r）
function AP.layoutRules(P, pg)
    local F = pg.flow
    local colW = math.floor((F.width - 3 * K.PAD) / 2)
    local lws, need = {}, 0
    for i, c in ipairs(AP.RULE_CARDS) do
        lws[i] = AP.labelWidth(c.keys)
        need = math.max(need, lws[i])
    end
    local two = colW - 2 * K.PAD >= need + AP.CARD_CTRL_W
    local ys = { F.y, F.y }
    for i, c in ipairs(AP.RULE_CARDS) do
        local col = two and c.col or 1
        if two then F.x, F.r, F.y = (col - 1) * (colW + K.PAD), (2 - col) * (colW + K.PAD), ys[col] end
        F:card()
        F:text("h:" .. c.id, getText(c.head), "text", UIFont.Medium)
        for _, key in ipairs(c.keys) do AP.ruleRow(P, pg, key, lws[i]) end
        F:cardEnd()
        ys[col] = F.y
    end
    F.x, F.r, F.y = 0, 0, math.max(ys[1], ys[2])
end

-- 規則頁一列。遠距拿取格數（使用者 2026-10-21）只在選「可以遠距拿」時能改；在家清除的屋齡門檻（2026-11-25）開關沒勾時反灰
-- （同地契掉落欄）
function AP.ruleRow(P, pg, key, lw)
    local o = Settings.BY_KEY[key]
    local onEdit = AP.RULE_RELAYOUT[key] and AP.onRelayout or nil
    local ctrls
    if o.type == "enum" then
        local labels = {}
        for i = 1, o.values do labels[i] = getText("Sandbox_MinidoracatSafehouse_" .. key .. "_option" .. i) end
        ctrls = AP.enumField(P, pg, key, labels, onEdit)
    elseif o.type == "bool" then
        ctrls = { AP.boolField(P, pg, key, nil, onEdit) }
    else
        ctrls = { AP.numField(P, pg, key, AP.fieldW(key, 70), onEdit) }
        if key == "FreeMaxArea" then ctrls[2] = AP.areaEqLabel(pg, key) end
        if key == "StorageReach" then
            ctrls[1]:setEnabled(pg.fields.StorageMode.value == Settings.STORAGE.REMOTE)
        elseif key == "ClearZombiesAfterHours" then
            ctrls[1]:setEnabled(pg.fields.ClearZombiesAtHome.el:getChecked())
        end
    end
    AP.formRow(pg, key, lw, ctrls)
    if key == "FreeMaxSide" and AP.bigSideWarn(P, pg, key) then AP.bigSideHelp(P, pg) end
    local help = AP.RULE_HELP[key]
    if help ~= nil then pg.flow:text(help[1], getText(help[2]), "textMuted") end
end

-- 伺服器狀態（health detail）、遷移狀態、全服用量、targeted recovery。不符的伺服器設定排成「設定｜目前值｜建議值｜原因」表，必要與建議
--   兩組共用欄位、組間留兩倍間距（使用者 2026-10-11：只列選項名看不懂、逐句說明又太複雜）；必要設定有〔修正伺服器設定〕，
--   建議設定每列最右一個〔套用〕（使用者 2026-10-12：一個一個選擇套用、表格列出目前值和建議值）
function AP.layoutStatus(P, pg)
    local F = pg.flow
    local h = P.options and P.options.health or {}
    AP.markTab(P, "status", h.blocked and "IGUI_MSH_Admin_TabWarn" or nil)
    local need, needNotes = AP.settingRows(h.blockers, h, "Need_")
    local suggest, suggestNotes = AP.settingRows(h.warnings, h, "Suggest_")
    local cols = AP.settingCols(AP.SETTING_HEADS, need, suggest)
    F:text("h:health", getText("IGUI_MSH_Admin_HealthHead"), "text", UIFont.Medium)
    if h.blocked then
        F:text("hb", getText("IGUI_MSH_Admin_NeedHead"), "warning")
        for i, k in ipairs(needNotes) do F:text("hx" .. i, getText("IGUI_MSH_Admin_Need_" .. k), "text") end
        if #need > 0 then
            F:text("hy", getText("IGUI_MSH_Admin_NeedWhy"), "textMuted")
            AP.settingTable(P, F, "hb", need, cols, AP.SETTING_HEADS, false)
            AP.layoutFix(P, F, h)
        end
    else
        F:text("hb", getText("IGUI_MSH_Admin_Healthy"), "text")
    end
    if #suggest + #suggestNotes > 0 then
        F.y = F.y + K.GAP
        F:text("hw", getText("IGUI_MSH_Admin_SuggestHead"), "text")
        local canChange = AP.canChangeOptions()
        AP.settingTable(P, F, "hw", suggest, cols, #need == 0 and AP.SETTING_HEADS or nil, canChange)
        for i, k in ipairs(suggestNotes) do F:text("hz" .. i, getText("IGUI_MSH_Admin_Suggest_" .. k), "text") end
        -- 必要表底下已經寫過一次
        if #suggest > 0 and #need == 0 and not canChange then
            F:text("hwn", getText("IGUI_MSH_Admin_FixNoPerm"), "textMuted")
        end
    end
    F.y = F.y + K.GAP
    local sw = P.options and P.options.settingsWarnings
    if type(sw) == "table" and #sw > 0 then
        local names = {}
        for i, k in ipairs(sw) do names[i] = AP.optionLabel(k) end
        F:text("hs", getText("IGUI_MSH_Admin_SettingsWarnings", table.concat(names, getText("IGUI_MSH_Admin_ListSep"))),
            "warning")
    end
    if h.hostile then F:text("hh", getText("IGUI_MSH_Admin_Hostile"), "warning") end
    F:text("hr", getText("IGUI_MSH_Admin_Reconcile", AP.timeText(h.lastSuccessAt), h.pendingRepair or 0,
        math.floor((h.longestDriftMs or 0) / 1000), h.interference or 0), "textMuted")
    if type(h.suppressed) == "number" and h.suppressed > 0 then
        F:text("hp", getText("IGUI_MSH_Admin_Suppressed", h.suppressed), "textMuted")
    end
    local lr = h.lastRecovery
    if type(lr) == "table" then
        F:text("hl", getText("IGUI_MSH_Admin_LastRecovery", lr.claimId or "-", lr.action or "-", lr.code or "-",
            AP.timeText(lr.at)), "textMuted")
    end
    AP.layoutMigration(P, pg)
    AP.layoutUsage(P, pg)
    AP.layoutRecovery(P, pg)
end

-- 全服用量（卡 #484）：間數、名單名字、釋出紀錄各一列（項目｜目前｜上限｜滿了會怎樣），到提示門檻用 warning 色
function AP.layoutUsage(P, pg)
    local u = P.usage
    if type(u) ~= "table" then return end
    local F, rows = pg.flow, {}
    for i, c in ipairs(MSH.CAPACITY) do
        local n, limit = tonumber(u[c.id]) or 0, MSH.LIMIT[c.limit]
        local pct = math.floor(n * 100 / limit)
        rows[i] = { name = getText("IGUI_MSH_Admin_Usage_" .. c.id), now = n .. " (" .. pct .. "%)", want = tostring(limit),
            why = getText("IGUI_MSH_Admin_UsageNote_" .. c.id), token = pct >= MSH.CAPACITY_WARN and "warning" or nil }
    end
    F.y = F.y + K.GAP
    F:text("h:us", getText("IGUI_MSH_Admin_UsageHead"), "text", UIFont.Medium)
    AP.settingTable(P, F, "us", rows, AP.settingCols(AP.USAGE_HEADS, rows, {}), AP.USAGE_HEADS, false)
end

-- 不符的伺服器設定 → 表格列 { name, now, want, why }（目前值、建議值照伺服器送來的 current／wants，Health.lua）；
--   沒有建議值的（沙盒、資料檔讀不到）放第二個回傳值，寫成段落
function AP.settingRows(list, h, kind)
    local rows, notes = {}, {}
    local wants = type(h.wants) == "table" and h.wants or {}
    local now = type(h.current) == "table" and h.current or {}
    for _, k in ipairs(type(list) == "table" and list or {}) do
        local want = wants[k]
        if want ~= nil then
            rows[#rows + 1] = { name = k, now = tostring(now[k] or "-"), want = tostring(want),
                why = getText("IGUI_MSH_Admin_" .. kind .. k) }
        else
            notes[#notes + 1] = k
        end
    end
    return rows, notes
end

-- 表頭四欄的翻譯鍵：伺服器設定兩張表、全服用量表
AP.SETTING_HEADS = { "IGUI_MSH_Admin_ColSetting", "IGUI_MSH_Admin_ColNow", "IGUI_MSH_Admin_ColWant", "IGUI_MSH_Admin_ColWhy" }
AP.USAGE_HEADS = { "IGUI_MSH_Admin_ColItem", "IGUI_MSH_Admin_ColNow", "IGUI_MSH_Admin_ColLimit", "IGUI_MSH_Admin_ColNote" }

-- 兩張表共用欄位的 x：寬度照表頭與兩張表全部的列量（左緣對齊）
function AP.settingCols(heads, a, b)
    local nameW = K.textW(UIFont.Small, getText(heads[1]))
    local nowW = K.textW(UIFont.Small, getText(heads[2]))
    local wantW = K.textW(UIFont.Small, getText(heads[3]))
    for _, rows in ipairs({ a, b }) do
        for _, r in ipairs(rows) do
            nameW = math.max(nameW, K.textW(UIFont.Small, r.name))
            nowW = math.max(nowW, K.textW(UIFont.Small, r.now))
            wantW = math.max(wantW, K.textW(UIFont.Small, r.want))
        end
    end
    local xNow = K.PAD + nameW + 2 * K.GAP
    local xWant = xNow + nowW + 2 * K.GAP
    return { xNow = xNow, xWant = xWant, xWhy = xWant + wantW + 2 * K.GAP }
end

-- 一張四欄的表（heads＝表頭的翻譯鍵，nil＝不畫表頭）：設定名與值一行，最後一欄換行；列的 token＝目前值的顏色；apply＝每列最右一個〔套用〕
--   （AP.onFix 讀按鈕上的 mshOption）。列高照原因的行數與按鈕高，同列的字垂直置中
function AP.settingTable(P, F, key, rows, cols, heads, apply)
    local lh = K.fontH(UIFont.Small) + 2
    local whyW = F.width - K.PAD - cols.xWhy
    local function cell(k, text, x, y, token)
        local l = F:label(k, text, token)
        l:setX(x)
        l:setY(y)
    end
    if heads and #rows > 0 then
        for i, x in ipairs({ K.PAD, cols.xNow, cols.xWant, cols.xWhy }) do
            cell(key .. "h" .. i, getText(heads[i]), x, F.y, "textMuted")
        end
        F.y = F.y + lh + 2
    end
    for i, r in ipairs(rows) do
        local b, bw, bh = nil, 0, 0
        if apply then
            b = F:button(key .. i .. "a", getText("IGUI_MSH_Admin_ApplyOne"), P, AP.onFix)
            b.mshOption = r.name
            b:setEnabled(not P.fixBusy and #AP.fixCommands(P.options.health, { r.name }) > 0)
            bw, bh = b.width + K.GAP, b.height
        end
        local lines = K.wrap(P.UI, r.why, math.max(1, whyW - bw), UIFont.Small)
        local y, rowH = F.y, math.max(#lines * lh, bh, lh)
        local ty = y + math.floor((rowH - lh) / 2)
        cell(key .. i .. "n", r.name, K.PAD, ty)
        cell(key .. i .. "c", r.now, cols.xNow, ty, r.token)
        cell(key .. i .. "w", r.want, cols.xWant, ty)
        local wy = y + math.floor((rowH - #lines * lh) / 2)
        for j, line in ipairs(lines) do cell(key .. i .. "r" .. j, line, cols.xWhy, wy + (j - 1) * lh, "textMuted") end
        if b ~= nil then
            b:setX(F.width - K.PAD - b.width)
            b:setY(y + math.floor((rowH - bh) / 2))
        end
        F.y = y + rowH + 2
    end
    F.y = F.y + K.GAP - 2
end

-- 〔修正伺服器設定〕：帳號能改伺服器設定才有按鈕，否則只寫請伺服器主改。一般樣式：狀態頁的修正逐項確認，不搶主按鈕
function AP.layoutFix(P, F, h)
    if #AP.fixCommands(h) == 0 then return end
    if not AP.canChangeOptions() then return F:text("hn", getText("IGUI_MSH_Admin_FixNoPerm"), "textMuted") end
    local b = F:button("hfix", getText("IGUI_MSH_Admin_Fix"), P, AP.onFix)
    b:setEnabled(not P.fixBusy)
    F:row({ b })
    -- 翻譯包可能在原版按鈕名後面多一個空白（sh-adminfix-1011b 德文：「ansehen “」）
    F:text("hn", getText("IGUI_MSH_Admin_FixHow", MSH.trim(getText("IGUI_AdminPanel_SeeServerOptions"))), "textMuted")
end

-- 走原版伺服器設定畫面同一條路（ISServerOptions.lua:184 /changeoption、:220 /reloadoptions）：引擎檢查帳號的
--   ChangeAndReloadServerOptions 並寫 admin log（ChangeOptionCommand.java:26-51）；/reloadoptions 重讀設定檔再送給所有玩家
--   （ReloadOptionsCommand.java、GameServer.sendOptionsToClients）。keys 預設是全部必要設定，只送還列在必要或建議清單上的
--   （重抓狀態後送出的那幾項都沒指令了＝改好了）。選項名只收英數、值只收英數與逗號（ChatStreams 的串流清單）：
--   參數照引號切（CommandBase.java:210-213），引號拆不壞指令
function AP.fixCommands(h, keys)
    local cmds, lines = {}, {}
    h = type(h) == "table" and h or {}
    local wants = type(h.wants) == "table" and h.wants or {}
    local listed = {}
    for _, list in ipairs({ h.blockers, h.warnings }) do
        for _, k in ipairs(type(list) == "table" and list or {}) do listed[k] = true end
    end
    keys = keys or h.blockers
    for _, k in ipairs(type(keys) == "table" and keys or {}) do
        local v = wants[k]
        if listed[k] and v ~= nil and string.match(tostring(k), "^%w+$") and string.match(tostring(v), "^[%w,]+$") then
            cmds[#cmds + 1] = "/changeoption " .. k .. " \"" .. v .. "\""
            lines[#lines + 1] = k .. " = " .. v
        end
    end
    if #cmds > 0 then cmds[#cmds + 1] = "/reloadoptions" end
    return cmds, lines
end

-- 原版伺服器設定畫面同一個權限（ISServerOptions.lua:32、119）
function AP.canChangeOptions()
    local p = getPlayer()
    local role = p and p:getRole()
    return role ~= nil and role:hasCapability(Capability.ChangeAndReloadServerOptions) == true
end

-- 〔修正伺服器設定〕（全部必要設定）與建議表每列的〔套用〕（按鈕上的 mshOption 那一項）共用：確認後送原版指令，
--   AP.FIX_WAIT_MS 後重抓狀態
function AP.onFix(P, button)
    local keys = button ~= nil and button.mshOption ~= nil and { button.mshOption } or nil
    local cmds, lines = AP.fixCommands(P.options and P.options.health, keys)
    if #cmds == 0 or P.fixBusy then return end
    P.UI.Dialog.show(MSH.Client.windowOpts(P.UI, { title = getText("IGUI_MSH_Admin_Fix"), theme = P.theme,
        text = getText("IGUI_MSH_Admin_FixText", table.concat(lines, "\n")),
        confirmText = getText(keys and "IGUI_MSH_Admin_ApplyOne" or "IGUI_MSH_Admin_Fix"), cancelText = getText("UI_Cancel"),
        onResult = function(ok)
            if not ok or P.fixBusy then return end
            for _, c in ipairs(cmds) do SendCommandToServer(c) end
            P.fixBusy, P.fixDue, P.fixKeys = true, getTimestampMs() + AP.FIX_WAIT_MS, keys
            AP.say(P, getText("IGUI_MSH_Admin_FixSent"), "textMuted")
            AP.layoutPage(P, "status")
        end }))
end

-- 送出 AP.FIX_WAIT_MS 後只重抓狀態（欄位不重設：還沒套用的規則編輯留著），看送出的那幾項是不是都改好了
function AP.checkFix(P)
    local keys = P.fixKeys
    MSH.Client.send("adminOptions", {}, function(res)
        P.fixBusy, P.fixKeys = nil, nil
        if res.ok then P.options = res end
        local done = res.ok and #AP.fixCommands(res.health, keys) == 0
        AP.say(P, getText(done and "IGUI_MSH_Admin_FixDone" or "IGUI_MSH_Admin_FixLater"), done and "text" or "warning")
        AP.layoutPage(P, "status")
        AP.layoutPage(P, "rules")   -- 頂端那一行健檢結果
    end)
end

-- 遷移（自動接管原版安全屋，§9）：狀態、等待原因、已接管與依原因略過的筆數、這次開服的當機修復
AP.MIG_SKIPS = { "BAD_RECT", "BAD_OWNER", "IDENTITY", "DUPLICATE_RECT", "DUPLICATE_ID", "OVER_CAP" }
function AP.layoutMigration(P, pg)
    local m = P.migration
    if type(m) ~= "table" then return end
    local F = pg.flow
    local state = m.state == "waiting" and "waiting" or (m.state == "done" and "done" or "none")
    F:text("mg", getText("IGUI_MSH_Admin_Migration", getText("IGUI_MSH_Admin_Mig_" .. state)),
        state == "waiting" and "warning" or "textMuted")
    if state == "none" then return end
    if state == "waiting" and m.reason ~= nil then
        F:text("mw", getText("IGUI_MSH_Admin_MigWait_" .. tostring(m.reason)), "warning")
    end
    F:text("ma", getText("IGUI_MSH_Admin_MigAdopted", tonumber(m.adopted) or 0), "textMuted")
    local parts, total = {}, 0
    local skipped = type(m.skipped) == "table" and m.skipped or {}
    for _, code in ipairs(AP.MIG_SKIPS) do
        local n = tonumber(skipped[code])
        if n ~= nil and n > 0 then
            total = total + n
            parts[#parts + 1] = getText("IGUI_MSH_Admin_MigSkip_" .. code, n)
        end
    end
    if total > 0 then
        F:text("ms", getText("IGUI_MSH_Admin_MigSkipped", total, table.concat(parts, getText("IGUI_MSH_Admin_ListSep"))),
            "textMuted")
        F:text("mf", getText("IGUI_MSH_Admin_MigSkipFile", tostring(m.file or "-")), "textMuted")
    end
    local fixed = (tonumber(m.restored) or 0) + (tonumber(m.reattached) or 0)
    if fixed > 0 then
        F:text("mr", getText("IGUI_MSH_Admin_MigRepaired", fixed), "textMuted")
    end
end

-- 非 active 的紀錄；quarantined 可重新綁定或釋出（§10.6 targeted recovery，不做地圖瀏覽與傳送）。
-- 當機補回（Journal.lua）：這次開機自動補回的間數一行；CRASH_UNCONFIRMED 的列底下一行說明怎麼決定
function AP.layoutRecovery(P, pg)
    local F = pg.flow
    F.y = F.y + K.GAP
    F:text("h:rec", getText("IGUI_MSH_Admin_RecoveryHead"), "text", UIFont.Medium)
    local restored = P.crash and tonumber(P.crash.restored) or 0
    if restored > 0 then F:text("cr:n", getText("IGUI_MSH_Admin_CrashRestored", restored), "textMuted") end
    if P.claimsError ~= nil then return F:text("rc", AP.codeText(P.claimsError), "errorText", nil) end
    if P.claims == nil then return F:text("rc", getText("IGUI_MSH_Admin_Loading"), "textMuted") end
    if #P.claims == 0 then return F:text("rc", getText("IGUI_MSH_Admin_RecoveryNone"), "textMuted") end
    local unconfirmed = false
    for i, c in ipairs(P.claims) do
        local l = F:label("rc" .. i, getText("IGUI_MSH_Admin_RecoveryRow", c.claimId, AP.lifeText(c.lifecycle),
            tostring(c.quarantineReason or "-"), tostring(c.owner or "-")))
        local row = { l }
        if c.lifecycle == MSH.LIFECYCLE.QUARANTINED then
            local rb = F:button("rcb" .. i, getText("IGUI_MSH_Admin_Rebind"), P, AP.onRebind)
            local rr = F:button("rcr" .. i, getText("IGUI_MSH_Admin_ForceRelease"), P, AP.onForceRelease, "danger")
            rb.internal, rr.internal = c, c
            rb:setEnabled(P.busy == nil)
            rr:setEnabled(P.busy == nil)
            row[2], row[3] = rb, rr
        end
        F:row(row)
        if c.quarantineReason == "CRASH_UNCONFIRMED" then unconfirmed = true end
    end
    if unconfirmed then F:text("cr:hint", getText("IGUI_MSH_Admin_CrashHint"), "textMuted") end
end

-- 原版安全屋頁（不歸本 MOD 管、不會被閒置收回；使用者 2026-10-23 設計稿 safehouse-foreign-1023，同日改成自己一頁：
-- 間數多時不跟規則頁的設定混在一起）。每間一列標題＋〔傳送〕〔釋出...〕，下面三行：屋主、成員數、大小、左上角；
-- 多久沒人進去（超過 IdleDays 用 warning，也寫出天數：不只靠顏色）；來源
AP.DAY_MS = 86400000
function AP.layoutForeign(P, pg)
    local F, f = pg.flow, P.foreign
    if f == nil then return F:text("fo", getText("IGUI_MSH_Admin_Loading"), "textMuted") end
    if f.error ~= nil then return F:text("fo", AP.codeText(f.error), "errorText") end
    if f.count == 0 then return F:text("fo", getText("IGUI_MSH_Admin_ForeignNone"), "textMuted") end
    F:text("fo:i", getText("IGUI_MSH_Admin_ForeignIntro"), "textMuted")
    if f.stale > 0 then
        F:text("fo", getText("IGUI_MSH_Admin_ForeignStale", f.count, f.stale, f.idleDays), "warning")
    else
        F:text("fo", getText("IGUI_MSH_Admin_ForeignCount", f.count), "text")
    end
    local canTp = MSH.ZoneList ~= nil and MSH.ZoneList.canTeleport()
    for i, r in ipairs(f.list) do AP.foreignRow(P, F, i, r, f.idleDays, canTp) end
    if f.more > 0 then F:text("fo:m", getText("IGUI_MSH_Admin_ForeignMore", f.more, #f.list), "textMuted") end
    if not canTp then F:text("fo:tp", getText("IGUI_MSH_ZoneList_NoTeleport"), "textMuted") end
end

function AP.foreignRow(P, F, i, r, days, canTp)
    local k, rc = "fo" .. i, r.rect
    local tp = F:button(k .. "t", getText("IGUI_MSH_ZoneList_Teleport"), P, AP.onForeignTeleport)
    local rel = F:button(k .. "r", getText("IGUI_MSH_Admin_ForceRelease"), P, AP.onForeignRelease, "danger")
    tp.internal, rel.internal = r, r
    tp:setEnabled(canTp)
    rel:setEnabled(P.busy == nil)
    F:row({ F:label(k, AP.foreignName(r)), tp, rel })
    F:text(k .. ":a", getText("IGUI_MSH_Admin_ForeignWho", r.owner, r.members, rc.w, rc.h, rc.x, rc.y), "textMuted")
    local stale = days > 0 and r.idleMs > days * AP.DAY_MS
    F:text(k .. ":b", stale and getText("IGUI_MSH_Admin_ForeignStaleRow", math.floor(r.idleMs / AP.DAY_MS), days)
        or AP.idleText(r.idleMs), stale and "warning" or "textMuted")
    local why = r.origin == "skip" and getText("IGUI_MSH_Admin_ForeignSkip_" .. tostring(r.reason))
        or getText("IGUI_MSH_Admin_Foreign_" .. tostring(r.origin))
    F:text(k .. ":c", why, "textMuted")
end

function AP.foreignName(r) return r.title ~= "" and r.title or r.owner end

-- 多久沒人進去：滿 1 天寫天數、滿 1 小時寫小時，不到 1 小時另一句
function AP.idleText(ms)
    local h = math.floor(ms / 3600000)
    if h >= 24 then return getText("IGUI_MSH_Admin_ForeignIdleDays", math.floor(h / 24)) end
    if h >= 1 then return getText("IGUI_MSH_Admin_ForeignIdleHours", h) end
    return getText("IGUI_MSH_Admin_ForeignIdleRecent")
end

-- 〔傳送〕：同禁建區視窗送原版 /teleportto 到範圍中央那格（ZoneList.sendTeleport；沒有 TeleportToCoordinates 時按鈕停用）
function AP.onForeignTeleport(P, b)
    local r, ZL = b.internal, MSH.ZoneList
    if ZL == nil or not ZL.canTeleport() then return end
    local x, y = r.rect.x + math.floor(r.rect.w / 2), r.rect.y + math.floor(r.rect.h / 2)
    ZL.sendTeleport(x, y, 0)
    AP.say(P, getText("IGUI_MSH_ZoneList_Teleported", AP.foreignName(r), x, y), "text")
end

-- 〔釋出...〕：danger 確認框，確定才送 adminForeignRelease（伺服器要範圍、屋主、原版建立時間都對上才移除）
function AP.onForeignRelease(P, b)
    local r = b.internal
    local name = AP.foreignName(r)
    P.UI.Dialog.show(MSH.Client.windowOpts(P.UI, { title = getText("IGUI_MSH_Admin_ForeignReleaseTitle"), theme = P.theme,
        danger = true, text = getText("IGUI_MSH_Admin_ForeignReleaseText", name, r.owner),
        confirmText = getText("IGUI_MSH_Admin_ReleaseConfirm"), cancelText = getText("UI_Cancel"),
        onResult = function(ok)
            if not ok then return end
            local args = { rect = MSH.Rect.copy(r.rect), owner = r.owner, created = r.created }
            AP.mutate(P, "adminForeignRelease", args, function(res)
                if res.ok then
                    AP.say(P, getText("IGUI_MSH_Admin_ForeignReleased", name), "text")
                else
                    AP.say(P, AP.codeText(res.code), "errorText")
                end
                AP.loadForeign(P)
                AP.loadSpawns(P)
            end)
        end }))
end

function AP.lifeText(lc) return getText("IGUI_MSH_Admin_Life_" .. tostring(lc)) end

function AP.recoverDone(P, res)
    if res.ok then
        AP.say(P, getText("IGUI_MSH_Admin_Recovered", res.claimId or "-"), "text")
    else
        AP.say(P, AP.codeText(res.code), "errorText")
    end
    AP.reload(P)
end

function AP.onRebind(P, b)
    local c = b.internal
    P.UI.Dialog.show(MSH.Client.windowOpts(P.UI, { title = getText("IGUI_MSH_Admin_Rebind"), theme = P.theme,
        text = getText("IGUI_MSH_Admin_RebindText", c.claimId),
        input = { text = c.owner or "", placeholder = getText("IGUI_MSH_Admin_OwnerPlaceholder") },
        confirmText = getText("IGUI_MSH_Admin_Rebind"), cancelText = getText("UI_Cancel"),
        onResult = function(ok, input)
            if not ok then return end
            local who = MSH.trim(input or "")
            local args = { claimId = c.claimId, action = "rebind" }
            if who ~= "" and who ~= c.owner then
                if not MSH.validUsername(who) then return AP.say(P, AP.codeText("BAD_USER"), "errorText") end
                args.targetUsername = who
            end
            AP.mutate(P, "adminRecover", args, function(res) AP.recoverDone(P, res) end)
        end }))
end

function AP.onForceRelease(P, b)
    local c = b.internal
    P.UI.Dialog.show(MSH.Client.windowOpts(P.UI, { title = getText("IGUI_MSH_Admin_ReleaseConfirm"), theme = P.theme,
        danger = true,
        text = getText("IGUI_MSH_Admin_ForceReleaseText", c.claimId, tostring(c.owner or "-")),
        confirmText = getText("IGUI_MSH_Admin_ReleaseConfirm"), cancelText = getText("UI_Cancel"),
        onResult = function(ok)
            if ok then
                AP.mutate(P, "adminRecover", { claimId = c.claimId, action = "release" },
                    function(res) AP.recoverDone(P, res) end)
            end
        end }))
end

-- ===== 地契頁 =====

function AP.economyReady(P) return P.plans ~= nil and P.plans.economy == "READY" end

-- 啟用的等級數（沙盒 TiersEnabled）：不是輸入框，是表格底下的〔新增第 N 級〕〔移除第 N 級〕（使用者 2026-10-12：
-- 「管理員要添加才那麼多，預設顯示 3 個就好，顯示可以設定的上限」）。值放在欄位的 value，按〔套用變更〕才送出
function AP.tierField(P, pg)
    local f = field(pg, "TiersEnabled", "enum")
    f.kind, f.el = "enum", nil   -- 舊版這欄是輸入框（熱重載後沿用的欄位）
    AP.syncField(P, pg, f)
    return f
end

function AP.onTierAdd(P)
    local pg = P.pages.deeds
    local f = pg.fields.TiersEnabled
    if f and f.value < MSH.MAX_TIER then f.value = f.value + 1 end
    AP.layoutPage(P, pg.id)
end

function AP.onTierRemove(P)
    local pg = P.pages.deeds
    local f = pg.fields.TiersEnabled
    if f and f.value > 1 then f.value = f.value - 1 end
    AP.layoutPage(P, pg.id)
end

function AP.onRelayout(P, pg) AP.layoutPage(P, pg.id) end

-- 面積在外框前面（使用者 2026-10-12：以格數為主），面積框旁邊寫「（24 × 24）」。名額三欄是數字（使用者 2026-10-15：
-- 每一級設免費、可買、可租幾個），最後一欄「每人最多」＝三個相加，只顯示
AP.DEED_COLS = { "Tier", "Area", "Side", "Loot", "Craft", "Free", "Buy", "Rent", "Max" }
AP.DEED_MIN_W = { Tier = 40, Side = 56, Area = 64, Loot = 56, Craft = 70, Free = 44, Buy = 44, Rent = 44, Max = 56 }
AP.DEED_FIELD_W = { Side = 52, Area = 60, Loot = 52, Free = 44, Buy = 44, Rent = 44 }   -- 下限；實際寬度見 AP.fieldW
AP.DEED_FIELD_KEY = { Side = "Side", Area = "Area", Loot = "LootChance", Free = "FreeSlots", Buy = "BuySlots",
    Rent = "RentSlots" }
-- TextField 文字區兩側內距（Controls.lua FIELD_PAD 6＋TEXTBOX_INSET 2，各兩側）再留 4 格餘裕：placeholder 寬＋這個＝不截字
AP.FIELD_CHROME = 20
-- 預設高 800：1080p 下付費頁與規則頁不用捲（使用者 2026-10-11 620 時付費頁要捲）；K.center 夾到螢幕高，可再拉大小
AP.PANEL_W, AP.PANEL_H, AP.MIN_H = 780, 800, 400
AP.FIX_WAIT_MS = 3000   -- 〔套用必要設定〕送出後多久重抓狀態（伺服器 Health 每 500 ms 重讀設定）
AP.SCROLL_GUTTER = 12   -- ScrollPanel 右側固定保留的捲軸槽（ScrollPanel:contentWidth）

-- 整數上限的位數（不用 tostring：1e9 會印成科學記號）
function AP.digits(max)
    local d, n = 1, math.floor(math.abs(max))
    while n >= 10 do d, n = d + 1, math.floor(n / 10) end
    return d
end

-- 一個數字欄最寬合法值的寬度：整數部分＝上限的位數 × 目前字型最寬的數字（0–9 逐一量，比例字型也不低估），
-- 小數（掉落機率）再加小數點與兩位；下限為負時加負號。用 getTextManager():MeasureStringX 量（同 placeholder 那次），
-- 不猜字型倍率（繁中 200% 字型實機「1600」被裁成「160(」）。只在排版時呼叫，不在 render
function AP.numberTextW(lo, hi, decimals)
    local digitW = 0
    for d = 0, 9 do digitW = math.max(digitW, K.textW(UIFont.Small, tostring(d))) end
    local w = AP.digits(hi) * digitW
    if decimals then w = w + K.textW(UIFont.Small, ".") + decimals * digitW end
    if lo ~= nil and lo < 0 then w = w + K.textW(UIFont.Small, "-") end
    return w
end

-- 數字輸入框寬：最寬合法值＋兩側內距；minW 只當下限
function AP.sampleW(textW, minW)
    return math.max(minW or 0, textW + AP.FIELD_CHROME)
end

-- 沙盒選項的數字框寬
function AP.fieldW(key, minW)
    local o = Settings.BY_KEY[key]
    return AP.sampleW(AP.numberTextW(o.min, o.max, o.type == "double" and 2 or nil), minW)
end

-- 付費頁欄位寬（範圍見 AP.PLAN_RANGE）
function AP.planFieldW(fieldName, minW)
    local r = AP.PLAN_RANGE[fieldName]
    return AP.sampleW(AP.numberTextW(r[1], r[2]), minW)
end

function AP.deedFieldW(c) return AP.fieldW("Tier1" .. AP.DEED_FIELD_KEY[c], AP.DEED_FIELD_W[c]) end

-- 面積框旁的「（24 × 24）」（使用者 2026-10-12：「格子都可以讓管理員自由調整對吧? 旁邊可以括號是以幾乘幾計算的」）：
-- 照輸入框目前的字，打字時跟著變（面積框的 onEdit 重排整頁）；不是數字就空白
function AP.areaEqLabel(pg, key)
    local v = tonumber(MSH.trim(pg.fields[key].el:getText()))
    local text = (v ~= nil and v >= 1) and getText("IGUI_MSH_Admin_AreaEq", MSH.Client.areaSquare(math.floor(v))) or ""
    return pg.flow:label("aq:" .. key, text, "textMuted")
end

-- 最寬的樣子「（約 150 × 150）」：數字最多三位（面積上限 LIMIT.HARD_AREA＝150²），每位用最寬的數字量
function AP.areaEqW()
    return K.textW(UIFont.Small, getText("IGUI_MSH_Admin_AreaEq", getText("IGUI_MSH_AreaSquareAbout", "")))
        + 6 * AP.numberTextW(0, 9)
end

-- 外框超過 Settings.loadSide 時，那一列底下用 warning 色寫一行並回 true（使用者 2026-11-08：「當有人填寫超過那個值的時候,
-- 要加上醒目的文字提醒」）；為什麼與怎麼辦由呼叫端在表格（規則頁是那一列）底下寫一次 AP.bigSideHelp，不在每列重複。
-- 照輸入框目前的字，外框框的 onEdit 重排整頁，所以打字時就出現、存好的值超過時也一直在；超過選項上限的值〔套用變更〕
-- 時會標錯，不另外警告。只有開著避開道路才逐格讀地圖；這兩項照伺服器存好的值（排除頁改了要先〔套用變更〕，切回這頁時
-- 重排才跟著變）
function AP.bigSideWarn(P, pg, key)
    local side = AP.slotNum(pg, key)
    local edge = Settings.loadSide(AP.effective(P.values, "RoadMargin"))
    local warn = side > edge and side <= Settings.BY_KEY[key].max and AP.effective(P.values, "AvoidRoads")
    if warn then pg.flow:text("big:" .. key, getText("IGUI_MSH_Admin_BigSide", side, edge), "warning") end
    return warn
end

function AP.bigSideHelp(P, pg)
    local margin = AP.effective(P.values, "RoadMargin")
    pg.flow:text("bigHelp", getText("IGUI_MSH_Admin_BigSideHelp", Settings.loadSide(margin), Settings.loadSide(margin, true)),
        "textMuted")
end

-- 欄位 x 位置與寬度：表頭、該欄控制項（列標「N 級」取 8 級、製作取四個難度名稱最寬者、輸入框、開關）都量進去。
-- 回 xs, 表格右緣, ws
function AP.deedColumns()
    local xs, ws, x = {}, {}, K.PAD
    for _, c in ipairs(AP.DEED_COLS) do
        local w = math.max(AP.DEED_MIN_W[c], K.textW(UIFont.Small, getText("IGUI_MSH_Admin_Col_" .. c)) + 8)
        if c == "Tier" then
            w = math.max(w, K.textW(UIFont.Small, getText("IGUI_MSH_Admin_TierN", MSH.MAX_TIER)) + 8)
        elseif c == "Craft" then
            for i = 1, 4 do
                w = math.max(w, K.textW(UIFont.Small, getText("Sandbox_MinidoracatSafehouse_CraftLevel_option" .. i)) + 24)
            end
        elseif AP.DEED_FIELD_KEY[c] then
            w = math.max(w, AP.deedFieldW(c) + (c == "Area" and K.GAP + AP.areaEqW() or 0))
        else   -- Max：三個名額上限都填到最大時的和
            local B = Settings.BY_KEY
            w = math.max(w, AP.numberTextW(0, B.Tier1FreeSlots.max + B.Tier1BuySlots.max + B.Tier1RentSlots.max) + 8)
        end
        xs[c], ws[c] = x, w
        x = x + w + K.GAP
    end
    return xs, x - K.GAP, ws
end

-- 面板寬：預設寬與地契表格需要的寬取大者（譯文變長的部分算進寬度，家族 pitfalls），上限由 K.center 夾到螢幕寬
function AP.panelWidth()
    local _, right = AP.deedColumns()
    return math.max(AP.PANEL_W, right + K.PAD + AP.SCROLL_GUTTER)
end

function AP.layoutDeeds(P, pg)
    local F = pg.flow
    local econ = AP.economyReady(P)
    local k = AP.tierField(P, pg).value
    local head = { F:label("kLabel", getText("IGUI_MSH_Admin_TiersCount", k, MSH.MAX_TIER)) }
    if AP.shopApi() then head[#head + 1] = F:button("shop", getText("IGUI_MSH_Admin_ShopAdd"), P, AP.onShop) end
    F:row(head)
    -- 掉落總開關（使用者 2026-10-13：預設關）；關著時掉落欄反灰，切換就重排
    local loot = AP.boolField(P, pg, "DeedLoot", nil, AP.onRelayout)
    AP.formRow(pg, "DeedLoot", AP.labelWidth({ "DeedLoot" }), { loot })
    local lootOn = loot:getChecked()
    local xs, _, ws = AP.deedColumns()
    local hy = F.y
    for _, c in ipairs(AP.DEED_COLS) do
        local l = F:label("hd:" .. c, getText("IGUI_MSH_Admin_Col_" .. c), "textMuted")
        l:setX(xs[c])
        l:setY(hy)
    end
    F.y = hy + K.fontH(UIFont.Small) + 4
    -- 只排啟用的等級：移除的那級欄位不在這一輪（f.gen 不同），〔套用變更〕不會送它沒套用的改動。
    -- 存值照實顯示（不夾範圍），列數不超過上限
    local big = false
    for n = 1, math.min(k, MSH.MAX_TIER) do big = AP.layoutDeedRow(P, pg, n, econ, xs, ws, lootOn) or big end
    if big then AP.bigSideHelp(P, pg) end
    local add = F:button("tierAdd", getText(k < MSH.MAX_TIER and "IGUI_MSH_Admin_TierAdd" or "IGUI_MSH_Admin_TierMax",
        k < MSH.MAX_TIER and k + 1 or MSH.MAX_TIER), P, AP.onTierAdd)
    add:setEnabled(k < MSH.MAX_TIER)
    local remove = F:button("tierRemove", getText("IGUI_MSH_Admin_TierRemove", k), P, AP.onTierRemove)
    remove:setEnabled(k > 1)
    local tip = getText("Sandbox_MinidoracatSafehouse_TiersEnabled_tooltip")
    add:setTooltip(tip)
    remove:setTooltip(tip)
    F:row({ add, remove })
    if not econ then F:text("noEcon", getText("IGUI_MSH_Admin_NoEconomyDeeds"), "textMuted") end
end

function AP.layoutDeedRow(P, pg, n, econ, xs, ws, lootOn)
    local F = pg.flow
    local p = "Tier" .. n
    local tl = F:label("tn" .. n, getText("IGUI_MSH_Admin_TierN", n))
    local ctrls = {
        Tier = tl,
        Area = AP.numField(P, pg, p .. "Area", AP.deedFieldW("Area"), AP.onRelayout),
        Side = AP.numField(P, pg, p .. "Side", AP.deedFieldW("Side"), AP.onRelayout),
        Loot = AP.numField(P, pg, p .. "LootChance", AP.deedFieldW("Loot")),
        Craft = AP.craftButton(P, pg, n, ws.Craft),
        Free = AP.numField(P, pg, p .. "FreeSlots", AP.deedFieldW("Free"), AP.onRelayout),
        Buy = AP.numField(P, pg, p .. "BuySlots", AP.deedFieldW("Buy"), AP.onRelayout),
        Rent = AP.numField(P, pg, p .. "RentSlots", AP.deedFieldW("Rent"), AP.onRelayout),
    }
    local free, buy, rent = AP.slotNum(pg, p .. "FreeSlots"), AP.slotNum(pg, p .. "BuySlots"), AP.slotNum(pg, p .. "RentSlots")
    ctrls.Max = F:label("mx" .. n, tostring(free + buy + rent), "textMuted")
    local eq = AP.areaEqLabel(pg, p .. "Area")
    local rowH = 0
    for _, c in pairs(ctrls) do rowH = math.max(rowH, c.height) end
    for _, c in ipairs(AP.DEED_COLS) do
        local el = ctrls[c]
        el:setX(xs[c])
        el:setY(F.y + math.floor((rowH - el.height) / 2))
        if el ~= tl and el ~= ctrls.Max then
            el:setEnabled((econ or (c ~= "Buy" and c ~= "Rent")) and (lootOn or c ~= "Loot"))
        end
    end
    eq:setX(xs.Area + ctrls.Area.width + K.GAP)
    eq:setY(F.y + math.floor((rowH - eq.height) / 2))
    F.y = F.y + rowH + 4
    if AP.nobodyCanBuild(free, buy, rent, econ) then
        F:text("warn" .. n, getText("IGUI_MSH_Admin_NobodyCanBuild", n), "warning")
    end
    return AP.bigSideWarn(P, pg, p .. "Side")
end

-- 製作難度：點一下換下一個（不開放→寬鬆→標準→嚴格）；滑鼠移過去預覽選中難度的配方（不開放時預覽標準版，§7.7）。
-- 寬度固定是整欄寬（deedColumns 已量四個難度名稱）：沒給寬度的框架按鈕換字會照新字改寬，點過的那列就和別列不齊
-- （UI 框架 Controls.lua Button:setTitle → fitWidth；2026-10-11 使用者截圖：2 級變窄）
function AP.craftButton(P, pg, n, w)
    local key = "Tier" .. n .. "Craft"
    local f = field(pg, key, "enum")
    AP.syncField(P, pg, f)
    local UI, theme = P.UI, P.theme
    local b = pg.flow:get("f:" .. key, function()
        local btn = UI.Button.new({ x = 0, y = 0, width = w, title = "", theme = theme, target = P, onClick = AP.onCraft })
        local move, out = btn.onMouseMove, btn.onMouseMoveOutside
        btn.onMouseMove = function(self, dx, dy)
            if move then move(self, dx, dy) end
            AP.showTip(P, self)
        end
        btn.onMouseMoveOutside = function(self, dx, dy)
            if out then out(self, dx, dy) end
            AP.hideTip(P, self)
        end
        return btn
    end)
    b.internal, b.field, b.page = n, f, pg
    b:setTitle(getText("Sandbox_MinidoracatSafehouse_CraftLevel_option" .. tostring(f.value)))
    b:setTooltip(getText("Sandbox_MinidoracatSafehouse_" .. key .. "_tooltip"))
    b:setWidth(w)
    return b
end

function AP.onCraft(P, b)
    local f = b.field
    f.value, P.dirty = f.value % 4 + 1, true
    b:setTitle(getText("Sandbox_MinidoracatSafehouse_CraftLevel_option" .. tostring(f.value)))
    AP.showTip(P, b)
end

-- 原版配方提示框；標題列建立時沒傳 player，配方要光線時會對 nil 呼叫 tooDarkToRead，
-- 所以建立期間在 ISWidgetTitleHeader 類別上暫放 player、建好寫進實例再還原（deeds-ui-sp 實測）。
-- 每次移動都重新 activate：同一配方會 bringToTop，視窗被點到上層後提示框能回到上面（ISCraftRecipeTooltip.lua:220-224）
function AP.showTip(P, b)
    local level = AP.CRAFT_LEVELS[b.field.value] or "Standard"
    local sm = getScriptManager()
    local recipe = sm and sm:getCraftRecipe("CraftMinidoracatSafehouseDeed" .. b.internal .. level)
    local player = getPlayer()
    if recipe == nil or player == nil or ISCraftRecipeTooltip == nil or ISWidgetTitleHeader == nil then return end
    local prev = rawget(ISWidgetTitleHeader, "player")
    ISWidgetTitleHeader.player = player
    local ok = pcall(ISCraftRecipeTooltip.activateToolTipFor, b, player, recipe, nil, true)
    ISWidgetTitleHeader.player = prev
    local t = b.__toolTip
    if t and t.titleWidget then t.titleWidget.player = player end
    if ok then P.tips[b] = true end
end

function AP.hideTip(P, b)
    if P.tips[b] and ISCraftRecipeTooltip then ISCraftRecipeTooltip.deactivateToolTipFor(b) end
    P.tips[b] = nil
end

function AP.hideTips(P)
    local list = {}
    for b in pairs(P.tips) do list[#list + 1] = b end
    for _, b in ipairs(list) do AP.hideTip(P, b) end
end

-- 到經濟中心上架：Economy 客戶端 rev 4＋shopAdd（計畫 §1.3）
function AP.shopApi()
    local EC = MinidoracatEconomy
    local CL = EC and EC.v1 and EC.v1.Client
    local caps = CL and CL.CAPABILITIES
    if CL and CL.API_MAJOR == 1 and (CL.API_REVISION or 0) >= 4 and type(caps) == "table" and caps.shopAdd == true
        and type(CL.openAdminShop) == "function" then
        return CL
    end
    return nil
end

function AP.onShop(P)
    local CL = AP.shopApi()
    if CL == nil then return end
    local items = {}
    for n = 1, AP.effective(P.values, "TiersEnabled") do items[n] = MSH.DEED_PREFIX .. n end
    local ok, done, err = pcall(CL.openAdminShop, MSH.MOD_ID, items)
    if not ok or done ~= true then
        AP.say(P, getText("IGUI_MSH_Admin_ShopFailed", tostring(ok and err or done)), "errorText")
    end
end

-- ===== 排除頁 =====

function AP.categories()
    local R = MinidoracatMiniMapResourceAPI
    local out = {}
    if type(R) == "table" and type(R.categories) == "function" then
        local ok, list, n = pcall(R.categories)
        if ok and type(list) == "table" then
            for i = 1, n or #list do
                local c = list[i]
                if type(c) == "table" and type(c.key) == "string" then
                    out[#out + 1] = { key = c.key, label = type(c.nameKey) == "string" and getText(c.nameKey) or c.key }
                end
            end
        end
    end
    if #out == 0 then
        for k in string.gmatch(Settings.DEFAULT_RESOURCE_CATS, "[^;]+") do out[#out + 1] = { key = k, label = k } end
    end
    return out
end

function AP.layoutExclusions(P, pg)
    local F = pg.flow
    local keys = { "AvoidRoads", "RoadMargin", "RoadKinds", "AvoidResources", "ResourceRule", "ResourceCats",
        "AvoidSpawnPoints", "SpawnPointMargin" }
    local lw = AP.labelWidth(keys)
    F:text("h:roads", getText("IGUI_MSH_Admin_RoadsHead"), "text", UIFont.Medium)
    AP.formRow(pg, "AvoidRoads", lw, { AP.boolField(P, pg, "AvoidRoads") })
    AP.formRow(pg, "RoadMargin", lw, { AP.numField(P, pg, "RoadMargin", AP.fieldW("RoadMargin", 52)) })
    local kinds = {}
    for i, k in ipairs(Settings.ROAD_KINDS) do kinds[i] = { key = k, label = getText("IGUI_MSH_Admin_Road_" .. k) } end
    AP.formRow(pg, "RoadKinds", lw, AP.listField(P, pg, "RoadKinds", kinds, Settings.DEFAULT_ROAD_KINDS))
    -- 自家車道放寬用的停車場資料來源（§8.1；MiniMap parkingIn v4 有沒有）
    F:text("parking", getText(P.options and P.options.parkingApi and "IGUI_MSH_Admin_ParkingMiniMap"
        or "IGUI_MSH_Admin_ParkingNone"), "textMuted")
    -- 服主關掉避開道路之前先看到另一個選擇：只在某個地方放行道路（設計稿 plan-allowzone-1125）
    F:text("roadsExempt", getText("IGUI_MSH_Admin_RoadsExemptHint"), "textMuted")
    F.y = F.y + K.GAP
    F:text("h:res", getText("IGUI_MSH_Admin_ResourcesHead"), "text", UIFont.Medium)
    -- 沒有 MiniMap：這組設定藏起來，只寫要裝小地圖 MOD 才有這個功能（使用者 2026-10-12：「可以判斷隱藏，或者顯示
    -- 要裝小地圖MOD才有這功能」）
    if not (P.options and P.options.resourceApi) then
        F:text("noMiniMap", getText("IGUI_MSH_Admin_NoMiniMap"), "textMuted")
    else
        AP.formRow(pg, "AvoidResources", lw, { AP.boolField(P, pg, "AvoidResources") })
        AP.formRow(pg, "ResourceRule", lw, AP.enumField(P, pg, "ResourceRule", {
            getText("Sandbox_MinidoracatSafehouse_ResourceRule_option1"), getText("Sandbox_MinidoracatSafehouse_ResourceRule_option2") }))
        F:text("ruleHelp", getText("Sandbox_MinidoracatSafehouse_ResourceRule_tooltip"), "textMuted")
        AP.formRow(pg, "ResourceCats", lw, AP.listField(P, pg, "ResourceCats", AP.categories(), Settings.DEFAULT_RESOURCE_CATS))
    end
    AP.layoutSpawns(P, pg, lw)
    AP.layoutZones(P, pg)
end

-- ===== 新角色出生點的保護區（伺服器 Spawns.lua，卡 #254；服主 2026-12-10）=====
-- 開關與邊界照沙盒；下面是伺服器讀到的出生點（沒收到時警告這項不擋）與壓到保護區的屋：本 MOD 的屋〔代為放棄〕同玩家頁
-- （adminRelease，帶清單那一版的 revision），原版屋同原版安全屋頁（adminForeignRelease）；〔傳送〕送到出生點那格、那一層。
-- 關掉這項時照樣列，管理員打開前就看得到會擋到誰
function AP.layoutSpawns(P, pg, lw)
    local F = pg.flow
    F.y = F.y + K.GAP
    F:text("h:spawns", getText("IGUI_MSH_Admin_SpawnsHead"), "text", UIFont.Medium)
    AP.formRow(pg, "AvoidSpawnPoints", lw, { AP.boolField(P, pg, "AvoidSpawnPoints", nil, nil) })
    AP.formRow(pg, "SpawnPointMargin", lw, { AP.numField(P, pg, "SpawnPointMargin", AP.fieldW("SpawnPointMargin", 52), nil) })
    F:text("sp:hint", getText("IGUI_MSH_Admin_SpawnsHint"), "textMuted", nil)
    local s = P.spawns
    if s == nil then return F:text("sp:load", getText("IGUI_MSH_Admin_Loading"), "textMuted", nil) end
    if s.error ~= nil then return F:text("sp:err", AP.codeText(s.error), "errorText", nil) end
    if not s.ready then
        return F:text("sp:missing", getText(s.fired and "IGUI_MSH_Admin_SpawnsEmpty" or "IGUI_MSH_Admin_SpawnsMissing"), "warning", nil)
    end
    if s.points > 0 then F:text("sp:count", getText("IGUI_MSH_Admin_SpawnsCount", s.points, s.buildings, s.outdoor), "textMuted", nil) end
    if s.ini ~= nil then F:text("sp:ini", getText("IGUI_MSH_Admin_SpawnsIni", s.ini.x, s.ini.y, s.ini.z), "textMuted", nil) end
    if s.bad > 0 then F:text("sp:bad", getText("IGUI_MSH_Admin_SpawnsBad", s.bad), "warning", nil) end
    if #s.conflicts == 0 then return F:text("sp:none", getText("IGUI_MSH_Admin_SpawnsNoConflict"), "textMuted", nil) end
    F:text("sp:n", getText("IGUI_MSH_Admin_SpawnsConflicts", #s.conflicts + s.more), "warning", nil)
    local canTp = MSH.ZoneList ~= nil and MSH.ZoneList.canTeleport()
    for i, r in ipairs(s.conflicts) do AP.spawnRow(P, F, i, r, canTp) end
    if s.more > 0 then F:text("sp:more", getText("IGUI_MSH_Admin_SpawnsMore", s.more), "textMuted", nil) end
    if not canTp then F:text("sp:tp", getText("IGUI_MSH_ZoneList_NoTeleport"), "textMuted", nil) end
end

function AP.spawnRow(P, F, i, r, canTp)
    local k, mine = "sp" .. i, r.kind == "claim"
    local tp = F:button(k .. "t", getText("IGUI_MSH_ZoneList_Teleport"), P, AP.onSpawnTeleport, nil)
    local rel = F:button(k .. "r", getText("IGUI_MSH_Admin_ForceRelease"), P, AP.onSpawnRelease, "danger")
    tp.internal, rel.internal, rel.owner = r, r, r.owner
    tp:setEnabled(canTp)
    rel:setEnabled(P.busy == nil)
    local name = mine and getText("IGUI_MSH_Admin_SpawnClaim", r.claimId, r.owner, AP.lifeText(r.lifecycle))
        or getText("IGUI_MSH_Admin_SpawnForeign", AP.foreignName(r))
    F:row({ F:label(k, name, nil, nil), tp, rel }, nil)
    F:text(k .. ":a", getText("IGUI_MSH_Admin_SpawnAt", r.point.x, r.point.y, r.point.z), "textMuted", nil)
end

-- 按鈕照列號重用（Flow:button 只在第一次建立時接回呼），同一列重抓後可能換了種類：按下時才照 kind 分派
function AP.onSpawnRelease(P, b)
    if b.internal.kind == "claim" then return AP.onRelease(P, b) end
    return AP.onForeignRelease(P, b)
end

function AP.onSpawnTeleport(P, b)
    local r, ZL = b.internal, MSH.ZoneList
    if ZL == nil or not ZL.canTeleport() then return end
    ZL.sendTeleport(r.point.x, r.point.y, r.point.z)
    AP.say(P, getText("IGUI_MSH_Admin_SpawnTeleported", r.point.x, r.point.y), "text")
end

-- ===== 管理員區域：禁建區與道路豁免區（伺服器 Zones.lua；不看小地圖，一律顯示）=====
-- 這頁只寫各種類的個數與〔管理區域〕：清單、搜尋、傳送、新增、刪除、檔案狀態在側邊的管理員區域視窗（ZoneList.lua；使用者
-- 2026-10-16：數量多了要另外的視窗管理、能傳送過去看）。框架不合時按鈕停用並寫原因
function AP.layoutZones(P, pg)
    local F = pg.flow
    F.y = F.y + K.GAP
    F:text("h:zones", getText("IGUI_MSH_Admin_ZonesHead"), "text", UIFont.Medium)
    F:text("zhint", getText("IGUI_MSH_Admin_ZonesHint"), "textMuted")
    if P.zonesError ~= nil then F:text("zerr", AP.codeText(P.zonesError), "errorText") end
    if P.zones ~= nil then
        local nEx = 0
        for _, z in ipairs(P.zones) do
            if z.kind == MSH.ZONE_KIND.ROADEXEMPT then nEx = nEx + 1 end
        end
        F:text("zcount", getText("IGUI_MSH_Admin_ZonesKindCount", #P.zones - nEx, nEx, P.zonesMax or MSH.LIMIT.MAX_ZONES),
            "textMuted")
    elseif P.zonesError == nil then
        F:text("zload", getText("IGUI_MSH_Admin_Loading"), "textMuted")
    end
    local ZL = MSH.ZoneList
    local ready = ZL ~= nil and ZL.available()
    local manage = F:button("zmanage", getText("IGUI_MSH_Admin_ZoneManage"), P, AP.onZoneManage)
    manage:setEnabled(ready and P.busy == nil)
    F:row({ manage })
    if not ready then F:text("zblock", getText("IGUI_MSH_Create_NeedFramework"), "warning") end
end

-- 〔管理禁建區〕：同 ManagerWindow.openCreate，先收起管理員面板（不擋地面）；禁建區視窗關掉時開回排除頁（ZoneList.close），
-- 沒開成就馬上開回來（面板不能就此消失）
function AP.onZoneManage(P)
    if P.busy ~= nil then return end
    P.win:close()
    if MSH.ZoneList.open({ fromAdmin = true }) == nil then AP.open({ tab = "exclusions" }) end
end

-- ===== 套用（設定頁） =====

function AP.onApply(P)
    if P.busy then return end
    if P.current == "paid" then return AP.applyPlans(P) end
    local pg = P.pages[P.current]
    if P.values == nil then return end
    local changes, n = AP.pending(P, pg)
    if n == 0 then return AP.say(P, getText("IGUI_MSH_Admin_NoChanges"), "textMuted") end
    local errs, bad = AP.localErrors(changes, P.values)
    if bad > 0 then return AP.showErrors(P, pg, errs) end
    pg.errors = {}
    AP.mutate(P, "adminSetOptions", { changes = changes }, function(res)
        if res.ok then
            P.values = res.values or P.values
            AP.resync(P, pg.id)
            AP.say(P, getText("IGUI_MSH_Admin_Saved", n), "text")
            -- 開關與邊界改了，衝突清單照新設定重抓；回覆前不留舊清單（不能拿舊判定釋出）
            if changes.AvoidSpawnPoints ~= nil or changes.SpawnPointMargin ~= nil then
                P.spawns = nil
                AP.loadSpawns(P)
            end
            AP.layoutPage(P, pg.id)
            return
        end
        local se = AP.serverErrors(res)
        if se then return AP.showErrors(P, pg, se) end
        AP.say(P, AP.codeText(res.code), "errorText")
    end)
end

-- 每則原因都是整句（句尾已有「。」或「.」），用空格串起來：清單分隔「、」會變成「。、」（2026-11-08 E2E 截圖：外框、面積
-- 都填超過上限時底列寫成「須介於 1 到 9216。、…」）；Lua 原始碼不能寫「。」去掉句尾（Kahlua 截斷非 ASCII 字面值）
function AP.showErrors(P, pg, errs)
    pg.errors = errs
    local parts = {}
    for _, o in ipairs(Settings.OPTIONS) do
        if errs[o.key] then parts[#parts + 1] = getText("IGUI_MSH_Admin_FieldError", AP.optionLabel(o.key), AP.errorText(o.key, errs[o.key])) end
    end
    AP.layoutPage(P, pg.id)
    AP.say(P, table.concat(parts, " "), "errorText")
end

-- ===== 玩家頁 =====

function AP.layoutPlayers(P, pg)
    local F, UI, theme, p = pg.flow, P.UI, P.theme, P.pager
    local search = F:get("search", function()
        return UI.TextField.new({ x = 0, y = 0, width = 220, theme = theme, placeholder = getText("IGUI_MSH_Admin_Search"),
            maxLength = MSH.LIMIT.USERNAME_CHARS, onChange = function(_, text) AP.pagerType(P.pager, text, getTimestampMs()) end })
    end)
    local row = { search }
    for _, id in ipairs(AP.FILTERS) do
        local b = F:button("flt:" .. id, getText("IGUI_MSH_Admin_Filter_" .. id), P, AP.onFilter, "chip")
        b.internal = id
        b:setActive(p.filter == id)
        row[#row + 1] = b
    end
    F:row(row)
    local prev = F:button("prev", getText("IGUI_MSH_Admin_Prev"), P, AP.onPage)
    local nxt = F:button("next", getText("IGUI_MSH_Admin_Next"), P, AP.onPage)
    prev.internal, nxt.internal = -1, 1
    prev:setEnabled(p.page > 1)
    nxt:setEnabled(p.page < p.pages)
    F:row({ prev, F:label("pageOf", getText("IGUI_MSH_Admin_PageOf", p.page, p.pages, p.total), "textMuted"), nxt })
    if p.error then
        F:text("perr", AP.codeText(p.error), "errorText")
    elseif p.shown ~= AP.pagerKey(p) then
        F:text("perr", getText("IGUI_MSH_Admin_Loading"), "textMuted")
    elseif #p.rows == 0 then
        F:text("perr", getText("IGUI_MSH_Admin_NoPlayers"), "textMuted")
    end
    local nameW = 0
    for _, r in ipairs(p.rows) do nameW = math.max(nameW, K.textW(UIFont.Small, r.name)) end
    for i, r in ipairs(p.rows) do AP.layoutPlayerRow(P, pg, i, r, nameW + K.GAP) end
end

function AP.layoutPlayerRow(P, pg, i, r, nameW)
    local F = pg.flow
    local name = F:label("pn" .. i, r.name)
    name:setWidth(nameW)
    local usage = getText(r.override >= 0 and "IGUI_MSH_Admin_UsageCustom" or "IGUI_MSH_Admin_Usage", r.used, r.free)
    local lim = F:button("po" .. i, getText("IGUI_MSH_Admin_SetLimit"), P, AP.onOverride)
    local open = P.selected == r.name
    local view = F:button("pv" .. i, getText(open and "IGUI_MSH_Admin_Hide" or "IGUI_MSH_Admin_View"), P, AP.onView)
    lim.internal, view.internal = r, r.name
    lim:setEnabled(P.busy == nil)
    F:row({ name, F:label("pu" .. i, usage, "textMuted"), lim, view })
    if not open then return end
    local claims = type(r.claims) == "table" and r.claims or {}
    if #claims == 0 then return F:text("pc" .. i, getText("IGUI_MSH_Admin_NoClaims"), "textMuted") end
    for j, c in ipairs(claims) do
        local key = "pc" .. i .. ":" .. j
        local l = F:label(key, getText("IGUI_MSH_Admin_ClaimRow", c.claimId, tostring(c.title or ""), c.tier or "-",
            AP.lifeText(c.lifecycle)))
        local rel = F:button(key .. "r", getText("IGUI_MSH_Admin_Release"), P, AP.onRelease, "danger")
        rel.internal, rel.owner = c, r.name
        rel:setEnabled(P.busy == nil and c.lifecycle ~= MSH.LIFECYCLE.RELEASING)
        F:row({ l, rel }, K.PAD + 16)
    end
end

function AP.onFilter(P, b)
    AP.pagerSet(P.pager, "filter", b.internal)
    AP.layoutPage(P, "players")
end

function AP.onPage(P, b)
    local p = P.pager
    AP.pagerSet(p, "page", math.max(1, math.min(p.pages, p.page + b.internal)))
    AP.layoutPage(P, "players")
end

function AP.onView(P, b)
    P.selected = P.selected ~= b.internal and b.internal or nil
    AP.layoutPage(P, "players")
end

function AP.onOverride(P, b)
    local r = b.internal
    local def = AP.effective(P.values, "Tier1FreeSlots")
    P.UI.Dialog.show(MSH.Client.windowOpts(P.UI, { title = getText("IGUI_MSH_Admin_SetLimit"), theme = P.theme,
        text = getText("IGUI_MSH_Admin_OverrideText", r.name, def),
        input = { text = r.override >= 0 and tostring(r.override) or "", placeholder = getText("IGUI_MSH_Admin_OverridePlaceholder") },
        confirmText = getText("IGUI_MSH_Admin_Save"), cancelText = getText("UI_Cancel"),
        onResult = function(ok, input)
            if not ok then return end
            local t = MSH.trim(input or "")
            local n = t == "" and -1 or AP.parseInt(t)
            if n == nil or n < -1 or n > 1000 then return AP.say(P, getText("IGUI_MSH_Admin_OverrideBad"), "errorText") end
            AP.mutate(P, "adminSetOverride", { targetUsername = r.name, n = n }, function(res)
                if res.ok then
                    AP.say(P, getText("IGUI_MSH_Admin_OverrideSaved", r.name), "text")
                    AP.pagerInvalidate(P.pager)
                else
                    AP.say(P, AP.codeText(res.code), "errorText")
                end
            end)
        end }))
end

-- 代為放棄：danger 對話框；帶畫面上那一版的 revision，期間被改過就 STALE_REVISION、不放棄
function AP.onRelease(P, b)
    local c = b.internal
    P.UI.Dialog.show(MSH.Client.windowOpts(P.UI, { title = getText("IGUI_MSH_Admin_ReleaseForOwnerConfirm"), theme = P.theme,
        danger = true,
        text = getText("IGUI_MSH_Admin_ReleaseText", b.owner, tostring(c.title or ""), c.claimId),
        confirmText = getText("IGUI_MSH_Admin_ReleaseForOwnerConfirm"), cancelText = getText("UI_Cancel"),
        onResult = function(ok)
            if not ok then return end
            AP.mutate(P, "adminRelease", { claimId = c.claimId, expectedRevision = c.revision }, function(res)
                if res.ok then
                    AP.say(P, getText("IGUI_MSH_Admin_Released", c.claimId), "text")
                else
                    AP.say(P, AP.codeText(res.code), "errorText")
                end
                AP.pagerInvalidate(P.pager)
                AP.loadClaims(P)
                AP.loadSpawns(P)
            end)
        end }))
end

-- 每 tick：〔套用必要設定〕到時間就重抓狀態；玩家頁才送分頁請求（debounce、一次一筆、送出間隔都在 pagerPump）
function AP.onTick()
    local P = AP.instance
    if P ~= nil and P.fixDue ~= nil and getTimestampMs() >= P.fixDue then
        P.fixDue = nil
        AP.checkFix(P)
    end
    if P ~= nil and P.dirty and AP.visible(P) then AP.updatePending(P) end
    if not AP.visible(P) or P.current ~= "players" then return end
    local args, key = AP.pagerPump(P.pager, getTimestampMs())
    if args == nil then return end
    local rid = MSH.Client.send("adminPlayers", args, function(res)
        if AP.pagerReply(P.pager, key, res, getTimestampMs()) then AP.layoutPage(P, "players") end
    end)
    if rid == nil then P.pager.inflight = nil end
    AP.layoutPage(P, "players")
end

-- ===== 付費頁 =====

function AP.planLabel(f) return getText("IGUI_MSH_Admin_Plan_" .. f) end

function AP.planField(P, pg, key, value, width, enabled)
    local UI, theme = P.UI, P.theme
    local tf = pg.flow:get("pl:" .. key, function()
        return UI.TextField.new({ x = 0, y = 0, width = width, theme = theme, onChange = function() P.dirty = true end })
    end)
    if tf.width ~= width then tf:setWidth(width) end
    local st = pg.plan
    if st.at[key] ~= pg.version then
        st.at[key] = pg.version
        tf:setText(value ~= nil and tostring(value) or "")
    end
    tf:setEnabled(enabled ~= false)
    tf.mshEnabled = enabled ~= false
    AP.markError(P, tf, pg.errors[key] and AP.errorText(pg.errors[key].field, pg.errors[key].reason) or nil)
    return tf
end

function AP.layoutPaid(P, pg)
    local F, plans = pg.flow, P.plans
    if plans == nil then return F:text("load", getText("IGUI_MSH_Admin_Loading"), "textMuted") end
    if plans.economy ~= "READY" then
        local why = MSH.SlotsWindow.BLOCKERS[plans.economy]
        return F:text("load", why and getText(why) or AP.codeText(plans.economy), "warning")
    end
    local tiers = plans.tiers or {}
    local base = tiers[1] and tiers[1].plan or {}
    pg.plan = pg.plan or { at = {} }
    local st = pg.plan
    if st.version ~= pg.version then
        st.version, st.currency, st.autoRenew = pg.version, base.permanentCurrency, base.autoRenewAllowed == true
    end
    F:text("h:shared", getText("IGUI_MSH_Admin_PlanShared"), "text", UIFont.Medium)
    local lw = 0
    for _, f in ipairs(AP.PLAN_SHARED) do lw = math.max(lw, K.textW(UIFont.Small, AP.planLabel(f))) end
    lw = math.max(lw, K.textW(UIFont.Small, AP.planLabel("currency"))) + K.GAP
    local cl = F:label("pl:currencyL", AP.planLabel("currency"))
    cl:setWidth(lw)
    local row = { cl }
    -- 伺服器只回 Economy 啟用中的幣別（Economy.enabledCurrencies）；目前選的不在清單裡＝已停用或已移除，
    -- 玩家用它付款會被拒（使用者 2026-10-11）
    local E, listed = MSH.SlotsWindow.api(), false
    for _, cur in ipairs(plans.currencies or {}) do
        local b = F:button("cur:" .. cur, E and E.currencyName and E.currencyName(cur) or cur, P, AP.onCurrency, "chip")
        b.internal = cur
        b:setActive(st.currency == cur)
        row[#row + 1] = b
        listed = listed or cur == st.currency
    end
    F:row(row)
    if st.currency ~= nil and not listed then
        F:text("cur:off", getText("IGUI_MSH_Admin_PlanCurrencyOff",
            E and E.currencyName and E.currencyName(st.currency) or tostring(st.currency)), "warning")
    end
    for _, f in ipairs(AP.PLAN_SHARED) do
        local l = F:label("pl:" .. f .. "L", AP.planLabel(f))
        l:setWidth(lw)
        F:row({ l, AP.planField(P, pg, f, base[f], AP.planFieldW(f, 70)) })
    end
    local auto = F:checkbox("pl:auto", AP.planLabel("autoRenewAllowed"), P, AP.onPlanAuto)
    auto:setChecked(st.autoRenew, true)
    F:row({ auto })
    F.y = F.y + K.GAP
    F:text("h:tiers", getText("IGUI_MSH_Admin_PlanTiers"), "text", UIFont.Medium)
    F:text("planNote", getText("IGUI_MSH_Admin_PlanNote"), "textMuted")
    -- 只列啟用的等級（使用者 2026-10-12：「管理員要添加才那麼多，預設顯示 3 個就好，顯示可以設定的上限」）；
    -- 等級在「地契」頁新增或移除，這裡寫目前幾級、最多幾級並給一顆跳過去的按鈕
    local k = AP.effective(P.values, "TiersEnabled")
    local tw = K.textW(UIFont.Small, getText("IGUI_MSH_Admin_TierN", 8)) + K.GAP
    for _, t in ipairs(tiers) do
        if t.tier <= k then
            local tl = F:label("pt" .. t.tier, getText("IGUI_MSH_Admin_TierN", t.tier))
            tl:setWidth(tw)
            local plan = t.plan or {}
            local row = { tl,
                F:label("pp" .. t.tier .. "L", AP.planLabel("permanentPrice"), "textMuted"),
                AP.planField(P, pg, "permanentPrice:" .. t.tier, plan.permanentPrice, AP.planFieldW("permanentPrice", 90)),
                F:label("pr" .. t.tier .. "L", AP.planLabel("rentalPrice"), "textMuted"),
                AP.planField(P, pg, "rentalPrice:" .. t.tier, plan.rentalPrice, AP.planFieldW("rentalPrice", 90)) }
            -- 閒置保險的每日價格（insure<N> 方案的 rentalPrice；伺服器回 insureReady 才有）
            if plans.insureReady and type(t.insure) == "table" then
                local ip = type(t.insure.plan) == "table" and t.insure.plan or {}
                row[#row + 1] = F:label("pi" .. t.tier .. "L", AP.planLabel("insurePrice"), "textMuted")
                row[#row + 1] = AP.planField(P, pg, "insurePrice:" .. t.tier, ip.rentalPrice, AP.planFieldW("insurePrice", 90))
            end
            F:row(row)
            if t.provisional then F:text("pv" .. t.tier, getText("IGUI_MSH_Admin_PlanProvisional"), "warning") end
            local te = pg.tierErrors and pg.tierErrors[t.tier]
            if te then F:text("pe" .. t.tier, te, "errorText") end
        end
    end
    F:row({ F:label("planCount", getText("IGUI_MSH_Admin_TiersCount", k, MSH.MAX_TIER), "textMuted"),
        F:button("goDeeds", getText("IGUI_MSH_Admin_GoDeeds"), P, AP.onGoDeeds) })
    -- 閒置保險的作用直接寫在表格下（使用者 2026-10-15：「應該要寫清楚作用」；只放滑鼠提示會被忽略，同規則頁 MaxPieces）。
    -- 伺服器沒開賣時（IdleInsure 關或 IdleDays 0，同 Idle.canInsure）再寫一句：玩家買不到、沒有扣款、怎麼開
    if plans.insureReady then
        F.y = F.y + K.GAP
        F:text("insureNote", getText("IGUI_MSH_Admin_InsureNote", AP.planLabel("insurePrice"),
            getText("IGUI_MSH_Manager_Insure"), getText("IGUI_MSH_Entry_Button")), "textMuted")
        if P.values ~= nil and not (AP.effective(P.values, "IdleInsure") and AP.effective(P.values, "IdleDays") > 0) then
            F:text("insureOff", getText("IGUI_MSH_Admin_InsureOff", getText("IGUI_MSH_Admin_Tab_rules"),
                getText("Sandbox_MinidoracatSafehouse_IdleInsure"), getText("Sandbox_MinidoracatSafehouse_IdleDays")), "text")
        end
    end
end

function AP.onGoDeeds(P)
    AP.select(P, "deeds")
end

function AP.onCurrency(P, b)
    P.pages.paid.plan.currency = b.internal
    AP.layoutPage(P, "paid")
end

function AP.onPlanAuto(P, checked)
    P.pages.paid.plan.autoRenew, P.dirty = checked, true
end

-- 讀出付費頁的輸入：shared（改過的共用欄位）、prices[tier]、errors；共用欄位以第一級的方案當顯示值
function AP.gatherPlans(P, pg)
    local tiers = P.plans.tiers or {}
    local base = tiers[1] and tiers[1].plan or {}
    local st, F = pg.plan, pg.flow
    local shared, prices, errs, bad = {}, {}, {}, 0
    for _, f in ipairs(AP.PLAN_SHARED) do
        local v = AP.parseInt(F.pool["pl:" .. f]:getText())
        local e = AP.planFieldError(f, v)
        if e then
            errs[f], bad = { field = f, reason = e }, bad + 1
        elseif v ~= base[f] then
            shared[f] = v
        end
    end
    if st.currency ~= nil then
        if st.currency ~= base.permanentCurrency then shared.permanentCurrency = st.currency end
        if st.currency ~= base.rentalCurrency then shared.rentalCurrency = st.currency end
    end
    if st.autoRenew ~= (base.autoRenewAllowed == true) then shared.autoRenewAllowed = st.autoRenew end
    for _, t in ipairs(tiers) do
        local p = {}
        for _, f in ipairs({ "permanentPrice", "rentalPrice", "insurePrice" }) do
            local key = f .. ":" .. t.tier
            local el = F.pool["pl:" .. key]
            if el ~= nil and el.mshEnabled and el:isVisible() then   -- 沒列出的等級（還沒啟用）不讀
                local v = AP.parseInt(el:getText())
                local e = AP.planFieldError(f, v)
                if e then
                    errs[key], bad = { field = f, reason = e }, bad + 1
                else
                    p[f] = v
                end
            end
        end
        prices[t.tier] = p
    end
    return shared, prices, errs, bad
end

function AP.applyPlans(P)
    local pg = P.pages.paid
    if P.plans == nil or P.plans.economy ~= "READY" or pg.plan == nil then return end
    local shared, prices, errs, bad = AP.gatherPlans(P, pg)
    pg.errors, pg.tierErrors = errs, {}
    if bad > 0 then
        AP.layoutPage(P, "paid")
        return AP.say(P, getText("IGUI_MSH_Admin_PlanFix"), "errorText")
    end
    -- 保險價格不是等級方案的欄位：拿出來另外組 insure<N> 的方案
    local insure = {}
    for tier, p in pairs(prices) do insure[tier], p.insurePrice = p.insurePrice, nil end
    local list = AP.planChanges(P.plans.tiers, shared, prices)
    if P.plans.insureReady then
        for _, item in ipairs(AP.insureChanges(P.plans.tiers, pg.plan.currency, insure)) do list[#list + 1] = item end
    end
    if #list == 0 then return AP.say(P, getText("IGUI_MSH_Admin_NoChanges"), "textMuted") end
    AP.sendPlans(P, list, 1, 0)
end

-- 逐級依序送（一次一筆 mutation）；某級失敗不影響其他級，最後重讀方案
function AP.sendPlans(P, list, i, okCount)
    local item = list[i]
    local pg = P.pages.paid
    if item == nil then
        local failed = #list - okCount
        AP.say(P, getText(failed == 0 and "IGUI_MSH_Admin_PlanSaved" or "IGUI_MSH_Admin_PlanPartial", okCount, failed),
            failed == 0 and "text" or "errorText")
        local keep = pg.tierErrors
        MSH.Client.send("adminPlans", {}, function(res)
            P.plans = res.ok and res or { economy = res.code }
            AP.resync(P, "paid")
            pg.tierErrors = keep
            AP.layoutPage(P, "paid")
        end)
        return
    end
    local sent = AP.mutate(P, "adminSetPlan", { tier = item.tier, product = item.product, values = item.values,
        expectedRevision = item.expectedRevision },
        function(res)
            if res.ok then
                okCount = okCount + 1
            else
                local field = item.product == "insure" and "insurePrice" or res.field
                local where = field and getText("IGUI_MSH_Admin_PlanField", AP.planLabel(field)) or ""
                local msg = getText("IGUI_MSH_Admin_PlanTierError", item.tier, AP.codeText(res.code), where)
                local old = pg.tierErrors[item.tier]
                pg.tierErrors[item.tier] = old and (old .. " " .. msg) or msg
            end
            AP.sendPlans(P, list, i + 1, okCount)
        end)
    if not sent then return end
end

if first then
    Events.OnTick.Add(function() MSH.AdminPanel.onTick() end)
    MSH.Client.on("alert", "adminPanel", function(a) MSH.AdminPanel.onAlert(a) end)
    MSH.Client.on("zones", "adminPanel", function(z) MSH.AdminPanel.onZonesSync(z) end)
    MSH.Client.on("login", "adminPanel", function() MSH.AdminPanel.onLogin() end)
    MSH.Client.on("sandbox", "adminPanel", function() MSH.AdminPanel.onSandbox() end)
end
