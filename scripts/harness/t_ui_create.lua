-- 建立面板的狀態機（CreatePanel.lua，計畫 §10.4）與框選工具（Select.lua，§7.2）：
-- idle 閘門（分割畫面、伺服器閘門、沒地契、等級未啟用、名額已滿）、走位框選、預檢冷卻與舊結果、
-- 送出 → 待定 → 查詢結果 → 成功、失敗 → preview 帶原因、快取過期不當失敗、死亡 → idle、重新框選指令、地契右鍵。
return function(T)
    local check = T.check
    local MSH = T.bootClient()
    local P, Sel = MSH.CreatePanel, MSH.Select
    local p = T.player({ name = "alice", x = 10.5, y = 10.5, items = { "MinidoracatSafehouse.Deed2" } })
    local opened = {}
    MSH.ManagerWindow = { open = function(o) opened[#opened + 1] = o end }

    local function lastSent() return T.clientSent[#T.clientSent] end
    local function sentOf(command)
        local out = {}
        for _, s in ipairs(T.clientSent) do if s.command == command then out[#out + 1] = s end end
        return out
    end
    local function reply(sent, fields)
        local r = { command = sent.command, requestId = sent.args.requestId, ok = true, code = "OK" }
        for k, v in pairs(fields or {}) do r[k] = v end
        T.fire("OnServerCommand", MSH.MODULE, "result", r)
    end
    local function walkRect(m, x1, y1)
        P.model = m   -- OnTick 只推進開著的那一個面板（預檢排程、死亡檢查）
        if m.phase == P.IDLE then check(P.startSelect(m, Sel.WALK), "idle 沒有閘門時可以開始框選") end
        Sel.mark(m.sel, p)
        p.x, p.y = x1, y1
        T.tick(1)
        return P.finish(m, T.now)
    end
    -- 先讓清單快取有一筆舊屋（送出時用來認新屋）
    MSH.Client.refreshList()
    reply(lastSent(), { claims = { { claimId = 3, revision = 1, title = "old", actorRole = "owner", bits = 63 } } })

    T.section("建立面板：idle 閘門")
    local m = P.newModel({ deedType = "MinidoracatSafehouse.Deed2" }, 0)
    check(m.tier == 2 and m.deedType == "MinidoracatSafehouse.Deed2" and P.gate(m) == nil, "用地契開：2 級、沒有閘門")
    local split = P.newModel({ deedType = "MinidoracatSafehouse.Deed2" }, 1)
    check(P.gate(split) == "SPLIT" and not P.startSelect(split, Sel.WALK) and split.phase == P.IDLE,
        "分割畫面次玩家：閘門 SPLIT、不能開始框選")
    check(P.newModel({ deedType = "MinidoracatSafehouse.Deed7" }, 0).tier == 2, "指定的地契不在背包：改用持有的那張")
    p.inv:AddItem("MinidoracatSafehouse.Deed5")
    local t5 = P.newModel({ deedType = "MinidoracatSafehouse.Deed5" }, 0)
    check(t5.tier == 5 and P.gate(t5) == MSH.CODE.TIER_DISABLED, "等級未啟用（預設前 3 級）：TIER_DISABLED")
    local bare = T.player({ name = "bob", offline = true })
    local saved = getSpecificPlayer
    getSpecificPlayer = function() return bare end
    check(P.gate(P.newModel({}, 0)) == MSH.CODE.NO_DEED, "沒有地契：NO_DEED")
    getSpecificPlayer = saved
    T.sandbox("CreateMode", MSH.Settings.CREATE.FREE)
    local free = P.newModel({ deedType = "MinidoracatSafehouse.Deed2" }, 0)
    check(free.source == MSH.SOURCE.FREE and free.deedType == nil and P.gate(free) == nil, "免費模式：不帶地契、以 1 級計")
    T.sandbox("CreateMode", MSH.Settings.CREATE.DEED)

    -- 名額摘要同時一筆、間隔 SLOTS_GAP_MS（Client.refreshSlots）：每次重抓前先等過間隔；結果由 "slots" 事件交給開著的面板
    local gap = MSH.Client.SLOTS_GAP_MS
    P.model = m
    local function slots(res)
        T.advance(gap)
        P.refreshSlots(m)
        reply(lastSent(), res)
    end
    -- 2 級（m 用 2 級地契）：免費 0、付費名額 1 個已經用掉、還能買
    local function tier2(extra)
        local t = { tier = 2, free = { n = 0, used = 0 }, buy = { n = 1, have = 0, open = true },
            rent = { n = 0, have = 0, open = false }, usable = 1, paid = 1, grace = 0, full = false }
        for k, v in pairs(extra or {}) do t[k] = v end
        return t
    end
    slots({ blocked = "HEALTH_BLOCKED", tiers = {} })
    check(P.gate(m) == "HEALTH_BLOCKED" and not P.startSelect(m, Sel.WALK), "伺服器閘門（slots.blocked）擋住框選")
    slots({ tiers = { { tier = 1, free = { n = 1, used = 0 } }, tier2() } })
    check(P.gate(m) == MSH.CODE.QUOTA_FULL, "這一級免費 0、付費名額用完（1 級還有免費也不算）：QUOTA_FULL")
    slots({ tiers = { tier2({ full = true }) } })
    check(P.gate(m) == MSH.CODE.TIER_FULL, "可買可租都到上限：TIER_FULL（不顯示〔前往付費〕）")
    slots({ tiers = { tier2({ usable = 2, grace = 1 }) } })
    check(P.gate(m) == MSH.CODE.QUOTA_FULL, "多的那個名額在寬限中：不能建")
    slots({ tiers = { tier2({ usable = 2 }) } })
    check(P.gate(m) == nil, "還有付費名額：可以建")
    slots({ tiers = { tier2({ free = { n = 1, used = 0 } }) } })
    check(P.gate(m) == nil, "這一級還有免費名額：可以建")
    T.advance(gap)
    P.refreshSlots(m)
    T.fire("OnServerCommand", MSH.MODULE, "result",
        { command = "slots", requestId = lastSent().args.requestId, ok = false, code = "DEDICATED_ONLY" })
    check(P.gate(m) == "DEDICATED_ONLY", "非專用伺服器：DEDICATED_ONLY")
    m.blocked = nil

    T.section("建立面板：走位框選與預檢")
    check(walkRect(m, 14.2, 12.9) and m.phase == P.PREVIEW, "走到對角後〔完成〕進入 preview")
    local pv = lastSent()
    check(pv.command == "preview" and #pv.args.rects == 1 and pv.args.rects[1].x == 10 and pv.args.rects[1].y == 10
        and pv.args.rects[1].w == 5 and pv.args.rects[1].h == 3 and pv.args.deedType == "MinidoracatSafehouse.Deed2",
        "預檢送出提案範圍（一塊）與地契")
    local before = #sentOf("preview")
    local kept = P.edit(m) and m.phase == P.SELECTING and Sel.result(m.sel).rects
    check(kept and #kept == 1 and kept[1].w == 5 and kept[1].h == 3, "〔修改範圍〕回框選、範圍保留")
    check(P.clear(m) and Sel.isEmpty(m.sel) and m.phase == P.SELECTING, "〔清除〕清空範圍")
    p.x, p.y = 10, 10
    walkRect(m, 15, 15)
    T.tick(6)
    -- 伺服器卡頓時，從送出算的間隔擋不住：兩筆在伺服器上可能相隔不到 500 ms，第二筆（現在的範圍）被丟
    check(#sentOf("preview") == before, "上一筆預檢還沒回覆：新範圍先不送")
    reply(pv, { pass = true, checks = {} })
    check(m.checks == nil, "舊範圍的晚到預檢結果不收")
    T.tick(5)
    check(#sentOf("preview") == before, "回覆後不到 PREVIEW_GAP_MS：不送（間隔從回覆算）")
    T.tick(1)
    check(#sentOf("preview") == before + 1, "回覆後滿間隔才送新範圍")
    reply(lastSent(), { pass = false, checks = { { name = "roads", ok = false, code = "ROAD" },
        { name = "quota", ok = false, code = "QUOTA_FULL", tier = 2, buy = { amount = 100, currency = "USD" } } } })
    check(m.pass == false and #m.checks == 2 and not P.toConfirm(m), "預檢沒過：留在 preview、不能確認")
    check(P.recheck(m, T.now) and m.previewWant and m.previewRid == nil, "〔重新預檢〕照冷卻排程，不立刻送")
    T.tick(6)
    reply(lastSent(), { pass = true, checks = { { name = "roads", ok = true } } })
    check(m.pass == true and P.toConfirm(m) and m.phase == P.CONFIRM, "預檢通過 → confirm")

    T.section("建立面板：送出、待定、查詢結果、成功")
    check(not P.submit(m, "bad[title]") and m.titleBad and m.phase == P.CONFIRM, "不合法的名稱不送出")
    check(not P.submit(m, string.rep("a", 41)), "超過 40 字元的名稱不送出")
    check(P.submit(m, "  Home  ") and m.phase == P.SUBMITTING, "送出 → submitting")
    local cr = lastSent()
    check(cr.command == "create" and cr.args.title == "Home" and cr.args.deedType == "MinidoracatSafehouse.Deed2"
        and cr.args.rects[1].w == 6 and MSH.Client.isPending(cr.args.requestId), "create 帶 mutation requestId、名稱與地契")
    T.advance(10000)
    T.tick(6)
    check(m.phase == P.PENDING, "10 秒沒結果 → result-pending")
    local n = #T.clientSent
    check(P.queryResult(m) and #T.clientSent == n + 1 and lastSent().args.requestId == cr.args.requestId,
        "〔查詢結果〕用同一 requestId 重送")
    reply(lastSent(), { claimId = 9, revision = 1 })
    check(m.phase == P.DONE and opened[1] and opened[1].claimId == 9, "收到成功 → 開管理視窗並選中新屋")

    T.section("建立面板：失敗回 preview 帶原因")
    local f = P.newModel({ deedType = "MinidoracatSafehouse.Deed2" }, 0)
    p.x, p.y = 10, 10
    walkRect(f, 12, 12)
    T.tick(6)
    reply(lastSent(), { pass = true, checks = {} })
    P.toConfirm(f)
    P.submit(f, "")
    check(lastSent().args.title == nil, "名稱空白＝不帶（伺服器用帳號名）")
    reply(lastSent(), { ok = false, code = "OCCUPIED" })
    check(f.phase == P.PREVIEW and f.failCode == "OCCUPIED" and f.pass == false and not P.toConfirm(f),
        "失敗 → preview 顯示原因、要重新預檢才能再建")

    T.section("建立面板：快取過期不當失敗")
    P.recheck(f, T.now)
    T.tick(6)
    reply(lastSent(), { pass = true, checks = {} })
    P.toConfirm(f)
    P.submit(f, "")
    T.advance(71000)
    T.tick(6)
    local ls = lastSent()
    check(f.phase == P.PENDING and f.expired and ls.command == "list", "過了伺服器快取時間：維持待定、改抓清單")
    reply(ls, { claims = { { claimId = 3, actorRole = "owner" } } })
    check(f.phase == P.PENDING and f.notice == "UNCONFIRMED", "清單沒有新屋：仍是待定（無法確認），不當失敗")
    check(P.queryResult(f) and lastSent().command == "list", "再查詢：重抓清單")
    reply(lastSent(), { claims = { { claimId = 3, actorRole = "owner" }, { claimId = 12, actorRole = "owner" } } })
    check(f.phase == P.DONE and opened[2] and opened[2].claimId == 12, "清單出現新屋 → 當成功")
    -- 重新框選／升級：舊的那間還在清單就不是這次的結果（多出來的可能是管理員剛轉給我的另一間）
    local rm = P.newModel({ mode = "redraw", claimId = 3, revision = 4, tier = 1, source = "deed",
        rects = { { x = 10, y = 10, w = 8, h = 8 } }, deedType = "MinidoracatSafehouse.Deed2" }, 0)
    rm.phase, rm.known, rm.knownValid = P.PENDING, { [3] = true }, true
    -- 前面留著一筆還沒回的 list 時，這次的 resolve 會排在它後面重送：回到 resolving 結束為止
    local function listReply(m, claims)
        for _ = 1, 3 do
            if not m.resolving then return end
            reply(lastSent(), { claims = claims })
        end
    end
    local function row(id, tier) return { claimId = id, actorRole = "owner", deedTier = tier } end
    check(rm.tier == 2, "升級模型：要求的等級是新地契的 2 級")
    P.resolve(rm)
    listReply(rm, { row(3, 1), row(13, 2) })
    check(rm.phase == P.PENDING and rm.notice == "UNCONFIRMED", "升級待定：舊屋還在、多一間不認得的 → 仍是待定，不當成功")
    for _, rows in ipairs({ { row(13, 2), row(14, 2) }, { row(14, 2), row(13, 2) } }) do
        P.resolve(rm)
        listReply(rm, rows)
        check(rm.phase == P.PENDING and rm.notice == "UNCONFIRMED",
            "升級待定：舊屋不在、同時多出兩間（" .. rows[1].claimId .. " 在前）→ 分不出是哪間，仍是待定")
    end
    P.resolve(rm)
    listReply(rm, { row(15, 1) })
    check(rm.phase == P.PENDING and rm.notice == "UNCONFIRMED", "升級待定：舊屋不在、新屋等級不是這次要的 → 仍是待定")
    P.resolve(rm)
    listReply(rm, { row(14, 2) })
    check(rm.phase == P.DONE and rm.newClaimId == 14, "舊屋不在、恰好一間等級相符的新屋 → 當成功")
    local cm = P.newModel({ deedType = "MinidoracatSafehouse.Deed2" }, 0)
    cm.phase, cm.known, cm.knownValid = P.PENDING, { [3] = true }, true
    P.resolve(cm)
    listReply(cm, { row(3, 1), row(12, 2), row(16, 2) })
    check(cm.phase == P.PENDING and cm.notice == "UNCONFIRMED", "建立待定：同時多出兩間 → 分不出是哪間，仍是待定")

    T.section("建立面板：死亡 → idle")
    local d = P.newModel({ deedType = "MinidoracatSafehouse.Deed2" }, 0)
    P.model = d
    P.startSelect(d, Sel.WALK)
    Sel.mark(d.sel, p)
    p.dead = true
    T.tick(1)
    check(d.phase == P.IDLE and d.notice == MSH.CODE.DEAD and d.sel == nil, "框選中死亡 → idle")
    check(P.gate(d) == MSH.CODE.DEAD and not P.startSelect(d, Sel.WALK), "死了不能再開始框選")
    p.dead = false
    P.model = nil

    T.section("建立面板：重新框選指令")
    local r = P.newModel({ mode = "redraw", claimId = 3, revision = 4, tier = 2 }, 0)
    p.x, p.y = 30, 30
    T.advance(1000)
    walkRect(r, 33, 34)
    local rp = lastSent()
    check(rp.command == "preview" and rp.args.claimId == 3 and rp.args.deedType == nil, "重新框選的預檢帶 claimId、不帶地契")
    reply(rp, { pass = true, checks = {} })
    P.toConfirm(r)
    P.submit(r, "ignored")
    local rd = lastSent()
    check(rd.command == "redraw" and rd.args.claimId == 3 and rd.args.expectedRevision == 4 and rd.args.title == nil
        and rd.args.deedType == nil, "送 redraw：claimId、expectedRevision、同一等級（不帶地契與名稱）")

    T.section("建立面板：用地契升級（重新框選帶地契）")
    local D2, D3 = "MinidoracatSafehouse.Deed2", "MinidoracatSafehouse.Deed3"
    check(P.upgradeTier(1) == 2 and P.upgradeTier(2) == nil, "可升到哪級：背包裡比它高、啟用的最低一級（5 級沒啟用不算）")
    T.sandbox("CreateMode", MSH.Settings.CREATE.FREE)
    check(P.upgradeTier(1) == nil, "免費模式：不能用地契升級")
    T.sandbox("CreateMode", MSH.Settings.CREATE.DEED)
    local u = P.newModel({ mode = "redraw", claimId = 3, revision = 4, tier = 1, deedType = D2 }, 0)
    check(u.upgradeFrom == 1 and u.tier == 2 and u.deedType == D2 and P.gate(u) == nil, "升級 model：從 1 級換 2 級、沒有閘門")
    check(P.gate(P.newModel({ mode = "redraw", claimId = 3, revision = 4, tier = 2, deedType = D2 }, 0)) == MSH.CODE.TIER_DISABLED,
        "2 級屋、背包只有更高的 5 級（沒啟用）：TIER_DISABLED")
    check(P.gate(P.newModel({ mode = "redraw", claimId = 3, revision = 4, tier = 5, deedType = D3 }, 0)) == MSH.CODE.NO_DEED,
        "背包沒有比它高的地契：NO_DEED")
    p.x, p.y = 30, 30
    T.advance(1000)
    walkRect(u, 33, 34)
    local up = lastSent()
    check(up.command == "preview" and up.args.claimId == 3 and up.args.deedType == D2, "升級的預檢帶 claimId 與新地契")
    reply(up, { pass = true, checks = {} })
    P.toConfirm(u)
    P.submit(u, "ignored")
    local ud = lastSent()
    check(ud.command == "redraw" and ud.args.claimId == 3 and ud.args.expectedRevision == 4 and ud.args.deedType == D2
        and ud.args.title == nil, "升級送 redraw：claimId、expectedRevision、新地契（不帶名稱）")
    P.model = nil

    T.section("地契右鍵「使用地契」")
    local function menu(playerNum, items)
        local opts = {}
        local ctx = { addOption = function(_, name, target, fn, param)
            local o = { name = name, target = target, fn = fn, param = param }
            opts[#opts + 1] = o
            return o
        end }
        T.fire("OnFillInventoryObjectContextMenu", playerNum, ctx, items)
        return opts
    end
    local deed = T.item("MinidoracatSafehouse.Deed3")
    local o = menu(0, { { items = { deed, deed } } })
    check(#o == 1 and o[1].target == "MinidoracatSafehouse.Deed3" and o[1].param == 0 and not o[1].notAvailable,
        "疊起來的地契也有「使用地契」")
    check(#menu(0, { T.item("Base.Plank") }) == 0, "不是地契不加選項")
    local o1 = menu(1, { deed })
    check(#o1 == 1 and o1[1].notAvailable == true, "分割畫面次玩家：選項不可用")

    T.section("建立面板：畫面（假框架）—不透明視窗、即時大小、地板上的範圍與問題格")
    local G = { "MinidoracatUI", "ISPanel", "getCore", "getTextManager", "UIFont", "getJoypadData", "getText",
        "getMouseX", "getMouseY", "isMouseButtonDown", "screenToIsoX", "screenToIsoY",
        "wasMouseActiveMoreRecentlyThanJoypad" }
    local savedG = {}
    for _, k in ipairs(G) do savedG[k] = _G[k] end
    local function class(base)
        local c = {}
        c.__index = c
        if base then setmetatable(c, { __index = base }) end
        function c:derive() return class(self) end
        return c
    end
    local Base = class()
    function Base:new(x, y, w, h)
        return setmetatable({ x = x or 0, y = y or 0, width = w or 60, height = h or 20, visible = true }, self)
    end
    for _, k in ipairs({ "initialise", "addChild", "bringToTop", "drawText", "setTooltip", "setActive",
        "fitWidth", "setInvalid", "setIcon", "removeFromUIManager", "addToUIManager",
        "onJoypadDirUp", "onJoypadDirDown", "onJoypadDirLeft", "onJoypadDirRight", "onFocusShoulder" }) do
        Base[k] = function() end
    end
    function Base:setVisible(b) self.visible = b end
    function Base:getIsVisible() return self.visible end
    function Base:setX(n) self.x = n end
    function Base:setY(n) self.y = n end
    function Base:getX() return self.x end
    function Base:getY() return self.y end
    function Base:setWidth(n) self.width = n end
    function Base:setHeight(n) self.height = n end
    function Base:setEnabled(b) self.enabled = b end
    function Base:setTitle(t) self.title = t end
    function Base:setStyle(s) self.style = s end
    function Base:getText() return "" end
    function Base:contentTop() return 24 end
    function Base:close() self.visible = false end
    ISPanel = class(Base)
    UIFont = { Small = "Small", Medium = "Medium" }
    getCore = function() return { getScreenWidth = function() return 1280 end, getScreenHeight = function() return 720 end } end
    getTextManager = function()
        return { getFontHeight = function() return 16 end, MeasureStringX = function(_, _, s) return #s * 7 end }
    end
    getJoypadData = function() return nil end
    getText = function(k, ...)
        local a = { ... }
        return #a == 0 and k or (k .. "|" .. table.concat(a, ","))
    end
    local function col(r) return { r = r, g = 0, b = 0, a = 1 } end
    local colors = { text = col(0.1), textMuted = col(0.2), warning = col(0.3), accent = col(0.4), errorText = col(0.5) }
    local caps = { window = true, controls = true, focus = true }
    local function make(o) local e = Base.new(Base, o.x, o.y, o.width, o.height or 20) for k, x in pairs(o) do e[k] = x end return e end
    MinidoracatUI = { v1 = { API_MAJOR = 1, API_REVISION = 17, CAPABILITIES = caps,
        Theme = { defaultPalette = function() return {} end, create = function() return { colors = colors } end },
        Window = { new = function(o) return make(o) end },
        Button = { new = function(o) return make(o) end },
        TextField = { new = function(o) return make(o) end },
    } }
    MSH.Client._theme = nil
    T.sandbox("Tier2Side", 40)   -- 這段的走位拉 50 × 10＝500 格：外框上限設 40（預設 64）才會只超過外框
    P.open({ deedType = "MinidoracatSafehouse.Deed2" })
    local vm = P.model
    local v = vm.view

    -- 地板染色的假世界（env T.tintWorld）：frame() 回這一幀之後玩家這層染著的格子與顏色、強度
    local tw = T.tintWorld()
    local function frame()
        P.View.frame(v)
        return tw.lit(0)
    end
    local function colorOf(c) return c.r .. "/" .. c.g .. "/" .. c.b end
    local function count(cells)
        local n = 0
        for _ in pairs(cells) do n = n + 1 end
        return n
    end
    -- 每幀不配置、範圍沒變時不碰地板：先暖一幀，停掉 GC 量 200 幀的記憶體增量與 setHighlightColor 次數
    local function steady()
        P.View.frame(v)
        local sets = tw.sets
        collectgarbage("collect")
        collectgarbage("stop")
        local kb = collectgarbage("count")
        for _ = 1, 200 do P.View.frame(v) end
        local grown = collectgarbage("count") - kb
        collectgarbage("restart")
        return grown, tw.sets - sets
    end
    -- 面板上的一行字（layout 重建的 v.lines）：回 token
    local function lineTok(text)
        for _, l in ipairs(v.lines) do
            if l.text == text then return l.token end
        end
        return nil
    end
    -- 看得到的主要按鈕（黃色）一次只有一顆，而且是這顆
    local function onlyPrimary(name)
        local found = nil
        for k, b in pairs(v.btn) do
            if b.visible and b.style == "primary" then
                if found ~= nil then return false end
                found = k
            end
        end
        return found == name
    end
    p.x, p.y = 10, 10
    P.startSelect(vm, Sel.WALK)
    check(onlyPrimary("mark"), "走位、範圍還空著：只有〔設第一角〕是主要按鈕")
    Sel.mark(vm.sel, p)
    p.x, p.y = 39, 19
    local c1, k1, a1 = frame()
    check(v.sizeText == "IGUI_MSH_Select_Pending|30,10" and count(c1) == 300 and c1["10,10"] and c1["39,19"]
        and k1["10,10"] == colorOf(Sel.FLOOR_OK) and a1["10,10"] == Sel.PENDING_TINT,
        "拉到一半的那塊：每幀寫出大小、整塊地板染成框選的顏色")
    check(onlyPrimary("apply"), "拉到一半：只有〔加入這塊〕是主要按鈕")
    check(lineTok("IGUI_MSH_Select_CellAreaMax|1024,IGUI_MSH_AreaSquare|32") == "textMuted"
        and lineTok("IGUI_MSH_Select_CellBounds|40,40") == "textMuted" and lineTok("4") == "textMuted"
        and lineTok("IGUI_MSH_Select_ColMax") == "textMuted",
        "上限欄寫出格數（旁邊是幾乘幾：1,024 是 32 × 32）、外框與塊數上限（沙盒預設 4 塊，不是硬上限）")
    check(lineTok("IGUI_MSH_Create_Step1") == "accent" and lineTok("IGUI_MSH_Create_Step2") == "textMuted",
        "步驟列：框選中是第 1 步")
    check(v.btn.cancel.visible and v.btn.cancel.x + v.btn.cancel.width == v.w - 12 and v.btn.cancel.y == v.btn.done.y
        and v.btn.done.y > v.btn.apply.y and v.btn.apply.y > v.btn.add.y,
        "按鈕分兩排：這一塊的〔加入〕〔挖掉〕與〔加入這塊〕在上，整間的〔完成〕在下，〔取消〕同一排靠右")
    p.x, p.y = 41, 19
    local c1b = frame()
    check(c1b["41,19"] and c1b["40,10"] and count(c1b) == 320, "走位終點往外走：拉到一半那塊跟著長大")
    p.x, p.y = 59, 19
    check(P.applyPiece(vm) and Sel.bounds(vm.sel) == nil, "〔加入這塊〕：走到的那塊套用進範圍")
    local c2, k2, a2 = frame()
    check(lineTok("IGUI_MSH_Select_CellBounds|50,10") == "errorText" and lineTok("IGUI_MSH_Select_CellArea|500") == "text"
        and k2["10,10"] == colorOf(colors.errorText)
        and a2["10,10"] == Sel.PIECE_TINT[1] and c2["59,19"] and k2["59,19"] == colorOf(Sel.FLOOR_OK)
        and a2["59,19"] == Sel.CURSOR_TINT,
        "只有外框超過：表裡目前的外框與範圍都變錯誤色（面積在上限內照常）；游標（玩家所在格）蓋在上面")
    check(onlyPrimary("done"), "範圍有東西、沒有拉到一半：只有〔完成〕是主要按鈕")
    local gs, ss = steady()
    check(ss == 0 and gs < 1, "框選畫面範圍沒變時每幀不配置、不碰地板（200 幀增加 " .. string.format("%.2f", gs)
        .. " KB、重設 " .. ss .. " 格）")
    check(P.undo(vm) and Sel.isEmpty(vm.sel), "〔復原〕退回上一步：範圍又是空的")
    -- 外框超過 Settings.loadSide（預設 96）又在上限內：提醒要站在範圍中間（使用者 2026-11-08）；只有開著避開道路才提醒，超過上限時只寫錯誤
    local function bigWarn(edge) return "IGUI_MSH_Select_BigWarn|" .. edge .. ",IGUI_MSH_Select_Done,IGUI_MSH_Create_Confirm" end
    T.sandbox("Tier2Side", 150)
    T.sandbox("Tier2Area", 22500)
    p.x, p.y = 10, 10
    Sel.mark(vm.sel, p)
    p.x, p.y = 106, 19
    P.applyPiece(vm)
    frame()
    check(lineTok(bigWarn(96)) == "warning", "外框 97 × 10、在上限內：用警告色寫要站在範圍中間，點名〔完成〕與送出建立的〔建立〕")
    T.sandbox("RoadMargin", 4)
    P.View.layout(v)
    check(lineTok(bigWarn(90)) == "warning", "道路安全邊界 4（每塊往外多讀 4 格）：門檻跟著降到 90")
    T.sandbox("RoadMargin", 0)
    P.View.layout(v)
    check(lineTok(bigWarn(98)) == nil and lineTok(bigWarn(96)) == nil, "道路安全邊界 0：門檻 98，外框 97 不提醒")
    T.sandbox("RoadMargin", 1)
    T.sandbox("AvoidRoads", false)
    P.View.layout(v)
    check(lineTok(bigWarn(96)) == nil, "沒開避開道路（不逐格讀地圖）：不提醒")
    T.sandbox("AvoidRoads", true)
    T.sandbox("Tier2Side", 40)
    P.View.layout(v)
    check(lineTok(bigWarn(96)) == nil and lineTok("IGUI_MSH_Select_CellBounds|97,10") == "errorText",
        "超過這一級的外框上限：只寫錯誤、不另外提醒")
    T.sandbox("Tier2Area", 1024)
    local nlDetail = { name = "roads", ok = false, code = "NOT_LOADED", x = 1, y = 2 }
    local nlNear = "IGUI_MSH_Create_Action_NOT_LOADED_Near|IGUI_MSH_Create_Recheck"
    local nlReason, nlAction = P.reasonOf("NOT_LOADED", nlDetail, 97)
    check(nlReason == "IGUI_MSH_Create_Reason_NOT_LOADED" and nlAction == "IGUI_MSH_Create_Action_NOT_LOADED|96,IGUI_MSH_Create_Recheck",
        "建立時的 NOT_LOADED、外框 97：寫遊戲載入範圍的原因與做法（帶 96、點名〔重新預檢〕），不用物品搜尋的通用句")
    check(select(2, P.reasonOf("NOT_LOADED", nlDetail, 96)) == nlNear and select(2, P.reasonOf("NOT_LOADED", nlDetail)) == nlNear,
        "外框剛好 96、或不知道外框（禁建區面板）：只叫人走到中間再按〔重新預檢〕，不叫人縮到 96 以內")
    T.sandbox("RoadMargin", 4)
    check(select(2, P.reasonOf("NOT_LOADED", nlDetail, 91)) == "IGUI_MSH_Create_Action_NOT_LOADED|90,IGUI_MSH_Create_Recheck"
        and select(2, P.reasonOf("NOT_LOADED", nlDetail, 90)) == nlNear,
        "道路安全邊界 4：門檻降到 90，外框 91 才多寫縮小或分兩間")
    T.sandbox("RoadMargin", 1)
    check(P.undo(vm) and Sel.isEmpty(vm.sel), "（還原）〔復原〕退回空範圍")
    -- 空心提示：外框裡沒圈到的格子不受保護（L 形 8×8＋4×4 → 外框 12×8＝96 格，圈了 80 格）
    local function uncovered()
        for _, l in ipairs(v.lines) do
            if string.find(l.text, "IGUI_MSH_Select_Uncovered", 1, true) then return l.text end
        end
        return nil
    end
    p.x, p.y = 10, 10
    Sel.mark(vm.sel, p)
    p.x, p.y = 17, 17
    P.applyPiece(vm)
    frame()
    check(uncovered() == nil, "實心矩形：沒有空心提示")
    p.x, p.y = 18, 10
    Sel.mark(vm.sel, p)
    p.x, p.y = 21, 13
    P.applyPiece(vm)
    frame()
    check(uncovered() == "IGUI_MSH_Select_Uncovered|16", "L 形：框選頁寫出外框裡 16 格沒圈到")
    check(P.undo(vm) and P.undo(vm) and Sel.isEmpty(vm.sel), "（還原）〔復原〕兩次退回空範圍")
    p.x, p.y = 10, 10
    Sel.mark(vm.sel, p)
    p.x, p.y = 17, 17
    local c2b = frame()
    check(count(c2b) == 64 and c2b["10,10"] and c2b["17,17"] and not c2b["59,19"],
        "〔復原〕後重新拉一塊：退回的範圍與舊游標格都取消染色")
    P.finish(vm, T.now)
    T.tick(7)
    local pvs = lastSent()
    check(pvs.command == "preview" and pvs.args.rects[1].w == 8, "完成後送預檢（走位還沒套用的那塊也算進去）")
    local c3, k3 = frame()
    check(count(c3) == 64 and c3["10,10"] and c3["17,17"] and not c3["18,18"] and k3["10,10"] == colorOf(Sel.FLOOR_OK),
        "等預檢時照樣在地板上畫範圍（框選的顏色），沒有游標格")
    reply(pvs, { pass = false, checks = {
        { name = "roads", ok = false, code = "ROAD", x = 12, y = 13, kind = "main", areas = { 12, 13, 1, 1, 15, 11, 2, 7 } },
        { name = "resources", ok = false, code = "RESOURCE", cat = "police", x = 5, y = 5, w = 20, h = 30 },
        { name = "overlap", ok = false, code = "TOO_CLOSE", x = 19, y = 10, w = 4, h = 4 },
        { name = "quota", ok = false, code = "QUOTA_FULL", tier = 2 },
        { name = "identity", ok = true } } })
    local c4, k4, a4 = frame()
    local err, acc = colorOf(colors.errorText), colorOf(Sel.FLOOR_OK)
    check(k4["12,13"] == err and k4["15,11"] == err and k4["16,17"] == err and k4["5,5"] == err and k4["24,34"] == err
        and k4["22,13"] == err and a4["12,13"] > Sel.PIECE_TINT[1] and not c4["25,5"] and not c4["4,5"]
        and not c4["5,35"] and count(c4) == 20 * 30,
        "沒過的項目：每塊道路格、資源點整棟、相鄰範圍用錯誤色、更深地染，邊界照座標（全落在資源點那棟 20×30 裡）")
    check(k4["13,13"] == err and k4["10,10"] == err, "範圍和資源點整棟重疊的格子顯示錯誤色（標紅蓋過範圍）")
    -- 設計稿 pre-v1：沒過的集中在最上面的錯誤卡，過了的收成一列；主按鈕是〔修改範圍〕
    local function lineY(text)
        for _, l in ipairs(v.lines) do
            if l.text == text then return l.y end
        end
        return nil
    end
    local failY, othersY = nil, lineY("IGUI_MSH_Create_OthersPassed|1")
    for _, l in ipairs(v.lines) do
        if failY == nil and string.find(l.text, "IGUI_MSH_Create_CheckFail|", 1, true) then failY = l.y end
    end
    check(lineTok("IGUI_MSH_Create_Step2") == "accent" and onlyPrimary("edit") and v.btn.confirm.visible
        and v.btn.confirm.enabled == false and v.btn.recheck.visible and v.btn.create == nil,
        "預檢沒過：第 2 步、主按鈕是〔修改範圍〕，送出鈕看得到但停用，沒有另一顆〔建立安全屋〕")
    check(failY ~= nil and othersY ~= nil and failY < othersY and lineTok("IGUI_MSH_Create_Check_identity") == nil
        and lineTok("IGUI_MSH_Create_MarksHint") == "textMuted" and #v.boxes >= 2
        and v.boxes[1].fill == "errorSurface" and v.boxes[1].y < failY,
        "沒過的項目在錯誤卡裡排在最上面、寫出地上紅格的意思；過了的收成「其他 1 項通過」、預設不展開")
    -- 間距太近寫出至少要隔幾格（使用者 2026-10-12）：數字是伺服器同步來的 ClaimGap，管理員改了就跟著換
    local closeLine = "IGUI_MSH_Create_CheckFail|IGUI_MSH_Create_Check_overlap,IGUI_MSH_Code_TOO_CLOSE|"
    check(lineTok(closeLine .. "2") == "errorText", "間距太近：寫出至少要隔 2 格（沙盒預設 ClaimGap）")
    T.sandbox("ClaimGap", 5)
    P.View.layout(v)
    check(lineTok(closeLine .. "5") == "errorText" and lineTok(closeLine .. "2") == nil,
        "管理員把間距改成 5（sandboxSync）：重排後寫 5")
    T.sandbox("ClaimGap", 2)
    -- 同陣營間距（使用者 2026-10-15）：伺服器在 TOO_CLOSE 帶這次要隔的格數 gap，照它寫，不看 ClaimGap
    local closeRow
    for _, c in ipairs(vm.checks) do if c.code == "TOO_CLOSE" then closeRow = c end end
    closeRow.gap = 3
    P.View.layout(v)
    check(lineTok(closeLine .. "3") == "errorText" and lineTok(closeLine .. "2") == nil,
        "伺服器帶 gap 3（對方同陣營）：寫 3、不寫 ClaimGap 的 2")
    closeRow.gap = nil
    P.View.layout(v)
    local gp, sp = steady()
    check(sp == 0 and gp < 1, "預檢畫面每幀不配置、不碰地板（200 幀增加 " .. string.format("%.2f", gp) .. " KB、重設 "
        .. sp .. " 格）")
    -- 預檢畫面的 NOT_LOADED 照這次範圍的外框寫做法（better-interface 2026-11-08）
    local savedChecks, savedRects = vm.checks, vm.rects
    local nlBig = "IGUI_MSH_Create_Action_NOT_LOADED|96,IGUI_MSH_Create_Recheck"
    vm.checks = { { name = "roads", ok = false, code = "NOT_LOADED", x = 1, y = 2 } }
    P.View.layout(v)
    check(lineTok(nlNear) == "textMuted" and lineTok(nlBig) == nil, "預檢外框 8 × 8 沒載入：只叫人走到中間，不提縮小")
    vm.rects = { { x = 10, y = 10, w = 97, h = 10 } }
    P.View.layout(v)
    check(lineTok(nlBig) == "textMuted" and lineTok(nlNear) == nil, "預檢外框 97 × 10 沒載入：多寫外框超過 96 時縮小或分兩間")
    check(uncovered() == nil, "預檢頁、實心範圍：沒有空心提示")
    vm.rects = { { x = 10, y = 10, w = 8, h = 8 }, { x = 18, y = 10, w = 4, h = 4 } }
    P.View.layout(v)
    check(uncovered() == "IGUI_MSH_Select_Uncovered|16", "預檢頁、L 形：範圍行下面寫 16 格沒圈到")
    -- 道路豁免區（plan-allowzone-1125）：伺服器不回略過哪些格，客戶端用公開清單算這塊在不在區內
    local savedZones = MSH.Client.zones.list
    local function ex(id, rects) return { id = id, kind = "roadexempt", name = "Hwy" .. id, rects = rects } end
    local box = { { x = 10, y = 10, w = 8, h = 8 } }
    local c1a, n1 = P.exemptCover(box, { ex(1, { { x = 0, y = 0, w = 30, h = 30 } }) })
    local c2a = P.exemptCover(box, { ex(2, { { x = 10, y = 10, w = 4, h = 8 } }), ex(3, { { x = 14, y = 10, w = 4, h = 8 } }) })
    local c3a = P.exemptCover(box, { ex(4, { { x = 10, y = 10, w = 8, h = 7 } }) })
    local c4a = P.exemptCover(box, { ex(5, { { x = 18, y = 18, w = 5, h = 5 } }), { id = 6, kind = "nobuild", name = "N", rects = box } })
    check(c1a == "all" and n1 == "Hwy1" and c2a == "all" and c3a == "part" and c4a == nil,
        "整塊在區內＝all（兩個區拼起來蓋滿也算）；差一列＝part；只碰到角或是禁建區＝不算")
    vm.rects, vm.checks = box, { { name = "roads", ok = true } }
    MSH.Client.zones.list = { ex(4, { { x = 10, y = 10, w = 8, h = 7 } }) }
    P.View.layout(v)
    check(not v.expanded and lineTok("IGUI_MSH_Create_Check_roads") == nil
        and lineTok("IGUI_MSH_Create_RoadsExemptPart|Hwy4") == "textMuted",
        "收合時：道路那一項不列，但「區外的道路照擋」那句照樣看得到")
    v.btn.expand.onClick()   -- 之後都展開看各項
    MSH.Client.zones.list = { ex(1, { { x = 0, y = 0, w = 30, h = 30 } }) }
    P.View.layout(v)
    check(lineTok("IGUI_MSH_Create_RoadsExempt|Hwy1") == "text" and lineTok("IGUI_MSH_Create_Check_roads") == nil,
        "預檢道路過了、整塊在道路豁免區內：那一項改寫「在道路豁免區內，道路不擋」")
    MSH.Client.zones.list = { ex(4, { { x = 10, y = 10, w = 8, h = 7 } }) }
    P.View.layout(v)
    check(lineTok("IGUI_MSH_Create_Check_roads") == "text" and lineTok("IGUI_MSH_Create_RoadsExemptPart|Hwy4") == "textMuted",
        "一部分在區內：道路照常一項，下面補一句區外的道路照擋")
    local sep = getText("IGUI_MSH_Admin_ListSep")
    local twoZones = { ex(2, { { x = 10, y = 10, w = 4, h = 8 } }), ex(3, { { x = 14, y = 10, w = 4, h = 8 } }) }
    local _, n2 = P.exemptCover(box, twoZones)
    MSH.Client.zones.list = twoZones
    P.View.layout(v)
    check(n2 == "Hwy2" .. sep .. "Hwy3" and lineTok("IGUI_MSH_Create_RoadsExempt|Hwy2" .. sep .. "Hwy3") == "text",
        "兩個區拼起來蓋滿：兩個區名都寫，用清單分隔符號串起來（review R12）")
    -- 很多個區拼起來蓋滿：最多寫兩個區名，其餘寫「等 N 區」，那一項不會長到把按鈕推出畫面（review round2 Q7）
    local five, longName = {}, {}
    local maxName = MSH.LIMIT.TITLE_CHARS
    for i = 1, 5 do
        longName[i] = string.rep(string.char(64 + i), maxName - 3) .. " #" .. i
        local r = i < 5 and { x = 8 + 2 * i, y = 10, w = 2, h = 8 } or { x = 10, y = 16, w = 8, h = 2 }
        five[i] = { id = 10 + i, kind = "roadexempt", name = longName[i], rects = { r } }
    end
    local c5, n5 = P.exemptCover(box, five)
    MSH.Client.zones.list = five
    P.View.layout(v)
    local want5 = getText("IGUI_MSH_Create_ExemptNamesMore", longName[1] .. sep .. longName[2], 5, 3)
    local row5 = getText("IGUI_MSH_Create_RoadsExempt", want5)
    five[6] = { id = 16, kind = "roadexempt", name = string.rep("F", maxName), rects = { { x = 10, y = 10, w = 8, h = 1 } } }
    local _, n6 = P.exemptCover(box, five)
    five[6] = nil
    check(c5 == "all" and n5 == want5 and not string.find(n5, longName[3], 1, true) and not string.find(n5, longName[5], 1, true)
        and lineTok(row5) == "text"
        and n6 == getText("IGUI_MSH_Create_ExemptNamesMore", longName[1] .. sep .. longName[2], 6, 4),
        "五個長名稱的區拼起來蓋滿：只寫前兩個區名＋等 5 區（其餘 3 區）；再多一區也只改數字，那一項不會變長")
    MSH.Client.zones.list = { ex(1, { { x = 0, y = 0, w = 30, h = 30 } }) }
    T.sandbox("AvoidRoads", false)
    P.View.layout(v)
    local offExempt = lineTok("IGUI_MSH_Create_RoadsExempt|Hwy1")
    local offRoads = lineTok("IGUI_MSH_Create_Check_roads")
    T.sandbox("AvoidRoads", true)
    check(offExempt == nil and offRoads == "text", "避開道路關著：道路本來就不擋，不寫道路豁免區（review R12）")
    MSH.Client.zones.list = savedZones
    vm.checks, vm.rects = savedChecks, savedRects
    P.View.layout(v)
    P.recheck(vm, T.now)
    T.tick(7)
    reply(lastSent(), { pass = true, checks = { { name = "roads", ok = true } } })
    local c6, k6 = frame()
    check(count(c6) == 64 and k6["12,13"] == acc and k6["10,10"] == acc and not c6["5,5"],
        "預檢通過：只剩範圍，問題格回到範圍的顏色、範圍外的取消")
    check(vm.phase == P.PREVIEW and lineTok("IGUI_MSH_Create_Step3") == "accent" and v.field.visible
        and onlyPrimary("confirm") and v.btn.confirm.enabled and not v.btn.recheck.visible
        and lineTok("IGUI_MSH_Create_AllPassed") == "text" and lineTok("IGUI_MSH_Create_SourceDeed|2") == "text"
        and lineTok("IGUI_MSH_Create_DeedNoRefund") == "textMuted",
        "預檢全部通過（設計稿 conf）：同一頁就有名稱欄、用掉哪張地契與〔建立〕（第 3 步），不必再按一次進確認頁")
    -- 區域清單換了版本：停在預檢畫面就重新預檢（review R25）
    vm.previewZonesRev = 4
    local pv25 = #sentOf("preview")
    MSH.Client.emit("zones", { list = {}, rev = 4 })
    local kept = vm.checks ~= nil and not vm.previewWant
    MSH.Client.emit("zones", { list = {}, rev = 5 })
    check(kept and vm.checks == nil and vm.previewWant and #sentOf("preview") == pv25,
        "清單 rev 和送預檢時一樣：結果留著；變了：清掉舊結果、照冷卻排程重新預檢（不立刻送）")
    T.tick(7)
    check(#sentOf("preview") == pv25 + 1, "冷卻過了送新的預檢")
    reply(lastSent(), { pass = true, checks = { { name = "roads", ok = true } } })
    vm.previewZonesRev = -1
    MSH.Client.emit("zones", { list = {}, rev = 6 })
    local base6 = vm.checks ~= nil and not vm.previewWant and vm.previewZonesRev == 6
    MSH.Client.emit("zones", { list = {}, rev = 6 })
    local same6 = vm.checks ~= nil and not vm.previewWant
    MSH.Client.emit("zones", { list = {}, rev = 7 })
    check(base6 and same6 and vm.checks == nil and vm.previewWant,
        "送預檢時還沒有清單（rev -1）：第一份清單 rev 6 記成基準、不重送；同版不重送；之後換成 rev 7 才重新預檢（review round2 Q6）")
    T.tick(7)
    reply(lastSent(), { pass = true, checks = { { name = "roads", ok = true } } })
    P.toConfirm(vm)
    local c7 = frame()
    check(vm.phase == P.CONFIRM and count(c7) == 64, "confirm 照樣畫範圍")
    P.back(vm)
    do
        v.field.getText = function() return "bad[title]" end
        local n0 = #sentOf("create")
        v.btn.confirm.onClick()
        local bad = vm.phase == P.PREVIEW and vm.titleBad and #sentOf("create") == n0
        MSH.Client.emit("zones", { list = {}, rev = 8 })   -- 這輪預檢送出時清單還沒到（rev -1）：8 記成基準，9 才算換版
        MSH.Client.emit("zones", { list = {}, rev = 9 })
        check(bad and vm.previewWant and not vm.titleBad,
            "一鍵送出遇到不合法名稱：不送、退回 preview 標紅；區域清單換版照樣重檢，重檢清掉紅框（2026-12-12 評審）")
        v.field.getText = nil
        T.tick(7)
        reply(lastSent(), { pass = true, checks = { { name = "roads", ok = true } } })
    end
    local nCreate = #sentOf("create")
    v.btn.confirm.onClick()
    local c8 = frame()
    check(vm.phase == P.SUBMITTING and #sentOf("create") == nCreate + 1, "預檢通過的那頁按一次〔建立〕就送出")
    check(count(c8) == 64, "送出中照樣畫範圍")
    reply(lastSent(), { ok = false, code = "ROAD", x = 14, y = 11, kind = "street", areas = { 14, 11, 3, 1 } })
    local _, k9 = frame()
    check(vm.phase == P.PREVIEW and k9["14,11"] == err and k9["16,11"] == err and k9["17,11"] == acc,
        "建立失敗回 preview：失敗結果帶的道路格也標出")
    check(next(vm.checks) == nil, "建立被拒時清掉舊的通過項：剛被拒的道路不算進「其他 N 項通過」（oracle L2）")
    P.recheck(vm, T.now)
    T.tick(7)
    reply(lastSent(), { pass = false, checks = { { name = "size", ok = false, code = "TOO_BIG", maxSide = 40, maxArea = 1600 } } })
    local c10, k10 = frame()
    check(count(c10) == 64 and k10["10,10"] == err and k10["17,17"] == err, "太大（沒有座標可指）：範圍本身改錯誤色")
    local function anyError(cs)
        for _, c in pairs(cs) do
            if c == err then return true end
        end
        return false
    end
    P.recheck(vm, T.now)
    T.tick(7)
    reply(lastSent(), { pass = false, checks = {
        { name = "size", ok = false, code = "TOO_BIG", maxSide = 40, maxArea = 1600 },
        { name = "roads", ok = false, code = "ROAD", areas = { 12, 13, 1, 1 } } } })
    check(anyError(select(2, frame())), "（對照）修改範圍前地上有紅色")
    local keptV = P.edit(vm) and Sel.result(vm.sel).rects
    check(keptV and #keptV == 1 and keptV[1].w == 8 and vm.phase == P.SELECTING, "〔修改範圍〕回框選、範圍保留")
    check(not anyError(select(2, frame())), "修改範圍：地上不留上一輪的問題格與紅色範圍")
    P.finish(vm, T.now)
    T.tick(7)
    reply(lastSent(), { pass = false, checks = { { name = "roads", ok = false, code = "ROAD", areas = { 12, 13, 1, 1 } } } })
    P.back(vm)
    check(vm.phase == P.IDLE and next((frame())) == nil, "取消回 idle：地上什麼都不染")
    -- 地面顯示範圍（"ranges" 圖層）在框選底下：框選蓋過的格子取消框選後換回範圍的顏色
    local below = { r = 0.9, g = 0.9, b = 0.1, a = 0.7 }
    MSH.FloorTint.put(getCell(), "ranges", 10, 10, 0, below)
    MSH.FloorTint.put(getCell(), "ranges", 30, 30, 0, below)
    check(P.startSelect(vm, Sel.WALK), "（前置）再開始框選")
    p.x, p.y = 10, 10
    Sel.mark(vm.sel, p)
    p.x, p.y = 12, 12
    local _, kb = frame()
    check(kb["10,10"] == acc and kb["30,30"] == colorOf(below), "框選蓋過地面範圍；範圍外的地面範圍照舊")
    P.back(vm)
    local cb, kb2 = frame()
    check(count(cb) == 2 and kb2["10,10"] == colorOf(below), "取消框選：那格換回地面範圍的顏色，不會被一起取消")
    MSH.FloorTint.clear("ranges")
    -- 疊色的地面範圍（顏色帶 ov）在框選底下也一樣：框選蓋過的那格改成框選的染色、拿掉疊色；取消框選換回疊色。
    -- 玩家站到 (15,15)，(10,10) 不在人物身體蓋得到的格子裡（FloorTint.BODY_*），本來就是疊色
    local belowOv = { r = 0.9, g = 0.9, b = 0.1, a = 0.7, ov = { r = 0.1, g = 0.2, b = 0.9, a = 0.45 } }
    p.x, p.y = 15, 15
    MSH.FloorTint.watchPlayers(getTimestampMs())
    MSH.FloorTint.put(getCell(), "ranges", 10, 10, 0, belowOv)
    check(tw.overlay(0)["10,10"] == true and tw.lit(0)["10,10"] == nil, "（前置）人物不在附近的地面範圍是疊色")
    check(P.startSelect(vm, Sel.WALK), "（前置）框選蓋過疊色的那格")
    p.x, p.y = 10, 10
    Sel.mark(vm.sel, p)
    p.x, p.y = 15, 15
    local _, kb3 = frame()
    check(kb3["10,10"] == acc and tw.overlay(0)["10,10"] == nil, "框選蓋過疊色的地面範圍：那格是框選的染色、不疊色")
    P.back(vm)
    frame()
    check(tw.overlay(0)["10,10"] == true and tw.lit(0)["10,10"] == nil, "取消框選：那格換回疊色、地板不染")
    MSH.FloorTint.clear("ranges")
    -- 被房子擋住看幾列：正前方第 d 列是房子，而且 d ≤ 樓層數 × OCC_ROWS＋OCC_ROOF（3、2）。(47,27) 一層樓：(42,22) 在它
    -- 後面第 5 列、(41,21) 第 6 列；(37,47) 兩層樓（最高 z＝1）：(29,39) 第 8 列、(28,38) 第 9 列；(67,17) 沒有房間的
    -- 屋簷下（門廊）算一層：(62,12) 第 5 列、(61,11) 第 6 列，它自己那格也染色
    tw.buildings["47,27,0"], tw.buildings["37,47,0"], tw.buildings["67,17,0"] = true, 1, "roof"
    for _, c in ipairs({ { 42, 22 }, { 41, 21 }, { 29, 39 }, { 28, 38 }, { 62, 12 }, { 61, 11 }, { 67, 17 } }) do
        MSH.FloorTint.put(getCell(), "ranges", c[1], c[2], 0, belowOv)
    end
    local ovs, tints = tw.overlay(0), tw.lit(0)
    check(tints["42,22"] and not ovs["42,22"] and ovs["41,21"] and not tints["41,21"] and tints["29,39"] and ovs["28,38"],
        "一層樓擋到後面第 5 列（牆＋屋頂）、第 6 列照樣疊色；兩層樓擋到第 8 列、再後面照樣疊色")
    check(tints["62,12"] and ovs["61,11"] and tints["67,17"] and not ovs["67,17"],
        "沒有房間的屋簷下（門廊）算一層樓：後面第 5 列染色、第 6 列疊色，屋簷下那格自己也染色")
    MSH.FloorTint.clear("ranges")
    tw.buildings["47,27,0"], tw.buildings["37,47,0"], tw.buildings["67,17,0"] = nil, nil, nil
    -- 樓上（z＝1）的外緣格：空中（沒有格子）、有格子沒地板的不疊色也不染（疊色不看地板，會浮在半空）；有地板的照樣
    -- 疊色。沒有格子的那格之後有了地板（載入或蓋了地板），下一輪掃描改成疊色
    tw.air["50,50,1"], tw.nofloor["51,50,1"] = true, true
    for x = 50, 52 do MSH.FloorTint.put(getCell(), "ranges", x, 50, 1, belowOv) end
    local ovs1, tints1 = tw.overlay(1), tw.lit(1)
    check(not ovs1["50,50"] and not tints1["50,50"] and not ovs1["51,50"] and not tints1["51,50"] and ovs1["52,50"],
        "樓上的外緣格：空中、沒地板的格子不疊色也不染（不會浮在半空）；有地板的照樣疊色")
    tw.air["50,50,1"] = nil
    T.advance(MSH.FloorTint.SCAN_MS)
    MSH.FloorTint.tick()   -- 不 fire OnPreUIDraw：這裡 Ranges 關著，它的掃描會把手放的 "ranges" 格清掉
    check(tw.overlay(1)["50,50"] == true, "空中那格之後有了地板：下一輪掃描改成疊色")
    MSH.FloorTint.clear("ranges")
    tw.nofloor["51,50,1"] = nil
    -- 很長的範圍只染畫面看得到的格子外加 MARGIN 格（假鏡頭 x ±80，env T.tintWorld）；鏡頭移出這個範圍才重切；
    -- 區塊重新載入換了地板，下一輪（FloorTint.tick）補上
    local M = MSH.FloorTint.MARGIN
    check(P.startSelect(vm, Sel.WALK), "（前置）框選一塊比畫面還長的")
    p.x, p.y = 10, 10
    Sel.mark(vm.sel, p)
    p.x, p.y = 109, 10
    local cp = frame()
    check(cp["109,10"] and cp[(109 - 80 - M) .. ",10"] and not cp[(108 - 80 - M) .. ",10"],
        "拉到一半那塊比畫面還長：只染畫面看得到的格子外加 MARGIN 格")
    check(P.applyPiece(vm), "（前置）加入 100×1 的一塊")
    local cf = frame()
    check(cf["109,10"] and cf[(109 - 80 - M) .. ",10"] and not cf[(108 - 80 - M) .. ",10"],
        "很長的範圍只染畫面看得到的格子外加 MARGIN 格")
    p.x = 10
    cf = frame()
    local edge = 10 + 80 + M   -- 這時染到的最右一格
    check(cf["10,10"] and cf[edge .. ",10"] and not cf[(edge + 1) .. ",10"] and not cf["109,10"],
        "鏡頭移到另一頭：染色範圍跟著移")
    p.x = 10 + M - 1
    cf = frame()
    check(cf[edge .. ",10"] and not cf[(edge + 1) .. ",10"], "鏡頭移動不到 MARGIN 格：不重切")
    p.x = 10 + M + 1
    cf = frame()
    check(cf[(edge + 1) .. ",10"] and cf[(p.x + 80 + M) .. ",10"], "鏡頭移出染色範圍：照新的畫面重切")
    tw.floors["12,10,0"] = nil   -- 區塊重新載入：這格換了新的地板物件
    T.advance(MSH.FloorTint.SCAN_MS)
    T.fire("OnPreUIDraw")
    check(tw.floors["12,10,0"] ~= nil and tw.floors["12,10,0"].on, "區塊重新載入：下一輪補上框選的染色")
    P.back(vm)

    T.section("建立面板：滑鼠拖曳；按面板上的按鈕不改到框好的範圍")
    -- 假滑鼠：螢幕座標 ÷ 10 = 格子；isMouseButtonDown 讀 mouse.down
    local mouse = { x = 0, y = 0, down = false }
    getMouseX = function() return mouse.x end
    getMouseY = function() return mouse.y end
    isMouseButtonDown = function(b) return b == 0 and mouse.down end
    screenToIsoX = function(_, sx) return sx / 10 end
    screenToIsoY = function(_, _, sy) return sy / 10 end
    wasMouseActiveMoreRecentlyThanJoypad = function() return true end
    p.x, p.y = 15.5, 15.5
    check(P.startSelect(vm, Sel.DRAG), "選拖曳開始框選")
    mouse.x, mouse.y, mouse.down = 100, 100, true
    T.fire("OnMouseDown", 100, 100)   -- 地面上的點擊：沒有視窗接走才會觸發（UIManager.java:715-719）
    mouse.x, mouse.y = 199, 189
    T.tick(1)
    local x1, y1, w1, h1 = Sel.bounds(vm.sel)
    mouse.down = false
    T.tick(1)
    mouse.x, mouse.y = 500, 500
    T.tick(1)
    local r2 = Sel.result(vm.sel).rects
    check(x1 == 10 and y1 == 10 and w1 == 10 and h1 == 9 and Sel.bounds(vm.sel) == nil
        and r2 and #r2 == 1 and r2[1].x == 10 and r2[1].w == 10 and r2[1].h == 9,
        "按著拖曳：終點跟著游標；放開就套用這一塊，之後再移動滑鼠，範圍不變")
    -- 引擎：視窗裡的按鈕接走點擊後，改呼叫父視窗的 onMouseDownOutside（座標在視窗內，UIElement.java:1094-1110）；
    -- 那一下不觸發 OnMouseDown（UIManager.java:715-719）
    mouse.x, mouse.y, mouse.down = 900, 40, true
    if v.win.onMouseDownOutside then v.win.onMouseDownOutside(v.win, 30, 40) end
    T.tick(1)
    mouse.down = false
    v.btn.done.onClick()
    check(vm.phase == P.PREVIEW and #vm.rects == 1 and vm.rects[1].x == 10 and vm.rects[1].y == 10
        and vm.rects[1].w == 10 and vm.rects[1].h == 9,
        "按〔完成〕：用拖好的範圍（不會變成按鈕底下的 1×1）")
    P.back(vm)
    P.startSelect(vm, Sel.WALK)
    frame()
    check(next((tw.lit(0))) ~= nil, "（前置）框選中地上有範圍")
    P.close(vm)
    check(next((tw.lit(0))) == nil, "關掉面板：地上的框選跟著收掉")

    T.section("建立面板：讓出出生點範圍只能縮（客戶端也守，審查第 2 輪）")
    do
        local fm = P.newModel({ mode = "redraw", claimId = 501, revision = 4, spawnFix = true,
            rects = { { x = 100, y = 100, w = 10, h = 10 } } })
        P.previewBusy, P.previewDoneAt = false, nil
        fm.phase, fm.rects = P.PREVIEW, { { x = 100, y = 100, w = 11, h = 10 } }
        local n = #sentOf("preview")
        P.schedulePreview(fm, T.now)
        check(#sentOf("preview") == n and fm.failCode == "SPAWN_FIX_GROW" and fm.pass == false and fm.rangeBad
            and not P.previewBusy, "超出原本的範圍：不送預檢，直接標 SPAWN_FIX_GROW、範圍標紅")
        fm.rects = { { x = 102, y = 100, w = 8, h = 10 } }
        P.schedulePreview(fm, T.now)
        check(#sentOf("preview") == n + 1 and fm.failCode == nil, "縮在原本範圍內：照常送預檢")
        P.previewBusy, P.previewDoneAt = false, nil
    end

    T.section("建立面板：從管理視窗開的，關掉時開回管理視窗（使用者 2026-10-12）")
    local DEED2 = "MinidoracatSafehouse.Deed2"
    local n0 = #opened
    P.close(P.open({ deedType = DEED2, fromManager = true }))
    check(#opened == n0 + 1 and opened[#opened].claimId == nil, "從管理視窗開的：關掉時把管理視窗開回來")
    n0 = #opened
    P.close(P.open({ deedType = DEED2 }))
    check(#opened == n0, "從地契開的：關掉時不開管理視窗")
    P.open({ deedType = DEED2, fromManager = true })
    n0 = #opened
    local second = P.open({ deedType = DEED2 })   -- 例：建立面板開著時又在背包對地契按「使用地契」
    check(#opened == n0 and second.fromManager, "換開另一個面板：前一個關掉時不開管理視窗，交給新的這個")
    P.close(second)
    check(#opened == n0 + 1, "新的這個關掉時才開回管理視窗")
    local done = P.open({ deedType = DEED2, fromManager = true })
    n0 = #opened
    P.succeed(done, 77)
    check(#opened == n0 + 1 and opened[#opened].claimId == 77, "建立成功：管理視窗只開一次，開到新的那間")

    T.section("建立面板：用地契升級的畫面（假框架）")
    local um = P.open({ mode = "redraw", claimId = 3, revision = 4, tier = 1, source = "deed",
        rects = { { x = 10, y = 10, w = 8, h = 8 } }, deedType = DEED2 })
    v = um.view
    check(v.win.title == "IGUI_MSH_Create_UpgradeTitle" and lineTok("IGUI_MSH_Create_UpgradeTier|1,2") == "text"
        and lineTok("IGUI_MSH_Create_UpgradeHint") == "textMuted", "idle：標題、從 1 級升到 2 級、名單與重生點照舊的說明")
    um.rects, um.phase = { { x = 10, y = 10, w = 8, h = 8 }, { x = 18, y = 10, w = 4, h = 4 } }, P.CONFIRM
    P.View.layout(v)
    check(lineTok("IGUI_MSH_Create_UpgradeSource|2,1") == "text" and lineTok("IGUI_MSH_Create_UpgradeFrees|1") == "textMuted"
        and uncovered() == "IGUI_MSH_Select_Uncovered|16" and v.btn.confirm.title == "IGUI_MSH_Create_ConfirmUpgrade",
        "確認頁：用掉哪級地契、舊的不退、空出舊等級名額、空心提示；按鈕寫〔升級〕")
    check(v.btn.confirm.visible and not v.field.visible and v.btn.create == nil, "升級沒有名稱欄，送出鈕就是〔升級〕")
    v.win:setY(700)
    P.View.layout(v)
    check(v.win.y + v.win.height <= 720 and v.win.y >= 0, "面板長高時往上移，不超出螢幕底")
    v.btn.cancel.onClick()
    check(um.phase == P.IDLE, "確認頁按〔取消〕一路回到 idle（不是只退回預檢）")
    um.rects, um.phase = { { x = 10, y = 10, w = 8, h = 8 } }, P.CONFIRM
    v.win.onEscape()
    check(um.phase == P.IDLE and not um.closed, "確認頁按 Esc 也回到 idle、面板不關")
    P.close(um)
    um = P.open({ mode = "redraw", claimId = 3, revision = 4, tier = 1, source = "deed",
        rects = { { x = 10, y = 10, w = 8, h = 8 } } })
    check(um.view.btn.confirm.title == "IGUI_MSH_Create_ConfirmRedraw" and um.view.maxSide ~= nil,
        "一般重新框選的送出鈕寫〔改用新範圍〕、照等級上限畫")
    P.close(um)
    um = P.open({ mode = "redraw", claimId = 3, revision = 4, tier = 1, source = "legacy", spawnFix = true,
        rects = { { x = 10, y = 10, w = 8, h = 8 } } })
    check(um.view.maxSide == nil and um.view.maxArea == nil, "讓出出生點範圍：不套等級大小上限（只能縮在原範圍內）")
    P.close(um)

    T.section("建立面板：這次遊戲拖過的位置，下次照那裡開（使用者 2026-10-13）")
    P.lastPos = nil
    local pm = P.open({ deedType = DEED2 })
    local dx, dy = pm.view.win.x, pm.view.win.y
    pm.view.win:setX(200)
    pm.view.win:setY(300)
    P.close(pm)
    pm = P.open({ deedType = DEED2 })
    check(dx == 1280 - pm.view.w - 60 and dy == 120 and pm.view.win.x == 200 and pm.view.win.y == 300,
        "沒拖過開在右側預設位置；拖到 (200, 300) 關掉，下次開在 (200, 300)")
    pm.view.win:setX(5000)
    pm.view.win:setY(-50)
    P.close(pm)
    pm = P.open({ deedType = DEED2 })
    check(pm.view.win.x == 1280 - pm.view.w and pm.view.win.y == 0, "上次的位置超出畫面（換了解析度）：拉回畫面內")
    P.close(pm)
    P.lastPos = nil
    tw.restore()
    MSH.Client._theme = nil
    for _, k in ipairs(G) do _G[k] = savedG[k] end

    T.section("建立面板：框架不在時不報錯")
    local okOpen = pcall(P.open, { deedType = "MinidoracatSafehouse.Deed2" })
    check(okOpen and P.model == nil, "沒有 UI 框架：open 不丟錯、不留半套狀態（退 fallback）")
end
