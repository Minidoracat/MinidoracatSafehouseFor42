-- MinidoracatSafehouse/ManagerWindow.lua：安全屋管理視窗（M3，計畫 §10.3 版面稿、§6.4 manager 投影、§10.5 分享頁入口）。
-- 兩區「我的安全屋」／「分享給我的」來自 list；右側詳情來自 detail，分頁：概覽、成員與分享（SharingPage.lua）、土地規則。
-- 狀態只顯示最高優先的一個與下一步，其餘收進〔詳細〕；放棄用 UI.Dialog danger；重新框選帶倒數進建立面板；
--   清單底下有「在地面顯示範圍」開關（Ranges.lua）；loading／empty／error／stale-revision／result-pending 都有明確畫面。
-- 所有動作只送提案，畫面以伺服器結果與重抓的 list／detail 為準（§10.4 最後一段）。
-- UI 框架：MSH.Client.ui(MW.CAPS)；不合時退原版 ISPanel／ISButton 最小直角 fallback（AGENTS.md 鐵則「管理視窗不得整個消失」）。
-- 載入時不碰 ISPanel、框架或 getPlayer（harness T.bootClient 會載入本檔）；ISPanel 子類在第一次開窗時才建。
-- 出處：反編譯 D:/github/pz-decompiled-reference/snapshots/42.22.2-20261109/pz/zombie/；原版 Lua
--   D:/SteamLibrary/steamapps/common/ProjectZomboid/media/lua/；框架 D:/github/MinidoracatUIFor42（rev 16＋）。

if not isClient() then return end

require "MinidoracatSafehouse/Contract"
require "MinidoracatSafehouse/Settings"
require "MinidoracatSafehouse/Client"

local MSH = MinidoracatSafehouse
local first = MSH.ManagerWindow == nil
local MW = MSH.ManagerWindow or {}
MSH.ManagerWindow = MW
local LC, SRC = MSH.LIFECYCLE, MSH.SOURCE

-- rev 16：ScrollPanel、Text.wrap；Window／Button／Tabs／Dialog／VirtualList、Autocomplete（rev 11）更早（ui-framework 摘要 §1）
MW.CAPS = { "window", "controls", "dialog", "virtualList", "scrollPanel", "textWrap", "autocomplete" }
MW.PAD, MW.GAP = 10, 6
MW.LIST_PAD = 2   -- 清單（VirtualList）上下的內距
MW.TITLE_MIN = 6  -- 詳情標題至少留幾個中字寬（Medium 字高）；放不下時右上的按鈕換到標題下一行

-- ===== 狀態（§10.3）：只顯示最高優先的一個與下一步，其餘收進「詳細」 =====
-- 伺服器設定不完整 ＞ 修復已暫停 ＞ 成員同步受干擾 ＞ 租約寬限或到期保留中 ＞ 土地規則警告 ＞ 已保護；數字小＝優先。
-- 不認得的碼排在土地規則警告同級：不會被「已保護」蓋掉，也不搶前面幾級。
MW.PRIORITY = {
    SERVER_BLOCKED = 1,
    REPAIR_PAUSED = 2, QUARANTINED = 2,
    INTERFERENCE = 3, FACTION_TOO_LARGE = 3, FACTION_SUSPENDED = 3,
    LAPSED = 4,
    LAND_WARNING = 5,
    PROTECTED = 9,
}
MW.OTHER_PRIORITY = 5

function MW.rank(code)
    return MW.PRIORITY[code] or MW.OTHER_PRIORITY
end

