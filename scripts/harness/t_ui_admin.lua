-- 管理員面板與名額視窗的純邏輯（AdminPanel.lua、SlotsWindow.lua）：只送有改動的鍵、逐欄錯誤、玩家分頁的
-- debounce／一次一筆／送出間隔／過期回覆、付費頁只送有改動的等級、報價金額一致才付款、查單只認同一筆。
-- 最小假框架＋原版 ISUIElement／ISPanel／ISButton：只有 AdminPanel、SlotsWindow 用到的方法；元件記住狀態給斷言讀
local function fakeUI()
    local function class(base)
        local c = {}
        c.__index = c
        if base then setmetatable(c, { __index = base }) end
        function c:derive() return class(self) end
        return c
    end
    local Base = class()
    function Base:new(x, y, w, h)
        return setmetatable({ x = x or 0, y = y or 0, width = w or 60, height = h or 20, visible = true, kids = {} }, self)
    end
    function Base:initialise() end
    function Base:addChild(k) self.kids[#self.kids + 1] = k; k.parent = self end
    function Base:setVisible(v) self.visible = v end
    function Base:isVisible() return self.visible end
    function Base:setX(v) self.x = v end
    function Base:setY(v) self.y = v end
    function Base:getX() return self.x end
    function Base:getY() return self.y end
    function Base:setWidth(v) self.width = v end
    function Base:setHeight(v) self.height = v end
    function Base:getWidth() return self.width end
    function Base:getHeight() return self.height end
    function Base:addToUIManager() self.added = true end
    function Base:removeFromUIManager() self.added = false end
    function Base:bringToTop() end
    function Base:drawText() end
    function Base:setEnabled(v) self.enabled = v ~= false end
    function Base:setTooltip(t) self.tooltip = t end
    ISUIElement, ISPanel = Base, class(Base)
    ISButton = class(Base)
    function ISButton:new(x, y, w, h, title, target, onclick)
        local b = Base.new(self, x, y, w, h)
        b.title, b.target, b.onclick = title, target, onclick
        return b
    end
    UIFont = { Small = "Small", Medium = "Medium" }
    -- 量測模型：每字 fw.charW 像素（預設 7；放大字型的情境把它改成 14），字高 fw.charW × 16 / 7
    local fw = { charW = 7 }
    getTextManager = function()
        return { MeasureStringX = function(_, _, s) return #tostring(s) * fw.charW end,
            getFontHeight = function() return math.floor(fw.charW * 16 / 7) end }
    end
    getCore = function() return { getScreenWidth = function() return 1280 end, getScreenHeight = function() return 720 end } end
    local function make(cls, opts, h)
        local e = cls:new(opts.x, opts.y, opts.width or 60, opts.height or h or 20)
        for k, v in pairs(opts) do if e[k] == nil then e[k] = v end end
        e.enabled = true
        e._autoWidth = opts.width == nil   -- 同框架：沒給寬度的按鈕換字就照新字改寬（Controls.lua Button:setTitle）
        return e
    end
    local Button = class(Base)
    function Button:setTitle(t)
        self.title = t
        if self._autoWidth then self:fitWidth() end
    end
    function Button:fitWidth() self.width = #tostring(self.title) * 7 + 20 end
    function Button:setActive(v) self.active = v end
    function Button:isEnabled() return self.enabled end
    local Field = class(Base)
    function Field:getText() return self.text or "" end
    function Field:setText(t) self.text = t end
    function Field:setInvalid(v, m) self.invalid, self.invalidMessage = v, m end
    local Check = class(Base)
    function Check:getChecked() return self.checked == true end
    function Check:setLabel(l) self.label = l end
    function Check:setChecked(v, silent)
        v = v == true
        if v == (self.checked == true) then return end
        self.checked = v
        if not silent and self.onChange then self.onChange(self.target, v, self) end
    end
    local Tabs = class(Base)
    function Tabs:setSelected(id) self.selected = id end
    -- 同框架 layoutTabs：沒給寬度的整列照字寬，換標籤就重量（fw.measureTabs 才量；平常照 fw.tabsW／60）
    function fw.tabsWidth(items)
        local w = 4
        for _, it in ipairs(items) do w = w + #it.label * fw.charW + 26 end
        return w
    end
    function Tabs:setItemLabel(id, label)
        for _, it in ipairs(self.items) do if it.id == id then it.label = label end end
        if self._autoWidth and fw.measureTabs then self.width = fw.tabsWidth(self.items) end
    end
    local Win = class(Base)
    function Win:contentTop() return 24 end
    local Scroll = class(Base)
    function Scroll:contentWidth() return self.width - 12 end
    function Scroll:setScrollHeight(h) self.scrollHeight = h end
    function Scroll:scrollTo(el) self.scrolledTo = el end
    local colors = {}
    for _, t in ipairs({ "text", "textMuted", "textDisabled", "warning", "errorText" }) do colors[t] = { r = 1, g = 1, b = 1, a = 1 } end
    local caps = {}
    for _, c in ipairs({ "window", "controls", "dialog", "scrollPanel", "textWrap", "textFieldInvalid", "toast" }) do caps[c] = true end
    fw.toasts = {}
    MinidoracatUI = { v1 = { API_MAJOR = 1, API_REVISION = 17, CAPABILITIES = caps,
        Theme = { defaultPalette = function() return {} end, create = function() return { colors = colors } end },
        Text = { fit = function(s) return s end, wrap = function(s) return { s } end },
        Window = { new = function(o) return make(Win, o) end },
        ScrollPanel = { new = function(o) return make(Scroll, o) end },
        Tabs = { new = function(o)
            local e = make(Tabs, o, 24)
            e._autoWidth = o.width == nil
            if o.width == nil then   -- 沒給寬度＝整列字寬（同框架 layoutTabs）；長語言改 fw.tabsW
                e.width = fw.tabsW or (fw.measureTabs and fw.tabsWidth(o.items)) or e.width
            end
            return e
        end },
        Button = { new = function(o) return make(Button, o, 26) end },
        TextField = { new = function(o) return make(Field, o, 22) end },
        Checkbox = { new = function(o) return make(Check, o, 20) end },
        Dialog = { show = function(o) fw.dialog = o return o end },
        Toast = { show = function(o) fw.toasts[#fw.toasts + 1] = o.message end },
    } }
    function fw.click(b)
        if b.enabled ~= false and b.onClick then b.onClick(b.target, b) end
    end
    return fw
end

return function(T)
    local check = T.check
    local MSH = T.bootClient()
    local AP, SW = MSH.AdminPanel, MSH.SlotsWindow
    check(AP ~= nil and SW ~= nil and type(AP.open) == "function" and type(SW.open) == "function",
        "AdminPanel、SlotsWindow 在客戶端載入（載入時不碰 UI）")
    T.player({ name = "boss", admin = true })

    T.section("AdminPanel：只送有改動的鍵")
    local changes, n = AP.changedKeys({ ClaimGap = 2, MaxShares = 5, AllowFactionShare = true, RoadKinds = "main;street" },
        { ClaimGap = 2, MaxShares = 8, AllowFactionShare = true, RoadKinds = "main;street" })
    check(n == 1 and changes.MaxShares == 5 and changes.ClaimGap == nil, "沒改的鍵不送")
    local def = MSH.Settings.DEFAULT_ROAD_KINDS
    local order = MSH.Settings.ROAD_KINDS
    check(AP.listText(AP.listSet("", def), order) == AP.listText(AP.listSet("street;main", def), order),
        "清單選項：空字串（預設）與同一組項目的規範字串相同，不算改動")
    check(AP.listText({ main = true, foo = true }, order, { "foo" }) == "main;foo", "清單裡面板沒有 chip 的項目原樣保留")
    check(AP.effective({ ClaimGap = "x" }, "ClaimGap") == 2 and AP.effective(nil, "AllowFactionShare") == true,
        "伺服器值缺或型別不符時顯示預設")

    T.section("AdminPanel：逐欄錯誤")
    local errs, bad = AP.localErrors({ ClaimGap = 17, MaxShares = "abc", RedrawMinutes = 10 }, {})
    check(bad == 2 and errs.ClaimGap == "OUT_OF_RANGE" and errs.MaxShares == "OUT_OF_RANGE" and errs.RedrawMinutes == nil,
        "超出範圍、不是數字：標在各自欄位，合法的不標")
    errs, bad = AP.localErrors({ Tier1Area = 800 }, { Tier1Side = 30 })
    check(bad == 0, "跨欄位用面板讀到的伺服器值（邊長 30，面積 800 合法；客戶端 SandboxVars 是預設 24）")
    errs, bad = AP.localErrors({ Tier1Area = 901 }, { Tier1Side = 30 })
    check(bad == 1 and errs.Tier1Area == "AREA_OVER_SIDE", "面積超過邊長²：標在面積欄")
    errs, bad = AP.localErrors({ Tier2Side = 10 }, {})
    check(bad == 1 and errs.Tier2Area == "AREA_OVER_SIDE", "縮小邊長造成面積超過：標在該級面積欄")
    local se = AP.serverErrors({ ok = false, code = "BAD_OPTION", key = "ClaimGap", reason = "OUT_OF_RANGE" })
    check(se ~= nil and se.ClaimGap == "OUT_OF_RANGE", "伺服器 BAD_OPTION { key, reason } 對回欄位")
    check(AP.serverErrors({ ok = false, code = "SAVE_FAILED" }) == nil, "不是欄位錯誤就不標欄位")

    T.section("AdminPanel：這一級沒人建得了")
    check(not AP.nobodyCanBuild(1, 0, 0, false), "免費 1：建得了（沒有 Economy 也行）")
    check(AP.nobodyCanBuild(0, 0, 0, true), "三個都是 0：警告")
    check(AP.nobodyCanBuild(0, 2, 1, false), "只有可買／可租而 Economy 不可用：警告")
    check(not AP.nobodyCanBuild(0, 0, 1, true), "只有可租且 Economy 可用：建得了")

    T.section("AdminPanel：玩家分頁")
    local p = AP.pager()
    local args, key = AP.pagerPump(p, 0)
    check(args ~= nil and args.filter == "all" and args.page == 1 and args.query == nil, "開頁先抓全部玩家第 1 頁")
    check(AP.pagerPump(p, 100) == nil, "一筆在路上：不再送")
    AP.pagerType(p, "  Bo", 200)
    check(AP.pagerReply(p, key, { ok = true, rows = { { name = "x" } }, page = 1, pages = 3, total = 120 }, 210) == true
        and p.shown == AP.pagerKey(p), "回覆對得上目前條件：採用")
    check(AP.pagerPump(p, 700) == nil, "輸入還沒停 650 ms：不送")
    args, key = AP.pagerPump(p, 860)
    check(args ~= nil and args.query == "Bo" and args.page == 1, "停 650 ms 後送出（去頭尾空白）")
    AP.pagerSet(p, "filter", "owners")
    check(AP.pagerReply(p, key, { ok = true, rows = { { name = "Bob" } }, page = 1, pages = 1, total = 1 }, 900) == false
        and p.rows[1].name == "x", "送出後改了篩選：過期回覆丟掉、不蓋畫面")
    check(AP.pagerPump(p, 1500) == nil, "離上一筆回覆不到 650 ms：不送（伺服器 500 ms 內重送會丟）")
    args, key = AP.pagerPump(p, 1550)
    check(args ~= nil and args.filter == "owners" and args.query == "Bo", "回覆後滿 650 ms 送新條件")
    AP.pagerSet(p, "page", 9)
    check(AP.pagerReply(p, key, { ok = true, rows = {}, page = 1, pages = 1, total = 0 }, 2400) == false, "改了頁碼：舊頁回覆丟掉")
    -- 伺服器卡頓：上一筆在伺服器排了很久才處理，回覆一到就送的話兩筆在伺服器上相隔不到 500 ms、這一筆被丟
    check(AP.pagerPump(p, 2500) == nil, "回覆很慢：離送出已過 650 ms、離回覆還不到，不送（間隔從回覆算）")
    args, key = AP.pagerPump(p, 3050)
    AP.pagerReply(p, key, { ok = true, rows = { { name = "Bob" } }, page = 2, pages = 2, total = 51 }, 3100)
    check(args ~= nil and p.page == 2 and p.shown == AP.pagerKey(p) and AP.pagerPump(p, 4000) == nil,
        "頁碼超過最後一頁：採用伺服器夾過的頁碼，不再重抓")
    AP.pagerSet(p, "page", 1)
    args, key = AP.pagerPump(p, 4000)
    AP.pagerReply(p, key, { ok = false, code = "NO_REPLY" }, 14000)
    check(p.error == "NO_REPLY" and AP.pagerPump(p, 20000) == nil, "失敗：顯示原因、不自動重送")
    AP.pagerInvalidate(p)
    check(AP.pagerPump(p, 20000) ~= nil, "重新整理（invalidate）後重抓")
    AP.pagerType(p, "x\1" .. string.rep("a", 40), 20100)
    args = AP.pagerPump(p, 30000)
    check(args == nil and #p.query == MSH.LIMIT.USERNAME_CHARS and not string.find(p.query, "%c"),
        "關鍵字去控制字元並截到伺服器上限")

    T.section("AdminPanel：玩家頁送出（Client.send、requestId 配對）")
    local sentBefore = #T.clientSent
    local laid = 0
    local realLayout = AP.layoutPage
    AP.layoutPage = function() laid = laid + 1 end
    AP.instance = { win = { isVisible = function() return true end }, current = "players", pager = AP.pager() }
    AP.onTick()
    local sent = T.clientSent[#T.clientSent]
    check(#T.clientSent == sentBefore + 1 and sent.command == "adminPlayers" and sent.args.filter == "all"
        and MSH.validRequestId(sent.args.requestId), "玩家頁開著：送 adminPlayers（帶 requestId）")
    AP.onTick()
    check(#T.clientSent == sentBefore + 1, "回覆前不再送")
    T.fire("OnServerCommand", MSH.MODULE, "result", { command = "adminPlayers", requestId = sent.args.requestId, ok = true,
        code = "OK", rows = { { name = "alice", used = 1, free = 1, override = -1, claims = {} } }, page = 1, pages = 1, total = 1 })
    check(AP.instance.pager.rows[1].name == "alice" and laid >= 2, "回覆採用並重排")
    AP.instance.current = "rules"
    AP.pagerInvalidate(AP.instance.pager)
    T.advance(1000)
    AP.onTick()
    check(#T.clientSent == sentBefore + 1, "不在玩家頁：不送")
    AP.layoutPage, AP.instance = realLayout, nil

    T.section("AdminPanel：付費頁只送有改動的等級")
    local plan = { permanentEnabled = false, permanentCurrency = "survivor", permanentPrice = 1200, permanentLimit = 10,
        rentalEnabled = true, rentalCurrency = "survivor", rentalPrice = 100, rentalLimit = 10, rentalDays = 30,
        graceHours = 24, reminderHours = 24, autoRenewAllowed = true }
    local function copy(t) local o = {} for k, v in pairs(t) do o[k] = v end return o end
    local tiers = { { tier = 1, plan = copy(plan), revision = 4 }, { tier = 2, plan = copy(plan), revision = 9 } }
    local list = AP.planChanges(tiers, {}, { [1] = { permanentPrice = 1200, rentalPrice = 100 }, [2] = { rentalPrice = 300 } })
    local fields = 0
    for _ in pairs(list[1] and list[1].values or {}) do fields = fields + 1 end
    check(#list == 1 and list[1].tier == 2 and list[1].expectedRevision == 9 and list[1].values.rentalPrice == 300
        and list[1].values.permanentPrice == 1200 and fields == 12, "只送改了的那一級：完整 12 欄、帶該級 revision")
    list = AP.planChanges(tiers, { rentalDays = 7 }, {})
    check(#list == 2 and list[1].values.rentalDays == 7 and list[2].expectedRevision == 9, "共用欄位改了：每級各送一次")
    check(AP.planFieldError("rentalPrice", 0) == "OUT_OF_RANGE" and AP.planFieldError("rentalPrice", nil) == "OUT_OF_RANGE"
        and AP.planFieldError("graceHours", 0) == nil, "價格最小 1、空白不合法")

    T.section("SlotsWindow：付款流程的判斷")
    check(SW.quoteMatches({ amount = 700, currency = "survivor" }, { amount = 700, currency = "survivor" }),
        "報價與確認頁一致：付款")
    check(not SW.quoteMatches({ amount = 800, currency = "survivor" }, { amount = 700, currency = "survivor" })
        and not SW.quoteMatches({ amount = 700, currency = "gold" }, { amount = 700, currency = "survivor" }),
        "金額或幣別不同：不付款")
    -- Astra 02：確認頁到報價之間服主同價改天數，金額對得上也不能付
    local rq, rplan = { amount = 300, currency = "survivor", termsRevision = 6, periods = 1 }, { rentalDays = 30, revision = 6 }
    check(SW.termsMatch(rq, { days = 30 }, rplan) and SW.termsMatch({ termsRevision = 6 }, { days = 30 }, rplan)
        and SW.termsMatch(rq, {}, nil), "租用天數、條款版本、期數都對上（沒帶期數＝1）：付款；買斷不看方案")
    check(not SW.termsMatch(rq, { days = 30 }, { rentalDays = 7, revision = 6 })
        and not SW.termsMatch(rq, { days = 30 }, { rentalDays = 30, revision = 5 })
        and not SW.termsMatch(rq, { days = 1, periods = 3 }, { rentalDays = 1, revision = 6 })
        and not SW.termsMatch(rq, { days = 30 }, nil)
        and not SW.termsMatch({}, { days = 30 }, { rentalDays = 30 }),
        "同價但天數改了、方案不是報價那一版、期數不同、讀不到方案、報價與方案都沒帶版本：都不付款")
    check(SW.readsLeases({ rent = { have = 0 }, rentPrice = { amount = 1 } }) and SW.readsLeases({ rent = { have = 1 } })
        and not SW.readsLeases({ rent = { have = 0 } }),
        "摘要說 0 張租約但這一級有在租：照樣讀租約（摘要讀不到權益、過了寬限的租約都算 0，2026-12-12 評審）")
    check(SW.purchaseKey({ ok = false, unknown = true, error = "timeout" }) == "IGUI_MSH_Slots_NoAnswer"
        and SW.purchaseKey({ ok = false, error = "insufficient_funds" }) == nil
        and SW.purchaseKey({ ok = true }) == "IGUI_MSH_Slots_PaidDone", "付款逾時＝結果未知（保留付款鎖）；拒絕＝顯示原因")
    local E = { orderOutcome = function(r) return r.outcome end }
    check(SW.orderKey({ ok = true, known = true, order = { orderId = "B" }, outcome = "paid" }, { orderId = "A" }, E) == nil,
        "查回別筆訂單：不解除付款鎖")
    check(SW.orderKey({ ok = true, known = false, order = { orderId = "A" }, outcome = "paid" }, { orderId = "A" }, E) == nil,
        "同一筆但還不知道：不解除")
    check(SW.orderKey({ ok = true, known = true, order = { orderId = "A" }, outcome = "not_paid" }, { orderId = "A" }, E)
        == "IGUI_MSH_Slots_NoOrder", "同一筆、最終沒付款：解除並說明")
    check(SW.blocker(nil, true) == "IGUI_MSH_Slots_Loading" and SW.blocker({ economy = "ABSENT" }, true) == "IGUI_MSH_Slots_Absent"
        and SW.blocker({ economy = "READY" }, false) == "IGUI_MSH_Slots_NoClient" and SW.blocker({ economy = "READY" }, true) == nil,
        "Economy 不可用只給原因（沒有付款鈕）")
    check(SW.autoRenewOn({ autoRenew = true, autoRenewState = "pending_off" }) == false
        and SW.autoRenewOn({ autoRenewState = "pending_on" }) == true, "自動續租：已送出取消算關、送出開啟算開")

    T.section("AdminPanel／SlotsWindow：假框架下整個流程跑得動")
    local G = { "ISUIElement", "ISPanel", "ISButton", "getTextManager", "UIFont", "getCore", "getPlayer", "getScriptManager",
        "ISCraftRecipeTooltip", "ISWidgetTitleHeader", "MinidoracatUI", "MinidoracatEconomy" }
    local saved = {}
    for _, k in ipairs(G) do saved[k] = _G[k] end
    local fw = fakeUI()
    local boss = T.online[1]
    getPlayer = function() return boss end
    local tips = {}
    getScriptManager = function() return { getCraftRecipe = function(_, name) return { name = name } end } end
    ISWidgetTitleHeader = {}
    ISCraftRecipeTooltip = {
        activateToolTipFor = function(parent, player, r) parent.__toolTip = { recipe = r }; tips[#tips + 1] = r.name end,
        deactivateToolTipFor = function(parent) parent.__toolTip = nil end,
    }
    local function lastCmd(command)
        for i = #T.clientSent, 1, -1 do
            if T.clientSent[i].command == command then return T.clientSent[i] end
        end
        return nil
    end
    local function answer(command, fields)
        local s = lastCmd(command)
        local r = { command = command, requestId = s.args.requestId, ok = true, code = "OK" }
        for k, v in pairs(fields or {}) do r[k] = v end
        T.fire("OnServerCommand", MSH.MODULE, "result", r)
        return s
    end
    local values = {}
    for _, o in ipairs(MSH.Settings.OPTIONS) do values[o.key] = o.default end
    local P = AP.open({ tab = "deeds" })
    check(P ~= nil and lastCmd("adminOptions") and lastCmd("adminPlans") and lastCmd("adminClaims") and lastCmd("adminMigration"),
        "開面板：抓選項、付費方案、待處理紀錄、遷移狀態")
    answer("adminOptions", { values = values, health = { blocked = true, blockers = { "PlayerSafehouse" }, warnings = {} },
        settingsWarnings = {}, resourceApi = true, parkingApi = false })
    local planRow = function(tier, rev)
        return { tier = tier, revision = rev, plan = { permanentEnabled = false, permanentCurrency = "survivor",
            permanentPrice = 1200, permanentLimit = 10, rentalEnabled = false, rentalCurrency = "survivor", rentalPrice = 100,
            rentalLimit = 10, rentalDays = 30, graceHours = 24, reminderHours = 24, autoRenewAllowed = true } }
    end
    answer("adminPlans", { economy = "READY", currencies = { "survivor" }, tiers = { planRow(1, 3), planRow(2, 7) } })
    answer("adminClaims", { claims = { { claimId = 9, lifecycle = "quarantined", quarantineReason = "MISSING", owner = "eve" } },
        usage = { CLAIMS = 346, NAMES = 2048, RECORDS = 1024 } })
    answer("adminMigration", { migration = { state = "waiting", reason = "BSH_ACTIVE", adopted = 2,
        skipped = { OVER_CAP = 1, BAD_OWNER = 2 }, restored = 0, reattached = 0, file = "x/migration-completion.txt" } })
    local rules = P.pages.status.flow.pool   -- 先看狀態頁的遷移區，下面換成規則頁
    check(rules["mw#1"] ~= nil and rules["ma#1"] ~= nil and rules["ms#1"] ~= nil and rules["mf#1"] ~= nil
        and rules["mr#1"] == nil, "遷移區（狀態頁）：等待原因、已接管、依原因略過、清單檔位置；沒有修補就不顯示")
    -- 全服用量（卡 #484）：三項各一列，到 90% 換警告色；排在遷移之後、需要處理的安全屋之前
    check(rules.us1c.text == "346 (90%)" and rules.us1w.text == "384" and rules.us2c.text == "2048 (25%)" and rules.us2w.text == "8192"
        and rules.us3c.text == "1024 (100%)" and rules.us3w.text == "1024"
        and rules.us1c.color == rules.us3c.color and rules.us1c.color ~= rules.us2c.color,
        "狀態頁列出間數、成員名單、釋出紀錄的用量與上限，到 90% 換警告色")
    check(rules.us1n.text == "IGUI_MSH_Admin_Usage_CLAIMS" and rules.us1r1.text == "IGUI_MSH_Admin_UsageNote_CLAIMS"
        and rules.ush4.text == "IGUI_MSH_Admin_ColNote" and rules.us1c.x == rules.ush2.x and rules.us3r1.x == rules.ush4.x
        and rules["ma#1"].y < rules["h:us#1"].y and rules["h:us#1"].y < rules.us1n.y and rules.us3n.y < rules["h:rec#1"].y,
        "用量表有表頭、欄位對齊，說明在最後一欄")
    local before = lastCmd("adminClaims")
    T.fire("OnServerCommand", MSH.MODULE, "alert", { code = "CAPACITY_CLAIMS", detail = "384,384" })
    check(lastCmd("adminClaims") ~= before, "面板開著收到用量提示：重抓")
    answer("adminClaims", { claims = { { claimId = 9, lifecycle = "quarantined", quarantineReason = "MISSING", owner = "eve" } },
        usage = { CLAIMS = 384, NAMES = 2048, RECORDS = 1024 } })
    check(rules.us1c.text == "384 (100%)", "狀態頁的用量跟著換成提示說的數字")
    local function failed(s)
        T.fire("OnServerCommand", MSH.MODULE, "result", { command = "adminClaims", requestId = s.args.requestId, ok = false,
            code = "INTERNAL_ERROR" })
    end
    AP.loadClaims(P)
    local late = lastCmd("adminClaims")
    AP.loadClaims(P)
    local three = { claims = { { claimId = 9, lifecycle = "quarantined", quarantineReason = "MISSING", owner = "eve" } },
        usage = { CLAIMS = 383, NAMES = 2048, RECORDS = 1024 } }
    answer("adminClaims", three)
    failed(late)
    check(P.usage.CLAIMS == 383 and P.claimsError == nil and rules.us1c.text == "383 (99%)", "先送的查詢晚到又失敗：不蓋掉新的")
    AP.loadClaims(P)
    failed(lastCmd("adminClaims"))
    check(P.usage == nil and rules["rc#1"].text == AP.codeText("INTERNAL_ERROR"), "重抓失敗：寫原因，不停在載入中")
    AP.loadClaims(P)
    answer("adminClaims", three)
    check(P.usage.CLAIMS == 383 and P.claimsError == nil, "下一次成功就恢復")
    -- 原版安全屋頁（Foreign.lua，使用者 2026-10-23 設計稿 safehouse-foreign-1023；同日改成自己一頁）
    local function sends(command)
        local n = 0
        for _, s in ipairs(T.clientSent) do if s.command == command then n = n + 1 end end
        return n
    end
    local fp = P.pages.foreign and P.pages.foreign.flow and P.pages.foreign.flow.pool or {}
    check(lastCmd("adminForeign") ~= nil and fp["fo#1"] ~= nil and fp["fo#1"].text == "IGUI_MSH_Admin_Loading",
        "開面板也查原版安全屋；回覆前寫載入中")
    answer("adminForeign", { count = 3, stale = 1, idleDays = 14, more = 1, list = {
        { rect = { x = 10700, y = 9824, w = 8, h = 8 }, owner = "zed", title = "Zed old base", members = 0, created = 111,
            idleMs = 30 * 86400000, origin = "later" },
        { rect = { x = 10900, y = 9750, w = 6, h = 6 }, owner = "x.y", title = "", members = 3, created = 222,
            idleMs = 3 * 3600000, origin = "skip", reason = "BAD_OWNER" } } })
    local warnC, mutedC = P.theme.colors.warning, P.theme.colors.textMuted
    check(fp["fo#1"].text == "IGUI_MSH_Admin_ForeignStale" and fp["fo#1"].color == warnC
        and fp["fo:m#1"] ~= nil and fp["fo:m#1"]:isVisible(), "總數與超過天數（warning）、還有幾間沒列")
    check(rules["fo#1"] == nil and rules.fo1 == nil, "原版安全屋自己一頁：狀態頁（遷移）沒有這一段")
    rules = P.pages.rules.flow.pool
    AP.select(P, "foreign")
    check(not P.barFlow.pool.apply:isVisible() and P.barFlow.pool.reload:isVisible(),
        "原版安全屋頁沒東西可套用：底列只有〔重新載入〕")
    AP.select(P, "deeds")
    check(fp.fo1.text == "Zed old base" and fp.fo2.text == "x.y" and fp["fo1:b#1"].text == "IGUI_MSH_Admin_ForeignStaleRow"
        and fp["fo1:b#1"].color == warnC and fp["fo2:b#1"].text == "IGUI_MSH_Admin_ForeignIdleHours"
        and fp["fo2:b#1"].color == mutedC, "每間一列（沒標題用屋主）；超過天數那行 warning、也寫天數，其餘 textMuted")
    check(fp["fo1:c#1"].text == "IGUI_MSH_Admin_Foreign_later" and fp["fo2:c#1"].text == "IGUI_MSH_Admin_ForeignSkip_BAD_OWNER",
        "來源：之後才出現／接管時留下的原因")
    check(fp.fo1t.enabled == false and fp["fo:tp#1"] ~= nil and fp["fo:tp#1"]:isVisible() and fp.fo1r.enabled ~= false,
        "帳號沒有傳送權限：〔傳送〕停用並寫原因；〔釋出...〕可按")
    fw.click(fp.fo1r)
    check(fw.dialog ~= nil and fw.dialog.danger == true and fw.dialog.confirmText == "IGUI_MSH_Admin_ReleaseConfirm",
        "〔釋出...〕先開 danger 確認框，確認鈕不帶刪節號")
    local foreignAsks = sends("adminForeign")
    fw.dialog.onResult(false)
    check(lastCmd("adminForeignRelease") == nil, "取消：不送")
    fw.click(fp.fo1r)
    fw.dialog.onResult(true)
    local relSent = lastCmd("adminForeignRelease")
    check(relSent ~= nil and relSent.args.owner == "zed" and relSent.args.created == 111 and relSent.args.rect.x == 10700
        and relSent.args.rect.w == 8, "確認後送 adminForeignRelease（範圍、屋主、建立時間）")
    answer("adminForeignRelease", { title = "Zed old base" })
    check(sends("adminForeign") == foreignAsks + 1, "釋出之後重抓原版安全屋")
    answer("adminForeign", { count = 0, stale = 0, idleDays = 14, more = 0, list = {} })
    check(fp["fo#1"].text == "IGUI_MSH_Admin_ForeignNone" and not fp.fo1:isVisible() and not fp["fo:i#1"]:isVisible(),
        "0 間：只寫「沒有」，列與說明都收起")
    foreignAsks = sends("adminForeign")
    local spawnAsks = sends("adminSpawns")
    T.fire("OnServerCommand", MSH.MODULE, "alert", { code = "FOREIGN_APPEARED", detail = "1" })
    check(sends("adminForeign") == foreignAsks + 1 and sends("adminSpawns") == spawnAsks + 1,
        "面板開著時收到多了原版屋的提示：重抓原版安全屋頁與出生點清單")
    answer("adminZones", { zones = {}, max = 100, unreadable = false })   -- 開面板那一筆
    local zoneAsks = sends("adminZones")
    T.fire("OnServerCommand", MSH.MODULE, "alert", { code = "ZONES_RELOADED", detail = "1,0,0" })
    check(sends("adminZones") == zoneAsks + 1 and sends("adminForeign") == foreignAsks + 1,
        "收到 zones.json 套用了的提示：重抓排除頁的區域個數，不抓原版安全屋（review R23）")
    answer("adminZones", { zones = {}, max = 100, unreadable = false })
    T.fire("OnServerCommand", MSH.MODULE, "alert", { code = "INTERFERENCE", detail = "9" })
    check(sends("adminForeign") == foreignAsks + 1 and sends("adminZones") == zoneAsks + 1, "其他提示不重抓")
    -- 出生點保護區（卡 #254）：排除頁寫資料狀態、沒收到時警告、壓到的屋各自走自己的釋出流程
    local ep = P.pages.exclusions.flow.pool
    check(lastCmd("adminSpawns") ~= nil and ep["sp:load#1"] ~= nil and ep["sp:load#1"]:isVisible(), "開面板也查出生點；回覆前寫載入中")
    answer("adminSpawns", { fired = false, ready = false, points = 0, buildings = 0, outdoor = 0, bad = 0, conflicts = {}, more = 0 })
    check(ep["sp:missing#1"].text == "IGUI_MSH_Admin_SpawnsMissing" and ep["sp:missing#1"].color == warnC
        and not ep["sp:load#1"]:isVisible(), "沒收到出生點：warning 寫這項暫停、不擋")
    do -- 連送兩次查詢，先送的那筆晚到：不蓋掉畫面（只收最後送出的那一筆）
        AP.loadSpawns(P)
        local staleReq = lastCmd("adminSpawns")
        AP.loadSpawns(P)
        T.fire("OnServerCommand", MSH.MODULE, "result", { command = "adminSpawns", requestId = staleReq.args.requestId, ok = true,
            code = "OK", fired = true, ready = true, points = 7, buildings = 7, outdoor = 0, bad = 0, conflicts = {}, more = 0 })
        check(ep["sp:missing#1"]:isVisible() and ep["sp:count#1"] == nil, "又送了一次查詢後才到的舊回覆：不蓋掉畫面")
    end
    answer("adminSpawns", { fired = true, ready = true, points = 83, buildings = 82, outdoor = 1, bad = 2, more = 3, conflicts = {
        { kind = "claim", claimId = 546, revision = 2, owner = "amy", title = "", lifecycle = "active",
            point = { x = 10637, y = 10267, z = 0 } },
        { kind = "foreign", rect = { x = 11530, y = 6970, w = 5, h = 5 }, owner = "zed", title = "Zed", created = 333,
            point = { x = 11531, y = 6972, z = 0 } } } })
    check(ep["sp:count#1"].text == "IGUI_MSH_Admin_SpawnsCount" and ep["sp:bad#1"].color == warnC
        and ep["sp:n#1"].text == "IGUI_MSH_Admin_SpawnsConflicts" and ep.sp1.text == "IGUI_MSH_Admin_SpawnClaim"
        and ep.sp2.text == "IGUI_MSH_Admin_SpawnForeign" and ep["sp1:a#1"].text == "IGUI_MSH_Admin_SpawnAt"
        and ep["sp:more#1"]:isVisible() and not ep["sp:missing#1"]:isVisible(),
        "有資料：點數、讀不出的筆數（warning）、間數、每間一列加出生點座標、還有幾間沒列")
    fw.click(ep.sp1r)
    fw.dialog.onResult(true)
    local recSent = lastCmd("adminRelease")
    check(recSent ~= nil and recSent.args.claimId == 546 and recSent.args.expectedRevision == 2,
        "本 MOD 的屋〔釋出...〕：確認後送 adminRelease 帶清單那一版的 revision（同玩家頁；adminRecover 只收隔離中的）")
    spawnAsks = sends("adminSpawns")
    answer("adminRelease", { claimId = 546 })
    check(sends("adminSpawns") == spawnAsks + 1, "釋出之後重抓出生點清單")
    do -- 〔傳送〕送到出生點那一層
        local ZLs, tpSent, saveCan, saveSend = MSH.ZoneList, {}, MSH.ZoneList.canTeleport, SendCommandToServer
        ZLs.canTeleport, SendCommandToServer = function() return true end, function(c) tpSent[#tpSent + 1] = c end
        AP.onSpawnTeleport(P, { internal = { point = { x = 10681, y = 10311, z = 1 } } })
        ZLs.canTeleport, SendCommandToServer = saveCan, saveSend
        check(tpSent[1] == "/teleportto 10681.5,10311.5,1", "出生點〔傳送〕帶樓層（" .. tostring(tpSent[1]) .. "）")
    end
    -- 按鈕照列號重用：重抓後第 1 列換成原版屋，同一顆〔釋出...〕要改走原版屋（審查第 2 輪：回呼只在第一次建立時接）
    answer("adminSpawns", { fired = true, ready = true, points = 83, buildings = 82, outdoor = 1, bad = 0, more = 0, conflicts = {
        { kind = "foreign", rect = { x = 11530, y = 6970, w = 5, h = 5 }, owner = "zed", title = "Zed", created = 333,
            point = { x = 11531, y = 6972, z = 0 } } } })
    fw.click(ep.sp1r)
    fw.dialog.onResult(true)
    relSent = lastCmd("adminForeignRelease")
    check(relSent ~= nil and relSent.args.owner == "zed" and relSent.args.created == 333 and relSent.args.rect.x == 11530,
        "重抓後第 1 列換成原版屋：同一顆〔釋出...〕改送 adminForeignRelease（同原版安全屋頁）")
    spawnAsks = sends("adminSpawns")
    answer("adminForeignRelease", { title = "Zed" })
    check(sends("adminSpawns") == spawnAsks + 1, "釋出原版屋之後也重抓出生點清單")
    answer("adminSpawns", { fired = true, ready = true, points = 83, buildings = 82, outdoor = 1, bad = 0, more = 0, conflicts = {
        { kind = "claim", claimId = 600, revision = 5, owner = "bo", title = "", lifecycle = "lapsed",
            point = { x = 10637, y = 10267, z = 0 } } } })
    fw.click(ep.sp1r)
    fw.dialog.onResult(true)
    recSent = lastCmd("adminRelease")
    check(recSent ~= nil and recSent.args.claimId == 600 and recSent.args.expectedRevision == 5,
        "反過來換成本 MOD 的屋：同一顆改送 adminRelease")
    answer("adminRelease", { claimId = 600 })
    answer("adminSpawns", { fired = true, ready = true, points = 83, buildings = 82, outdoor = 1, bad = 0, more = 0, conflicts = {} })
    -- 公開清單換版（zonesSync）：排除頁的個數跟著重抓；伺服器先推 zonesSync 再發 ZONES_RELOADED，兩個一起來只送一筆（review round2 Q10）
    local C = MSH.Client
    local r0 = C.zones.rev
    local z0 = sends("adminZones")
    C.takeZones({ zones = {}, rev = r0 + 1 })
    local afterSync = sends("adminZones")
    T.fire("OnServerCommand", MSH.MODULE, "alert", { code = "ZONES_RELOADED", detail = "1,0,0" })
    local afterAlert = sends("adminZones")
    answer("adminZones", { zones = { { id = 1, kind = "nobuild", name = "A", rects = { { x = 0, y = 0, w = 5, h = 5 } } } },
        max = 100, unreadable = false, rev = r0 + 1 })
    T.fire("OnServerCommand", MSH.MODULE, "alert", { code = "ZONES_RELOADED", detail = "0,0,0" })
    C.takeZones({ zones = {}, rev = r0 + 1 })
    check(afterSync == z0 + 1 and afterAlert == z0 + 1 and sends("adminZones") == z0 + 1 and P.zonesRev == r0 + 1
        and #P.zones == 1, "zonesSync 換版：面板開著就重抓；送出中再來 ZONES_RELOADED 不另送；手上已是那一版時提示與同版推播都不送")
    -- 先送出（沒指定版本）、送出中又換版：回覆不是那一版就再抓一次，是了就停
    AP.loadZones(P)
    C.takeZones({ zones = {}, rev = r0 + 2 })
    local inflight = sends("adminZones")
    answer("adminZones", { zones = {}, max = 100, unreadable = false, rev = r0 + 1 })
    local refetch = sends("adminZones")
    answer("adminZones", { zones = {}, max = 100, unreadable = false, rev = r0 + 2 })
    check(inflight == z0 + 2 and refetch == z0 + 3 and sends("adminZones") == z0 + 3 and P.zonesRev == r0 + 2,
        "送出中換版：回覆比要的舊就再抓一次（只一次），回到要的那一版就停")
    P.win:setVisible(false)
    C.takeZones({ zones = {}, rev = r0 + 3 })
    T.fire("OnServerCommand", MSH.MODULE, "alert", { code = "ZONES_RELOADED", detail = "1,0,0" })
    local hidden = sends("adminZones")
    P.win:setVisible(true)
    check(hidden == z0 + 3, "面板關著：換版與提示都不抓")
    local deeds = P.pages.deeds.flow.pool
    local function shown(key) return deeds[key] ~= nil and deeds[key]:isVisible() end
    check(shown("f:Tier1Side") and shown("f:Tier3RentSlots") and not shown("f:Tier4Side") and not shown("warn1#1")
        and shown("warn2#1") and shown("warn3#1") and deeds.mx1.text == "1" and deeds.mx2.text == "0",
        "地契頁只列啟用的 3 級（預設）；只有 1 級免費 1 個，2、3 級三個數都是 0 → 那兩列警告、每人最多 0")
    -- 地契掉落總開關（使用者 2026-10-13：預設關）：關著時掉落欄反灰，勾起來不用存檔就能改
    check(shown("f:DeedLoot") and not deeds["f:DeedLoot"]:getChecked() and deeds["f:Tier1LootChance"].enabled == false
        and deeds["f:Tier3LootChance"].enabled == false and deeds["f:Tier1Area"].enabled ~= false,
        "地契掉落預設關：各級掉落欄反灰，其他欄照常")
    deeds["f:DeedLoot"]:setChecked(true)
    check(deeds["f:Tier1LootChance"].enabled ~= false and deeds["f:Tier3LootChance"].enabled ~= false,
        "勾起地契掉落：掉落欄馬上可以改")
    deeds["f:DeedLoot"]:setChecked(false)
    -- 遠距拿取站的範圍（使用者 2026-10-21，預設 0）：只在「可以遠距拿」時能改，點 chip 不用存檔就重排
    check(rules["f:StorageReach"] ~= nil and rules["f:StorageReach"].enabled == false,
        "物品搜尋預設只指引：「安全屋外的範圍」反灰")
    fw.click(rules["f:StorageMode:3"])
    check(rules["f:StorageReach"].enabled ~= false, "點〔可以遠距拿〕：範圍欄馬上可以改")
    fw.click(rules["f:StorageMode:2"])
    check(rules["f:StorageReach"].enabled == false, "改回〔只指引〕：範圍欄又反灰")
    -- 安全屋範圍內不生成殭屍（2026-11-22，預設關）：副作用（管理員與其他 MOD 生成的也會刪）寫在欄位底下
    check(rules["f:NoZombieSpawn"] ~= nil and not rules["f:NoZombieSpawn"]:getChecked()
        and rules["zombiesHelp#1"] ~= nil and rules["zombiesHelp#1"].text == "Sandbox_MinidoracatSafehouse_NoZombieSpawn_tooltip",
        "規則頁有「範圍內不生成殭屍」：預設不勾，底下寫選項說明")
    check(rules["f:ClearZombiesAtHome"] ~= nil and not rules["f:ClearZombiesAtHome"]:getChecked()
        and rules["zombiesHomeHelp#1"] ~= nil
        and rules["zombiesHomeHelp#1"].text == "Sandbox_MinidoracatSafehouse_ClearZombiesAtHome_tooltip",
        "規則頁有「有人在家時清除殭屍」：預設不勾，底下寫選項說明")
    -- 在家清除的屋齡門檻（2026-11-25，預設 24 小時）：開關沒勾時反灰，勾了不用存檔就能改
    check(rules["f:ClearZombiesAfterHours"] ~= nil and rules["f:ClearZombiesAfterHours"]:getText() == "24"
        and rules["f:ClearZombiesAfterHours"].enabled == false, "「建立後等待（小時）」預設 24、開關沒勾時反灰")
    rules["f:ClearZombiesAtHome"]:setChecked(true)
    check(rules["f:ClearZombiesAfterHours"].enabled ~= false, "勾起在家清除：時數欄馬上可以改")
    rules["f:ClearZombiesAtHome"]:setChecked(false)
    check(rules["f:ClearZombiesAfterHours"].enabled == false, "取消勾選：時數欄又反灰")
    local tiers = P.pages.deeds.fields.TiersEnabled
    fw.click(deeds.tierAdd)
    check(tiers.value == 4 and shown("f:Tier4Side") and shown("f:Tier4Craft"), "〔新增第 4 級〕：多出第 4 級那一列")
    deeds["f:Tier4Side"]:setText("50")
    fw.click(deeds.tierRemove)
    check(tiers.value == 3 and not shown("f:Tier4Side"), "〔移除第 4 級〕：那一列收起")
    for _ = 1, 6 do fw.click(deeds.tierAdd) end
    check(tiers.value == 8 and shown("f:Tier8RentSlots") and deeds.tierAdd.enabled == false and deeds.tierRemove.enabled ~= false,
        "加到上限 8 級：〔新增〕停用")
    for _ = 1, 8 do fw.click(deeds.tierRemove) end
    check(tiers.value == 1 and not shown("f:Tier2Side") and deeds.tierRemove.enabled == false and deeds.tierAdd.enabled ~= false,
        "減到 1 級：〔移除〕停用")
    fw.click(deeds.tierAdd)
    fw.click(deeds.tierAdd)
    -- 面積框旁寫幾乘幾（使用者 2026-10-12：「旁邊可以括號是以幾乘幾計算的」），打字時跟著變、不是數字就空白；
    -- 放在面積框右邊，最寬的「（150 × 150）」也不壓到外框那欄
    local realGetText = getText
    getText = function(k, ...)
        local a = { ... }
        return #a == 0 and k or (k .. "|" .. table.concat(a, ","))
    end
    local area1 = deeds["f:Tier1Area"]
    local area1Text = area1:getText()
    local function typeArea(t)
        area1:setText(t)
        area1.onChange(area1, t)
    end
    typeArea("576")
    local eq1 = deeds["aq:Tier1Area"]
    local xsEq = AP.deedColumns()
    check(eq1 ~= nil and eq1:isVisible() and eq1.text == "IGUI_MSH_Admin_AreaEq|IGUI_MSH_AreaSquare|24"
        and eq1.x >= area1.x + area1.width, "面積 576：框的右邊寫（24 × 24）")
    typeArea("1000")
    check(eq1.text == "IGUI_MSH_Admin_AreaEq|IGUI_MSH_AreaSquareAbout|32" and eq1.x + eq1.width <= xsEq.Side,
        "打成 1000：跟著改成（約 32 × 32），不壓到外框那欄")
    typeArea("abc")
    check(eq1.text == "", "不是數字：空白")
    typeArea("22500")
    check(eq1.text == "IGUI_MSH_Admin_AreaEq|IGUI_MSH_AreaSquare|150" and eq1.x + eq1.width <= xsEq.Side,
        "打成上限 22500：（150 × 150）也不壓到外框那欄")
    -- 外框超過 Settings.loadSide（預設道路安全邊界 1 時 96）那一列底下寫警告（使用者 2026-11-08：「當有人填寫超過那個值的時候,
    -- 要加上醒目的文字提醒」）：打字時就出現、改回 96 就消失；規則頁的免費模式外框也一樣
    local function typeInto(el, t)
        el:setText(t)
        el.onChange(el, t)
    end
    local side1 = deeds["f:Tier1Side"]
    local side1Text = side1:getText()
    typeInto(side1, "97")
    check(shown("big:Tier1Side#1") and deeds["big:Tier1Side#1"].text == "IGUI_MSH_Admin_BigSide|97,96"
        and shown("bigHelp#1") and deeds["bigHelp#1"].text == "IGUI_MSH_Admin_BigSideHelp|96,144",
        "1 級外框打成 97：那一列底下寫警告（外框、96），表格底下寫一次說明（任何螢幕 96、1920×1080 以上 144）")
    local side2 = deeds["f:Tier2Side"]
    local side2Text = side2:getText()
    typeInto(side2, "120")
    check(shown("big:Tier2Side#1") and shown("big:Tier1Side#1") and deeds["bigHelp#2"] == nil,
        "兩級都超過：兩列各一行警告，說明只寫一次")
    typeInto(side2, side2Text)
    typeInto(side1, "96")
    check(not shown("big:Tier1Side#1") and not shown("bigHelp#1"), "改回 96：警告與說明都消失")
    typeInto(side1, "151")
    check(not shown("big:Tier1Side#1"), "超過選項上限 150：不寫這個警告（〔套用變更〕時標錯）")
    P.values.RoadMargin = 4
    typeInto(side1, "91")
    check(shown("big:Tier1Side#1") and deeds["big:Tier1Side#1"].text == "IGUI_MSH_Admin_BigSide|91,90",
        "道路安全邊界存成 4（每塊往外多讀 4 格）：門檻降到 90，外框 91 就警告")
    P.values.RoadMargin = 1
    P.values.AvoidRoads = false
    typeInto(side1, "120")
    check(not shown("big:Tier1Side#1"), "避開道路關著（不逐格讀地圖）：外框 120 也不警告")
    P.values.AvoidRoads = true
    typeInto(side1, side1Text)
    local rulesP = P.pages.rules.flow.pool
    local freeSide = rulesP["f:FreeMaxSide"]
    local freeText = freeSide:getText()
    typeInto(freeSide, "150")
    check(rulesP["big:FreeMaxSide#1"] ~= nil and rulesP["big:FreeMaxSide#1"]:isVisible()
        and rulesP["big:FreeMaxSide#1"].text == "IGUI_MSH_Admin_BigSide|150,96" and rulesP["bigHelp#1"] ~= nil
        and rulesP["bigHelp#1"]:isVisible(), "規則頁免費模式外框打成 150：底下寫警告與說明")
    typeInto(freeSide, freeText)
    check(not rulesP["big:FreeMaxSide#1"]:isVisible() and not rulesP["bigHelp#1"]:isVisible(), "改回原值：警告與說明都消失")
    getText = realGetText
    typeArea(area1Text)

    deeds["f:Tier1Side"]:setText("30")
    local buy2 = deeds["f:Tier2BuySlots"]
    buy2:setText("2")
    buy2.onChange(buy2, "2")
    check(not shown("warn2#1") and shown("warn3#1") and deeds.mx2.text == "2",
        "2 級可買打成 2（Economy 可用）：那列警告消失、每人最多跟著變 2；3 級照舊警告")
    buy2:setText("x")
    buy2.onChange(buy2, "x")
    check(shown("warn2#1") and deeds.mx2.text == "0", "不是數字：當 0 算（警告回來）")
    buy2:setText("2")
    buy2.onChange(buy2, "2")
    local craft = deeds["f:Tier1Craft"]
    craft:onMouseMove(0, 0)
    check(tips[#tips] == "CraftMinidoracatSafehouseDeed1Standard", "滑鼠移到製作格：預覽選中難度的配方")
    fw.click(craft)
    check(tips[#tips] == "CraftMinidoracatSafehouseDeed1Strict", "換難度後預覽跟著換")
    local cw = select(3, AP.deedColumns()).Craft
    check(craft.width == cw and deeds["f:Tier2Craft"].width == cw and deeds["f:Tier3Craft"].width == cw,
        "換難度後按鈕寬度不變：每一列都是整欄寬（實際 " .. craft.width .. "／" .. cw .. "）")
    craft:onMouseMoveOutside(0, 0)
    check(craft.__toolTip == nil, "滑鼠離開收掉提示框")
    local apply = P.barFlow.pool.apply
    fw.click(apply)
    local sent = lastCmd("adminSetOptions")
    local keys = {}
    for k in pairs(sent and sent.args.changes or {}) do keys[#keys + 1] = k end
    check(sent ~= nil and #keys == 3 and sent.args.changes.Tier1Side == 30 and sent.args.changes.Tier2BuySlots == 2
        and sent.args.changes.Tier1Craft == 4,
        "套用：只送地契頁改過的三個鍵；加回原數的等級數、移除那級改過的欄位不送（實際 " .. table.concat(keys, ",") .. "）")
    answer("adminSetOptions", { ok = false, code = "BAD_OPTION", key = "Tier1Side", reason = "OUT_OF_RANGE" })
    check(deeds["f:Tier1Side"].invalid == true and P.busy == nil, "伺服器回欄位錯誤：標在那一欄")
    deeds["f:Tier1Side"]:setText("abc")
    local before = #T.clientSent
    fw.click(apply)
    check(#T.clientSent == before and deeds["f:Tier1Side"].invalid == true, "本機檢查不過：不送出")

    AP.select(P, "paid")
    local paid = P.pages.paid.flow.pool
    paid["pl:rentalPrice:2"]:setText("300")
    fw.click(apply)
    sent = lastCmd("adminSetPlan")
    check(sent ~= nil and sent.args.tier == 2 and sent.args.expectedRevision == 7 and sent.args.values.rentalPrice == 300,
        "付費頁：只送改了的 2 級，帶 2 級的 revision")
    answer("adminSetPlan", { ok = false, code = "STALE_REVISION" })
    check(lastCmd("adminPlans") ~= nil and P.pages.paid.tierErrors[2] ~= nil, "逐級回錯，結束後重讀方案")
    check(paid["cur:off#1"] == nil and paid["cur:survivor"].active == true, "目前的幣別在清單裡：chip 選中、沒有停用警告")
    -- 伺服器只回 Economy 啟用中的幣別；目前的 survivor 被停用：不列它的 chip、顯示警告（使用者 2026-10-11）
    answer("adminPlans", { economy = "READY", currencies = { "gold" }, tiers = { planRow(1, 4), planRow(2, 8) } })
    local off = paid["cur:off#1"]
    check(off ~= nil and off:isVisible() and string.find(off.text, "IGUI_MSH_Admin_PlanCurrencyOff", 1, true) ~= nil
        and paid["cur:gold"]:isVisible() and not paid["cur:survivor"]:isVisible(), "目前的幣別停用了：不列它的 chip、顯示警告")
    fw.click(paid["cur:gold"])
    check(not paid["cur:off#1"]:isVisible() and paid["cur:gold"].active == true, "改選啟用中的幣別：警告消失")

    AP.select(P, "players")
    T.advance(1000)
    AP.onTick()
    answer("adminPlayers", { rows = { { name = "eve", used = 1, free = 1, override = -1,
        claims = { { claimId = 4, title = "home", revision = 6, lifecycle = "active", tier = 2 } } } }, page = 1, pages = 1, total = 1 })
    local pp = P.pages.players.flow.pool
    fw.click(pp.pv1)
    check(pp["pc1:1r"] ~= nil and pp["pc1:1r"]:isVisible(), "〔查看〕列出該玩家的安全屋")
    fw.click(pp["pc1:1r"])
    check(fw.dialog ~= nil and fw.dialog.danger == true and fw.dialog.confirmText == "IGUI_MSH_Admin_ReleaseForOwnerConfirm",
        "代為放棄先開 danger 對話框，確認鈕不帶刪節號")
    fw.dialog.onResult(true)
    sent = lastCmd("adminRelease")
    check(sent ~= nil and sent.args.claimId == 4 and sent.args.expectedRevision == 6, "確認後送 adminRelease（帶 revision）")
    answer("adminRelease", { claimId = 4 })
    fw.click(pp.po1)
    fw.dialog.onResult(true, "3")
    sent = lastCmd("adminSetOverride")
    check(sent ~= nil and sent.args.targetUsername == "eve" and sent.args.n == 3, "改個人上限送 adminSetOverride")
    answer("adminSetOverride", {})
    -- 從原版安全屋清單〔檢視〕別人的屋（Entry.safehouseUIAdd → AP.open{ player }）
    fw.click(pp["flt:overrides"])
    AP.open({ tab = "players", player = "kim" })
    check(P.current == "players" and P.selected == "kim" and pp.search ~= nil and pp.search:getText() == "kim",
        "開玩家頁、搜尋框填屋主、要展開那一位")
    T.advance(1000)
    AP.onTick()
    local q = lastCmd("adminPlayers")
    check(q ~= nil and q.args.query == "kim" and q.args.page == 1, "不等打字停頓：下一個 tick 就送搜尋")
    check(q ~= nil and q.args.filter == "all", "停在「有自訂上限」篩選時也回到全部玩家（屋主不一定設了上限）")
    answer("adminPlayers", { rows = { { name = "kim", used = 1, free = 1, override = -1,
        claims = { { claimId = 2, title = "L", revision = 3, lifecycle = "active", tier = 1 } } } }, page = 1, pages = 1, total = 1 })
    check(pp["pc1:1r"] ~= nil and pp["pc1:1r"]:isVisible(), "回覆到了直接展開，列出那位的安全屋與〔代為放棄...〕")

    -- 名額視窗：假 Economy 客戶端
    local calls = {}
    local env = { plan = { rentalEnabled = true, autoRenewAllowed = true, rentalPrice = 100, rentalCurrency = "survivor",
        rentalDays = 30, revision = 5 }, entitlement = { revision = 2, rentals = { { id = "L1", quantity = 1, state = "active",
        paidUntil = T.now + 86400000, autoRenew = false } } } }
    local function rec(name) return function(...) calls[#calls + 1] = { name = name, args = { ... } } return "rid" end end
    local E = { requestState = rec("requestState"), quote = rec("quote"), purchase = rec("purchase"), getOrder = rec("getOrder"),
        setAutoRenew = rec("setAutoRenew"), onChanged = function() end,
        getState = function(_, product) return (product == "tier2" or product == "tier4") and env or nil end,
        errorText = function(c) return c end, currencyName = function(c) return c end, remainingText = function() return "1d" end,
        stateText = function(s) return s end, orderOutcome = function(r) return r.order and r.order.status end }
    MinidoracatEconomy = { v1 = { Client = { API_MAJOR = 1, API_REVISION = 4, CAPABILITIES = { entitlements = true, rentals = true },
        Entitlements = E } } }
    local function lastCall(name)
        for i = #calls, 1, -1 do if calls[i].name == name then return calls[i].args end end
        return nil
    end
    local w = SW.open({ tier = 2 })
    -- 名額 B（使用者 2026-10-15）：每一級免費、可買、可租三個數
    local function tierRow(t, extra)
        local r = { tier = t, enabled = true, free = { n = 0, used = 0 }, buy = { n = 0, have = 0, open = false },
            rent = { n = 0, have = 0, open = false }, owned = 0, max = 0, usable = 0, paid = 0, grace = 0, full = true }
        for k, v in pairs(extra or {}) do r[k] = v end
        return r
    end
    local slotsData = { economy = "READY", tiers = {
        tierRow(1, { free = { n = 1, used = 1 }, owned = 1, max = 1 }),
        tierRow(2, { buy = { n = 5, have = 0, open = true }, rent = { n = 2, have = 1, open = true }, owned = 1, max = 7,
            usable = 1, paid = 1, full = false, buyPrice = { amount = 3600, currency = "survivor" },
            rentPrice = { amount = 300, currency = "survivor", days = 30 } }),
        tierRow(3),
        tierRow(4, { enabled = false, rent = { n = 0, have = 1, open = false }, owned = 1, max = 1, usable = 1, paid = 1 }) } }
    local function countCmd(command)
        local c = 0
        for _, s in ipairs(T.clientSent) do if s.command == command then c = c + 1 end end
        return c
    end
    answer("slots", slotsData)
    local sp = w.flow.pool
    check(sp.buy1 == nil and sp.buy2 ~= nil and sp.rent2 ~= nil and sp["cap1#1"] == nil,
        "不賣的等級不顯示買斷／租用鈕，也不寫「已達上限」")
    check(sp["t3#1"] == nil and sp["t2#1"] ~= nil, "三個數都是 0、也沒有房子的等級不列")
    check(sp["off4#1"] ~= nil and sp["off4#1"]:isVisible() and sp.rent4 == nil and sp["l4:1#1"] ~= nil and sp["l4:1#1"]:isVisible(),
        "關閉但還有付費屋的等級：寫明只能續租、沒有租用新名額的鈕、租約直接列在卡裡")
    check(sp.buy2.title == "IGUI_MSH_Slots_BuyBtn" and sp.rent2.title == "IGUI_MSH_Slots_RentBtn" and sp["bl2#1"]:isVisible()
        and sp["rl2#1"]:isVisible() and sp.a2:isVisible(), "按鈕只寫動詞、價格寫在左邊的標籤；標題列右邊寫最大面積")
    check(w.body.scrolledTo == sp["t2#1"] and w.focusTier == 2, "從建立面板帶等級開：捲到那一級的卡；租約還在讀，先不放掉")
    check(w.win.height <= 720 and w.body.height == w.win.height - 24 and w.win.height < 540,
        "視窗高跟著內容（內容少就比預設矮），上限是螢幕高（實際 " .. w.win.height .. "）")
    -- 有租約的級不用按鈕就讀 Economy 狀態，一次一級（2026-12-12 設計稿 slots-v1 拿掉〔租約〕展開）
    do
    local function stateCalls()
        local r = {}
        for _, c in ipairs(calls) do if c.name == "requestState" then r[#r + 1] = c.args[2] end end
        return table.concat(r, ",")
    end
    check(stateCalls() == "tier2", "有租約的級自動讀狀態、一次一級：先送 2 級，4 級等回覆（實際 " .. stateCalls() .. "）")
    lastCall("requestState")[3]({ ok = true })
    check(stateCalls() == "tier2,tier4", "2 級回覆後才送 4 級；沒有租約的 1 級不讀（實際 " .. stateCalls() .. "）")
    lastCall("requestState")[3]({ ok = false, error = "timeout" })
    check(sp["le4#1"]:isVisible() and sp.retry4:isVisible() and not sp["l4:1#1"]:isVisible() and sp["l2:1#1"]:isVisible()
        and not (sp["le2#1"] and sp["le2#1"]:isVisible()), "4 級讀不到：只有 4 級寫原因與〔重試〕，2 級的租約照列")
    check(w.focusTier == nil, "全部讀完才放掉帶入的等級")
    fw.click(sp.retry4)
    fw.click(sp.retry4)
    check(stateCalls() == "tier2,tier4,tier4" and #w.stateQueue == 0 and w.stateError[4] == nil,
        "〔重試〕只重讀那一級、按下就拿掉原因；連按不重複排")
    lastCall("requestState")[3]({ ok = true })
    check(not sp["le4#1"]:isVisible() and not sp.retry4:isVisible() and sp["l4:1#1"]:isVisible(), "重讀成功：列出租約")
    end
    fw.click(sp.buy2)
    fw.dialog.onResult(true)
    local q = lastCall("quote")
    check(q ~= nil and q[2] == "tier2" and q[3] == "permanent" and q[4] == 1, "確認後先報價")
    local nSlots = countCmd("slots")
    T.advance(MSH.Client.SLOTS_GAP_MS)   -- 名額摘要同時一筆、間隔 SLOTS_GAP_MS（Client.refreshSlots）
    q[5]({ ok = true, quote = { id = "Q1", orderId = "O1", amount = 4000, currency = "survivor" } })
    check(lastCall("purchase") == nil and countCmd("slots") == nSlots + 1, "報價金額和確認頁不同：不付款、重抓摘要")
    answer("slots", slotsData)
    fw.click(sp.rent2)
    fw.dialog.onResult(true)
    nSlots = countCmd("slots")
    T.advance(MSH.Client.SLOTS_GAP_MS)
    lastCall("quote")[5]({ ok = true, quote = { id = "Q1r", orderId = "O1r", amount = 300, currency = "survivor",
        termsRevision = 6, periods = 1 }, snapshot = { plan = { rentalDays = 7, revision = 6 } } })
    check(lastCall("purchase") == nil and countCmd("slots") == nSlots + 1 and w.message == "IGUI_MSH_Slots_TermsChanged"
        and w.messageToken == "warning", "同價但每期天數改了（確認頁 30 天、報價那一版 7 天）：不付款、說明、重抓摘要")
    answer("slots", slotsData)
    fw.click(sp.buy2)
    fw.dialog.onResult(true)
    lastCall("quote")[5]({ ok = true, quote = { id = "Q2", orderId = "O2", amount = 3600, currency = "survivor" } })
    local pc = lastCall("purchase")
    check(pc ~= nil and pc[2] == "Q2", "金額一致：用同一張報價付款")
    pc[3]({ ok = false, unknown = true, error = "timeout" })
    check(w.order ~= nil and sp.check2 ~= nil and sp.check2:isVisible() and sp.buy2.enabled == false
        and sp["status2#1"] ~= nil and sp["status2#1"]:isVisible() and not (sp["status#1"] and sp["status#1"]:isVisible()),
        "付款逾時：保留付款鎖、只給〔查詢購買結果〕；說明和按鈕都在 2 級底下，不在視窗最底")
    fw.click(sp.check2)
    local go = lastCall("getOrder")
    check(go ~= nil and go[3] == "O2" and lastCall("purchase") == pc, "查詢只讀同一筆訂單，不重送付款")
    nSlots = countCmd("slots")
    T.advance(MSH.Client.SLOTS_GAP_MS)
    go[4]({ ok = true, known = true, order = { orderId = "O2", status = "paid" } })
    check(w.order == nil and countCmd("slots") == nSlots + 1, "查回最終結果才解除，並重抓摘要")
    check(fw.toasts[#fw.toasts] == "IGUI_MSH_Slots_PaidDone" and sp["status2#1"]:isVisible(),
        "付款完成：跳通知，結果也寫在 2 級底下")
    answer("slots", slotsData)
    local box = sp["l2:1a"]
    box:setChecked(true)
    check(box:getChecked() == false and fw.dialog ~= nil, "開自動續租：勾選先還原、確認同意條款後才送")
    fw.dialog.onResult(true)
    local ar = lastCall("setAutoRenew")
    check(ar ~= nil and ar[3] == true and ar[4] == 2 and ar[5] == 5 and ar[7] == "L1", "送出該張租約的自動續租（帶版本與條款版本）")
    check(sp["lr2#1"] ~= nil and sp["lr2#1"]:isVisible(), "租約最後寫租約和房子的關係")

    -- 2026-11-15 正式服：改價後 Economy 把自動續租停在 paused_terms（autoRenew 仍是 true），視窗卻寫「開著」，到期沒扣款就停用
    ar[6]({ ok = true })
    local entBefore = env.entitlement
    local paused = { id = "L1", quantity = 1, state = "active", paidUntil = T.now + 86400000, autoRenew = true,
        autoRenewState = "paused_terms", autoTerms = { price = 300, currency = "survivor", days = 30 } }
    env.entitlement = { revision = 3, rentals = { paused } }
    SW.layout(w)
    check(box:getChecked() == true and box.label == "IGUI_MSH_Slots_AutoPaused" and sp["l2:1t#1"] ~= nil
        and sp["l2:1t#1"]:isVisible() and sp["l2:1g"] ~= nil and sp["l2:1g"]:isVisible(),
        "條款改了：開關仍勾著（才能取消）但寫「暫停」，並寫新舊條款、給〔同意〕")
    fw.dialog = nil
    fw.click(sp["l2:1g"])
    check(fw.dialog ~= nil, "〔同意〕先開確認框")
    fw.dialog.onResult(true)
    ar = lastCall("setAutoRenew")
    check(ar ~= nil and ar[3] == true and ar[4] == 3 and ar[5] == 5 and ar[7] == "L1", "同意後送目前條款版本的同意")
    ar[6]({ ok = true })
    paused.autoRenewState, paused.autoTerms = "on", { price = 100, currency = "survivor", days = 30 }
    SW.layout(w)
    check(box.label == "IGUI_MSH_Slots_AutoRenew" and not sp["l2:1g"]:isVisible() and not sp["l2:1t#1"]:isVisible(),
        "條款相同、開著：一般標籤，不寫條款、沒有〔同意〕")
    paused.autoRenewState = "paused_system"
    SW.layout(w)
    check(box.label == "IGUI_MSH_Slots_AutoPaused" and not sp["l2:1g"]:isVisible() and not sp["l2:1t#1"]:isVisible(),
        "系統暫停、條款沒變：寫「暫停」，不叫玩家同意沒變的條款")
    paused.autoRenewState = "paused_terms"
    SW.layout(w)
    check(box.label == "IGUI_MSH_Slots_AutoPaused" and not sp["l2:1g"]:isVisible() and not sp["l2:1t#1"]:isVisible(),
        "paused_terms 但條款和方案相同（例如超過可租上限）：寫「暫停」、沒有〔同意〕")
    env.entitlement = entBefore

    -- 2026-10-15 帳本：同一級在可租 1 時多租了第二張。到上限：〔租用〕停用並寫原因、伺服器那邊也擋（t_economy）
    T.advance(MSH.Client.SLOTS_GAP_MS)
    SW.refresh(w)
    answer("slots", { economy = "READY", tiers = { tierRow(2, { rent = { n = 1, have = 2, open = false }, owned = 1, max = 2,
        usable = 2, paid = 1, rentPrice = { amount = 300, currency = "survivor", days = 30 } }) } })
    local quotes = 0
    for _, c in ipairs(calls) do if c.name == "quote" then quotes = quotes + 1 end end
    fw.click(sp.rent2)
    local after = 0
    for _, c in ipairs(calls) do if c.name == "quote" then after = after + 1 end end
    check(sp.rent2:isVisible() and sp.rent2.enabled == false and sp["cap2#1"] ~= nil and sp["cap2#1"]:isVisible()
        and after == quotes, "可租 1、已租 2：〔租用〕停用、寫「已達這一級的上限」，按了也不報價")
    check(sp["sp2#1"] ~= nil and sp["sp2#1"]:isVisible(), "多租的那張還沒用來建屋：寫還能用付費名額再建幾間")
    -- 八級都有買斷、租用與租約：內容比螢幕高，視窗停在螢幕高、底邊不出畫面，其餘用捲的
    do
    local many = {}
    for i = 1, 8 do
        many[i] = tierRow(i, { buy = { n = 5, have = 0, open = true }, rent = { n = 2, have = 1, open = true }, owned = 1, max = 7,
            full = false, buyPrice = { amount = 3600, currency = "survivor" }, rentPrice = { amount = 300, currency = "survivor", days = 30 } })
    end
    T.advance(MSH.Client.SLOTS_GAP_MS)
    SW.refresh(w)
    answer("slots", { economy = "READY", tiers = many })
    check(w.flow.y + 24 > 720 and w.win.height == 720 and w.win:getY() + w.win.height <= 720 and w.body.height == 696,
        "內容比螢幕高：視窗高＝螢幕高、整個在畫面內（內容 " .. (w.flow.y + 24) .. "）")
    end

    T.section("SlotsWindow：什麼時候重抓名額摘要（Economy 推送、自己的清單、沙盒；自己讀狀態不算）")
    -- 假 Economy 照 ECEntitlementClient：每個 requestState 回覆先通知 onChanged（版本相同也通知），再呼叫回呼；
    -- entitlement.changed 推送先採用（onChanged），再呼叫 onPush（:301-321）
    local listeners, pushers, waiting, stateReqs = {}, {}, {}, 0
    local env3 = { sourceMod = SW.SRC, productId = "tier2", plan = env.plan,
        entitlement = { revision = 2, usable = 1, rentals = env.entitlement.rentals } }
    local function notify(e) for _, fn in ipairs(listeners) do fn(e) end end
    local function push(args)
        notify(args)
        for _, fn in ipairs(pushers) do fn(args) end
    end
    local E3 = {}
    for k, v in pairs(E) do E3[k] = v end
    E3.onChanged = function(fn) listeners[#listeners + 1] = fn end
    E3.onPush = function(fn) pushers[#pushers + 1] = fn end
    E3.getState = function() return env3 end
    E3.requestState = function(src, product, cb)
        stateReqs = stateReqs + 1
        waiting[#waiting + 1] = cb
        return "rid"
    end
    local function respond()
        local list = waiting
        waiting = {}
        for _, cb in ipairs(list) do
            notify(env3)
            if cb then cb({ ok = true }) end
        end
    end
    local function answerSlots()
        local s = lastCmd("slots")
        if s and MSH.Client.isPending(s.args.requestId) then answer("slots", slotsData) end
    end
    local function rounds(n)
        for _ = 1, n do
            answerSlots()
            respond()
            T.advance(1000)
            T.fire("OnTick")   -- 間隔滿了才送的那一筆（Client.pumpSlots）
        end
    end
    MinidoracatEconomy.v1.Client.Entitlements = E3
    SW.instance = nil
    local base = countCmd("slots")
    T.advance(MSH.Client.SLOTS_GAP_MS)
    local w3 = SW.open({ tier = 2 })
    rounds(2)
    local settled = countCmd("slots")
    rounds(8)
    check(settled - base == 1 and countCmd("slots") == settled and #waiting == 0,
        "展開一級：自己的 requestState 回覆不觸發重抓，slots 只送開窗那一次（實際 " .. (countCmd("slots") - base) .. " 次）")
    env3 = { sourceMod = SW.SRC, productId = "tier2", plan = env.plan,
        entitlement = { revision = 3, usable = 2, rentals = env.entitlement.rentals } }
    notify(env3)
    rounds(3)
    check(countCmd("slots") == settled, "自己讀到的快照變了（沒有推送）：只重排，不重抓")
    push(env3)
    check(countCmd("slots") == settled + 1, "Economy 推送 entitlement.changed（付款、續租、到期）：重抓一次摘要")
    rounds(6)
    check(countCmd("slots") == settled + 1 and SW.visible(w3), "重抓後又穩定下來")
    -- 2026-10-13 前用「狀態指紋變了才重抓」：展開那一級的 requestState 還在路上時，別處來的推送被當成自己的回覆略過
    SW.requestState(w3)
    local n = countCmd("slots")
    push({ sourceMod = SW.SRC, productId = "tier2", entitlement = { revision = 4, usable = 3 } })
    check(#waiting == 1 and countCmd("slots") == n + 1, "展開那一級正在讀狀態時來的推送：照樣重抓")
    rounds(4)
    n = countCmd("slots")
    push({ sourceMod = "OtherMod", productId = "tier2" })
    rounds(2)
    check(countCmd("slots") == n, "別的 MOD 的推送：不重抓")
    MSH.Client.emit("claims", MSH.Client.claims)
    check(countCmd("slots") == n + 1, "自己的安全屋清單重抓了（建立、放棄、停用）：名額視窗開著就重抓「使用」數")
    rounds(2)
    MSH.Client.emit("sandbox")
    check(countCmd("slots") == n + 2, "沙盒變了（管理員改每人上限）：重抓")
    rounds(2)
    w3.win:setVisible(false)
    n = countCmd("slots")
    push({ sourceMod = SW.SRC, productId = "tier2" })
    MSH.Client.emit("claims", MSH.Client.claims)
    rounds(2)
    check(countCmd("slots") == n, "名額視窗和建立面板都沒開：不抓")
    -- 名額視窗從沒開過、只開了建立面板（換一個還沒登記過的 Economy 客戶端）：在 Economy 錢包或別處付款
    local pushers4 = {}
    local E4 = {}
    for k, v in pairs(E3) do E4[k] = v end
    E4.onChanged = function() end
    E4.onPush = function(fn) pushers4[#pushers4 + 1] = fn end
    MinidoracatEconomy.v1.Client.Entitlements = E4
    local CP = MSH.CreatePanel
    local cm = {}
    CP.model = cm
    CP.refreshSlots(cm)
    answer("slots", { free = { n = 1, used = 1 }, tiers = {} })
    T.advance(MSH.Client.SLOTS_GAP_MS)
    n = countCmd("slots")
    for _, fn in ipairs(pushers4) do fn({ sourceMod = SW.SRC, productId = "tier2" }) end
    answer("slots", slotsData)
    check(#pushers4 == 1 and countCmd("slots") == n + 1 and cm.slots ~= nil and cm.slots.tiers[2].usable == 1,
        "建立面板打開時就登記 Economy 推送：別處付款後，開著的建立面板拿到新名額")
    CP.model = nil

    T.section("AdminPanel：分頁列照字寬排")
    -- 框架 Tabs 不縮字、放不下就畫出框外：整列比預設面板寬時面板跟著變寬（西語六頁實測右緣 752，離預設面板的 756 只差 4）。
    -- 假量字拿鍵名當字，地契表格本來就撐到螢幕上限：這裡讓表格不比預設寬，只看分頁列
    local realPanelWidth = AP.panelWidth
    AP.panelWidth = function() return AP.PANEL_W end
    fw.tabsW = 1000
    AP.instance = nil
    local PT = AP.open({ tab = "rules" })
    check(PT.tabs.width >= 1000 and PT.tabs.x + PT.tabs.width <= PT.win.width,
        "分頁列比預設面板寬：面板跟著變寬，整列在框內（面板 " .. PT.win.width .. "）")
    fw.tabsW = nil
    -- 七頁不帶記號放得進預設面板，全部帶記號（未套用 ·、狀態 (!)）放不進：開窗就照帶記號的量，加上記號也不出框
    do
        local gt = getText
        getText = function(k, a)
            if string.find(k, "^IGUI_MSH_Admin_Tab_") then return "Tabname!" end
            if k == "IGUI_MSH_Admin_TabDirty" or k == "IGUI_MSH_Admin_TabWarn" then return a .. " (!!!!)" end
            return k
        end
        fw.measureTabs = true
        AP.instance = nil
        local PM = AP.open({ tab = "rules" })
        local plain = fw.tabsWidth(PM.tabs.items)
        for _, id in ipairs(AP.TABS) do   -- 會加記號的：狀態頁 (!)、有〔套用變更〕的頁 ·
            AP.markTab(PM, id, id == "status" and "IGUI_MSH_Admin_TabWarn" or (AP.APPLY[id] and "IGUI_MSH_Admin_TabDirty" or nil))
        end
        local marked = fw.tabsWidth(PM.tabs.items)
        check(#AP.TABS == 7 and AP.TABS[1] == "status" and plain + 24 <= AP.PANEL_W and marked + 24 > AP.PANEL_W
            and PM.tabs.x + marked <= PM.win.width - PM.tabs.x and PM.tabs.width == PM.win.width - 2 * PM.tabs.x,
            "七頁能加記號的全加上（" .. marked .. "）也在框內；換標籤後分頁列照舊撐滿整列（面板 " .. PM.win.width .. "）")
        for _, id in ipairs(AP.TABS) do AP.markTab(PM, id, nil) end   -- 拿掉記號：字寬變窄，整列仍撐滿（不縮回字寬）
        check(PM.tabs.width == PM.win.width - 2 * PM.tabs.x and fw.tabsWidth(PM.tabs.items) == plain,
            "記號拿掉後分頁列仍撐滿整列（" .. PM.tabs.width .. "），不縮回字寬")
        fw.measureTabs, getText, AP.instance = nil, gt, nil
    end
    AP.panelWidth = realPanelWidth

    T.section("AdminPanel：譯文變長時欄寬、按鈕寬與面板寬跟著量測")
    -- 量測模型：fakeUI 的 MeasureStringX＝字數 × 7。放法文／俄文長度等級的譯文，placeholder 比原本固定欄寬 52 長
    local realGetText = getText
    local long = {
        IGUI_MSH_Admin_Col_Tier = "Niveau", IGUI_MSH_Admin_Col_Side = "Cote",
        IGUI_MSH_Admin_Col_Area = "Surface", IGUI_MSH_Admin_Col_Loot = "Chance de butin",
        IGUI_MSH_Admin_Col_Craft = "Fabrication", IGUI_MSH_Admin_Col_Free = "Gratuit", IGUI_MSH_Admin_Col_Buy = "Achat",
        IGUI_MSH_Admin_Col_Rent = "Location", IGUI_MSH_Admin_Col_Max = "Max par joueur", IGUI_MSH_Admin_TierN = "Niveau %1",
        Sandbox_MinidoracatSafehouse_CraftLevel_option1 = "Desactivee", Sandbox_MinidoracatSafehouse_CraftLevel_option2 = "Facile",
        Sandbox_MinidoracatSafehouse_CraftLevel_option3 = "Standard", Sandbox_MinidoracatSafehouse_CraftLevel_option4 = "Stricte",
        IGUI_MSH_Admin_SetLimit = "Limite gratuite par joueur...",
    }
    getText = function(key, a)
        local v = long[key]
        if v == nil then return key end
        return (string.gsub(v, "%%1", tostring(a)))
    end
    local tm = getTextManager()
    local function measure(s) return tm:MeasureStringX(UIFont.Small, s) end
    AP.instance = nil
    local PL = AP.open({ tab = "deeds" })
    answer("adminOptions", { values = values, health = {}, settingsWarnings = {}, resourceApi = false, parkingApi = false })
    local dp = PL.pages.deeds
    local _, right = AP.deedColumns()
    check(right > AP.PANEL_W - 10 - AP.SCROLL_GUTTER and right + 10 <= dp.sp:contentWidth() and PL.win.width <= 1260,
        "表格比預設寬還寬時面板跟著變寬，表格右緣不超出面板（右緣 " .. right .. "、面板 " .. PL.win.width .. "）")
    local mx = dp.flow.pool.mx1
    check(mx.x + mx.width <= dp.sp:contentWidth(), "最右一欄（每人最多）也在面板內")
    AP.select(PL, "players")
    T.advance(1000)
    AP.onTick()
    answer("adminPlayers", { rows = { { name = "eve", used = 0, free = 1, override = -1, claims = {} } }, page = 1, pages = 1, total = 1 })
    local lim = PL.pages.players.flow.pool.po1
    check(lim.width >= measure(long.IGUI_MSH_Admin_SetLimit) and lim.x + lim.width <= PL.pages.players.sp:contentWidth(),
        "玩家列〔免費上限…〕依標籤量寬、不截字（按鈕 " .. lim.width .. "）")
    getText = realGetText
    AP.instance = nil

    T.section("AdminPanel：放大字型時數字框寬依最寬合法值量測")
    -- 繁中 200% 字型：每字寬加倍；標籤用短字（中文標籤短），數字欄的寬度由值決定
    local short = { IGUI_MSH_Admin_TierN = "Lv %1",
        Sandbox_MinidoracatSafehouse_CraftLevel_option1 = "Off", Sandbox_MinidoracatSafehouse_CraftLevel_option2 = "Easy",
        Sandbox_MinidoracatSafehouse_CraftLevel_option3 = "Std", Sandbox_MinidoracatSafehouse_CraftLevel_option4 = "Hard" }
    getText = function(key, a)
        local v = short[key] or (string.find(key, "^IGUI_MSH_Admin_Col_") and "Ab") or nil
        if v == nil then return key end
        return (string.gsub(v, "%%1", tostring(a)))
    end
    fw.charW = 14
    local PB = AP.open({ tab = "deeds" })
    answer("adminOptions", { values = values, health = {}, settingsWarnings = {}, resourceApi = false, parkingApi = false })
    answer("adminPlans", { economy = "READY", currencies = { "survivor" }, tiers = { planRow(1, 3), planRow(2, 7) } })
    local PAD_IN = 16   -- TextField 兩側內距（FIELD_PAD 6＋TEXTBOX_INSET 2，各兩側）
    local function fits(el, widest) return el ~= nil and el.width >= measure(widest) + PAD_IN end
    local deedPool = PB.pages.deeds.flow.pool
    local narrow = {}
    for _, s in ipairs({ { "Tier1Side", "150" }, { "Tier1Area", "22500" }, { "Tier1Area", "99999" }, { "Tier3Area", "99999" },
        { "Tier1FreeSlots", "100" }, { "Tier1BuySlots", "100" }, { "Tier1RentSlots", "10" }, { "Tier1LootChance", "100.00" } }) do
        if not fits(deedPool["f:" .. s[1]], s[2]) then narrow[#narrow + 1] = s[1] .. "=" .. tostring(deedPool["f:" .. s[1]] and deedPool["f:" .. s[1]].width) end
    end
    check(#narrow == 0, "地契頁每個數字框寬 ≥ 量到的最寬合法值＋內距（太窄：" .. table.concat(narrow, ",") .. "）")
    local xs2, right2 = AP.deedColumns()
    local area1 = deedPool["f:Tier1Area"]
    check(xs2.Side >= area1.x + area1.width and right2 + 10 <= PB.pages.deeds.sp:contentWidth()
        and deedPool.mx1.x + deedPool.mx1.width <= PB.pages.deeds.sp:contentWidth(),
        "欄寬跟著重算、表格右緣在面板內（右緣 " .. right2 .. "、面板 " .. PB.win.width .. "）")
    narrow = {}
    local rulesPool = PB.pages.rules.flow.pool
    for _, key in ipairs(AP.RULE_KEYS) do
        local o = MSH.Settings.BY_KEY[key]
        if o.type == "int" and not fits(rulesPool["f:" .. key], tostring(o.max)) then narrow[#narrow + 1] = key end
    end
    if not fits(PB.pages.exclusions.flow.pool["f:RoadMargin"], "8") then narrow[#narrow + 1] = "RoadMargin" end
    check(#narrow == 0, "規則頁、排除頁的數字框放得下上限值（太窄：" .. table.concat(narrow, ",") .. "）")
    narrow = {}
    local paidPool = PB.pages.paid.flow.pool
    for _, k in ipairs({ "permanentPrice:1", "rentalPrice:2" }) do
        if not fits(paidPool["pl:" .. k], "1000000000") then narrow[#narrow + 1] = k end
    end
    for _, f in ipairs(AP.PLAN_SHARED) do
        if not fits(paidPool["pl:" .. f], string.rep("9", AP.digits(AP.PLAN_RANGE[f][2]))) then narrow[#narrow + 1] = f end
    end
    check(#narrow == 0, "付費頁價格、租金與共用欄位放得下範圍上限（太窄：" .. table.concat(narrow, ",") .. "）")
    fw.charW = 7
    getText = realGetText
    AP.instance = nil

    T.section("AdminPanel：規則頁的重新框選次數上限")
    local PR = AP.open({ tab = "rules" })
    answer("adminOptions", { values = values, health = {}, settingsWarnings = {}, resourceApi = false, parkingApi = false })
    local rl = PR.pages.rules.flow.pool["f:RedrawLimit"]
    check(rl ~= nil and rl:isVisible() and rl:getText() == "5" and rl.width >= measure("20") + 16,
        "RedrawMinutes 後面有次數上限欄，顯示伺服器值 5、放得下上限 20")
    local sentN = countCmd("adminSetOptions")
    rl:setText("21")
    fw.click(PR.barFlow.pool.apply)
    check(countCmd("adminSetOptions") == sentN and rl.invalid == true, "超出 1–20：本機標錯、不送出")
    rl:setText("0")
    fw.click(PR.barFlow.pool.apply)
    check(countCmd("adminSetOptions") == sentN and rl.invalid == true, "0 也不合法（最少 1）")
    rl:setText("2")
    fw.click(PR.barFlow.pool.apply)
    local ss = lastCmd("adminSetOptions")
    local nk = 0
    for _ in pairs(ss and ss.args.changes or {}) do nk = nk + 1 end
    check(countCmd("adminSetOptions") == sentN + 1 and nk == 1 and ss.args.changes.RedrawLimit == 2,
        "改成 2：只送 RedrawLimit = 2")
    local saved2 = {}
    for k, v in pairs(values) do saved2[k] = v end
    saved2.RedrawLimit = 2
    answer("adminSetOptions", { values = saved2 })
    check(rl:getText() == "2" and not rl.invalid and PR.values.RedrawLimit == 2, "存檔成功：欄位改回伺服器值 2、清掉錯誤")
    AP.instance = nil

    T.section("AdminPanel：出生點的開關或邊界改了就重抓衝突清單（審查第 1、2 輪）")
    do
        local PS = AP.open({ tab = "exclusions" })
        answer("adminOptions", { values = values, health = {}, settingsWarnings = {}, resourceApi = false, parkingApi = false })
        answer("adminSpawns", { fired = true, ready = true, points = 1, buildings = 1, outdoor = 0, bad = 0, more = 0, conflicts = {} })
        local sp0 = PS.pages.exclusions.flow.pool
        local marginF = sp0["f:SpawnPointMargin"]
        check(marginF ~= nil and marginF:isVisible(), "排除頁有出生點邊界欄")
        marginF:setText("3")
        fw.click(PS.barFlow.pool.apply)
        local asks0 = sends("adminSpawns")
        local saved3 = {}
        for k, v in pairs(values) do saved3[k] = v end
        saved3.SpawnPointMargin = 3
        answer("adminSetOptions", { values = saved3 })
        check(PS.spawns == nil and sends("adminSpawns") == asks0 + 1 and sp0["sp:load#1"]:isVisible(),
            "套用新的邊界：清掉舊清單（寫載入中、不能按舊的釋出）並重抓")
        answer("adminSpawns", { fired = true, ready = true, points = 1, buildings = 1, outdoor = 0, bad = 0, more = 0, conflicts = {} })
        asks0 = sends("adminSpawns")
        MSH.Client.emit("sandbox")
        check(sends("adminSpawns") == asks0, "沙盒同步、出生點設定沒變：不重抓")
        T.sandbox("SpawnPointMargin", 4)
        MSH.Client.emit("sandbox")
        check(PS.spawns == nil and sends("adminSpawns") == asks0 + 1, "別的管理員改了邊界（沙盒同步）：開著的面板也清掉舊清單重抓")
        MSH.Client.emit("sandbox")
        check(sends("adminSpawns") == asks0 + 1, "同一個值再同步一次：不再送")
        answer("adminSpawns", { fired = true, ready = true, points = 1, buildings = 1, outdoor = 0, bad = 0, more = 0, conflicts = {} })
        T.sandbox("SpawnPointMargin", 2)
        AP.instance = nil
    end

    T.section("AdminPanel：每個沙盒選項都能在面板上改（沒有小地圖時資源點那組除外）")
    -- 使用者 2026-10-12：「所有沙盒設定，管理面板都要有」；沒有小地圖時「可以判斷隱藏，或者顯示要裝小地圖MOD才有這功能」
    local all = {}
    for k, v in pairs(values) do all[k] = v end
    all.TiersEnabled = 8
    local function missingKeys(P0)
        local out = {}
        for _, o in ipairs(MSH.Settings.OPTIONS) do
            local found = false
            for _, id in ipairs({ "rules", "deeds", "exclusions" }) do
                local pg = P0.pages[id]
                local f = pg.fields[o.key]
                -- 〔套用變更〕收的就是這些欄位（AP.onApply：這一輪排到、元件看得見）
                if f ~= nil and f.gen == pg.flow.gen and (f.el == nil or f.el:isVisible()) then found = true end
            end
            if not found then out[#out + 1] = o.key end
        end
        return out
    end
    local PA = AP.open({ tab = "rules" })
    answer("adminOptions", { values = all, health = {}, settingsWarnings = {}, resourceApi = true, parkingApi = false })
    local missing = missingKeys(PA)
    check(#missing == 0, "有小地圖、啟用 8 級：每個選項都有排出來的欄位（缺：" .. table.concat(missing, ",") .. "）")
    AP.instance = nil
    local PN = AP.open({ tab = "exclusions" })
    answer("adminOptions", { values = all, health = {}, settingsWarnings = {}, resourceApi = false, parkingApi = false })
    missing = missingKeys(PN)
    local RES = { AvoidResources = true, ResourceRule = true, ResourceCats = true }
    local onlyRes = #missing == 3
    for _, k in ipairs(missing) do if not RES[k] then onlyRes = false end end
    local ex = PN.pages.exclusions.flow.pool
    check(onlyRes and ex["noMiniMap#1"] ~= nil and ex["noMiniMap#1"]:isVisible(),
        "沒有小地圖：只藏資源點那三項，寫明要裝小地圖 MOD 才有這個功能（藏起來的：" .. table.concat(missing, ",") .. "）")
    AP.instance = nil

    T.section("AdminPanel：付費頁只列啟用的等級，收起的等級不讀")
    local four = {}
    for k, v in pairs(values) do four[k] = v end
    four.TiersEnabled = 4
    local PP = AP.open({ tab = "paid" })
    answer("adminOptions", { values = four, health = {}, settingsWarnings = {}, resourceApi = false, parkingApi = false })
    answer("adminPlans", { economy = "READY", currencies = { "survivor" },
        tiers = { planRow(1, 1), planRow(2, 1), planRow(3, 1), planRow(4, 1), planRow(5, 1) } })
    local pp = PP.pages.paid.flow.pool
    check(pp["pl:rentalPrice:4"] ~= nil and pp["pl:rentalPrice:4"]:isVisible() and pp["pl:rentalPrice:5"] == nil,
        "只列啟用的 4 級（Economy 有 5 級的方案）")
    pp["pl:rentalPrice:4"]:setText("abc")
    PP.values.TiersEnabled = 3   -- 地契頁移除第 4 級並套用後
    AP.layoutPage(PP, "paid")
    pp["pl:rentalPrice:2"]:setText("300")
    fw.click(PP.barFlow.pool.apply)
    local ps = lastCmd("adminSetPlan")
    check(not pp["pl:rentalPrice:4"]:isVisible() and PP.pages.paid.errors["rentalPrice:4"] == nil
        and ps ~= nil and ps.args.tier == 2 and ps.args.values.rentalPrice == 300,
        "收起的第 4 級：留在欄位裡的錯字不擋套用、不送，只送改了的 2 級")
    fw.click(pp.goDeeds)
    check(PP.current == "deeds", "〔到地契頁增減等級〕切到地契頁")
    AP.instance = nil

    T.section("AdminPanel：閒置收回的規則與保險每日價格（使用者 2026-10-14）")
    local at = {}
    for i, k in ipairs(AP.RULE_KEYS) do at[k] = i end
    check(at.IdleDays == at.LapseKeepDays + 1 and at.IdleBuyDays == at.IdleDays + 1 and at.IdleInsure == at.IdleBuyDays + 1,
        "規則頁：LapseKeepDays 後面依序是 IdleDays、IdleBuyDays、IdleInsure")
    local PI = AP.open({ tab = "paid" })
    answer("adminOptions", { values = values, health = {}, settingsWarnings = {}, resourceApi = false, parkingApi = false })
    answer("adminPlans", { economy = "READY", currencies = { "survivor" }, tiers = { planRow(1, 3), planRow(2, 7) } })
    local rp = PI.pages.rules.flow.pool
    check(rp["f:IdleDays"]:isVisible() and rp["f:IdleDays"]:getText() == "14" and rp["f:IdleBuyDays"]:getText() == "30"
        and rp["f:IdleInsure"]:isVisible() and not rp["f:IdleInsure"]:getChecked(), "規則頁排出三個欄位、顯示伺服器值")
    check(PI.pages.paid.flow.pool["pl:insurePrice:1"] == nil and PI.pages.paid.flow.pool["insureNote#1"] == nil,
        "伺服器沒回 insureReady：付費頁沒有保險價格欄與保險說明")
    AP.instance = nil
    local function insRow(tier, rev, insRev)
        local row = planRow(tier, rev)
        row.insure = { revision = insRev, provisional = true, plan = { permanentEnabled = false, permanentCurrency = "survivor",
            permanentPrice = 1, permanentLimit = 0, rentalEnabled = true, rentalCurrency = "survivor", rentalPrice = 50,
            rentalLimit = 1, rentalDays = 1, graceHours = 0, reminderHours = 0, autoRenewAllowed = false } }
        return row
    end
    local PJ = AP.open({ tab = "paid" })
    answer("adminOptions", { values = values, health = {}, settingsWarnings = {}, resourceApi = false, parkingApi = false })
    answer("adminPlans", { economy = "READY", currencies = { "survivor", "gold" }, insureReady = true,
        tiers = { insRow(1, 3, 11), insRow(2, 7, 12) } })
    local jp = PJ.pages.paid.flow.pool
    local ip2 = jp["pl:insurePrice:2"]
    check(ip2 ~= nil and ip2:isVisible() and ip2:getText() == "50" and jp["pl:insurePrice:1"]:isVisible(),
        "insureReady：每個啟用的等級多一格保險每日價格（顯示目前的 rentalPrice）")
    check(jp["insureNote#1"] ~= nil and jp["insureNote#1"]:isVisible() and jp["insureOff#1"] ~= nil and jp["insureOff#1"]:isVisible(),
        "insureReady、IdleInsure 關：表格下寫保險的作用，再寫目前沒開賣（使用者 2026-10-15）")
    PJ.values.IdleInsure = true
    AP.layoutPage(PJ, "paid")
    check(jp["insureNote#1"]:isVisible() and not jp["insureOff#1"]:isVisible(), "IdleInsure 開、IdleDays > 0：不寫沒開賣")
    PJ.values.IdleInsure = false
    AP.layoutPage(PJ, "paid")
    local nPlan = countCmd("adminSetPlan")
    ip2:setText("0")
    fw.click(PJ.barFlow.pool.apply)
    check(countCmd("adminSetPlan") == nPlan and PJ.pages.paid.errors["insurePrice:2"] ~= nil and ip2.invalid == true,
        "保險價格 0：本機標錯、不送")
    ip2:setText("80")
    fw.click(PJ.barFlow.pool.apply)
    local si = lastCmd("adminSetPlan")
    local nf = 0
    for _ in pairs(si.args.values) do nf = nf + 1 end
    check(countCmd("adminSetPlan") == nPlan + 1 and si.args.product == "insure" and si.args.tier == 2
        and si.args.expectedRevision == 12 and si.args.values.rentalPrice == 80 and si.args.values.rentalDays == 1 and nf == 12,
        "改 2 級保險價格：只送 insure 方案（product＝insure、完整 12 欄、帶保險方案的 revision），等級方案不送")
    answer("adminSetPlan", { ok = false, code = "STALE_REVISION" })
    check(PJ.pages.paid.tierErrors[2] ~= nil and lastCmd("adminPlans") ~= nil, "保險方案回錯：寫在那一級底下、結束後重讀方案")
    answer("adminPlans", { economy = "READY", currencies = { "survivor", "gold" }, insureReady = true,
        tiers = { insRow(1, 3, 11), insRow(2, 7, 12) } })
    fw.click(jp["cur:gold"])
    fw.click(PJ.barFlow.pool.apply)
    local sent2 = {}
    for _ = 1, 4 do
        local s = lastCmd("adminSetPlan")
        sent2[#sent2 + 1] = (s.args.product or "tier") .. s.args.tier .. ":" .. tostring(s.args.values.rentalCurrency)
        answer("adminSetPlan", {})
    end
    check(table.concat(sent2, ",") == "tier1:gold,tier2:gold,insure1:gold,insure2:gold",
        "改共用幣別：等級方案與保險方案都改（" .. table.concat(sent2, ",") .. "）")
    AP.instance = nil

    T.section("AdminPanel：伺服器狀態表（目前值、建議值）、〔修正伺服器設定〕與逐項〔套用〕")
    local W = { PlayerSafehouse = "false", AntiCheatSafeHouse = "3", AllowCoop = "false", ['War" /kick boss'] = "false",
        ChatStreams = "s,r,f", SaveWorldEveryMinutes = '10" /kick boss', SafehouseAllowRespawn = "false" }
    local H0 = { blockers = { "PlayerSafehouse", "SandboxVars", 'War" /kick boss', "AntiCheatSafeHouse" },
        warnings = { "AllowCoop", "ChatStreams", "SaveWorldEveryMinutes" }, wants = W }
    local cmds, lines = AP.fixCommands(H0)
    check(#cmds == 3 and cmds[1] == '/changeoption PlayerSafehouse "false"' and cmds[2] == '/changeoption AntiCheatSafeHouse "3"'
        and cmds[3] == "/reloadoptions" and #lines == 2,
        "〔修正伺服器設定〕只改不符的必要設定（沒有值的、建議的不送）、只送英數，最後重新載入設定讓所有玩家生效")
    cmds = AP.fixCommands(H0, { "ChatStreams" })
    check(#cmds == 2 and cmds[1] == '/changeoption ChatStreams "s,r,f"' and cmds[2] == "/reloadoptions",
        "逐項〔套用〕：只送那一項，串流清單的逗號照送")
    check(#AP.fixCommands(H0, { "SaveWorldEveryMinutes" }) == 0 and #AP.fixCommands(H0, { "SafehouseAllowRespawn" }) == 0,
        "值有引號、或那一項已經不在清單上（改好了）：不送")
    check(#AP.fixCommands(nil) == 0 and #AP.fixCommands({ blockers = { "SandboxVars" }, wants = W }) == 0,
        "沒有要改的伺服器設定：一個指令都不送（也不重新載入）")
    local commands, savedSend = {}, SendCommandToServer
    SendCommandToServer = function(c) commands[#commands + 1] = c end
    local function blockedOptions(warnings)
        return { values = values, settingsWarnings = {}, resourceApi = false, parkingApi = false,
            health = { blocked = true, blockers = { "PlayerSafehouse", "SandboxVars", "AntiCheatSafeHouse" },
                warnings = warnings or { "ChatStreams", "SaveWorldEveryMinutes" },
                wants = { PlayerSafehouse = "false", AntiCheatSafeHouse = "3", SaveWorldEveryMinutes = "10",
                    ChatStreams = "s,r,f", AllowCoop = "false" },
                current = { PlayerSafehouse = "true", AntiCheatSafeHouse = "4", SaveWorldEveryMinutes = "0",
                    ChatStreams = "s,r,sh,f", AllowCoop = "false" } } }
    end
    do   -- 主函式的 local 已到 200 上限：這段的暫存在區塊結束時釋放
        local PF = AP.open({ tab = "rules" })
        answer("adminOptions", blockedOptions())
        local pool, rpool = PF.pages.status.flow.pool, PF.pages.rules.flow.pool
        function fw.tabOf(P, id)   -- 分頁標籤；下一段（未套用的變更）也用
            for _, it in ipairs(P.tabs.items) do if it.id == id then return it.label end end
        end
        local tabOf = fw.tabOf
        -- 設計稿 admin-v1：健檢表搬到狀態頁，規則頁頂只留一行結果與〔查看狀態〕；擋住時狀態頁籤加 (!)
        check(tabOf(PF, "status") == "IGUI_MSH_Admin_TabWarn" and rpool.health.text == "IGUI_MSH_Admin_HealthLineBlocked"
            and rpool.viewStatus:isVisible() and rpool.hfix == nil and rpool.hb1n == nil,
            "暫停中：狀態頁籤加警告記號；規則頁頂一行「設定不完整」＋〔查看狀態〕，表格不在規則頁")
        fw.click(rpool.viewStatus)
        check(PF.current == "status" and PF.pages.status.sp:isVisible() and not PF.barFlow.pool.apply:isVisible(),
            "按〔查看狀態〕切到狀態頁；狀態頁沒有〔套用變更〕（表格裡的〔套用〕立刻生效）")
        check(pool.hb1n.text == "PlayerSafehouse" and pool.hb1c.text == "true" and pool.hb1w.text == "false"
            and pool.hb1r1.text == "IGUI_MSH_Admin_Need_PlayerSafehouse" and pool.hb2c.text == "4" and pool.hb2w.text == "3"
            and pool["hx1#1"].text == "IGUI_MSH_Admin_Need_SandboxVars",
            "必要設定一項一列（設定、目前值、建議值、原因）；沒有值可改的寫成段落")
        check(pool.hw1n.text == "ChatStreams" and pool.hw1c.text == "s,r,sh,f" and pool.hw1w.text == "s,r,f"
            and pool.hw2c.text == "0" and pool.hw2w.text == "10" and pool.hbh4:isVisible() and pool.hwh1 == nil,
            "建議也排成表格、列出目前值與建議值；表頭只在第一張表")
        check(pool.hb1c.x == pool.hw1c.x and pool.hb1w.x == pool.hw1w.x and pool.hb1r1.x == pool.hw2r1.x
            and pool.hw1n.x + pool.hw1n.width < pool.hw1c.x and pool.hw1c.x + pool.hw1c.width < pool.hw1w.x
            and pool.hw1w.x + pool.hw1w.width < pool.hb1r1.x,
            "兩張表共用欄位：各欄上下對齊，照兩張表最寬的字排、不重疊")
        check(pool.hfix == nil and pool.hw1a == nil and pool["hn#1"].text == "IGUI_MSH_Admin_FixNoPerm",
            "帳號不能改伺服器設定：沒有〔修正伺服器設定〕也沒有〔套用〕，只請伺服器主改")
        boss.canOptions = true
        local wrapW, realWrap = {}, MinidoracatUI.v1.Text.wrap
        MinidoracatUI.v1.Text.wrap = function(s, w) wrapW[s] = w return { s } end
        AP.layoutPage(PF, "status")
        MinidoracatUI.v1.Text.wrap = realWrap
        wrapW.flowW = PF.pages.status.flow.width
        check(pool.hfix ~= nil and pool.hfix:isVisible() and pool["hn#1"].text == "IGUI_MSH_Admin_FixHow" and pool.hb1a == nil,
            "能改：必要設定有〔修正伺服器設定〕、沒有逐項按鈕")
        check(pool.hw1a:isVisible() and pool.hw2a:isVisible() and pool.hw1a.x == pool.hw2a.x
            and pool.hw1a.x + pool.hw1a.width <= wrapW.flowW
            and pool.hw1r1.x + wrapW.IGUI_MSH_Admin_Suggest_ChatStreams < pool.hw1a.x
            and wrapW.IGUI_MSH_Admin_Need_PlayerSafehouse > wrapW.IGUI_MSH_Admin_Suggest_ChatStreams,
            "建議設定每列最右一個〔套用〕：原因欄讓出按鈕的寬再換行（必要表沒有按鈕，原因欄照舊）")
        check(pool.hw1a.y <= pool.hw1n.y and pool.hw1a.y + pool.hw1a.height >= pool.hw1n.y + pool.hw1n.height
            and pool.hw2n.y >= pool.hw1a.y + pool.hw1a.height, "列高照按鈕高、字垂直置中，下一列不疊到按鈕")
        fw.click(pool.hw2a)
        check(fw.dialog.confirmText == "IGUI_MSH_Admin_ApplyOne" and #commands == 0, "〔套用〕先確認（確認鈕是〔套用〕），確認前不送")
        fw.dialog.onResult(true)
        check(#commands == 2 and commands[1] == '/changeoption SaveWorldEveryMinutes "10"' and commands[2] == "/reloadoptions"
            and pool.hw1a.enabled == false and pool.hfix.enabled == false, "確認後只送那一項；等結果時全部按鈕停用")
        T.advance(AP.FIX_WAIT_MS)
        AP.onTick()
        answer("adminOptions", blockedOptions({ "ChatStreams" }))
        check(PF.message == "IGUI_MSH_Admin_FixDone" and not pool.hw2n:isVisible() and pool.hw1a.enabled == true,
            "那一項改好了（必要設定還沒改也算）：說已修正、那一列消失、其他按鈕恢復")
        commands = {}
        rpool["f:MaxShares"]:setText("7")
        fw.click(pool.hfix)
        fw.dialog.onResult(false)
        check(#commands == 0, "確認框按取消：不送")
        fw.click(pool.hfix)
        check(fw.dialog.confirmText == "IGUI_MSH_Admin_Fix", "〔修正伺服器設定〕的確認鈕照舊")
        fw.dialog.onResult(true)
        check(#commands == 3 and commands[1] == '/changeoption PlayerSafehouse "false"'
            and commands[2] == '/changeoption AntiCheatSafeHouse "3"' and commands[3] == "/reloadoptions"
            and pool.hfix.enabled == false, "確認後送全部必要設定，等結果時按鈕停用")
        local nOpt, nPlans = countCmd("adminOptions"), countCmd("adminPlans")
        T.advance(AP.FIX_WAIT_MS - 1)
        AP.onTick()
        check(countCmd("adminOptions") == nOpt, "等滿 FIX_WAIT_MS 才重抓")
        T.advance(1)
        AP.onTick()
        check(countCmd("adminOptions") == nOpt + 1 and countCmd("adminPlans") == nPlans, "時間到只重抓狀態")
        answer("adminOptions", blockedOptions())
        check(PF.message == "IGUI_MSH_Admin_FixLater" and pool.hfix.enabled == true, "還沒改好：說還沒生效、可以再按")
        fw.click(pool.hfix)
        fw.dialog.onResult(true)
        T.advance(AP.FIX_WAIT_MS)
        AP.onTick()
        answer("adminOptions", { values = values, settingsWarnings = {}, resourceApi = false, parkingApi = false,
            health = { blocked = false, blockers = {}, warnings = {}, wants = {} } })
        check(PF.message == "IGUI_MSH_Admin_FixDone" and not pool.hfix:isVisible() and pool["hb#1"].text == "IGUI_MSH_Admin_Healthy",
            "改好：說已修正、改顯示檢查通過")
        check(tabOf(PF, "status") == "IGUI_MSH_Admin_Tab_status" and rpool.health.text == "IGUI_MSH_Admin_Healthy",
            "改好：狀態頁籤拿掉警告記號，規則頁頂那一行跟著改成檢查通過")
        check(rpool["f:MaxShares"]:getText() == "7", "只重抓狀態：還沒套用的規則編輯留著")
        AP.select(PF, "paid")
        check(PF.message == nil, "換到別的分頁：上一頁的結果訊息（已修正）清掉")
    end

    T.section("AdminPanel：未套用的變更（設計稿 admin-v1：分頁標籤加記號、底列寫幾項）")
    do
        AP.instance = nil
        local PD = AP.open({ tab = "rules" })
        answer("adminOptions", { values = values, health = {}, settingsWarnings = {}, resourceApi = false, parkingApi = false })
        local rp, bar, tabOf = PD.pages.rules.flow.pool, PD.barFlow.pool, fw.tabOf
        AP.onTick()
        check(tabOf(PD, "rules") == "IGUI_MSH_Admin_Tab_rules" and PD.pages.rules.pending == 0
            and (bar.pending == nil or not bar.pending:isVisible()), "剛載入：沒有記號、底列不寫未套用")
        -- 主函式的 local 已到 200 上限：這段的暫存都放在 s
        local s = { n = countCmd("adminSetOptions"), k = 0, saved = {} }
        for _, kv in ipairs({ { "ClaimGap", values.ClaimGap + 1 }, { "StorageReach", values.StorageReach + 2 } }) do
            local f = rp["f:" .. kv[1]]
            f:setText(tostring(kv[2]))
            f.onChange(f, f:getText())
        end
        check(PD.dirty == true and tabOf(PD, "rules") == "IGUI_MSH_Admin_Tab_rules", "打字只設旗標，不在按鍵當下重算")
        AP.onTick()
        check(rp["f:StorageReach"].enabled == false and PD.pages.rules.pending == 2
            and tabOf(PD, "rules") == "IGUI_MSH_Admin_TabDirty" and bar.pending:isVisible()
            and tabOf(PD, "deeds") == "IGUI_MSH_Admin_Tab_deeds" and PD.dirty == nil,
            "下一個 tick：規則頁籤加記號、底列寫未套用 2 項（反灰的遠距格數也算）；別頁不受影響")
        fw.click(bar.apply)
        s.ss = lastCmd("adminSetOptions")
        for _ in pairs(s.ss and s.ss.args.changes or {}) do s.k = s.k + 1 end
        check(countCmd("adminSetOptions") == s.n + 1 and s.k == PD.pages.rules.pending,
            "底列的計數和〔套用變更〕實際送出的鍵數一樣（" .. s.k .. "）")
        for k, v in pairs(values) do s.saved[k] = v end
        s.saved.ClaimGap, s.saved.StorageReach = values.ClaimGap + 1, values.StorageReach + 2
        answer("adminSetOptions", { values = s.saved })
        AP.onTick()
        check(PD.pages.rules.pending == 0 and tabOf(PD, "rules") == "IGUI_MSH_Admin_Tab_rules" and not bar.pending:isVisible(),
            "套用成功：記號與未套用計數都清掉")
        AP.select(PD, "deeds")
        AP.onTick()
        for _, el in pairs(PD.pages.deeds.flow.pool) do
            if s.craft == nil and el.field ~= nil and el.onClick == AP.onCraft then s.craft = el end
        end
        if s.craft then fw.click(s.craft) end
        AP.onTick()
        check(s.craft ~= nil and PD.pages.deeds.pending == 1 and tabOf(PD, "deeds") == "IGUI_MSH_Admin_TabDirty",
            "地契頁只切製作難度：下一個 tick 地契頁籤也加記號、寫未套用 1 項（2026-12-12 評審）")
        s.n, fw.dialog = countCmd("adminOptions"), nil
        fw.click(bar.reload)
        check(fw.dialog ~= nil and fw.dialog.title == "IGUI_MSH_Admin_ReloadConfirm" and countCmd("adminOptions") == s.n,
            "有未套用的變更時按〔重新載入〕：先問、還沒重抓（2026-12-12 使用者照建議）")
        fw.dialog.onResult(false)
        check(countCmd("adminOptions") == s.n and PD.pages.deeds.pending == 1, "取消：不重抓、草稿留著")
        fw.dialog.onResult(true)
        check(countCmd("adminOptions") == s.n + 1, "確定：才重抓")
        AP.instance = nil
    end

    T.section("AdminPanel：規則頁的卡片（設計稿 admin-v1，欄寬夠才分兩欄）")
    do
        AP.instance = nil
        local PC = AP.open({ tab = "rules" })
        answer("adminOptions", { values = values, health = {}, settingsWarnings = {}, resourceApi = false, parkingApi = false })
        local cp = PC.pages.rules.flow.pool
        local gapF, share, spawnF = cp["f:ClaimGap"], cp["h:share#1"], cp["f:NoZombieSpawn"]
        check(share.x > gapF.x + gapF.width and share.y < gapF.y and cp["h:storage#1"].x < share.x
            and spawnF.x > gapF.x + gapF.width,
            "欄寬夠：分兩欄，右欄的卡（分享、殭屍）在左欄（間距、物品搜尋）右邊，不疊到左欄的欄位")
        local gt = getText
        getText = function(k, a) return string.find(k, "^Sandbox_") and string.rep("L", 80) or gt(k, a) end
        AP.layoutPage(PC, "rules")
        getText = gt
        check(cp["h:area#1"].x == share.x and share.y > gapF.y and cp["h:storage#1"].y < cp["h:zombies#1"].y,
            "選項名長到一欄放不下名字加欄位：退單欄，卡照順序往下排")
        AP.instance = nil
    end

    T.section("AdminPanel：管理員登入時安全屋變更已經暫停 → 補一則提示（開服就不符時沒有人在線，伺服器的提示送不到）")
    local nLogin, nToast = countCmd("adminOptions"), #fw.toasts
    -- 假 getText 回原鍵，alertText 會當成沒有這個碼的字：換掉它，直接看碼與 detail
    local realAlertText = MSH.Client.alertText
    MSH.Client.alertText = function(code, detail) return code .. ":" .. detail end
    MSH.Client.emit("login", true)
    check(countCmd("adminOptions") == nLogin + 1, "管理員登入：查一次伺服器狀態")
    answer("adminOptions", blockedOptions())
    MSH.Client.alertText = realAlertText
    check(#fw.toasts == nToast + 1 and fw.toasts[#fw.toasts] == "HEALTH_BLOCKED:PlayerSafehouse,SandboxVars,AntiCheatSafeHouse",
        "暫停中：跳管理員提示（和在線時伺服器送的同一個碼，帶不符的項目）")
    MSH.Client.emit("login", false)
    answer("adminOptions", { values = values, settingsWarnings = {}, resourceApi = false, parkingApi = false,
        health = { blocked = false, blockers = {}, warnings = {}, wants = {} } })
    check(countCmd("adminOptions") == nLogin + 2 and #fw.toasts == nToast + 1, "清單抓不到也查；檢查通過：不跳")
    boss.admin = false
    MSH.Client.emit("login", true)
    check(countCmd("adminOptions") == nLogin + 2, "一般玩家登入：不查（查了也只會被拒）")
    boss.admin = true
    SendCommandToServer, boss.canOptions, AP.instance = savedSend, nil, nil

    MinidoracatEconomy = nil
    local w2 = SW.open({})
    slotsData.economy = "ABSENT"
    answer("slots", slotsData)
    check(w2.flow.pool.buy2 ~= nil and not w2.flow.pool.buy2:isVisible(), "Economy 不可用：只顯示原因、沒有付款鈕")
    local swallowed = {}
    for _, l in ipairs(T.prints) do
        if string.find(l, "failed", 1, true) then swallowed[#swallowed + 1] = l end
    end
    check(#swallowed == 0, "回呼沒有被吞掉的錯誤（" .. table.concat(swallowed, " / ") .. "）")

    AP.instance, SW.instance = nil, nil

    MinidoracatUI = nil
    check(pcall(AP.open, {}) and pcall(SW.open, {}), "沒有 UI 框架：退最小 fallback、不報錯")
    AP.instance, SW.instance = nil, nil
    for _, k in ipairs(G) do _G[k] = saved[k] end
end