-- d：list 列或 detail。回傳 top, rest（rest 照優先序）；沒有任何問題時 top＝PROTECTED、rest 空
function MW.statusCodes(d)
    local codes, seen = {}, {}
    local function add(c)
        if type(c) == "string" and c ~= "PROTECTED" and not seen[c] then
            seen[c] = true
            codes[#codes + 1] = c
        end
    end
    add(d.healthSummary)
    if d.lifecycle == LC.LAPSED then add("LAPSED") end
    if d.lifecycle == LC.QUARANTINED then add("QUARANTINED") end
    local fs = d.factionShare
    if type(fs) == "table" then
        if fs.state == "SUSPENDED" then
            add("FACTION_SUSPENDED")
        elseif fs.projected == false then
            add("FACTION_TOO_LARGE")
        end
    end
    if #codes == 0 then return "PROTECTED", codes end
    MSH.sortSafe(codes, function(a, b) return MW.rank(a) < MW.rank(b) end)
    return table.remove(codes, 1), codes
end

-- 狀態文字與下一步（沒有下一步回 nil）；getText 找不到鍵時回鍵本身（原版 Translator）
function MW.statusText(code)
    local key = "IGUI_MSH_Manager_Status_" .. tostring(code)
    local text = getText(key)
    if text == key then text = getText("IGUI_MSH_Manager_Status_Other", tostring(code)) end
    local nkey = "IGUI_MSH_Manager_Next_" .. tostring(code)
    local nextStep = getText(nkey)
    if nextStep == nkey then nextStep = nil end
    return text, nextStep
end

-- 放棄確認框的段落鍵（§10.3、§7.6）：第一句用本 MOD 自己的鍵（原版 IGUI_SafehouseUI_ReleaseConfirm 英文寫 release、
-- 和〔放棄安全屋〕對不上，繁中是半形問號，2026-10-13 發布前回歸 ui-mp 截圖）；用地契建的寫明地契不退；
-- 重新框選緩衝期內提示改用〔重新框選〕。不用「取消安全屋」（和〔取消〕撞字）。
function MW.releaseKeys(d, redrawLeftMs)
    local keys = { "IGUI_MSH_Manager_ReleaseConfirm" }
    if d.source == SRC.DEED then keys[#keys + 1] = "IGUI_MSH_Manager_ReleaseNoRefund" end
    if (redrawLeftMs or 0) > 0 then keys[#keys + 1] = "IGUI_MSH_Manager_ReleaseTryRedraw" end
    return keys
end

-- 〔重新框選〕的標題：剩餘時間。剩餘次數（actions.redrawsLeft，沙盒 RedrawLimit）寫在概覽「範圍」列的值（MW.rangeText）
function MW.redrawTitle(leftMs)
    return getText("IGUI_MSH_Manager_Redraw", MW.clock(leftMs))
end

-- 「範圍」列的值：伺服器有給剩餘次數時寫「還能重新框選 N 次」（「還能 N 次」式的句子，不寫「N＋複數名詞」）；
-- 舊伺服器沒有這欄、或時限已過只剩〔用地契升級〕時空白
function MW.rangeText(leftMs, redrawsLeft)
    if leftMs > 0 and MSH.isInt(redrawsLeft) and redrawsLeft > 0 then
        return getText("IGUI_MSH_Manager_RedrawsLeft", redrawsLeft)
    end
    return ""
end

-- 倒數 m:ss（秒無條件進位；固定寬度另由版面以 0 量寬）
function MW.clock(ms)
    local s = math.max(0, math.ceil(ms / 1000))
    return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

-- ===== 閒置收回與保險（使用者 2026-10-14，decisions.md）：資料只來自 detail 的 idle（契約見 Idle.lua）=====
MW.DAY_MS = 86400000

-- 保留時間列的值與色票；kind off、不認得或 free／buy 沒有剩餘時間時回 nil（不顯示這列）。leftMs＝本機倒數到的剩餘：
-- ≥ 1 天寫「天＋小時」，不到寫「小時＋分」（分無條件進位），0＝到期
function MW.idleText(idle, leftMs)
    local k = idle.kind
    if k == "rent" then return getText("IGUI_MSH_Manager_IdleRent"), "textMuted" end
    if k == "unknown" then return getText("IGUI_MSH_Manager_IdleUnknown"), "textMuted" end
    if (k ~= "free" and k ~= "buy") or not MSH.isFinite(leftMs) then return nil end
    local m = math.max(0, math.ceil(leftMs / 60000))
    if m == 0 then return getText("IGUI_MSH_Manager_IdleDue"), "warning" end
    if m >= 1440 then
        return getText("IGUI_MSH_Manager_IdleLeftDays", math.floor(m / 1440), math.floor(m % 1440 / 60)), "text"
    end
    return getText("IGUI_MSH_Manager_IdleLeftHours", math.floor(m / 60), m % 60), "warning"
end

-- 保留時間列的滑鼠提示：誰進範圍會重新計時、這間的天數、歸零會怎樣、保險到哪天（insuredDate 沒有＝沒保險）。
-- 段落用原版 ISRichTextPanel 的 <LINE>：提示框寫 "\n" 時不換行（ISButton.updateTooltip 的 maxLineWidth 1000）
function MW.idleTip(idle, insuredDate)
    if idle.kind == "rent" then return getText("IGUI_MSH_Manager_IdleTipRent") end
    if idle.kind == "unknown" then return getText("IGUI_MSH_Manager_IdleTipUnknown") end
    local parts = { getText("IGUI_MSH_Manager_IdleTipWho"), getText("IGUI_MSH_Manager_IdleTipDays", idle.days or 0),
        getText("IGUI_MSH_Manager_IdleTipRelease") }
    if insuredDate then parts[#parts + 1] = getText("IGUI_MSH_Manager_IdleTipInsured", insuredDate) end
    return table.concat(parts, " <LINE> ")
end

-- 買 d 天後預計還剩多久（契約：max(剩餘, 保險剩餘＋d 天＋門檻天數)）
function MW.insureEstimate(leftMs, insuredMs, days, d)
    return math.max(leftMs or 0, (insuredMs or 0) + (d + (days or 0)) * MW.DAY_MS)
end

-- 輸入的天數：1..maxDays 的整數，否則 nil
function MW.insureDays(text, maxDays)
    local n = tonumber(MSH.trim(tostring(text or "")))
    if not MSH.isInt(n) or n < 1 or n > maxDays then return nil end
    return n
end

-- 保險要 Economy 客戶端能一次付多期（CAPABILITIES.rentalPeriods）；沒有就不給〔延長保留〕
function MW.insureApi()
    local SW = MSH.SlotsWindow
    if SW == nil then return nil end
    local E, CL = SW.api()
    if E ~= nil and CL.CAPABILITIES.rentalPeriods == true then return E end
    return nil
end

-- 付款狀態（busy／pay／order）放在這個表，交給名額視窗的付款流程（SlotsWindow startQuote…onOrder）；訊息寫到頁尾
function MW.insurePayer(mw)
    return { mw = mw, ready = MW.insureReady, relayout = MW.insureRelayout, refresh = MW.insureRefresh,
        texts = { IGUI_MSH_Slots_PaidDone = "IGUI_MSH_Manager_InsurePaid" } }
end

function MW.insureReady() return MW.insureApi() ~= nil end

function MW.insureRelayout(p)
    local mw = p.mw
    if p.busy then
        mw.msg, mw.msgToken = getText("IGUI_MSH_Slots_Busy"), "textMuted"
    elseif p.message then
        mw.msg, mw.msgToken, p.message = p.message, p.messageToken, nil
    end
    mw:layout()
end

-- 報價變了或付款有結果：重抓詳情（剩餘時間、保險、續保用的租約）
function MW.insureRefresh(p) p.mw:loadDetail() end

-- 重生點（使用者 2026-10-14）：〔設為重生點〕停用的原因鍵，可以設時回 nil。伺服器沒開放、或 0 號玩家不在這間的任一塊裡
-- （客戶端只是先擋，伺服器用自己的座標再判一次，Respawn.lua）。prerender 每幀呼叫，不配置
function MW.respawnBlock(d)
    if not d.respawn.allowed then return "IGUI_MSH_Manager_RespawnOff" end
    local p = getSpecificPlayer(0)
    if p == nil or type(d.rects) ~= "table" or not MSH.Rect.listContains(d.rects, p:getX(), p:getY()) then
        return "IGUI_MSH_Manager_RespawnStandInside"
    end
    return nil
end

-- 管理員面板只在 CanSetupSafehouses 顯示（伺服器才是防線）；api-sources.md「getRole():hasCapability」
function MW.isAdmin()
    local p = getSpecificPlayer(0)
    local role = p and p:getRole()
    return role ~= nil and Capability ~= nil and role:hasCapability(Capability.CanSetupSafehouses) == true
end

-- ===== ISPanel 子類（第一次開窗才建）=====
local V = nil

local function classes()
    if V ~= nil then return V end
    V = {}
    -- 文字列：排版時 add 好（text, x, y, token, icon, font），render 只畫、不配置。card／rule 是卡片底與 1px 分隔線
    -- （mgr-var1、share-var1），畫在文字底下；card 色票是框架 rev 22，舊框架退 hover（同一種淡白底）
    local Lines = ISPanel:derive("MSHManagerLines")
    function Lines:clear() self.rows, self.rects = {}, {} end
    function Lines:card(x, y, w, h) self.rects[#self.rects + 1] = { x = x, y = y, w = w, h = h, card = true } end
    function Lines:rule(x, y, w) self.rects[#self.rects + 1] = { x = x, y = y, w = w, h = 1 } end
    function Lines:add(text, x, y, ...)
        local token, icon, font = ...
        self.rows[#self.rows + 1] = { text = text or "", x = x, y = y, token = token or "text", icon = icon,
            font = font or UIFont.Small }
    end
    function Lines:render()
        local theme = self.theme
        local c = theme.colors
        local rects = self.rects
        local cardToken = c.card and "card" or "hover"
        for i = 1, #rects do
            local r = rects[i]
            if r.card then
                theme:fill(self, r.x, r.y, r.w, r.h, cardToken)
                theme:border(self, r.x, r.y, r.w, r.h, "border")
            else
                theme:fill(self, r.x, r.y, r.w, r.h, "border")
            end
        end
        local rows, size = self.rows, self.iconSize
        for i = 1, #rows do
            local r = rows[i]
            local col = c[r.token] or c.text
            local x = r.x
            if r.icon ~= nil then
                self.UI.Icons.draw(self, r.icon, x, r.y + self.iconDy, size, col, 1)
                x = x + size + 4
            end
            self:drawText(r.text, x, r.y, col.r, col.g, col.b, col.a, r.font)
        end
    end
    V.Lines = Lines

    -- 內容區：清單底色在 prerender（子元件之前）畫；倒數每秒換一次標題
    local Body = ISPanel:derive("MSHManagerBody")
    function Body:prerender() self.mw:prerender(self) end
    V.Body = Body

    -- 清單列：名稱 Text.fit，截斷時 hover 顯示全名（借原版 ISButton:updateTooltip，ISButton.lua:316-346；
    -- 框架 Controls.lua:98-105 同法）；第二行狀態圖示＋文字（已保護＝打勾，其餘＝警告色）
    local Cell = ISPanel:derive("MSHManagerCell")
    function Cell:prerender()
        if self.tooltip or self.tooltipUI then ISButton.updateTooltip(self) end
    end
    function Cell:render()
        local row = self.row
        if row == nil then return end
        local mw = self.mw
        local theme, c = mw.theme, mw.theme.colors
        if self.list:isSelected(self.index) then
            theme:fill(self, 0, 0, self.width, self.height, "selected")
        elseif self:isMouseOver() then
            theme:fill(self, 0, 0, self.width, self.height, "hover")
        end
        local t = c.text
        self:drawText(self.title, 8, 5, t.r, t.g, t.b, t.a, UIFont.Small)
        local s = c[self.token] or t
        local y = 7 + mw.fh
        mw.UI.Icons.draw(self, self.icon, 8, y + mw.iconDy, 14, s, 1)
        self:drawText(self.sub, 26, y, s.r, s.g, s.b, s.a, UIFont.Small)
    end
    V.Cell = Cell

    -- 文字列上的滑鼠提示（Lines 不吃滑鼠）：蓋在那一列上的透明面板，同 Cell 借原版 ISButton:updateTooltip
    local Hover = ISPanel:derive("MSHManagerHover")
    function Hover:prerender()
        if self.tooltip or self.tooltipUI then ISButton.updateTooltip(self) end
    end
    V.Hover = Hover
    return V
end

-- ===== 視窗 =====
local W = {}
W.__index = W

local function measure(s)
    return getTextManager():MeasureStringX(UIFont.Small, s)              -- ISButton.lua:233
end

function W.new(UI)
    classes()
    local self = setmetatable({ UI = UI, area = "mine", tab = "overview", listState = "loading", expanded = false }, W)
    self.theme = MSH.Client.theme(UI)
    self.fh = getTextManager():getFontHeight(UIFont.Small)
    self.fhM = getTextManager():getFontHeight(UIFont.Medium)
    self.ch = self.fh + 10
    self.rowH = self.fh * 2 + 14   -- 清單一列：名稱＋狀態兩行
    self.GAP = MW.GAP
    self.iconW = 18
    self.iconDy = math.floor((self.fh - 14) / 2)
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    local w = math.min(860, math.floor(sw * 0.9))
    local h = math.min(560, math.floor(sh * 0.9))
    self.win = UI.Window.new(MSH.Client.windowOpts(UI, { x = math.floor((sw - w) / 2), y = math.floor((sh - h) / 2),
        width = w, height = h, title = getText("IGUI_MSH_Manager_Title"), icon = "house", theme = self.theme,
        resizable = true, minWidth = 300, minHeight = 280,
        onResize = function() self:layout() end }))
    self:build()
    return self
end

-- 框架按鈕（先 addChild 再移位：pitfalls.md UI「先 setX 再 addChild 會被夾在螢幕內」）
-- style、icon、width 選用，用 ... 接：Kahlua 少傳的參數不保證是 nil（pz-family-docs/pitfalls.md「選用參數用 ... 接」）
function W:button(parent, title, onClick, target, ...)
    local style, icon, width = ...
    local b = self.UI.Button.new({ x = 0, y = 0, width = width, height = self.ch, title = title, style = style, icon = icon,
        theme = self.theme, target = target or self, onClick = onClick })
    parent:addChild(b)
    b:setVisible(false)
    return b
end

function W:newLines(parent)
    local l = V.Lines:new(0, 0, 10, 10)
    l.background = false
    l.wantMouseEvents = false          -- 純顯示：不吃下層點擊（pitfalls.md UI「純顯示的置頂面板會吃掉下層點擊」）
    l.theme, l.UI, l.iconSize, l.iconDy = self.theme, self.UI, 14, self.iconDy
    l.rows, l.rects = {}, {}
    l:initialise()
    parent:addChild(l)
    return l
end

function W:place(el, x, y)
    el:setX(x)
    el:setY(y)
    el:setVisible(true)
end

function W:fit(s, w)
    return self.UI.Text.fit(s or "", w, UIFont.Small)
end

function W:measure(s) return measure(s) end

-- 依序排一排元件，放不下就換行；回傳最後一排的底
function W:flow(items, x0, y, w)
    local x = x0
    for _, el in ipairs(items) do
        if x > x0 and x + el.width > x0 + w then
            x, y = x0, y + self.ch + MW.GAP
        end
        self:place(el, x, y)
        x = x + el.width + MW.GAP
    end
    return y + self.ch
end

-- 文字段落換行後逐行加入；回傳下一行 y
function W:addWrapped(L, text, x, y, w, token, font)
    local lh = font == UIFont.Medium and self.fhM or self.fh
    local lines = self.UI.Text.wrap(text or "", w, font or UIFont.Small)
    for i = 1, #lines do L:add(lines[i], x, y + (i - 1) * lh, token, nil, font) end
    return y + #lines * lh
end

local LABELS = { "Role", "Owner", "Location", "Source", "Slot", "Created", "Shares", "ReleaseAt", "Idle", "Respawn", "Range",
    "Gap", "FactionGap", "Roads", "Resources", "Spawns", "Number" }

function W:build()
    local UI, win = self.UI, self.win
    local top = win:contentTop()
    local body = V.Body:new(0, top, win.width, win.height - top)
    body.background = false
    body.mw = self
    body:initialise()
    win:addChild(body)
    self.body = body
    self.back = self:newLines(body)          -- 第一個子元件：狀態文字畫在其他元件底下

    self.areaTabs = UI.Tabs.new({ x = 0, y = 0, height = self.ch, theme = self.theme, target = self, onSelect = W.onArea,
        selected = "mine", items = {
            { id = "mine", label = getText("IGUI_MSH_Manager_AreaMine", 0) },
            { id = "shared", label = getText("IGUI_MSH_Manager_AreaShared", 0) } } })
    body:addChild(self.areaTabs)
    -- 上列分主次（mgr-var1）：〔建立安全屋〕是主按鈕，〔重新整理〕只有圖示（說明放 tooltip，也是鍵盤焦點的說明）
    self.btnRefresh = self:button(body, "", W.onRefresh, self, nil, "reload", self.ch)
    self.btnRefresh:setTooltip(getText("IGUI_MSH_Manager_Refresh"))
    self.btnSlots = self:button(body, getText("IGUI_MSH_Manager_Slots"), W.onSlots, self, nil, "coins")
    self.btnIndoor = self:button(body, getText("IGUI_MSH_Manager_Indoor"), W.onIndoor, self, nil, "house")
    self.btnCreate = self:button(body, getText("IGUI_MSH_Manager_Create"), W.onCreate, self, "primary", "plus")
    self.btnAdmin = self:button(body, getText("IGUI_MSH_Manager_Admin"), W.onAdmin, self, nil, "settings")

    local c = self.theme.colors
    self.list = UI.VirtualList.new({ x = 0, y = 0, width = 200, height = 200, rowHeight = self.rowH, padding = MW.LIST_PAD,
        createCell = function(l)
            local cell = V.Cell:new(0, 0, 0, 0)
            cell.background = false
            cell.list, cell.mw = l, self
            return cell
        end,
        bindCell = function(_, cell, row, index) self:bindCell(cell, row, index) end,
        unbindCell = function(_, cell) cell.row, cell.tooltip = nil, nil end,
        onSelect = function(_, row) if row then self:pick(row.claimId) end end,
        onHighlight = function(_, row) if row and not self.narrow then self:pick(row.claimId) end end,
        colors = { thumb = c.textMuted, thumbHover = c.text, track = c.hover } })
    self.list:initialise()
    body:addChild(self.list)
    self.list:setVisible(false)
    -- 清單底下：在地面顯示範圍（總開關＋五類 chip＋整片顯示；關窗照畫；Ranges.lua，使用者 2026-10-11、10-12、10-16）
    self.rangesBox = UI.Checkbox.new({ x = 0, y = 0, label = getText("IGUI_MSH_Manager_ShowRanges"),
        tooltip = getText("IGUI_MSH_Manager_ShowRanges_tooltip"), checked = MSH.Ranges ~= nil and MSH.Ranges.isOn(),
        theme = self.theme, target = self, onChange = W.onRanges })
    body:addChild(self.rangesBox)
    self.rangesBox:setVisible(false)
    self.rangesChrome = self.rangesBox.width - measure(self.rangesBox.label)   -- 開關本體＋間距
    -- 每類一顆 chip，圖示是原版純白貼圖（media/ui/whitebar.png，12x40 全白）染成那類在地面的顏色（框架 rev 17 iconColor）
    self.rangeChips = {}
    if MSH.Ranges ~= nil then
        local tex = UI.CAPABILITIES.buttonIconColor == true and getTexture("media/ui/whitebar.png") or nil
        for _, kind in ipairs(MSH.Ranges.KINDS) do
            local b = self:button(body, getText("IGUI_MSH_Ranges_" .. kind), W.onRangeKind, self, "chip", tex)
            b.internal = kind
            if tex ~= nil then b:setIconColor(MSH.Ranges.SWATCHES[kind]) end
            self.rangeChips[#self.rangeChips + 1] = b
        end
    end
    -- chip 下一列：整片顯示（關著只畫外緣；使用者 2026-10-16）
    self.fillBox = UI.Checkbox.new({ x = 0, y = 0, label = getText("IGUI_MSH_Manager_RangesFill"),
        tooltip = getText("IGUI_MSH_Manager_RangesFill_tooltip"), checked = MSH.Ranges ~= nil and MSH.Ranges.isFill(),
        theme = self.theme, target = self, onChange = W.onRangesFill })
    body:addChild(self.fillBox)
    self.fillBox:setVisible(false)
    self.fillChrome = self.fillBox.width - measure(self.fillBox.label)
    self.btnCreateEmpty = self:button(body, getText("IGUI_MSH_Manager_Create"), W.onCreate, self, "primary", "plus")

    self.btnBack = self:button(body, getText("IGUI_MSH_Manager_Back"), W.onBack, self, nil, "chevronLeft")
    self.btnRename = self:button(body, getText("IGUI_MSH_Manager_Rename"), W.onRename, self)
    self.btnStorage = self:button(body, getText("IGUI_MSH_Storage_Open"), W.onStorage, self, nil, "search")
    self.tabs = UI.Tabs.new({ x = 0, y = 0, height = self.ch, theme = self.theme, target = self, onSelect = W.onTab,
        selected = "overview", items = {
            { id = "overview", label = getText("IGUI_MSH_Manager_TabOverview") },
            { id = "share", label = getText("IGUI_MSH_Manager_TabShare") },
            { id = "land", label = getText("IGUI_MSH_Manager_TabLand") } } })
    body:addChild(self.tabs)
    self.scroll = UI.ScrollPanel.new({ x = 0, y = 0, width = 200, height = 200, theme = self.theme })
    body:addChild(self.scroll)
    self.lines = self:newLines(self.scroll)
    self.btnDetails = self:button(self.scroll, getText("IGUI_MSH_Manager_Details"), W.onDetails, self, "ghost")
    self.btnRedraw = self:button(self.scroll, "", W.onRedraw, self, nil, nil, 1)     -- 明示寬度：倒數不改寬
    self.btnUpgrade = self:button(self.scroll, getText("IGUI_MSH_Manager_Upgrade"), W.onUpgrade, self)
    self.btnSpawnFix = self:button(self.scroll, getText("IGUI_MSH_Manager_SpawnFix"), W.onSpawnFix, self, "primary", nil, nil)
    self.btnRelease = self:button(self.scroll, getText("IGUI_MSH_Manager_Release"), W.onRelease, self, "danger")
    self.btnLeave = self:button(self.scroll, getText("IGUI_MSH_Manager_Leave"), W.onLeave, self, "danger")
    self.btnRespawnSet = self:button(self.scroll, getText("IGUI_MSH_Manager_RespawnSet"), W.onRespawnSet, self)
    self.btnRespawnClear = self:button(self.scroll, getText("IGUI_MSH_Manager_RespawnClear"), W.onRespawnClear, self)
    self.idleHover = V.Hover:new(0, 0, 1, 1)
    self.idleHover.background = false
    self.idleHover:initialise()
    self.scroll:addChild(self.idleHover)
    self.idleHover:setVisible(false)
    self.btnInsure = self:button(self.scroll, getText("IGUI_MSH_Manager_Insure"), W.onInsure, self, nil, "coins")
    self.btnInsureCheck = self:button(self.scroll, getText("IGUI_MSH_Slots_CheckOrder"), W.onInsureCheck, self, "primary")
    self.ins = MW.insurePayer(self)
    self.overviewWidgets = { self.btnDetails, self.btnRedraw, self.btnUpgrade, self.btnSpawnFix, self.btnRelease, self.btnLeave,
        self.btnRespawnSet, self.btnRespawnClear, self.idleHover, self.btnInsure, self.btnInsureCheck }
    self.share = MSH.SharingPage.new(self, self.scroll)
    -- Esc／手把 B：分享頁有選取時先清掉選取（使用者 2026-10-20 核准批量修改），沒有才照框架的預設（收焦點框、關窗）
    win.onEscape = function() return self.tab == "share" and self.share:clearPicks() end

    self.btnQuery = self:button(body, getText("IGUI_MSH_Manager_QueryResult"), W.onQuery, self, "primary")
    self.btnDismiss = self:button(body, getText("IGUI_MSH_Manager_Dismiss"), W.onDismiss, self)
    self.hideable = { self.list, self.rangesBox, self.fillBox, self.btnCreateEmpty, self.btnBack, self.btnRename, self.tabs,
        self.scroll, self.btnQuery, self.btnDismiss, self.btnRefresh, self.btnSlots, self.btnIndoor, self.btnCreate, self.btnAdmin,
        self.btnStorage }
    for _, b in ipairs(self.rangeChips) do self.hideable[#self.hideable + 1] = b end

    -- 窄版門檻：詳細欄放不下最長的標籤加一個典型值（以目前字型量測，§10.3 Narrow）
    local lw = 0
    for _, k in ipairs(LABELS) do lw = math.max(lw, measure(getText("IGUI_MSH_Manager_Label_" .. k))) end
    self.labelW = lw
    self.needW = lw + MW.GAP * 2 + measure(getText("IGUI_MSH_Manager_ShapeValue", "00000", "00000", "00", "00", "0000", "4"))
        + 12 + MW.PAD
    self.ready = true
end

-- ===== 清單 =====
function W:bindCell(cell, row, index)
    cell.row, cell.index = row, index
    local w = cell.width - 16
    local title = row.title or ""
    cell.title = self:fit(title, w)
    cell.tooltip = cell.title ~= title and title or nil
    local top = MW.statusCodes(row)
    local text = MW.statusText(top)
    if row.actorRole == "member" then
        text = getText("IGUI_MSH_Manager_RowMember", text, MSH.SharingPage.bitsText(row.bits or 0))
    else
        local slot = MW.slotText(row.slot, row.deedTier)
        if slot then text = getText("IGUI_MSH_Manager_RowSlot", text, slot) end
    end
    local ok = top == "PROTECTED"
    cell.icon, cell.token = ok and "check" or "warning", ok and "textMuted" or "warning"
    cell.sub = self:fit(text, w - self.iconW)
end

-- 自己的房子用哪種名額（list 的 slot，使用者 2026-10-15：同名的房子要分得出來）；不認得或沒有回 nil
function MW.slotText(slot, tier)
    if slot == "legacy" then return getText("IGUI_MSH_Manager_SourceLegacy") end
    if slot == "free" then return getText("IGUI_MSH_Manager_SlotFree", tier or "-") end
    if slot == "paid" then return getText("IGUI_MSH_Manager_SlotPaid", tier or "-") end
    return nil
end

function W:fillList()
    local claims = MSH.Client.claims
    local rows = claims[self.area] or {}
    self.list:setItems(rows)
    local idx = nil
    for i, r in ipairs(rows) do
        if r.claimId == self.selectedId then idx = i end
    end
    self.list:setSelectedIndex(idx)
    self.areaTabs:setItemLabel("mine", getText("IGUI_MSH_Manager_AreaMine", #claims.mine))
    self.areaTabs:setItemLabel("shared", getText("IGUI_MSH_Manager_AreaShared", #claims.shared))
end

function W:refresh()
    if MSH.Client.claims.at == nil then self.listState = "loading" end
    MSH.Client.refreshList(function(res) self:onList(res) end)
end

-- 清單成功由 claims 事件處理（onClaims）；這裡只管失敗：沒有快取＝error 畫面，有快取＝照舊顯示、底部寫原因
function W:onList(res)
    if res.ok then return end
    if MSH.Client.claims.at == nil then
        self.listState, self.listCode = "error", res.code
        self:layout()
    else
        local reason, action = MSH.Client.codeText(res.code)
        self:say(action and (reason .. " " .. action) or reason, "errorText")
    end
end

-- 指定要選的那間（建立成功後 CreatePanel 呼叫 open{ claimId }）：清單裡出現才選
function W:applyWant()
    local id = self.wantId
    local row = id and MSH.Client.claims.byId[id]
    if row == nil then return end
    self.wantId = nil
    self.area = row.actorRole == "owner" and "mine" or "shared"
    self.areaTabs:setSelected(self.area, true)
    self.selectedId = nil
    self:select(id, self.wantTab)
    self.wantTab = nil
end

function W:onClaims()
    if MSH.Client.claims.at == nil then
        self.listState, self.listCode = "error", MSH.CODE.IDENTITY_UNVERIFIED
    else
        self.listState, self.listCode = "ready", nil
    end
    self:applyWant()
    local sel = self.selectedId
    if sel ~= nil then
        local row = MSH.Client.claims.byId[sel]
        if row == nil or (self.detail and row.actorRole ~= self.detail.actorRole) then
            self:clearSelection()
        elseif self.detail and row.revision ~= self.detail.revision and self.busy == nil then
            self:loadDetail()
        end
    end
    self:fillList()
    self:autoSelect()
    self:layout()
end

-- 寬版沒有選取時選該區第一間
function W:autoSelect()
    if self.selectedId ~= nil or self.narrow then return end
    local rows = MSH.Client.claims[self.area] or {}
    if rows[1] == nil then return end
    self:select(rows[1].claimId)
    self.showDetail = false   -- 自動選的不算使用者點選：窄版仍停在清單
end

function W:clearSelection()
    self.selectedId, self.detail, self.detailState, self.detailRid = nil, nil, nil, nil
    self.redrawDeadline, self.redrawsLeft, self.idleDeadline, self.insuredUntil = nil, nil, nil, nil
    self.showDetail = false
end

function W:select(id, tab)
    if id == self.selectedId then
        if self.narrow and not self.showDetail then
            self.showDetail = true
            self:layout()
        end
        return
    end
    self.selectedId, self.detail, self.detailState = id, nil, nil
    self.tab = tab or "overview"
    self.expanded, self.showDetail = false, true
    self.scroll:setYScroll(0)
    self:fillList()
    self:loadDetail()
    self:layout()
end

-- 使用者在清單換選別間：底列上一個動作的結果講的是前一間，清掉
function W:pick(id)
    if id ~= self.selectedId then self:clearResult() end
    self:select(id)
end

-- ===== 詳情 =====
function W:loadDetail()
    local id = self.selectedId
    if id == nil then return end
    if not (self.detail and self.detail.claimId == id) then self.detailState = "loading" end
    local rid
    rid = MSH.Client.send("detail", { claimId = id }, function(res) self:onDetail(id, rid, res) end)
    self.detailRid = rid
end

function W:onDetail(id, rid, res)
    if id ~= self.selectedId or rid ~= self.detailRid then return end   -- 換選了或有更新的請求
    self.detailRid = nil
    if res.ok then
        self.detail, self.detailState = res, "ready"
        local left = res.actions and res.actions.redrawRemainingMs or 0
        self.redrawDeadline = (MSH.isFinite(left) and left > 0) and getTimestampMs() + left or nil
        self.redrawsLeft = res.actions and res.actions.redrawsLeft or nil
        self.redrawShown = nil
        -- 閒置收回：伺服器給的是剩餘毫秒，從收到回覆時起算（同重新框選）
        local ik = type(res.idle) == "table" and res.idle or nil
        local now = getTimestampMs()
        local rem, ins = ik and ik.remainingMs, ik and ik.insuredMs
        self.idleDeadline = MSH.isFinite(rem) and now + math.max(0, rem) or nil
        self.insuredUntil = (MSH.isFinite(ins) and ins > 0) and now + ins or nil
        self.idleShown = nil
    elseif res.code == "NOT_FOUND" then
        self:clearSelection()
        MSH.Client.refreshList()
    else
        self.detailState, self.detailCode = "error", res.code
    end
    self:layout()
end

function W:redrawLeft()
    return self.redrawDeadline and math.max(0, self.redrawDeadline - getTimestampMs()) or 0
end

-- ===== 送出（一次一筆；送出後 disable 到伺服器結果，§10.3）=====
-- okText：成功訊息；onOk(res)：成功時呼叫，回傳字串會取代 okText
function W:mutate(command, args, okText, onOk)
    if self.busy ~= nil then return false end
    self.busyCommand, self.okText, self.onOk = command, okText, onOk
    self.busy = MSH.Client.send(command, args, function(res) self:onMutation(res) end, { mutation = true })
    if self.busy == nil then return false end
    self:say(getText("IGUI_MSH_Manager_Waiting"), "textMuted")
    return true
end

function W:finishBusy()
    self.busy, self.pendingRid, self.busyCommand, self.okText, self.onOk = nil, nil, nil, nil, nil
end

function W:reload()
    MSH.Client.refreshList()
    self:loadDetail()
end

function W:onMutation(res)
    if res.requestId ~= self.busy then return end
    if res.code == "NO_REPLY" then
        if res.pending and not res.expired then
            -- result-pending：〔查詢結果〕用同一 requestId 重送；〔關閉〕只關這段提示，不取消伺服器上的動作
            self.pendingRid = res.requestId
            self:say(getText("IGUI_MSH_Manager_Pending"), "warning")
            return
        end
        -- 伺服器結果快取過期：不解讀為失敗，重抓清單與詳情、以伺服器現況為準（§10.4 result-pending）
        self:finishBusy()
        self:say(getText("IGUI_MSH_Manager_Expired"), "warning")
        self:reload()
        return
    end
    local command, okText, onOk = self.busyCommand, self.okText, self.onOk
    self:finishBusy()
    if res.ok then
        local text = onOk and onOk(res) or okText
        if command == "release" or (command == "leave" and not res.viaFaction) then self:clearSelection() end
        self:say(text, "text")
        self:reload()
    elseif res.code == "STALE_REVISION" then
        self:say(getText("IGUI_MSH_Manager_Stale"), "warning")
        self:loadDetail()
    else
        local reason, action = MSH.Client.codeText(res.code)
        self:say(action and (reason .. " " .. action) or reason, "errorText")
        -- 伺服器剛關掉重生：重抓詳情，〔設為重生點〕跟著停用
        if res.code == "NOT_FOUND" or res.code == "WRONG_LIFECYCLE" or res.code == "RESPAWN_DISABLED" then self:reload() end
    end
end

function W:say(text, token)
    self.msg, self.msgToken = text, token or "text"
    self:layout()
end

-- 底列是剛才那個動作的結果（例：「已放棄這間安全屋。」），重新開窗或換選別間就清掉，免得寫在別間底下
-- （2026-10-14 玩家回報：放棄原版接管的那間、原地用地契建新屋後，新屋底下還留著這句）。
-- 還在等結果的（送出中、結果待定、保險付款中或待查）保留：底列說明現在為什麼按鈕停用
function W:clearResult()
    if self.busy ~= nil or self.pendingRid ~= nil or self.ins.busy ~= nil or self.ins.order ~= nil then return end
    self.msg = nil
end

-- ===== 繪製（Body:prerender；不配置，倒數每秒換一次標題字串）=====
function W:prerender(body)
    if self.dirty then
        self.dirty = false
        self:layout()
    end
    if self.wellX then self.theme:fill(body, self.wellX, self.wellY, self.wellW, self.wellH, "well") end
    -- 分享對象的候選下拉在捲動區裡：開著就捲到看得見（輸入框靠近底部時會被裁掉；下拉出現後捲動區下一幀才量到新的
    --   內容高、setYScroll 會先被夾住，所以每幀補；看得見時 scrollTo 不動）
    local ac = self.share.ac
    if ac:isOpen() then self.scroll:scrollTo(ac.list) end
    -- 〔設為重生點〕照玩家走進、走出範圍即時換可用與原因
    if self.btnRespawnSet:getIsVisible() and self.detail and MW.respawnBlock(self.detail) ~= self.respawnWhy then
        self.dirty = true
    end
    -- 閒置收回倒數：顯示的分鐘數變了才重排（最多每分鐘一次；≥ 1 天時字串每小時才變）
    local idl = self.idleDeadline
    if idl ~= nil and self.idleShown ~= nil and self.idleHover:getIsVisible() then
        local m = math.ceil((idl - getTimestampMs()) / 60000)
        if m < 0 then m = 0 end
        if m ~= self.idleShown then self.dirty = true end
    end
    local deadline = self.redrawDeadline
    if deadline == nil or not self.btnRedraw:getIsVisible() then return end
    local left = deadline - getTimestampMs()
    local sec = math.ceil(left / 1000)
    if sec == self.redrawShown then return end
    self.redrawShown = sec
    if left <= 0 then
        self.redrawDeadline = nil
        self.dirty = true
        return
    end
    self.btnRedraw:setTitle(MW.redrawTitle(left))
end

-- ===== 版面 =====
function W:layout()
    if not self.ready then return end
    local body, win = self.body, self.win
    local top = win:contentTop()
    body:setWidth(win.width)
    body:setHeight(win.height - top)
    local BW, BH = body.width, body.height
    local PAD, GAP, ch, fh = MW.PAD, MW.GAP, self.ch, self.fh
    local B = self.back
    B:clear()
    B:setWidth(BW)
    B:setHeight(BH)
    for _, el in ipairs(self.hideable) do el:setVisible(false) end
    self.wellX = nil

    -- 上列：左邊兩區分頁，右邊動作；放不下就把動作換到第二排，第二排也放不下（最小寬 300）就從左邊排、放不下再換行
    -- right 由右往左排：由左到右是〔建立安全屋〕〔名額〕〔室內檢查〕〔管理員〕〔重新整理〕（mgr-var1）。沒有安全屋時
    -- 空狀態的〔建立安全屋〕才是主按鈕，上列這顆退一般樣式（一個畫面只有一顆 primary）
    local claims = MSH.Client.claims
    self:place(self.areaTabs, PAD, PAD)
    local empty = self.listState == "ready" and #claims.mine + #claims.shared == 0
    self.btnCreate:setStyle(empty and "normal" or "primary")
    local right = { self.btnRefresh }
    if MSH.AdminPanel and MW.isAdmin() then right[#right + 1] = self.btnAdmin end
    if MSH.IndoorPanel then right[#right + 1] = self.btnIndoor end
    if MSH.SlotsWindow then right[#right + 1] = self.btnSlots end
    if MSH.CreatePanel then right[#right + 1] = self.btnCreate end
    local need = 0
    for _, b in ipairs(right) do need = need + b.width + GAP end
    local by = PAD
    if PAD + self.areaTabs.width + GAP + need > BW - PAD then by = PAD + ch + GAP end
    local mainTop
    if need - GAP > BW - PAD * 2 then
        local row = {}
        for i = #right, 1, -1 do row[#row + 1] = right[i] end   -- 由左到右的順序同靠右排時
        mainTop = self:flow(row, PAD, by, BW - PAD * 2) + PAD
    else
        local x = BW - PAD
        for _, b in ipairs(right) do
            x = x - b.width
            self:place(b, x, by)
            x = x - GAP
        end
        mainTop = by + ch + PAD
    end

    -- 頁尾：訊息最多兩行；結果待定時右邊〔查詢結果〕〔關閉〕
    local footH = math.max(ch, fh * 2)
    local footY = BH - PAD - footH
    local msgW = BW - PAD * 2
    if self.pendingRid then
        x = BW - PAD - self.btnDismiss.width
        self:place(self.btnDismiss, x, footY)
        x = x - GAP - self.btnQuery.width
        self:place(self.btnQuery, x, footY)
        msgW = x - GAP - PAD
    end
    if self.msg then
        local lines = self.UI.Text.wrap(self.msg, msgW, UIFont.Small)
        for i = 1, math.min(2, #lines) do B:add(lines[i], PAD, footY + (i - 1) * fh, self.msgToken) end
    end
    local mainH = footY - GAP - mainTop

    if empty then
        if self:layoutEmpty(PAD, mainTop, BW - PAD * 2, mainTop + mainH) then return self:layout() end
        return
    end

    local listW = math.max(160, math.min(300, math.floor(BW * 0.34)))
    local dx, dw = PAD * 2 + listW, BW - PAD * 3 - listW
    self.narrow = dw < self.needW
    local showList, showDetail = true, true
    if self.narrow then
        listW, dx, dw = BW - PAD * 2, PAD, BW - PAD * 2
        showDetail = self.showDetail == true and self.selectedId ~= nil
        showList = not showDetail
    end
    if showList and self:layoutList(PAD, mainTop, listW, mainH) then return self:layout() end
    if showDetail and self:layoutDetail(dx, mainTop, dw, mainH) then return self:layout() end
end

-- 在地面顯示範圍：總開關一列，底下五類 chip（放不下換行），再下一列整片顯示。總開關關著時 chip 與整片顯示停用；伺服器
-- 沒開放的那類停用、滑鼠提示寫原因。place＝false 只量高度。回傳整塊高度
function W:layoutRanges(x, y, w, place)
    local R, GAP = MSH.Ranges, MW.GAP
    local box = self.rangesBox
    box:setChecked(R.isOn(), true)
    local label = self:fit(getText("IGUI_MSH_Manager_ShowRanges"), w - self.rangesChrome)
    box:setLabel(label)
    box:setWidth(self.rangesChrome + measure(label))
    if place then self:place(box, x, y) end
    local on, cx, cy = R.isOn(), x, y + box.height + GAP
    for _, b in ipairs(self.rangeChips) do
        local kind = b.internal
        local allowed = R.allowed(kind)
        b:setActive(allowed and R.kindOn(kind))
        b:setEnabled(on and allowed)
        b:setTooltip(getText(allowed and "IGUI_MSH_Ranges_" .. kind .. "_tooltip" or "IGUI_MSH_Ranges_NotAllowed"))
        if cx > x and cx + b.width > x + w then cx, cy = x, cy + self.ch + GAP end
        if place then self:place(b, cx, cy) end
        cx = cx + b.width + GAP
    end
    if #self.rangeChips == 0 then return box.height end
    local fill = self.fillBox
    fill:setChecked(R.isFill(), true)
    local fillLabel = self:fit(getText("IGUI_MSH_Manager_RangesFill"), w - self.fillChrome)
    fill:setLabel(fillLabel)
    fill:setWidth(self.fillChrome + measure(fillLabel))
    fill:setEnabled(on)
    cy = cy + self.ch + GAP
    if place then self:place(fill, x, cy) end
    return cy + fill.height - y
end

-- 視窗不夠高、左欄或分享頁選了人之後的表單放不下時：最小高度提高到放得下為止並長高 px（不超過螢幕，貼著底就往上移），
-- 回 true＝長高了、要重排。字型大、譯文長、欄窄時「在地面顯示範圍」那塊會多換幾行；最小高度只升不降（使用者 2026-10-12
-- 問這塊會不會被擠掉）
function W:grow(px)
    local win = self.win
    local sh = getCore():getScreenHeight()
    local want = math.min(win.height + px, sh)
    if want <= win.height then return false end
    win.minHeight = math.max(win.minHeight, want)
    if win:getY() + want > sh then win:setY(math.max(0, sh - want)) end
    win:setHeight(want)
    return true
end

-- 左欄：上面是安全屋清單（VirtualList，列高固定、多了就捲），底下是「在地面顯示範圍」那塊。那塊先量高度、固定在底下，
-- 安全屋再多也不會把它擠出去；清單至少留兩列，留不到就把視窗長高（W:grow）。回 true＝長高了、要重排
function W:layoutList(x, y, w, h)
    local B, GAP = self.back, MW.GAP
    -- 欄窄時截字、滑鼠提示有全文；全域開關，ESC 選項頁改的也照這裡顯示
    if MSH.Ranges ~= nil then
        MSH.Ranges.readAllow()
        h = h - self:layoutRanges(x, y, w, false) - GAP
        local short = self.rowH * 2 + MW.LIST_PAD * 2 - h
        if short > 0 and self:grow(short) then return true end
        h = math.max(0, h)   -- 長到螢幕高還放不下（小螢幕配很大的字）：清單收到 0，不給負的高度
        self:layoutRanges(x, y + h + GAP, w, true)
    end
    self.wellX, self.wellY, self.wellW, self.wellH = x, y, w, h
    local rows = MSH.Client.claims[self.area] or {}
    if self.listState == "loading" then
        B:add(getText("IGUI_MSH_Manager_Loading"), x + GAP, y + GAP, "textMuted")
    elseif self.listState == "error" then
        local reason, action = MSH.Client.codeText(self.listCode)
        local ny = self:addWrapped(B, reason, x + GAP, y + GAP, w - GAP * 2, "errorText")
        if action then self:addWrapped(B, action, x + GAP, ny, w - GAP * 2, "textMuted") end
    elseif #rows == 0 then
        self:addWrapped(B, getText("IGUI_MSH_Manager_AreaEmpty_" .. self.area), x + GAP, y + GAP, w - GAP * 2, "textMuted")
    else
        self:place(self.list, x, y)
        if self.list.width ~= w or self.list.height ~= h then self.list:resize(w, h) end
    end
end

-- 沒有任何安全屋：地契說明＋〔建立安全屋〕（§10.2），底下「在地面顯示範圍」；bottom＝頁尾上緣，放不下就長高（回 true）
function W:layoutEmpty(x, y, w, bottom)
    local B, GAP = self.back, MW.GAP
    y = self:addWrapped(B, getText("IGUI_MSH_Manager_EmptyTitle"), x, y, w, "text", UIFont.Medium) + GAP
    local free = MSH.Settings.get().createMode == MSH.Settings.CREATE.FREE
    y = self:addWrapped(B, getText(free and "IGUI_MSH_Manager_EmptyFree" or "IGUI_MSH_Manager_EmptyDeed"), x, y, w,
        "textMuted") + GAP * 2
    if MSH.CreatePanel then
        self.btnCreateEmpty:setEnabled(self.busy == nil)
        self:place(self.btnCreateEmpty, x, y)
        y = y + self.ch + GAP * 3
    end
    -- 沒有自己的安全屋也看得到同陣營的、其他玩家的（伺服器開放時）
    if MSH.Ranges ~= nil then
        MSH.Ranges.readAllow()
        local rw = math.min(w, 420)
        local short = y + self:layoutRanges(x, y, rw, false) - bottom
        if short > 0 and self:grow(short) then return true end
        self:layoutRanges(x, y, rw, true)
    end
end

function W:layoutDetail(dx, y, dw, h)
    local B, GAP, ch = self.back, MW.GAP, self.ch
    local bottom = y + h
    if self.narrow then
        self:place(self.btnBack, dx, y)
        y = y + ch + GAP
    end
    local d = self.detail
    if self.selectedId == nil then
        B:add(getText("IGUI_MSH_Manager_PickOne"), dx, y, "textMuted")
        return
    end
    if d == nil then
        if self.detailState == "error" then
            local reason, action = MSH.Client.codeText(self.detailCode)
            local ny = self:addWrapped(B, reason, dx, y, dw, "errorText")
            if action then self:addWrapped(B, action, dx, ny, dw, "textMuted") end
        else
            B:add(getText("IGUI_MSH_Manager_Loading"), dx, y, "textMuted")
        end
        return
    end
    -- 標題：Text.wrap 換行、不截（§10.3）；右上〔搜尋物品〕（使用者 2026-10-20）與屋主的〔重新命名〕，標題放不下
    -- TITLE_MIN 時兩顆換到標題下一行（設計稿 temp/plan-storage-1020）
    local a = d.actions or {}
    local btns = {}
    if MW.canSearch(d) then
        self.btnStorage:setEnabled(true)
        btns[#btns + 1] = self.btnStorage
    end
    if a.canRename then
        self.btnRename:setEnabled(self.busy == nil)
        btns[#btns + 1] = self.btnRename
    end
    local bw = 0
    for _, b in ipairs(btns) do bw = bw + b.width + GAP end
    local inline = dw - bw >= self.fhM * MW.TITLE_MIN
    local ny = self:addWrapped(B, d.title or "", dx, y, inline and dw - bw or dw, "text", UIFont.Medium)
    local by = y
    if not inline and #btns > 0 then by = ny + GAP end
    local bx = dx + dw
    for i = #btns, 1, -1 do
        bx = bx - btns[i].width
        self:place(btns[i], bx, by)
        bx = bx - GAP
    end
    y = math.max(ny, #btns > 0 and by + ch or ny) + GAP
    -- 分頁：分享給我的只有概覽；帶 MANAGE 或 INVITE 多「成員與分享」；土地規則只給屋主（§10.3 第一點）
    local owner = d.actorRole == "owner"
    local canShare = MSH.SharingPage.canAdd(d)
    self.tabs:setItemVisible("share", canShare)
    self.tabs:setItemVisible("land", owner)
    if (self.tab == "share" and not canShare) or (self.tab == "land" and not owner) then self.tab = "overview" end
    self.tabs:setSelected(self.tab, true)
    self:place(self.tabs, dx, y)
    y = y + ch + GAP
    self:place(self.scroll, dx, y)
    self.scroll:setWidth(dw)
    self.scroll:setHeight(math.max(ch, bottom - y))
    local cw = self.scroll:contentWidth()
    for _, el in ipairs(self.overviewWidgets) do el:setVisible(false) end
    self.lines:clear()
    local endY
    if self.tab == "share" then
        -- 同一頁重排不先收起（Page:layout 自己管每個元件的顯示）：收起會讓正在打字的輸入框失焦
        self.lines:setVisible(false)
        endY = self.share:layout(d, 0, 0, cw)
        -- 選了人、名單收短了表單還放不下（字大、譯文長）：視窗長高到放得下，同左欄的 W:grow（回 true＝要重排）
        if self.share.short > 0 and self:grow(self.share.short) then return true end
    else
        self.share:hide()
        self:place(self.lines, 0, 0)
        endY = self.tab == "land" and self:layoutLand(d, cw) or self:layoutOverview(d, cw)
        self.lines:setWidth(cw)
        self.lines:setHeight(endY + MW.PAD)
    end
end

-- 一列「標籤　值」：值換行不截。選用 token、x0（標籤左緣；兩欄的右欄、卡片裡用），vx＝值的左緣
function W:infoRow(L, labelKey, value, y, vx, vw, ...)
    local token, x0 = ...
    x0 = x0 or 0
    L:add(self:fit(getText("IGUI_MSH_Manager_Label_" .. labelKey), vx - x0 - MW.GAP), x0, y, "textMuted")
    return self:addWrapped(L, value, vx, y, vw, token or "text") + 4
end

-- 一列「標籤　值」＋這一列的按鈕靠右（mgr-var1）。值留不到 6 個字高的寬時按鈕換到下一行靠右；按鈕一行也排不下
-- （最小寬 300）就從左邊換行排。回傳這一列的底
function W:actionRow(L, labelKey, value, token, btns, y, vx, cw)
    local GAP, ch = MW.GAP, self.ch
    local bw = 0
    for i = 1, #btns do bw = bw + btns[i].width + GAP end
    if #btns == 0 then return self:infoRow(L, labelKey, value, y, vx, cw - vx, token) end
    local inline = cw - vx - bw >= self.fh * 6
    local dy = math.floor((ch - self.fh) / 2)
    local ny = self:infoRow(L, labelKey, value, y + dy, vx, inline and cw - vx - bw or cw - vx, token)
    local by = inline and y or ny
    if bw - GAP > cw then return self:flow(btns, 0, by, cw) end
    local x = cw
    for i = #btns, 1, -1 do
        x = x - btns[i].width
        self:place(btns[i], x, by)
        x = x - GAP
    end
    return math.max(ny, by + ch)
end

function W:dateText(ms) return MSH.SlotsWindow.dateText(self.UI, ms) end

-- 概覽（mgr-var1，使用者 2026-12-12 核准）：最上面狀態卡（狀態、一句說明、〔詳細〕；〔讓出出生點範圍〕也在卡裡）、
--   兩欄基本資料（欄寬不足退單欄）、閒置收回／重生點／範圍三列各帶自己的按鈕、分隔線下危險操作
function W:layoutOverview(d, cw)
    local L, GAP, PAD, ch, fh = self.lines, MW.GAP, MW.PAD, self.ch, self.fh
    local a = d.actions or {}
    local idle = self.busy == nil
    local vx = math.min(self.labelW + GAP * 2, math.floor(cw / 3))
    local vw = cw - vx
    local textDy = math.floor((ch - fh) / 2)
    local left = self:redrawLeft()
    local y = 0

    -- 狀態卡：已保護＝打勾＋文字（不用綠色）；其他＝警告圖示＋warning 色；下一步在下一行
    local top, rest = MW.statusCodes(d)
    local text, nextStep = MW.statusText(top)
    local ok = top == "PROTECTED"
    local iw = cw - PAD * 2
    local bd = self.btnDetails
    bd:setTitle(getText(self.expanded and "IGUI_MSH_Manager_HideDetails" or "IGUI_MSH_Manager_Details"))
    self:place(bd, cw - PAD - bd.width, PAD)
    L:add(self:fit(text, iw - bd.width - GAP - self.iconW), PAD, PAD + textDy, ok and "text" or "warning",
        ok and "check" or "warning")
    y = PAD + ch + 2
    if nextStep then y = self:addWrapped(L, nextStep, PAD, y, iw, "textMuted") + 2 end
    if self.expanded then
        for _, code in ipairs(rest) do
            local t, n = MW.statusText(code)
            L:add(self:fit(t, iw - self.iconW), PAD, y, "warning", "warning")
            y = y + fh + 2
            if n then y = self:addWrapped(L, n, PAD, y, iw, "textMuted") + 2 end
        end
        if (top == "REPAIR_PAUSED" or top == "QUARANTINED") then
            y = self:infoRow(L, "Number", tostring(d.claimId), y, PAD + vx, iw - vx, nil, PAD)
        end
        y = self:addWrapped(L, getText("IGUI_MSH_Manager_KnownLimits"), PAD, y, iw, "textMuted")
    end
    -- 壓到新角色出生點的保護區（伺服器 Claims C.spawnFixable，卡 #254）：提示；重新框選的時限內照常用〔重新框選〕
    -- （提示也指向它），過了才給〔讓出出生點範圍〕（不限時、只能縮；伺服器 C.redrawTarget 在時限內走一般重畫）
    if a.spawnFix then
        y = self:addWrapped(L, getText(left > 0 and "IGUI_MSH_Manager_SpawnWarnRedraw" or "IGUI_MSH_Manager_SpawnWarn"), PAD,
            y + GAP, iw, "warning", nil)
        if left <= 0 and MSH.CreatePanel then
            self.btnSpawnFix:setEnabled(idle)
            self:place(self.btnSpawnFix, PAD, y + GAP)
            y = y + GAP + ch
        end
    end
    y = y + PAD
    L:card(0, 0, cw, y)
    y = y + GAP * 2

    -- 基本資料：兩欄（左右各「標籤　值」，一列取兩邊較高的），每欄的值留不到 8 個字高的寬就退單欄
    local info = {}
    local function item(k, v, ...) info[#info + 1] = { k, v, (...) } end
    if d.actorRole == "owner" then
        item("Role", getText("IGUI_MSH_Manager_RoleOwner"))
    else
        item("Role", MSH.SharingPage.roleText(d.bits or 0))
        local o = type(d.roster) == "table" and d.roster[1] or nil
        if o and o.role == "owner" then item("Owner", o.user or "") end
    end
    local rects = d.rects
    if type(rects) == "table" and #rects > 0 then
        local b, area = MSH.Rect.bounds(rects), MSH.Rect.listArea(rects)
        item("Location", #rects > 1 and getText("IGUI_MSH_Manager_ShapeValue", b.x, b.y, b.w, b.h, area, #rects)
            or getText("IGUI_MSH_Manager_RectValue", b.x, b.y, b.w, b.h, area))
    end
    if d.source == SRC.DEED then
        item("Source", getText("IGUI_MSH_Manager_SourceDeed", d.deedTier or "-"))
    elseif d.source == SRC.LEGACY then
        item("Source", getText("IGUI_MSH_Manager_SourceLegacy"))
    else
        item("Source", getText("IGUI_MSH_Manager_SourceFree"))
    end
    local eco = type(d.economy) == "table" and d.economy or nil
    if eco and eco.paid then
        item("Slot", getText("IGUI_MSH_Manager_SlotPaid", eco.tier or "-"))
    elseif eco and d.source ~= SRC.LEGACY then
        item("Slot", getText("IGUI_MSH_Manager_SlotFree", eco.tier or "-"))
    end
    local created = self:dateText(d.createdAt)
    if created then item("Created", created) end
    local releaseAt = eco and self:dateText(eco.releaseAt)
    if releaseAt then item("ReleaseAt", releaseAt, "warning") end
    if type(d.grants) == "table" then
        -- 個人分享幾人；陣營分享有效時另寫陣營與人數（兩份名單可能重疊，不相加）
        local shares = getText("IGUI_MSH_Manager_SharesValue", #d.grants)
        if MSH.SharingPage.factionLive(d) then
            shares = shares .. getText("IGUI_MSH_Slots_PartSep") .. getText("IGUI_MSH_Share_FactionRow", d.factionShare.name or "",
                getText("IGUI_MSH_Manager_SharesValue", d.factionShare.members or 0))
        end
        item("Shares", shares)
    end
    local half = math.floor((cw - GAP * 3) / 2)
    -- 標籤欄照這張表自己的標籤量、不設 1/3 上限：上限會截掉 ES「Compartido con」（2026-12-12 實機）；放不下就退單欄
    local ilw = 0
    for _, it in ipairs(info) do ilw = math.max(ilw, measure(getText("IGUI_MSH_Manager_Label_" .. it[1]))) end
    local hvx = ilw + GAP * 2
    local cols = half - hvx >= fh * 8 and 2 or 1
    local x2 = half + GAP * 3
    for i = 1, #info, cols do
        local it = info[i]
        if cols == 2 then
            local ny = self:infoRow(L, it[1], it[2], y, hvx, half - hvx, it[3])
            local it2 = info[i + 1]
            if it2 then ny = math.max(ny, self:infoRow(L, it2[1], it2[2], y, x2 + hvx, half - hvx, it2[3], x2)) end
            y = ny
        else
            y = self:infoRow(L, it[1], it[2], y, vx, vw, it[3])
        end
    end
    y = y + GAP * 2

    -- 閒置收回：倒數或「照租約」等，右邊〔延長保留〕；滑鼠提示寫規則（使用者 2026-10-14）。保險要屋主、伺服器說現在能買
    -- （idle.insure）、Economy 客戶端能一次付多期；結果未知時只給〔查詢購買結果〕
    local ik = type(d.idle) == "table" and d.idle or nil
    local now = getTimestampMs()
    local idleLeft = self.idleDeadline and math.max(0, self.idleDeadline - now) or nil
    local itext, itoken = nil, nil
    if ik then itext, itoken = MW.idleText(ik, idleLeft) end
    local ib = {}
    local insure = ik and d.actorRole == "owner" and type(ik.insure) == "table" and MW.insureApi() and ik.insure or nil
    if insure then
        self.btnInsure:setEnabled(idle and MSH.SlotsWindow.canPurchase(self.ins))
        ib[#ib + 1] = self.btnInsure
    end
    if self.ins.order ~= nil and self.ins.claimId == d.claimId then
        self.btnInsureCheck:setEnabled(self.ins.busy == nil)
        ib[#ib + 1] = self.btnInsureCheck
    end
    if itext or #ib > 0 then
        local y0 = y
        y = self:actionRow(L, "Idle", itext or "", itoken, ib, y, vx, cw) + GAP
        if itext then
            local hv = self.idleHover
            local insured = self.insuredUntil and self.insuredUntil > now and self:dateText(self.insuredUntil) or nil
            hv.tooltip = MW.idleTip(ik, insured)
            hv:setWidth(#ib > 0 and ib[1]:getY() == y0 and ib[1]:getX() - GAP or cw)
            hv:setHeight(y - GAP - y0)
            self:place(hv, 0, y0)
            self.idleShown = idleLeft and math.ceil(idleLeft / 60000) or nil
        end
    end
    -- 重生點：自己的點在這間＝座標＋〔清除重生點〕；active 才顯示「未設定／在別間」＋〔設為重生點〕（不是 active 的
    -- 不能設；不能設時停用、下一行寫原因）
    local rs = type(d.respawn) == "table" and d.respawn or nil
    if rs and not (rs.here or d.lifecycle == LC.ACTIVE) then rs = nil end
    self.respawnWhy = nil
    if rs then
        local h = rs.here
        local rb
        if h then
            self.btnRespawnClear:setEnabled(idle)
            rb = self.btnRespawnClear
        else
            self.respawnWhy = MW.respawnBlock(d)
            self.btnRespawnSet:setEnabled(idle and self.respawnWhy == nil)
            rb = self.btnRespawnSet
        end
        local rtext = h and getText("IGUI_MSH_Manager_RespawnHere", tostring(h.x), tostring(h.y), tostring(h.z))
            or getText(rs.elsewhere and "IGUI_MSH_Manager_RespawnElsewhere" or "IGUI_MSH_Manager_RespawnNone")
        y = self:actionRow(L, "Respawn", rtext, nil, { rb }, y, vx, cw)
        if self.respawnWhy then y = self:addWrapped(L, getText(self.respawnWhy), 0, y + 2, cw, "textMuted") end
        y = y + GAP
    end
    -- 範圍：剩幾次重新框選＋〔重新框選 · 剩 m:ss〕（固定寬：以 0 取代數字量寬，§10.9）＋〔用地契升級〕（背包有比這間高、
    -- 而且啟用的地契才給，不看重新框選的時限與次數）
    local gb = {}
    if d.actorRole == "owner" and left > 0 and MSH.CreatePanel then
        local title = MW.redrawTitle(left)
        self.btnRedraw:setTitle(title)
        self.btnRedraw:setWidth(measure((string.gsub(title, "%d", "0"))) + 20)
        self.btnRedraw:setEnabled(idle)
        self.redrawShown = math.ceil(left / 1000)
        gb[#gb + 1] = self.btnRedraw
    end
    if d.actorRole == "owner" and d.lifecycle == LC.ACTIVE and MSH.CreatePanel
        and MSH.CreatePanel.upgradeTier(d.deedTier) ~= nil then
        self.btnUpgrade:setEnabled(idle)
        gb[#gb + 1] = self.btnUpgrade
    end
    if #gb > 0 then y = self:actionRow(L, "Range", MW.rangeText(left, self.redrawsLeft), nil, gb, y, vx, cw) + GAP end

    -- 危險操作：分隔線下，標籤在左、按鈕靠右。屋主放棄；成員離開
    local danger = nil
    if a.canRelease then
        danger = self.btnRelease
    elseif d.actorRole == "member" and a.canLeave then
        danger = self.btnLeave
    end
    if danger then
        y = y + GAP
        L:rule(0, y, cw)
        y = y + GAP * 2
        danger:setEnabled(idle)
        local label = getText("IGUI_MSH_Manager_Danger")
        if measure(label) + GAP + danger.width > cw then   -- 同列放不下：標籤一行、按鈕下一行靠右
            L:add(self:fit(label, cw), 0, y, "textMuted")
            y = y + fh + 4
        else
            L:add(label, 0, y + textDy, "textMuted")
        end
        self:place(danger, cw - danger.width, y)
        y = y + ch
    end
    return y
end

-- 土地規則（§10.3「土地規則」點）：新建與重新框選套用的間距、道路、資源點；legacy 與伺服器設定狀態
function W:layoutLand(d, cw)
    local L, GAP = self.lines, MW.GAP
    local cfg = MSH.Settings.get()
    local vx = math.min(self.labelW + GAP * 2, math.floor(cw / 3))
    local vw = cw - vx
    local y = self:addWrapped(L, getText("IGUI_MSH_Manager_LandIntro"), 0, 0, cw, "textMuted") + GAP
    y = self:infoRow(L, "Gap", getText("IGUI_MSH_Manager_GapValue", cfg.claimGap), y, vx, vw)
    y = self:infoRow(L, "FactionGap", cfg.factionClaimGap > 0 and getText("IGUI_MSH_Manager_FactionGapValue", cfg.factionClaimGap)
        or getText("IGUI_MSH_Manager_FactionGapTouch"), y, vx, vw)
    local roads = getText("IGUI_MSH_Manager_Off")
    if cfg.avoidRoads then
        local names = {}
        for _, k in ipairs(MSH.Settings.ROAD_KINDS) do
            if cfg.roadKinds[k] then names[#names + 1] = getText("IGUI_MSH_Manager_Road_" .. k) end
        end
        roads = getText("IGUI_MSH_Manager_RoadsValue", table.concat(names, getText("IGUI_MSH_Share_ListSep")), cfg.roadMargin)
    end
    y = self:infoRow(L, "Roads", roads, y, vx, vw)
    local res = getText("IGUI_MSH_Manager_Off")
    if cfg.avoidResources then
        res = getText(cfg.resourceRule == MSH.Settings.RULE.ROOMS and "IGUI_MSH_Manager_ResourcesRooms"
            or "IGUI_MSH_Manager_ResourcesMinimap")
    end
    y = self:infoRow(L, "Resources", res, y, vx, vw)
    y = self:infoRow(L, "Spawns", cfg.avoidSpawnPoints and getText("IGUI_MSH_Manager_SpawnsValue", cfg.spawnPointMargin)
        or getText("IGUI_MSH_Manager_Off"), y, vx, vw, nil)
    y = y + GAP
    if d.source == SRC.LEGACY then y = self:addWrapped(L, getText("IGUI_MSH_Manager_LegacyNote"), 0, y, cw, "textMuted") + GAP end
    if d.healthSummary == "SERVER_BLOCKED" then
        local t, n = MW.statusText("SERVER_BLOCKED")
        y = self:addWrapped(L, t, 0, y, cw, "warning")
        if n then y = self:addWrapped(L, n, 0, y, cw, "textMuted") end
    end
    return y
end

-- ===== 按鈕 =====
function W.onArea(self, id)
    self.area = id
    self:clearSelection()
    self:fillList()
    self:autoSelect()
    self:layout()
end

function W.onTab(self, id)
    self.tab = id
    self.scroll:setYScroll(0)
    self:layout()
end

function W.onRefresh(self)
    self:refresh()
    self:loadDetail()
end

-- 從管理視窗開建立面板（建立、重新框選）：先把管理視窗收起來，框選時不擋地面；建立面板關掉時開回來（CreatePanel.close），
-- 建立成功時開到新的那間（CreatePanel.succeed）。使用者 2026-10-12：「按下建立安全屋的時候，視窗應該先關閉換成調整安全屋的
-- 小視窗，等調整安全屋的視窗關閉後才恢復原來視窗」。建立面板沒開成（框架不合、建窗失敗）就馬上開回來：管理視窗不能就此消失
function MW.openCreate(opts)
    if MSH.CreatePanel == nil then return end
    local w = MW.instance
    if w ~= nil and w.win:getIsVisible() then w.win:close() end
    opts.fromManager = true
    if MSH.CreatePanel.open(opts) == nil and not MW.isOpen() then MW.open() end
end

function W.onCreate()
    MW.openCreate({ mode = "create" })
end

-- 從管理視窗開室內檢查（查站的那格）：同建立面板，先收起管理視窗，面板關掉時開回來（IndoorPanel.close）；沒開成就馬上開回來
function MW.openIndoor()
    if MSH.IndoorPanel == nil then return end
    local w = MW.instance
    if w ~= nil and w.win:getIsVisible() then w.win:close() end
    if MSH.IndoorPanel.open({ fromManager = true }) == nil and not MW.isOpen() then MW.open() end
end

function W.onIndoor()
    MW.openIndoor()
end

-- 〔搜尋物品〕（使用者 2026-10-20）：沙盒 StorageMode 不是「關閉」、這間 active（詳情只給屋主與成員）、框架有面板要的能力
function MW.canSearch(d)
    local SP = MSH.StoragePanel
    return SP ~= nil and d.lifecycle == MSH.LIFECYCLE.ACTIVE
        and MSH.Settings.storageMode() ~= MSH.Settings.STORAGE.OFF and SP.available()
end

-- 開物品搜尋：同室內檢查，先收起管理視窗，面板關掉時開回這間（StoragePanel.close）；沒開成就馬上開回來
function MW.openStorage()
    local w = MW.instance
    local d = w and w.detail
    if MSH.StoragePanel == nil or d == nil then return end
    if w.win:getIsVisible() then w.win:close() end
    if MSH.StoragePanel.open({ detail = d, fromManager = true }) == nil and not MW.isOpen() then
        MW.open({ claimId = d.claimId })
    end
end

function W.onStorage()
    MW.openStorage()
end

function W.onSlots()
    if MSH.SlotsWindow then MSH.SlotsWindow.open({}) end
end

function W.onAdmin()
    if MSH.AdminPanel then MSH.AdminPanel.open({}) end
end

function W.onBack(self)
    self.showDetail = false
    self:layout()
end

function W.onDetails(self)
    self.expanded = not self.expanded
    self:layout()
end

function W.onRanges(self, checked)
    if MSH.Ranges ~= nil then MSH.Ranges.setOn(checked) end
end

function W.onRangesFill(self, checked)
    if MSH.Ranges ~= nil then MSH.Ranges.setFill(checked) end
end

function W.onRangeKind(self, b)
    local R = MSH.Ranges
    if R ~= nil then R.setKind(b.internal, not R.kindOn(b.internal)) end
end

-- 開關（這裡、ESC 選項頁）或伺服器開放的類別變了：重排範圍那一塊
function MW.onRangesChanged()
    if MW.isOpen() then MW.instance.dirty = true end
end

-- 重新框選：建立面板 selecting，從這間現在的各塊開始改（標題、等級同舊屋由 CreatePanel 處理，§7.6）
function W.onRedraw(self)
    local d = self.detail
    if d == nil then return end
    MW.openCreate({ mode = "redraw", claimId = d.claimId, revision = d.revision, tier = d.deedTier,
        source = d.source, rects = d.rects })
end

-- 讓出出生點保護區：同重新框選，從現在的各塊開始，建立面板改寫讓出的說明（CreatePanel opts.spawnFix）
function W.onSpawnFix(self)
    local d = self.detail
    if d == nil then return end
    MW.openCreate({ mode = "redraw", claimId = d.claimId, revision = d.revision, tier = d.deedTier,
        source = d.source, rects = d.rects, spawnFix = true })
end

-- 用地契升級：建立面板的重新框選帶上最低的那張更高級地契，範圍從現在的各塊開始（不改範圍也能直接升級）
function W.onUpgrade(self)
    local d = self.detail
    local tier = d and MSH.CreatePanel and MSH.CreatePanel.upgradeTier(d.deedTier)
    if tier == nil then return end
    MW.openCreate({ mode = "redraw", claimId = d.claimId, revision = d.revision, tier = d.deedTier,
        source = d.source, rects = d.rects, deedType = MSH.deedType(tier) })
end

function W.onRename(self)
    local d = self.detail
    if d == nil or self.busy ~= nil then return end
    self.UI.Dialog.show(MSH.Client.windowOpts(self.UI, { title = getText("IGUI_MSH_Manager_Rename"),
        text = getText("IGUI_MSH_Manager_RenameText"),
        theme = self.theme, input = { text = d.title or "" }, confirmText = getText("IGUI_MSH_Manager_RenameOk"),
        cancelText = getText("UI_Cancel"),
        onResult = function(ok, input)
            if not ok then return end
            local title = MSH.cleanTitle(input)
            if title == nil then
                local reason, action = MSH.Client.codeText("BAD_TITLE")
                return self:say(action and (reason .. " " .. action) or reason, "errorText")
            end
            self:mutate("rename", { claimId = d.claimId, title = title, expectedRevision = d.revision },
                getText("IGUI_MSH_Manager_Renamed"))
        end }))
end

-- 放棄：danger 確認框，確認鈕「放棄安全屋」、另一顆「取消」；只限屋主（§10.3）
function W.onRelease(self)
    local d = self.detail
    if d == nil or self.busy ~= nil then return end
    -- 第一列寫清楚是哪一間：名稱可能重複或被清單截字（Astra 13）；左上角同概覽「位置」列
    local b = type(d.rects) == "table" and #d.rects > 0 and MSH.Rect.bounds(d.rects) or nil
    local parts = { getText("IGUI_MSH_Manager_ReleaseWhich", d.title or "", d.claimId, d.deedTier or "-", b and b.x or "-",
        b and b.y or "-") }
    for _, k in ipairs(MW.releaseKeys(d, self:redrawLeft())) do parts[#parts + 1] = getText(k) end
    self.UI.Dialog.show(MSH.Client.windowOpts(self.UI, { title = getText("IGUI_MSH_Manager_ReleaseTitle"),
        text = table.concat(parts, "\n"),
        theme = self.theme, danger = true, confirmText = getText("IGUI_MSH_Manager_ReleaseOk"),
        cancelText = getText("UI_Cancel"),
        onResult = function(ok)
            if ok then
                self:mutate("release", { claimId = d.claimId, expectedRevision = d.revision },
                    getText("IGUI_MSH_Manager_Released"))
            end
        end }))
end

function W.onLeave(self)
    local d = self.detail
    if d == nil or self.busy ~= nil then return end
    local text = getText("IGUI_MSH_Manager_LeaveText", d.title or "")
    -- leave 只刪自己的 grant（Sharing.lua Sh.leave）：還在分享陣營裡就照樣靠陣營進得來
    if MSH.SharingPage.factionLive(d) then
        text = text .. "\n" .. getText("IGUI_MSH_Share_FactionKeeps", d.factionShare.name or "")
    end
    self.UI.Dialog.show(MSH.Client.windowOpts(self.UI, { title = getText("IGUI_MSH_Manager_LeaveTitle"),
        text = text, theme = self.theme, danger = true,
        confirmText = getText("IGUI_MSH_Manager_LeaveOk"), cancelText = getText("UI_Cancel"),
        onResult = function(ok)
            if not ok then return end
            self:mutate("leave", { claimId = d.claimId }, getText("IGUI_MSH_Manager_Left"), function(res)
                if res.viaFaction then return getText("IGUI_MSH_Manager_LeftViaFaction") end
                return nil
            end)
        end }))
end

-- 重生點：設在這間（點＝伺服器看到你站的那一格；有別間的點就取代）、清除（沒有確認框：隨時能再設）
function W.onRespawnSet(self)
    local d = self.detail
    if d == nil or self.busy ~= nil then return end
    self:mutate("setRespawn", { claimId = d.claimId, expectedRevision = d.revision },
        getText("IGUI_MSH_Manager_RespawnSaved"))
end

function W.onRespawnClear(self)
    if self.detail == nil or self.busy ~= nil then return end
    self:mutate("clearRespawn", {}, getText("IGUI_MSH_Manager_RespawnCleared"))
end

-- 閒置保險（使用者 2026-10-14）：先問天數（1..maxDays），再確認天數、每日價格、合計與預計保留到哪天；確認後走名額視窗
-- 的付款流程（報價金額＝每日價格 × 天數才付；結果未知只查同一筆、不重送）。框架 Dialog 只有一個輸入框、打字時不能改內文，
-- 所以合計放在第二步
function W.onInsure(self)
    local d = self.detail
    local ik = d and type(d.idle) == "table" and d.idle or nil
    local ins = ik and type(ik.insure) == "table" and ik.insure or nil
    local E = MW.insureApi()
    if ins == nil or E == nil or type(ins.price) ~= "number" or self.busy ~= nil
        or not MSH.SlotsWindow.canPurchase(self.ins) then
        return
    end
    local maxDays = MSH.isInt(ins.maxDays) and ins.maxDays or 365   -- Economy RENTAL_PERIODS_MAX
    self.UI.Dialog.show(MSH.Client.windowOpts(self.UI, { title = getText("IGUI_MSH_Manager_InsureTitle"),
        text = getText("IGUI_MSH_Manager_InsureAsk", MSH.SlotsWindow.money(E, { amount = ins.price, currency = ins.currency }),
            maxDays, ins.tier),
        theme = self.theme, input = { text = "", onlyNumbers = true }, confirmText = getText("IGUI_MSH_Manager_InsureNext"),
        cancelText = getText("UI_Cancel"),
        onResult = function(ok, input) if ok then self:insureConfirm(d, ins, input, maxDays) end end }))
end

function W:insureConfirm(d, ins, input, maxDays)
    local days = MW.insureDays(input, maxDays)
    if days == nil then return self:say(getText("IGUI_MSH_Manager_InsureBadDays", maxDays), "errorText") end
    local SW, E = MSH.SlotsWindow, MW.insureApi()
    if E == nil then return end
    local now = getTimestampMs()
    local left = self.idleDeadline and math.max(0, self.idleDeadline - now) or 0
    local insured = self.insuredUntil and math.max(0, self.insuredUntil - now) or 0
    -- 保險商品每期 1 天（Economy.lua 的保險方案），一次付 days 期：報價要對上天數與期數才付（Astra 02）
    local total = { amount = ins.price * days, currency = ins.currency, days = 1, periods = days }
    local est = self:dateText(now + MW.insureEstimate(left, insured, d.idle.days, days)) or "-"
    self.UI.Dialog.show(MSH.Client.windowOpts(self.UI, { title = getText("IGUI_MSH_Manager_InsureTitle"),
        text = getText("IGUI_MSH_Manager_InsureConfirm", days, SW.money(E, { amount = ins.price, currency = ins.currency }),
            SW.money(E, total), est, ins.tier),
        theme = self.theme, confirmText = getText("IGUI_MSH_Slots_Pay"), cancelText = getText("UI_Cancel"),
        onResult = function(ok)
            local p = self.ins
            if not ok or not SW.canPurchase(p) then return end
            p.productId, p.claimId = ins.product, d.claimId
            SW.startQuote(p, ins.tier, "rental", 1, total, ins.lease, days)
        end }))
end

-- 結果未知：唯讀查同一筆訂單，查回最終結果才解除付款鎖
function W.onInsureCheck(self)
    MSH.SlotsWindow.onCheckOrder(self.ins)
end

-- 結果待定：同一 requestId 重送；伺服器 60 秒內回快取的原結果（Client.retry）
function W.onQuery(self)
    if self.pendingRid and MSH.Client.retry(self.pendingRid) then
        self:say(getText("IGUI_MSH_Manager_Waiting"), "textMuted")
    end
end

-- 只收掉提示、不取消伺服器上的動作；重抓清單與詳情
function W.onDismiss(self)
    MSH.Client.forget(self.pendingRid)
    self:finishBusy()
    self.msg = nil
    self:reload()
    self:layout()
end

function W:show(opts)
    local p = getSpecificPlayer(0)
    self.me = p and p:getUsername() or nil
    self:clearResult()
    if not self.added then
        self.added = true
        self.win:addToUIManager()
    else
        self.win:setVisible(true)
        self.win:bringToTop()
    end
    if opts.claimId ~= nil then
        self.wantId, self.wantTab = opts.claimId, opts.tab
    elseif opts.tab ~= nil and self.selectedId ~= nil then
        self.tab = opts.tab
    end
    if MSH.Client.claims.at ~= nil then self.listState = "ready" end
    self:fillList()
    self:applyWant()
    self:autoSelect()
    self:refresh()
    self:layout()
end

-- ===== 最小直角 fallback（框架缺或版本不合）：原版 ISPanel／ISButton，只列清單與狀態 =====
-- ISPanel:new ISPanel.lua:96；ISButton:new ISButton.lua:479；drawText ISUIElement.lua:1293
function MW.fallbackRows()
    local rows = {}
    local claims = MSH.Client.claims
    for _, list in ipairs({ claims.mine, claims.shared }) do
        for _, row in ipairs(list) do
            rows[#rows + 1] = getText("IGUI_MSH_Manager_FallbackRow", row.title or "", (MW.statusText((MW.statusCodes(row)))))
        end
    end
    return rows
end

function MW.renderFallback(panel)
    local fh = getTextManager():getFontHeight(UIFont.Small)
    local w = MSH.Client.WARNING
    panel:drawText(getText("IGUI_MSH_Manager_Title"), 10, 8, 1, 1, 1, 1, UIFont.Small)
    panel:drawText(getText("IGUI_MSH_Manager_NeedFramework"), 10, 12 + fh, w.r, w.g, w.b, 1, UIFont.Small)
    local rows = MW.fallbackLines or {}
    for i = 1, #rows do panel:drawText(rows[i], 10, 20 + fh * (i + 1), 0.8, 0.8, 0.8, 1, UIFont.Small) end
end

function MW.openFallback()
    local f = MW.fallback
    if f == nil then
        local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
        local w, h = math.min(460, math.floor(sw * 0.9)), math.min(340, math.floor(sh * 0.9))
        f = ISPanel:new(math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h)
        f.moveWithMouse = true
        f:initialise()
        f.render = MW.renderFallback
        local btn = ISButton:new(w - 90, h - 32, 80, 24, getText("UI_Close"), f, function(o) o:setVisible(false) end)
        btn:initialise()
        f:addChild(btn)
        f:addToUIManager()
        MW.fallback = f
    end
    MW.fallbackLines = MW.fallbackRows()
    f:setVisible(true)
    MSH.Client.refreshList()
    return f
end

-- ===== 入口 =====
-- opts = { claimId?, tab? }（tab：overview／share／land；契約 M3「跨模組開窗」）
function MW.open(opts)
    opts = opts or {}
    local UI = MSH.Client.ui(MW.CAPS)
    if UI == nil then
        MSH.log("manager window: MinidoracatUI rev " .. tostring(MinidoracatUI and MinidoracatUI.v1
            and MinidoracatUI.v1.API_REVISION) .. " lacks required capabilities; using fallback")
        return MW.openFallback()
    end
    local w = MW.instance
    if w == nil or w.UI ~= UI then
        w = W.new(UI)
        MW.instance = w
    end
    w:show(opts)
    return w
end

function MW.isOpen()
    local w = MW.instance
    return w ~= nil and w.win:getIsVisible()
end

-- MSH.Client 事件：清單更新（含伺服器推送 changed 之後的重抓）時重排；選中那間被改了就重抓詳情
function MW.onClaims()
    if MW.fallback and MW.fallback:getIsVisible() then MW.fallbackLines = MW.fallbackRows() end
    if MW.isOpen() then MW.instance:onClaims() end
end

function MW.onChanged(args)
    local w = MW.instance
    if MW.isOpen() and type(args) == "table" and args.claimId == w.selectedId and w.busy == nil then w:loadDetail() end
end

if first then
    MSH.Client.on("claims", "ManagerWindow", function() MSH.ManagerWindow.onClaims() end)
    MSH.Client.on("changed", "ManagerWindow", function(args) MSH.ManagerWindow.onChanged(args) end)
    MSH.Client.on("ranges", "ManagerWindow", function() MSH.ManagerWindow.onRangesChanged() end)
    -- 管理員改沙盒：〔搜尋物品〕（StorageMode 關閉）與分享頁的遠距拿取 chip（只在可遠距拿取時排出）跟著重排
    MSH.Client.on("sandbox", "ManagerWindow", function() MSH.ManagerWindow.onRangesChanged() end)
end
