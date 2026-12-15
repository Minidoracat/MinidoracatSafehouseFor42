-- MinidoracatSafehouse/CreatePanel.lua：建立面板（計畫 §10.4 狀態表、§7.2 框選、§7.6 重新框選、§1.1 第 3、11 點）。
-- 入口：MSH.CreatePanel.open(opts)；地契物品右鍵「使用地契」（OnFillInventoryObjectContextMenu）；管理視窗「建立安全屋」
--   與〔重新框選〕（ManagerWindow.openCreate：先收起管理視窗，這裡關窗時開回來、建立成功時開到新的那間）。
--   opts = { deedType?, mode = "create" | "redraw", claimId?, revision?, tier?, source?, rects?, playerNum?, fromManager? }
--   （source：重新框選時舊屋的來源，決定顯示的大小上限；rects：重新框選時從舊屋的各塊開始改；
--    playerNum：開窗的玩家，分割畫面次玩家不能建；fromManager：從管理視窗開的）
-- 狀態機（不碰畫面，scripts/harness/t_ui_create.lua 直接測）：
--   idle → selecting（一塊一塊加入或挖掉，Select.lua／Shape.lua）→ preview → confirm → submitting → 成功（開管理視窗）／
--   失敗（回 preview 顯示原因）；preview／confirm 的〔修改範圍〕回 selecting、範圍保留；
--   result-pending（10 秒沒結果；〔查詢結果〕＝同一 requestId 重送，伺服器回快取的原結果；快取過期改抓 list，
--   已有新屋就當成功，**過期不解讀為失敗**）；selecting／preview／confirm 時死亡或離線 → idle。
-- 畫面全部照伺服器結果：預檢與 enable／disable 都來自 server structured result code（§10.4 最後一段）；
--   本地只顯示等級、上限（沙盒，sandboxSync 後為最新）與伺服器 slots 查詢回的名額與閘門。
-- 畫面用 UI 框架（MinidoracatUIFor42 rev ≥ 16：window、controls、focus）；能力不合或建窗失敗退最小直角 fallback
--   （vanilla ISPanel／ISButton 一句「需要更新 Minidoracat UI 框架」），不報錯（AGENTS.md 鐵則）。
-- 檔案載入時不碰 ISPanel、框架或玩家（harness T.bootClient 會載入本檔）。

if not isClient() then return end

require "MinidoracatSafehouse/Contract"
require "MinidoracatSafehouse/Settings"
require "MinidoracatSafehouse/Client"
require "MinidoracatSafehouse/Select"
require "MinidoracatSafehouse/FloorTint"

local MSH = MinidoracatSafehouse
local first = MSH.CreatePanel == nil
local P = MSH.CreatePanel or {}
MSH.CreatePanel = P

local CODE = MSH.CODE
local SRC = MSH.SOURCE
local Sel = MSH.Select

P.IDLE, P.SELECTING, P.PREVIEW, P.CONFIRM = "idle", "selecting", "preview", "confirm"
P.SUBMITTING, P.PENDING, P.DONE = "submitting", "result-pending", "done"
-- 預檢伺服器每人 500 ms 一次、冷卻中直接丟不回覆（Claims.lua preview cooldownMs、Server.lua coolingDown）；
-- 上一筆回覆（或逾時）之後至少隔這麼久才送下一筆，免得被丟掉後空等 10 秒（從回覆算，同 Client.refreshSlots）
P.PREVIEW_GAP_MS = 600
-- 本地閘門碼（不是伺服器結果碼）：文字鍵 IGUI_MSH_Create_Reason_<碼>／IGUI_MSH_Create_Action_<碼>
P.LOCAL_CODES = { SPLIT = true, OFFLINE = true, NO_REPLY = true, UNCONFIRMED = true }

local function player()
    return getSpecificPlayer(0)   -- LuaManager.java:4180-4184；分割畫面次玩家不能建，只看 0 號
end

local function changed(m)
    if m.onChange ~= nil then m.onChange(m) end
end

-- ===== 狀態機 =====

-- 背包（含巢狀容器）持有的地契等級，由低到高（getFirstTypeRecurse ItemContainer.java:1599）；above＝只列比它高的
function P.heldTiers(p, above)
    local out = {}
    if p == nil then return out end
    local inv = p:getInventory()
    for n = (above or 0) + 1, MSH.MAX_TIER do
        if inv:getFirstTypeRecurse(MSH.deedType(n)) ~= nil then out[#out + 1] = n end
    end
    return out
end

-- 管理視窗的〔用地契升級〕：背包裡比 from 高、而且啟用的最低一級；免費模式不用地契，回 nil
function P.upgradeTier(from)
    local cfg = MSH.Settings.get()
    if cfg.createMode == MSH.Settings.CREATE.FREE then return nil end
    for _, n in ipairs(P.heldTiers(player(), from)) do
        if cfg.tiers[n].enabled then return n end
    end
    return nil
end

-- 這次會用掉一張地契、佔用新等級的名額：建立，或用地契升級（重新框選帶地契）
local function newTier(m)
    return m.mode == "create" or m.upgradeFrom ~= nil
end

-- 建立模式選地契：免費模式不帶地契（伺服器以 1 級計名額、帶了反而 BAD_DEED，Claims.checkDeed）；
-- 指定的地契還在背包就用它，否則用持有的最低級；都沒有＝NO_DEED 閘門
function P.pickDeed(m, want)
    local cfg = MSH.Settings.get()
    if cfg.createMode == MSH.Settings.CREATE.FREE then
        m.source, m.tier, m.deedType, m.held = SRC.FREE, 1, nil, {}
        return
    end
    m.source = SRC.DEED
    m.held = P.heldTiers(player(), m.upgradeFrom)
    local tier = MSH.tierOfDeed(want)
    local has = false
    for _, n in ipairs(m.held) do
        if n == tier then has = true end
    end
    if not has then tier = m.held[1] end
    m.tier = tier
    m.deedType = tier and MSH.deedType(tier) or nil
end

-- opts.fromManager：從管理視窗開的（ManagerWindow.openCreate 先把它收起來），關掉時開回來（P.close）
function P.newModel(opts, playerNum)
    opts = opts or {}
    local m = { phase = P.IDLE, playerNum = playerNum or 0, mode = opts.mode == "redraw" and "redraw" or "create",
        fromManager = opts.fromManager == true }
    if m.mode == "redraw" then
        -- 等級沿用舊屋、不經過背包（§7.6）；範圍從舊屋的各塊開始
        m.claimId, m.revision, m.tier = opts.claimId, opts.revision, opts.tier
        m.source = opts.source == SRC.FREE and SRC.FREE or SRC.DEED
        if type(opts.rects) == "table" and #opts.rects > 0 then m.initRects = MSH.Rect.copyList(opts.rects) end
        -- 讓出出生點保護區（管理視窗〔讓出出生點範圍〕）：換說明、不套等級大小上限（legacy 舊屋可能本來就超過）；
        -- 只能縮由伺服器 C.checkSpawnFix 判
        m.spawnFix = opts.spawnFix == true
        -- 帶 deedType＝用地契升級：只能選比舊屋高的等級
        if opts.deedType ~= nil then
            m.upgradeFrom = opts.tier
            P.pickDeed(m, opts.deedType)
        end
    else
        P.pickDeed(m, opts.deedType)
    end
    return m
end

function P.redrawHint(m)
    return getText(m.spawnFix and "IGUI_MSH_Create_SpawnFixHint" or "IGUI_MSH_Create_RedrawHint")
end

-- 換用另一級地契（只在 idle）
function P.chooseTier(m, tier)
    if m.phase ~= P.IDLE or m.source ~= SRC.DEED then return false end
    P.pickDeed(m, MSH.deedType(tier))
    changed(m)
    return m.tier == tier
end

-- 伺服器 slots 回的這一級（啟用的等級，加上關閉但還有付費屋的等級；後者 gate 先回 TIER_DISABLED）
function P.tierSlots(m)
    local s = m.slots
    if type(s) ~= "table" or type(s.tiers) ~= "table" then return nil end
    for _, t in ipairs(s.tiers) do
        if t.tier == m.tier then return t end
    end
    return nil
end

-- 名額已滿：照伺服器 checkQuota 的順序——這一級的免費名額（已用 < 免費數）→ 付費名額（usable − 寬限中 > 付費間數）；
-- 都沒有時，可買、可租都到上限（full）回 TIER_FULL，不然 QUOTA_FULL。沒有 slots 資料就不判斷（預檢與建立仍由伺服器把關）
function P.quotaGate(m)
    if not newTier(m) then return nil end
    local t = P.tierSlots(m)
    if t == nil then return nil end
    local f = t.free or {}
    if (f.used or 0) < (f.n or 0) then return nil end
    if (t.usable or 0) - (t.grace or 0) > (t.paid or 0) then return nil end
    return t.full and CODE.TIER_FULL or CODE.QUOTA_FULL
end

-- idle 的閘門：回第一個擋住框選的碼或 nil（§10.4 idle 列）
function P.gate(m)
    if m.playerNum ~= 0 then return "SPLIT" end
    if m.blocked ~= nil then return m.blocked end
    local p = player()
    if p == nil then return "OFFLINE" end
    if p:isDead() then return CODE.DEAD end
    if not newTier(m) then return nil end
    if m.upgradeFrom ~= nil and m.deedType == nil then return CODE.NO_DEED end
    if m.source == SRC.DEED then
        if m.tier == nil then return CODE.NO_DEED end
        if not MSH.Settings.get().tiers[m.tier].enabled then return CODE.TIER_DISABLED end
    end
    return P.quotaGate(m)
end

-- 名額與伺服器閘門（slots：Economy 代理的查詢；blocked＝HEALTH_BLOCKED／NOT_SURVIVED）。和名額視窗共用 Client.refreshSlots
-- （伺服器 500 ms 冷卻），結果由 "slots" 事件送到開著的面板：在名額視窗付款後，這裡的名額閘門跟著解除，不必重開
function P.refreshSlots(m)
    if MSH.SlotsWindow ~= nil then MSH.SlotsWindow.listen() end   -- 沒開過名額視窗也要跟上 Economy 推送
    MSH.Client.refreshSlots()
end

function P.onSlots(m, res)
    if res.ok then
        m.slots, m.blocked = res, res.blocked
    elseif res.code == CODE.DEDICATED_ONLY or res.code == CODE.IDENTITY_UNVERIFIED or res.code == CODE.PERM_DENIED then
        m.blocked = res.code   -- 不能建立；其他失敗（沒回覆）只是沒有名額資料
    end
    changed(m)
end

function P.startSelect(m, tool)
    if m.phase ~= P.IDLE or P.gate(m) ~= nil then return false end
    m.tool = tool == Sel.WALK and Sel.WALK or Sel.DRAG
    P.lastTool = m.tool   -- 下次預設上次用的（§7.2）
    m.sel = Sel.new(m.tool, m.playerNum, m.initRects)
    m.phase, m.notice = P.SELECTING, nil
    changed(m)
    return true
end

local function clearPreview(m)
    m.checks, m.pass, m.failCode, m.failDetail, m.previewWant, m.previewRid = nil, nil, nil, nil, false, nil
    m.marks, m.rangeBad, m.titleBad = nil, false, false
end

-- 沒過的項目帶的座標（伺服器 detail 併進預檢項目或失敗結果）：道路 { areas }（Exclusions.roads，全部違規格合併成的
-- 矩形，扁平 x, y, w, h, ...）、未載入 { x, y }（第一個沒載入的格子）、資源點 { x, y, w, h }（整棟外框，可能超出範圍）、
-- 重疊與間距不足 { x, y, w, h }（對方範圍，Claims.checkOverlap）。收到結果時抽成平的數字陣列 x, y, w, h, ...，
-- 每幀只讀（V.frame 不配置）
local function addArea(marks, x, y, w, h)
    if not MSH.isInt(x) or not MSH.isInt(y) then return end
    local n = #marks
    marks[n + 1], marks[n + 2] = x, y
    marks[n + 3] = MSH.isInt(w) and w >= 1 and w or 1
    marks[n + 4] = MSH.isInt(h) and h >= 1 and h or 1
end

local function addMark(marks, e)
    if type(e) ~= "table" then return end
    local a = e.areas
    if type(a) == "table" and #a >= 4 then
        for i = 1, #a - 3, 4 do addArea(marks, a[i], a[i + 1], a[i + 2], a[i + 3]) end
    else
        addArea(marks, e.x, e.y, e.w, e.h)
    end
end

-- rangeBad：範圍本身就是問題（太大，沒有座標可指）時範圍改畫錯誤色；其餘範圍維持 accent、只標出問題格
function P.collectMarks(m)
    local marks, bad = {}, m.failCode == CODE.TOO_BIG or m.failCode == CODE.SPAWN_FIX_GROW
    for _, c in ipairs(m.checks or {}) do
        if c.ok == false then
            addMark(marks, c)
            if c.code == CODE.TOO_BIG or c.code == CODE.SPAWN_FIX_GROW then bad = true end
        end
    end
    if m.failCode ~= nil then addMark(marks, m.failDetail) end
    m.marks, m.rangeBad = marks, bad
end

-- 回 idle（取消、死亡、離線）；notice＝要在 idle 顯示的原因碼
function P.toIdle(m, notice)
    if m.sel ~= nil then Sel.stop(m.sel) end
    m.phase, m.sel, m.rects, m.notice = P.IDLE, nil, nil, notice
    clearPreview(m)
    changed(m)
end

-- 預檢排程：同一位玩家所有面板共用一條——同時一筆，上一筆回覆（或逾時）之後滿 PREVIEW_GAP_MS 才送下一筆。
-- 從送出算擋不住伺服器卡頓：第一筆在伺服器排很久才處理、回覆一到就送第二筆，兩筆在伺服器上相隔不到 500 ms，第二筆
-- （現在的範圍）被丟。送出中改了範圍就等這筆回來（舊範圍的結果不收）再送新的；到時間由 pump 送
function P.schedulePreview(m, now)
    clearPreview(m)
    m.previewWant = true
    P.pump(m, now or getTimestampMs())
end

function P.pump(m, now)
    if not (m.previewWant and m.phase == P.PREVIEW) or P.previewBusy then return end
    if P.previewDoneAt ~= nil and now - P.previewDoneAt < P.PREVIEW_GAP_MS then return end
    -- 讓出：超出原本的範圍就不送（伺服器在重新框選時限內走一般重畫、不驗子集；管理員線上延長時限時，按〔讓出〕
    -- 開的面板仍要守住「只能縮」）
    if m.spawnFix and m.initRects ~= nil and not MSH.Rect.listInside(m.rects, m.initRects) then
        m.previewWant = false
        m.checks, m.pass, m.failCode, m.failDetail = {}, false, CODE.SPAWN_FIX_GROW, { code = CODE.SPAWN_FIX_GROW }
        P.collectMarks(m)
        changed(m)
        return
    end
    m.previewWant, P.previewBusy = false, true
    -- 重新框選沒有 deedType；用地契升級才帶
    local args = { rects = MSH.Rect.copyList(m.rects), deedType = m.deedType }
    if m.mode == "redraw" then args.claimId = m.claimId end
    m.previewZonesRev = MSH.Client.zones.rev   -- 區域清單之後換了版本就重新預檢（P.onZones）
    m.previewRid = MSH.Client.send("preview", args, function(res)
        P.previewBusy, P.previewDoneAt = false, getTimestampMs()
        P.onPreview(m, res)
    end)
    if m.previewRid == nil then m.previewWant, P.previewBusy, P.previewDoneAt = true, false, now end
end

-- 〔完成〕：走位／手把還沒按〔加入這塊〕的那一塊也算進去；形狀合規則（Shape.result 沒有 err）才進 preview
function P.finish(m, now)
    if m.phase ~= P.SELECTING or m.sel == nil then return false end
    Sel.update(m.sel, player())
    Sel.commit(m.sel)
    local res = Sel.result(m.sel)
    if res.err ~= nil then
        changed(m)
        return false
    end
    Sel.stop(m.sel)
    m.rects, m.phase = MSH.Rect.copyList(res.rects), P.PREVIEW
    P.schedulePreview(m, now)
    changed(m)
    return true
end

-- 〔修改範圍〕：回 selecting 接著改（範圍、模式、復原紀錄都保留）
function P.edit(m)
    if m.phase ~= P.PREVIEW and m.phase ~= P.CONFIRM then return false end
    if m.sel == nil then m.sel = Sel.new(m.tool, m.playerNum, m.rects) end
    m.phase, m.rects = P.SELECTING, nil
    clearPreview(m)
    changed(m)
    return true
end

-- selecting 的編輯按鈕：模式（加入／挖掉）、〔加入這塊〕（走位、手把）、〔復原〕、〔清除〕
function P.setCut(m, cut)
    if m.phase ~= P.SELECTING or m.sel == nil then return false end
    Sel.setCut(m.sel, cut)
    changed(m)
    return m.sel.cut == (cut == true)
end

function P.applyPiece(m)
    if m.phase ~= P.SELECTING or m.sel == nil then return false end
    Sel.update(m.sel, player())
    local ok = Sel.commit(m.sel)
    changed(m)
    return ok
end

function P.undo(m)
    if m.phase ~= P.SELECTING or m.sel == nil then return false end
    local ok = Sel.undo(m.sel)
    changed(m)
    return ok
end

function P.clear(m)
    if m.phase ~= P.SELECTING or m.sel == nil then return false end
    local ok = Sel.clear(m.sel)
    changed(m)
    return ok
end

-- 〔重新預檢〕：同一個範圍再問一次（冷卻照排程）
function P.recheck(m, now)
    if m.phase ~= P.PREVIEW or m.rects == nil or m.previewWant or (m.previewRid ~= nil and m.checks == nil) then
        return false
    end
    P.schedulePreview(m, now)
    changed(m)
    return true
end

-- 公開的區域清單換了版本（道路豁免區或禁建區變了）：停在預檢畫面就照預檢排程重送一次，道路結果不留舊的。
-- 送出時還沒有清單（rev -1：開面板的第一份清單晚到）：第一份有效的 rev 記成基準、不重送，之後換版才重送。回 true＝重送了
function P.onZones(m, z)
    local rev = type(z) == "table" and z.rev or nil
    if m.phase ~= P.PREVIEW or m.rects == nil or m.previewWant or not MSH.isInt(rev) or rev < 0 then return false end
    local sent = m.previewZonesRev
    if not MSH.isInt(sent) or sent < 0 then
        m.previewZonesRev = rev
        return false
    end
    if rev == sent then return false end
    P.schedulePreview(m, getTimestampMs())
    changed(m)
    return true
end

function P.onPreview(m, res)
    if m.phase ~= P.PREVIEW or res.requestId ~= m.previewRid then return end   -- 舊範圍的晚到結果不收
    if res.ok then
        m.checks, m.pass = res.checks or {}, res.pass == true
    else
        m.checks, m.pass, m.failCode, m.failDetail = {}, false, res.code, res
    end
    P.collectMarks(m)
    changed(m)
end

function P.toConfirm(m)
    if m.phase ~= P.PREVIEW or m.pass ~= true then return false end
    m.phase = P.CONFIRM
    changed(m)
    return true
end

-- 〔取消〕／Esc：confirm 回 preview；selecting／preview 回 idle；其餘回 false（呼叫端關窗，submitting 不理）
function P.back(m)
    if m.phase == P.CONFIRM then
        m.phase = P.PREVIEW
        changed(m)
        return true
    end
    if m.phase == P.SELECTING or m.phase == P.PREVIEW then
        P.toIdle(m, nil)
        return true
    end
    return false
end

-- 〔建立〕：title 空白＝伺服器用帳號名；其餘照 MSH.cleanTitle（1–40 位元組、不含控制字元與 []）
function P.submit(m, titleText)
    if m.phase ~= P.CONFIRM then return false end
    local title = nil
    if m.mode == "create" and type(titleText) == "string" and MSH.trim(titleText) ~= "" then
        title = MSH.cleanTitle(titleText)
        if title == nil then
            m.titleBad = true
            changed(m)
            return false
        end
    end
    m.titleBad = false
    -- 送出當下已知的「我的安全屋」：快取過期後用來認出新屋（清單沒抓過就不能認，只能說無法確認）
    m.known, m.knownValid = {}, MSH.Client.claims.at ~= nil
    for _, row in ipairs(MSH.Client.claims.mine) do m.known[row.claimId] = true end
    local command, args = "create", { rects = MSH.Rect.copyList(m.rects) }
    if m.mode == "redraw" then
        command, args.claimId, args.expectedRevision, args.deedType = "redraw", m.claimId, m.revision, m.deedType
    else
        args.deedType, args.title = m.deedType, title
    end
    m.phase, m.failCode, m.failDetail, m.notice, m.expired, m.retried = P.SUBMITTING, nil, nil, nil, false, false
    m.rid = MSH.Client.send(command, args, function(res) P.onSubmit(m, res) end, { mutation = true })
    if m.rid == nil then m.phase, m.notice = P.CONFIRM, "OFFLINE" end
    changed(m)
    return m.rid ~= nil
end

local function openManager(opts)
    local W = MSH.ManagerWindow
    if W == nil or W.open == nil then return end
    local ok, err = pcall(W.open, opts)
    if not ok then MSH.log("ManagerWindow.open failed: " .. tostring(err)) end
end

function P.succeed(m, claimId)
    m.phase, m.newClaimId = P.DONE, claimId
    MSH.Client.refreshList()
    if not m.closed then
        P.close(m)
        openManager({ claimId = claimId })
    end
    changed(m)
end

-- 快取過期（或重送已不可能）：抓 authorized projection，恰好多一間送出時不認得的我的安全屋＝成功；否則維持待定
-- （多出兩間以上分不出哪間是這次的，例：等待期間管理員轉給我另一間）。
-- 重新框選（含升級）另外要舊的那間已經不在清單、新那間的等級是這次要的（重新框選沿用、升級是新地契的）
function P.resolve(m)
    m.resolving, m.notice = true, nil
    MSH.Client.refreshList(function(res)
        m.resolving = false
        if m.phase ~= P.PENDING then return end
        if res.ok and m.knownValid then
            local fresh, n, oldGone = nil, 0, true
            for _, row in ipairs(MSH.Client.claims.mine) do
                if not m.known[row.claimId] then fresh, n = row, n + 1 end
                if m.mode == "redraw" and row.claimId == m.claimId then oldGone = false end
            end
            if n == 1 and (m.mode ~= "redraw" or (oldGone and fresh.deedTier == m.tier)) then
                return P.succeed(m, fresh.claimId)
            end
        end
        m.notice = "UNCONFIRMED"
        changed(m)
    end)
end

function P.onSubmit(m, res)
    if res.requestId ~= m.rid then return end
    if res.ok then return P.succeed(m, res.claimId) end
    if res.code == "NO_REPLY" then
        if m.phase ~= P.SUBMITTING and m.phase ~= P.PENDING then return end
        m.phase = P.PENDING
        if res.expired then
            m.expired = true
            P.resolve(m)
        end
        changed(m)
        return
    end
    if m.closed then return end
    -- 上一輪預檢的通過項不留（伺服器剛拒的那項也在裡面，同 P.onPreview 失敗）
    m.phase, m.failCode, m.failDetail, m.pass, m.checks = P.PREVIEW, res.code, res, false, {}
    P.collectMarks(m)
    changed(m)
end

-- 〔查詢結果〕：同一 requestId 重送；Client 已放棄這筆（過了伺服器快取時間）就改抓清單
function P.queryResult(m)
    if m.phase ~= P.PENDING or m.resolving then return false end
    m.notice = nil
    if not m.expired and MSH.Client.retry(m.rid) then
        m.retried = true
    else
        m.expired = true
        P.resolve(m)
    end
    changed(m)
    return true
end

-- 每 tick：selecting／preview／confirm 死亡或離線 → idle；拖曳放開、走位終點跟著玩家；到時間的預檢送出
function P.update(m, now)
    local p = player()
    if m.phase == P.SELECTING or m.phase == P.PREVIEW or m.phase == P.CONFIRM then
        if p == nil then return P.toIdle(m, "OFFLINE") end
        if p:isDead() then return P.toIdle(m, CODE.DEAD) end
        if m.phase == P.SELECTING and m.sel ~= nil and Sel.update(m.sel, p) then changed(m) end
    elseif m.phase == P.IDLE then
        local dead = p == nil or p:isDead()
        if dead ~= m.dead then
            m.dead = dead
            changed(m)
        end
    end
    P.pump(m, now)
end

function P.onTick()
    if P.model ~= nil then P.update(P.model, getTimestampMs()) end
end

-- 地面上的左鍵（沒被任何視窗接走才會觸發，UIManager.java:712-716）：框選中就從這格開始拉
function P.onWorldMouseDown()
    local m = P.model
    if m ~= nil and m.phase == P.SELECTING and m.sel ~= nil then Sel.mouseDown(m.sel, player()) end
end

-- ===== 畫面 =====

local V = {}
P.View = V
local PAD, GAP, ICON = 12, 6, 16
local W_MIN, W_MAX = 420, 560
local FONT = UIFont and UIFont.Small

-- 原因碼 → 原因、動作（本地碼用自己的鍵，其餘照 Client.codeText；detail＝伺服器的檢查項目或失敗結果）。
-- NOT_LOADED 在建立時寫成遊戲載入範圍的限制與做法（使用者 2026-11-08：「無法建立的時候也要顯示原因」）。side＝範圍外框
-- 的長邊：超過 Settings.loadSide 才多寫「縮小或分成兩間」（better-interface 2026-11-08：96 × 96 站在角落時叫人縮到 96 以內
-- 會誤導）；沒有範圍（禁建區面板）只寫走到中間。物品搜尋的 NOT_LOADED 照 Client.codeText 的通用句
function P.reasonOf(code, detail, side)
    if P.LOCAL_CODES[code] then
        local akey = "IGUI_MSH_Create_Action_" .. code
        local action = getText(akey)
        return getText("IGUI_MSH_Create_Reason_" .. code), action ~= akey and action or nil
    end
    if code == CODE.NOT_LOADED then
        local edge, recheck = MSH.Settings.loadSide(MSH.Settings.get().roadMargin), getText("IGUI_MSH_Create_Recheck")
        local action = side ~= nil and side > edge and getText("IGUI_MSH_Create_Action_NOT_LOADED", tostring(edge), recheck)
            or getText("IGUI_MSH_Create_Action_NOT_LOADED_Near", recheck)
        return getText("IGUI_MSH_Create_Reason_NOT_LOADED"), action
    end
    return MSH.Client.codeText(code, detail)
end

-- 範圍外框的長邊（還沒有範圍時 nil）
function P.outlineSide(m)
    if m.rects == nil or #m.rects == 0 then return nil end
    local b = MSH.Rect.bounds(m.rects)
    return math.max(b.w, b.h)
end

local function wrap(v, text, width)
    if v.wrapOK then return v.UI.Text.wrap(text, width, FONT) end
    return { text }
end

-- 一段文字（換行後逐行記下；只在狀態改變時重建，render 只畫）。卡片裡內縮 v.inset，右邊留 v.padR 給同列的按鈕
local function para(v, text, token, icon, y)
    local x0 = PAD + v.inset
    local indent = icon ~= nil and (ICON + 4) or 0
    for i, line in ipairs(wrap(v, text, v.innerW - 2 * v.inset - v.padR - indent)) do
        v.lines[#v.lines + 1] = { text = line, token = token, icon = i == 1 and icon or nil, ix = x0, x = x0 + indent, y = y }
        y = y + v.lineH
    end
    return y + 2
end

-- 卡片：cardOpen 之後的文字與按鈕內縮，cardClose 記下底色（render 先畫底色再畫字）
local CARD = 8
local function cardOpen(v, y)
    v.inset = CARD
    return y + CARD - 2
end
local function cardClose(v, y0, y, fill, border)
    v.inset = 0
    local h = y - y0 + CARD - 2
    v.boxes[#v.boxes + 1] = { x = PAD, y = y0, w = v.innerW, h = h, fill = fill, border = border }
    return y0 + h + GAP
end

-- 步驟列「1 框選 › 2 預檢 › 3 確認」：目前那一步用 accent
local STEPS = { "IGUI_MSH_Create_Step1", "IGUI_MSH_Create_Step2", "IGUI_MSH_Create_Step3" }
local function stepBar(v, y, n)
    local x, sep = PAD, getText("IGUI_MSH_Create_StepSep")
    for i, key in ipairs(STEPS) do
        if i > 1 then
            v.lines[#v.lines + 1] = { text = sep, token = "textMuted", x = x, y = y }
            x = x + v.tm:MeasureStringX(FONT, sep)
        end
        local text = getText(key)
        v.lines[#v.lines + 1] = { text = text, token = i == n and "accent" or "textMuted", x = x, y = y }
        x = x + v.tm:MeasureStringX(FONT, text)
    end
    return y + v.lineH + GAP
end

local function reasonLines(v, code, token, y, detail)
    local reason, action = P.reasonOf(code, detail, P.outlineSide(v.m))
    y = para(v, reason, token, "warning", y)
    if action ~= nil then y = para(v, action, "textMuted", nil, y) end
    return y
end

-- 名額不足時的價格（detail 來自 QUOTA_FULL；沒有就用 slots 的該級還能買的那種價格）；回 y, 是否有可買的
local function priceLines(v, detail, y)
    local t = P.tierSlots(v.m)
    local buy = type(detail.buy) == "table" and detail.buy or (t and t.buy and t.buy.open and t.buyPrice)
    local rent = type(detail.rent) == "table" and detail.rent or (t and t.rent and t.rent.open and t.rentPrice)
    if type(buy) == "table" then
        y = para(v, getText("IGUI_MSH_Create_PriceBuy", tostring(buy.amount), tostring(buy.currency)), "textMuted", nil, y)
    end
    if type(rent) == "table" then
        y = para(v, getText("IGUI_MSH_Create_PriceRent", tostring(rent.amount), tostring(rent.currency),
            tostring(rent.days)), "textMuted", nil, y)
    end
    return y, type(buy) == "table" or type(rent) == "table"
end

local function place(b, x, y)
    b:setX(x)
    b:setY(y)
    b:setVisible(true)
end

-- 一列控制項，放不下換行；right（可省）靠右放在同一列，放不下就換到下一列靠右
local function row(v, list, y, right)
    local left, edge = PAD + v.inset, v.w - PAD - v.inset
    local x, h = left, 0
    for _, b in ipairs(list) do
        if x > left and x + b.width > edge then
            x, y, h = left, y + h + GAP, 0
        end
        place(b, x, y)
        x, h = x + b.width + GAP, math.max(h, b.height)
    end
    if right ~= nil and #right > 0 then
        local rw = -GAP
        for _, b in ipairs(right) do rw = rw + b.width + GAP end
        if x > left and x + rw > edge then x, y, h = left, y + h + GAP, 0 end
        x = math.max(x, edge - rw)
        for _, b in ipairs(right) do
            place(b, x, y)
            x, h = x + b.width + GAP, math.max(h, b.height)
        end
    end
    return y + h + GAP
end

-- 有幾格在外框裡卻沒圈到（空心或凹口）：那些格子不受保護，玩家常以為整個外框都算
local function uncoveredLine(v, n, y)
    if n <= 0 then return y end
    return para(v, getText("IGUI_MSH_Select_Uncovered", n), "text", nil, y)
end

-- 預檢之後的範圍行：外框、面積、塊數與左上角
local function areaLine(v, y)
    local rects = v.m.rects
    local b, area = MSH.Rect.bounds(rects), MSH.Rect.listArea(rects)
    y = para(v, getText("IGUI_MSH_Create_Area", b.w, b.h, area, #rects, b.x, b.y), "text", nil, y)
    return uncoveredLine(v, b.w * b.h - area, y)
end

local function confirmKey(m)
    if m.upgradeFrom ~= nil then return "IGUI_MSH_Create_ConfirmUpgrade" end
    return m.mode == "redraw" and "IGUI_MSH_Create_ConfirmRedraw" or "IGUI_MSH_Create_Confirm"
end

function P.defaultTool()
    if P.lastTool ~= nil then return P.lastTool end
    return getJoypadData(0) ~= nil and Sel.WALK or Sel.DRAG   -- 手把玩家預設走位（§7.2）
end

local function layoutIdle(v, y, list, right)
    local m, b = v.m, v.btn
    if m.upgradeFrom ~= nil then
        if m.tier ~= nil then
            y = para(v, getText("IGUI_MSH_Create_UpgradeTier", tostring(m.upgradeFrom), tostring(m.tier)), "text", nil, y)
        end
        y = para(v, getText("IGUI_MSH_Create_UpgradeHint"), "textMuted", nil, y)
    elseif m.mode == "redraw" then
        if m.tier ~= nil then y = para(v, getText("IGUI_MSH_Create_Tier", tostring(m.tier)), "text", nil, y) end
        y = para(v, P.redrawHint(m), "textMuted", nil, y)
    elseif m.source == SRC.FREE then
        y = para(v, getText("IGUI_MSH_Create_Free"), "text", nil, y)
    elseif m.tier ~= nil then
        y = para(v, getText("IGUI_MSH_Create_Tier", tostring(m.tier)), "text", nil, y)
    end
    if v.maxSide ~= nil then
        y = para(v, getText("IGUI_MSH_Create_Limit", tostring(v.maxSide), tostring(v.maxArea),
            MSH.Client.areaSquare(v.maxArea)), "textMuted", nil, y)
    end
    local t = P.tierSlots(m)
    if newTier(m) and t ~= nil then
        y = para(v, getText("IGUI_MSH_Create_QuotaTier", tostring(m.tier), tostring(t.owned or 0), tostring(t.max or 0)),
            "textMuted", nil, y)
        local parts = MSH.SlotsWindow and MSH.SlotsWindow.parts(t) or ""
        if parts ~= "" then y = para(v, parts, "textMuted", nil, y) end
    end
    if m.source == SRC.DEED and newTier(m) and #m.held > 1 then
        y = para(v, getText("IGUI_MSH_Create_ChooseDeed"), "text", nil, y)
        local chips = {}
        for i, n in ipairs(m.held) do
            local c = v.chips[i]
            c.tier = n
            c:setTitle(getText("IGUI_MSH_Create_TierChip", tostring(n)))
            c:fitWidth()
            c:setActive(n == m.tier)
            chips[#chips + 1] = c
        end
        y = row(v, chips, y, nil)
    end
    if m.notice ~= nil then y = reasonLines(v, m.notice, "warning", y) end
    local gate = P.gate(m)
    local pay = false
    if gate ~= nil then
        y = reasonLines(v, gate, "warning", y)
        if gate == CODE.QUOTA_FULL then y, pay = priceLines(v, { tier = m.tier }, y) end
    end
    y = para(v, getText("IGUI_MSH_Create_ChooseTool"), "text", nil, y)
    local walkFirst = P.defaultTool() == Sel.WALK
    b.drag:setStyle(walkFirst and "normal" or "primary")
    b.walk:setStyle(walkFirst and "primary" or "normal")
    b.drag:setEnabled(gate == nil)
    b.walk:setEnabled(gate == nil)
    if walkFirst then list[#list + 1] = b.walk; list[#list + 1] = b.drag
    else list[#list + 1] = b.drag; list[#list + 1] = b.walk end
    if pay and MSH.SlotsWindow ~= nil then list[#list + 1] = b.pay end
    right[1] = b.close
    return y
end

-- 框選中的「目前｜上限」表：面積、外框、塊數。形狀不合時目前那欄全用錯誤色，超過上限的只標那一格；
-- 讓出出生點範圍沒有面積與外框上限（v.maxSide nil），上限那兩格空著，塊數上限照寫
local ROWS = { "IGUI_MSH_Select_RowArea", "IGUI_MSH_Select_RowBounds", "IGUI_MSH_Select_RowPieces" }
local function shapeTable(v, res, max, bad, y)
    local empty = res.err == "EMPTY"
    local now = { empty and "-" or getText("IGUI_MSH_Select_CellArea", res.area),
        empty and "-" or getText("IGUI_MSH_Select_CellBounds", res.w, res.h),
        res.rects ~= nil and tostring(#res.rects) or "-" }
    local lim = { v.maxSide and getText("IGUI_MSH_Select_CellAreaMax", v.maxArea, MSH.Client.areaSquare(v.maxArea)),
        v.maxSide and getText("IGUI_MSH_Select_CellBounds", v.maxSide, v.maxSide), tostring(max) }
    local over = { not empty and v.maxArea ~= nil and res.area > v.maxArea,
        not empty and v.maxSide ~= nil and (res.w > v.maxSide or res.h > v.maxSide), false }
    local tm, colNow = v.tm, getText("IGUI_MSH_Select_ColNow")
    local w1, w2 = 0, tm:MeasureStringX(FONT, colNow)
    for i = 1, 3 do
        w1 = math.max(w1, tm:MeasureStringX(FONT, getText(ROWS[i])))
        w2 = math.max(w2, tm:MeasureStringX(FONT, now[i]))
    end
    local L, x1 = v.lines, PAD + w1 + 16
    local x2 = x1 + w2 + 16
    L[#L + 1] = { text = colNow, token = "textMuted", x = x1, y = y }
    L[#L + 1] = { text = getText("IGUI_MSH_Select_ColMax"), token = "textMuted", x = x2, y = y }
    for i = 1, 3 do
        y = y + v.lineH
        L[#L + 1] = { text = getText(ROWS[i]), token = "textMuted", x = PAD, y = y }
        L[#L + 1] = { text = now[i], token = (bad or over[i]) and "errorText" or "text", x = x1, y = y }
        if lim[i] then L[#L + 1] = { text = lim[i], token = "textMuted", x = x2, y = y } end
    end
    return y + v.lineH + 2
end

-- 框選中：說明、「目前｜上限」表、形狀的問題；「這一塊」那列（大小由 render 每幀畫）右邊是〔加入〕〔挖掉〕，
-- 走位與手把下一列是〔設第一角〕／〔加入這塊〕；分隔線下是整間的〔完成〕〔復原〕〔清除〕，〔取消〕靠右
local function layoutSelecting(v, y, list, right)
    local m, b, s = v.m, v.btn, v.m.sel
    local joy = s.tool == Sel.DRAG and Sel.usingJoypad(s)
    local pending = s.ax ~= nil
    v.corner, v.joy = pending, joy
    local hint = "IGUI_MSH_Select_DragHint"
    if s.tool == Sel.WALK then hint = "IGUI_MSH_Select_WalkHint" elseif joy then hint = "IGUI_MSH_Select_DragHintJoypad" end
    y = para(v, getText(hint), "textMuted", nil, y)
    if m.mode == "redraw" then
        y = para(v, m.upgradeFrom and getText("IGUI_MSH_Create_UpgradeHint") or P.redrawHint(m), "textMuted", nil, y)
    end
    local res = Sel.result(s)
    local bad = res.err ~= nil and res.err ~= "EMPTY"
    v.over = res.err ~= "EMPTY" and v.maxSide ~= nil
        and (res.w > v.maxSide or res.h > v.maxSide or res.area > v.maxArea)
    local max = s.shape.max
    y = shapeTable(v, res, max, bad, y)
    if res.err == nil then y = uncoveredLine(v, res.w * res.h - res.area, y) end
    if bad then y = para(v, getText("IGUI_MSH_Select_Err_" .. res.err, max), "errorText", "warning", y) end
    -- 外框超過 Settings.loadSide、又在上限內：先提醒要站在範圍中間（使用者 2026-11-08）。只有開著避開道路時預檢才逐格讀地圖；
    -- 讓出出生點範圍時伺服器不掃道路（Claims checkSpawnFix），不提醒
    local cfg = MSH.Settings.get()
    local edge = MSH.Settings.loadSide(cfg.roadMargin)
    if res.err == nil and not v.over and (res.w > edge or res.h > edge) and cfg.avoidRoads and not m.spawnFix then
        y = para(v, getText("IGUI_MSH_Select_BigWarn", tostring(edge), getText("IGUI_MSH_Select_Done"),
            getText(confirmKey(m))), "warning", "warning", y)
    end
    y = y + 4
    v.sizeY, v.sizeW, v.sizeH, v.sizeText = y + math.max(0, math.floor((b.add.height - v.lineH) / 2)), nil, nil, nil
    b.add:setActive(not s.cut)
    b.cut:setActive(s.cut)
    b.cut:setEnabled(not Sel.isEmpty(s))
    y = row(v, {}, y, { b.add, b.cut })
    -- 一次只有一顆主要按鈕（走位與手把原本〔設第一角〕或〔加入這塊〕和〔完成〕同時是黃色）：拉到一半或範圍還空著時
    -- 是〔設第一角〕／〔加入這塊〕，其餘是〔完成〕；滑鼠拖曳沒有這兩顆，一律〔完成〕
    local step = nil
    if s.tool == Sel.WALK or joy then
        if pending then
            b.apply:setTitle(getText(s.cut and "IGUI_MSH_Select_ApplyCut" or "IGUI_MSH_Select_ApplyAdd"))
            b.apply:fitWidth()
            step = b.apply
        else
            step = b.mark
        end
        y = row(v, { step }, y, nil)
    end
    v.boxes[#v.boxes + 1] = { x = PAD, y = y, w = v.innerW, h = 1, fill = "border", shape = "rect" }
    y = y + GAP
    local stepFirst = step ~= nil and (pending or Sel.isEmpty(s))
    if step ~= nil then step:setStyle(stepFirst and "primary" or "normal") end
    b.done:setStyle(stepFirst and "normal" or "primary")
    b.done:setEnabled(res.err == nil or pending)
    b.undo:setEnabled(Sel.canUndo(s))
    b.clear:setEnabled(not Sel.isEmpty(s))
    list[#list + 1] = b.done
    list[#list + 1] = b.undo
    list[#list + 1] = b.clear
    right[1] = b.cancel
    return y
end

-- 範圍在道路豁免區內的程度："all"＝整塊都在（道路一定不擋）、"part"＝一部分、nil＝沒碰到；第二個回傳是碰到的區名
-- （多個區合起來蓋住時用 Admin_ListSep 串起來，最多 EXEMPT_NAMES 個，其餘寫「等 N 區」：最多 100 區 × 40 字，全列會把按鈕推出畫面）。
-- 伺服器的道路步驟不回略過哪些格，客戶端用公開清單自己算：座標壓縮，每格只看左上角那個取樣點
P.EXEMPT_NAMES = 2
function P.exemptCover(rects, zones)
    local Rect = MSH.Rect
    local ex, names, hits = {}, {}, 0
    for _, z in ipairs(zones or {}) do
        if z.kind == MSH.ZONE_KIND.ROADEXEMPT and type(z.rects) == "table" then
            local hit = false
            for _, e in ipairs(z.rects) do
                for _, r in ipairs(rects) do
                    if Rect.overlaps(r, e, 0) then
                        ex[#ex + 1], hit = e, true
                        break
                    end
                end
            end
            if hit then
                hits = hits + 1
                if hits <= P.EXEMPT_NAMES then names[hits] = tostring(z.name) end
            end
        end
    end
    if #ex == 0 then return nil end
    local name = table.concat(names, getText("IGUI_MSH_Admin_ListSep"))
    if hits > P.EXEMPT_NAMES then name = getText("IGUI_MSH_Create_ExemptNamesMore", name, hits, hits - P.EXEMPT_NAMES) end
    local xs, ys = {}, {}
    for _, list in ipairs({ rects, ex }) do
        for _, r in ipairs(list) do
            xs[#xs + 1], xs[#xs + 2], ys[#ys + 1], ys[#ys + 2] = r.x, r.x + r.w, r.y, r.y + r.h
        end
    end
    local function less(a, b) return a < b end
    MSH.sortSafe(xs, less)
    MSH.sortSafe(ys, less)
    for i = 1, #xs - 1 do
        if xs[i + 1] > xs[i] then
            for j = 1, #ys - 1 do
                local x, y = xs[i], ys[j]
                if ys[j + 1] > y and Rect.listContains(rects, x, y) and not Rect.listContains(ex, x, y) then return "part", name end
            end
        end
    end
    return "all", name
end

-- 預檢全部通過之後：名稱欄（只有建立）、用掉什麼（卡片）、送出中的等待
local function confirmBlock(v, y, busy)
    local m = v.m
    if m.notice ~= nil then y = reasonLines(v, m.notice, "warning", y) end
    if m.mode == "create" then
        y = para(v, getText("IGUI_MSH_Create_TitleLabel"), "text", nil, y)
        local f = v.field
        f:setX(PAD)
        f:setY(y)
        f:setWidth(v.innerW)
        f:setVisible(true)
        f:setEnabled(not busy)
        if v.invalidOK then f:setInvalid(m.titleBad == true, m.titleBad and (P.reasonOf(CODE.BAD_TITLE)) or nil) end
        y = y + f.height + GAP
        if m.titleBad then y = reasonLines(v, CODE.BAD_TITLE, "errorText", y) end
    end
    local y0 = y
    y = cardOpen(v, y)
    if m.upgradeFrom ~= nil then
        y = para(v, getText("IGUI_MSH_Create_UpgradeSource", tostring(m.tier), tostring(m.upgradeFrom)), "text", "document", y)
        y = para(v, getText("IGUI_MSH_Create_UpgradeFrees", tostring(m.upgradeFrom)), "textMuted", nil, y)
    elseif m.mode == "redraw" then
        y = para(v, getText("IGUI_MSH_Create_RedrawSource"), "text", nil, y)
        y = para(v, P.redrawHint(m), "textMuted", nil, y)
    elseif m.source == SRC.FREE then
        y = para(v, getText("IGUI_MSH_Create_SourceFree"), "text", nil, y)
    else
        y = para(v, getText("IGUI_MSH_Create_SourceDeed", tostring(m.tier)), "text", "document", y)
        y = para(v, getText("IGUI_MSH_Create_DeedNoRefund"), "textMuted", nil, y)
    end
    y = cardClose(v, y0, y, "card", nil)
    if busy then y = para(v, getText("IGUI_MSH_Create_Waiting"), "warning", nil, y) end
    return y
end

-- 預檢之後（preview、confirm、送出中）共用一個畫面（設計稿 pre-v1、conf）：沒過的項目集中在最上面的錯誤卡（原因、做法、
-- 地上的紅格），過了的收成「其他 N 項通過」一列（可展開）；全部通過時同一頁就有名稱欄、用掉什麼與送出鈕
local function layoutCheck(v, y, list, right, busy)
    local m, b = v.m, v.btn
    y = areaLine(v, y)
    local checks, side = m.checks or {}, P.outlineSide(m)
    -- 道路豁免區：避開道路關著時道路本來就不擋，不寫
    local cover, zoneName = nil, nil
    if MSH.Settings.get().avoidRoads == true then
        for _, c in ipairs(checks) do
            if c.name == "roads" then cover, zoneName = P.exemptCover(m.rects, MSH.Client.zones.list) end
        end
    end
    -- 一部分在道路豁免區內：區外那部分的道路照擋（過或沒過都寫，收合時也看得到）
    local partLine = cover == "part" and getText("IGUI_MSH_Create_RoadsExemptPart", zoneName) or nil
    local pay, passed, y0 = false, 0, y
    y = cardOpen(v, y)
    local top = y
    if m.failCode ~= nil then
        y = reasonLines(v, m.failCode, "errorText", y, m.failDetail)
        if m.failCode == CODE.QUOTA_FULL then y, pay = priceLines(v, m.failDetail or {}, y) end
    end
    for _, c in ipairs(checks) do
        if c.ok then
            passed = passed + 1
        else
            local reason, action = P.reasonOf(c.code, c, side)
            y = para(v, getText("IGUI_MSH_Create_CheckFail", getText("IGUI_MSH_Create_Check_" .. tostring(c.name)), reason),
                "errorText", "warning", y)
            if action ~= nil then y = para(v, action, "textMuted", nil, y) end
            if c.code == CODE.QUOTA_FULL then
                local more
                y, more = priceLines(v, c, y)
                pay = pay or more
            end
            if c.name == "roads" and partLine ~= nil then
                y = para(v, partLine, "textMuted", nil, y)
                partLine = nil
            end
        end
    end
    if y > top then
        if (m.marks ~= nil and #m.marks > 0) or m.rangeBad then
            y = para(v, getText("IGUI_MSH_Create_MarksHint"), "textMuted", nil, y)
        end
        if pay and MSH.SlotsWindow ~= nil then y = row(v, { b.pay }, y, nil) end
        y = cardClose(v, y0, y, "errorSurface", "errorText")
    else
        v.inset, y = 0, y0
    end
    -- confirm 一定是通過之後才進得去（P.toConfirm）
    local ready = m.pass == true or m.phase ~= P.PREVIEW
    if m.checks == nil then
        y = para(v, getText("IGUI_MSH_Create_Checking"), "textMuted", nil, y)
    elseif passed > 0 then
        local e, c0 = b.expand, y
        e:setTitle(getText(v.expanded and "IGUI_MSH_Create_Collapse" or "IGUI_MSH_Create_Expand"))
        e:setIcon(v.expanded and "chevronDown" or "chevronRight")
        e:fitWidth()
        y = cardOpen(v, y)
        local ey = y
        place(e, v.w - PAD - CARD - e.width, ey)
        v.padR = e.width + GAP
        y = para(v, ready and getText("IGUI_MSH_Create_AllPassed") or getText("IGUI_MSH_Create_OthersPassed", passed),
            "text", "check", y + math.max(0, math.floor((e.height - v.lineH) / 2)))
        v.padR = 0
        y = math.max(y, ey + e.height + 2)
        if v.expanded then
            local names = {}
            for _, c in ipairs(checks) do
                if c.ok then
                    local name = c.name == "roads" and cover == "all" and getText("IGUI_MSH_Create_RoadsExempt", zoneName)
                        or getText("IGUI_MSH_Create_Check_" .. tostring(c.name))
                    if v.compact then names[#names + 1] = name else y = para(v, name, "text", "check", y) end
                end
            end
            -- 一項一行會超出螢幕（720p、大字）：併成一段（V.layout 量過才設 v.compact）
            if v.compact then y = para(v, table.concat(names, getText("IGUI_MSH_Slots_PartSep")), "text", "check", y) end
        end
        y = cardClose(v, c0, y, "card", nil)
    end
    if partLine ~= nil then y = para(v, partLine, "textMuted", nil, y) end
    if ready then y = confirmBlock(v, y, busy) end
    b.confirm:setStyle(ready and "primary" or "normal")
    b.confirm:setEnabled(ready and not busy)
    b.edit:setStyle(not ready and m.checks ~= nil and "primary" or "normal")
    b.edit:setEnabled(not busy)
    b.cancel:setEnabled(not busy)
    if ready then
        list[#list + 1] = b.confirm
        list[#list + 1] = b.edit
    else
        list[#list + 1] = b.edit
        if m.checks ~= nil then list[#list + 1] = b.recheck end
        list[#list + 1] = b.confirm
    end
    right[1] = b.cancel
    return y
end

local function layoutPending(v, y, list, right)
    local m, b = v.m, v.btn
    y = para(v, getText("IGUI_MSH_Create_Pending"), "warning", nil, y)
    if m.resolving then
        y = para(v, getText("IGUI_MSH_Create_Checking"), "textMuted", nil, y)
    elseif m.notice ~= nil then
        y = reasonLines(v, m.notice, "warning", y)
    elseif m.retried then
        y = para(v, getText("IGUI_MSH_Create_PendingRetried"), "textMuted", nil, y)
    end
    b.query:setEnabled(not m.resolving)
    list[#list + 1] = b.query
    right[1] = b.close
    return y
end

-- 排一次；展開的通過項一項一行會超出螢幕時回 true、不套高度（V.layout 改併成一段再排）
local function layoutPass(v)
    local m = v.m
    for _, b in pairs(v.btn) do b:setVisible(false) end
    for _, c in ipairs(v.chips) do c:setVisible(false) end
    v.field:setVisible(false)
    v.lines, v.boxes, v.inset, v.padR = {}, {}, 0, 0
    v.sizeY = nil
    v.maxSide, v.maxArea = nil, nil
    if m.tier ~= nil and not m.spawnFix then v.maxSide, v.maxArea = MSH.Settings.sizeLimit(MSH.Settings.get(), m.source, m.tier) end
    -- 步驟：框選 1；預檢中或沒過 2；通過之後（含確認、送出中、等結果）3
    local step = 3
    if m.phase == P.IDLE or m.phase == P.SELECTING then step = 1
    elseif m.phase == P.PREVIEW and m.pass ~= true then step = 2 end
    local list, right = {}, {}
    local y = stepBar(v, PAD, step)
    if m.phase == P.IDLE then y = layoutIdle(v, y, list, right)
    elseif m.phase == P.SELECTING then y = layoutSelecting(v, y, list, right)
    elseif m.phase == P.PREVIEW or m.phase == P.CONFIRM then y = layoutCheck(v, y, list, right, false)
    elseif m.phase == P.SUBMITTING then y = layoutCheck(v, y, list, right, true)
    elseif m.phase == P.PENDING then y = layoutPending(v, y, list, right) end
    y = row(v, list, y + 4, right) + PAD - GAP
    local h = v.top + y
    local sh = getCore():getScreenHeight()
    if h > sh and v.expanded and not v.compact then return true end
    v.body:setHeight(y)
    v.win:setHeight(h)
    -- 長高（預檢通過多了名稱欄與地契卡、展開通過項）時不超出螢幕底
    if v.win:getY() + h > sh then v.win:setY(math.max(0, sh - h)) end
    return false
end

-- 狀態改變時重排（不在每幀做）：藏全部控制項 → 依狀態放文字與按鈕 → 調高度 → 焦點框移到有效目標。
-- 每次先照一項一行排，放不下才併成一段（內容變短就回到一項一行）
function V.layout(v)
    if v.win == nil or v.m.phase == P.DONE then return end
    v.compact = false
    if layoutPass(v) then
        v.compact = true
        layoutPass(v)
    end
    local Focus = v.UI.Focus
    if Focus ~= nil and Focus.invalidate ~= nil then Focus.invalidate(v.win) end
end

-- 拉到一半那塊的大小（每幀；變了才重組字串）
local function pendingLine(v)
    local _, _, w, h = Sel.bounds(v.m.sel)
    if w ~= v.sizeW or h ~= v.sizeH then
        v.sizeW, v.sizeH = w, h
        v.sizeText = w ~= nil and getText("IGUI_MSH_Select_Pending", w, h) or nil
    end
end

P.MARK_TINT = { 1.0 }   -- 標紅比框選各塊（Select.PIECE_TINT）都深
local EMPTY = {}

-- m.rects（{ x, y, w, h } 的列表）→ FloorTint 要的扁平陣列；m.rects 換了才重排
local function flatOf(rects)
    local out = {}
    for i, r in ipairs(rects) do
        out[i * 4 - 3], out[i * 4 - 2], out[i * 4 - 1], out[i * 4] = r.x, r.y, r.w, r.h
    end
    return out
end

-- 預檢之後（preview、confirm、送出中）：照樣在地板上畫提案的各塊（輪流的強度，同 Select.draw），沒過的項目帶的格子
-- （"marks" 圖層）用錯誤色、更深地蓋在上面。每幀呼叫，FloorTint 只在範圍、標記或顏色變了時動地板
local function drawProposal(v, m, p)
    local z = math.floor(p:getZ())   -- IsoMovingObject.java:525
    if v.flatSrc ~= m.rects then v.flatSrc, v.flat = m.rects, flatOf(m.rects) end
    local Tint = MSH.FloorTint
    Tint.setRects("shape", v.flat, m.rangeBad and v.colors.errorText or Sel.FLOOR_OK, Sel.PIECE_TINT, z)
    Tint.setRects("marks", m.marks or EMPTY, v.colors.errorText, P.MARK_TINT, z)
    Tint.setRect("pending", nil)
end

-- 建立面板在地板上畫的三層（框選結束、取消、關窗時收掉；底下的地面範圍照常）
local function clearTint(v)
    if not v.tinted then return end
    v.tinted, v.flatSrc, v.flat = false, nil, nil
    local Tint = MSH.FloorTint
    Tint.clear("shape")
    Tint.clear("pending")
    Tint.clear("marks")
end

-- 每個 UI 幀（Body:prerender）：地上的範圍（FloorTint，變了才動地板）；框選中另有拖曳放開的套用、走位終點與那塊的大小
function V.frame(v)
    local m = v.m
    local p = player()
    if p == nil then return end
    local phase = m.phase
    if (phase == P.PREVIEW or phase == P.CONFIRM or phase == P.SUBMITTING) and m.rects ~= nil then
        v.tinted = true
        drawProposal(v, m, p)
        return
    end
    if phase ~= P.SELECTING or m.sel == nil then return clearTint(v) end
    local s = m.sel
    if Sel.update(s, p) or (s.ax ~= nil) ~= v.corner or (s.tool == Sel.DRAG and Sel.usingJoypad(s)) ~= v.joy then
        V.layout(v)
    end
    pendingLine(v)
    v.tinted = true
    MSH.FloorTint.setRects("marks", EMPTY, v.colors.errorText, P.MARK_TINT, math.floor(p:getZ()))
    Sel.draw(s, p, Sel.FLOOR_OK, v.colors.errorText, v.over)
end
V.clearTint = clearTint

-- 卡片底與框：Body:prerender 畫（引擎先跑 prerender、再畫子元件、最後才 render，UIElement.render），墊在卡內按鈕底下
function V.drawBoxes(el, v)
    local colors = v.colors
    for i = 1, #v.boxes do
        local b = v.boxes[i]
        -- card 是框架 rev 22 的色票，舊框架退回 well
        v.theme:fill(el, b.x, b.y, b.w, b.h, colors[b.fill] or colors.well, b.shape)
        if b.border ~= nil then v.theme:border(el, b.x, b.y, b.w, b.h, b.border) end
    end
end

function V.draw(el, v)
    local colors = v.colors
    local Icons = v.UI.Icons
    for i = 1, #v.lines do
        local l = v.lines[i]
        local c = colors[l.token] or colors.text
        if l.icon ~= nil then Icons.draw(el, l.icon, l.ix, l.y + v.iconDY, ICON, c) end
        el:drawText(l.text, l.x, l.y, c.r, c.g, c.b, c.a or 1, FONT)
    end
    if v.sizeY ~= nil and v.sizeText ~= nil and v.m.phase == P.SELECTING then
        local c = colors.text
        el:drawText(v.sizeText, PAD, v.sizeY, c.r, c.g, c.b, c.a or 1, FONT)
    end
end

local Body = nil   -- 第一次開窗才 derive（harness 載入時沒有 ISPanel）
local function bodyClass()
    if Body == nil then
        Body = ISPanel:derive("MinidoracatSafehouseCreateBody")
        function Body:prerender()
            V.frame(self.view)
            V.drawBoxes(self, self.view)
        end
        function Body:render() V.draw(self, self.view) end
    end
    return Body
end

-- 拖曳中的手把十字鍵屬於游標，按鈕改用 LB／RB 切換
local function joyDragging(m)
    return m.phase == P.SELECTING and m.sel ~= nil and m.sel.tool == Sel.DRAG and Sel.usingJoypad(m.sel)
end

-- 〔取消〕：預檢通過與確認是同一頁，confirm 也一路回 idle（P.back 只退回 preview）；回 false＝不在能取消的狀態
local function cancel(m)
    if m.phase == P.CONFIRM then P.back(m) end
    return P.back(m)
end

-- Esc／手把 B＝取消：selecting／preview／confirm 回 idle、submitting 不理、其餘關窗（不取消建立）
local function escape(m)
    if m.phase == P.SUBMITTING then return true end
    if not cancel(m) then P.close(m) end
    return true
end

-- 視窗的手把與按鍵；滑鼠拖曳不經視窗（Select.lua 檔頭：Events.OnMouseDown＋每幀讀按鍵狀態）
local function hookInput(v, win, m)
    local function dir(name, dx, dy)
        local base = win["onJoypadDir" .. name]
        win["onJoypadDir" .. name] = function(self, data)
            if joyDragging(m) then Sel.joyDir(m.sel, player(), dx, dy) else base(self, data) end
        end
    end
    dir("Up", 0, -1)
    dir("Down", 0, 1)
    dir("Left", -1, 0)
    dir("Right", 1, 0)
    local baseShoulder = win.onFocusShoulder
    win.onFocusShoulder = function(self, delta)
        if joyDragging(m) and v.UI.Focus ~= nil then v.UI.Focus.step(self, delta) else baseShoulder(self, delta) end
    end
    win.onEscape = function() return escape(m) end
    win.onClose = function() P.close(m) end
end

local function buildButtons(v, m, UI, theme)
    local function button(key, onClick, style)
        local b = UI.Button.new({ x = 0, y = 0, title = getText(key), style = style, theme = theme, onClick = onClick })
        v.body:addChild(b)
        b:setVisible(false)
        return b
    end
    local function now() return getTimestampMs() end
    v.btn = {
        drag = button("IGUI_MSH_Select_Drag", function() P.startSelect(m, Sel.DRAG) end),
        walk = button("IGUI_MSH_Select_Walk", function() P.startSelect(m, Sel.WALK) end),
        mark = button("IGUI_MSH_Select_Mark", function()
            if m.sel ~= nil and Sel.mark(m.sel, player()) then V.layout(v) end
        end, "primary"),
        done = button("IGUI_MSH_Select_Done", function() P.finish(m, now()) end, "primary"),
        edit = button("IGUI_MSH_Select_Edit", function() P.edit(m) end),
        add = button("IGUI_MSH_Select_Add", function() P.setCut(m, false) end, "chip"),
        cut = button("IGUI_MSH_Select_Cut", function() P.setCut(m, true) end, "chip"),
        apply = button("IGUI_MSH_Select_ApplyAdd", function() P.applyPiece(m) end, "primary"),
        undo = button("IGUI_MSH_Select_Undo", function() P.undo(m) end),
        clear = button("IGUI_MSH_Select_Clear", function() P.clear(m) end),
        cancel = button("UI_Cancel", function() cancel(m) end),
        expand = button("IGUI_MSH_Create_Expand", function()
            v.expanded = not v.expanded
            V.layout(v)
        end, "ghost"),
        recheck = button("IGUI_MSH_Create_Recheck", function() P.recheck(m, now()) end),
        pay = button("IGUI_MSH_Create_Pay", function()
            local ok, err = pcall(MSH.SlotsWindow.open, { tier = m.tier })
            if not ok then MSH.log("SlotsWindow.open failed: " .. tostring(err)) end
        end),
        -- 預檢通過那頁就是確認頁：一鍵 toConfirm＋submit。沒送出（名稱不合規則、離線）就退回 preview、同一頁標出來，
        -- 區域清單換版照樣重檢（P.onZones 只看 preview）
        confirm = button(confirmKey(m), function()
            if m.phase == P.PREVIEW then P.toConfirm(m) end
            if not P.submit(m, v.field:getText()) and m.phase == P.CONFIRM then P.back(m) end
        end, "primary"),
        query = button("IGUI_MSH_Create_Query", function() P.queryResult(m) end, "primary"),
        close = button("IGUI_MSH_Create_Close", function() P.close(m) end),
    }
    v.chips = {}
    for i = 1, MSH.MAX_TIER do
        local c
        c = UI.Button.new({ x = 0, y = 0, title = "", style = "chip", theme = theme,
            onClick = function() P.chooseTier(m, c.tier) end })
        v.body:addChild(c)
        c:setVisible(false)
        v.chips[i] = c
    end
    local p = player()
    v.field = UI.TextField.new({ x = PAD, y = 0, width = v.innerW, maxLength = MSH.LIMIT.TITLE_CHARS, theme = theme,
        placeholder = p and p:getUsername() or "" })
    v.body:addChild(v.field)
    v.field:setVisible(false)
end

function V.build(m, UI)
    local theme = MSH.Client.theme(UI)
    local caps = UI.CAPABILITIES or {}
    local tm = getTextManager()
    local sw = getCore():getScreenWidth()
    local w = math.max(W_MIN, math.min(W_MAX, sw - 40))
    local v = { m = m, UI = UI, theme = theme, colors = theme.colors, w = w, innerW = w - PAD * 2, lines = {}, boxes = {},
        tm = tm, inset = 0, padR = 0,
        lineH = tm:getFontHeight(FONT) + 2, wrapOK = caps.textWrap == true and UI.Text ~= nil and UI.Text.wrap ~= nil,
        invalidOK = caps.textFieldInvalid == true }
    v.iconDY = math.floor((v.lineH - 2 - ICON) / 2)
    -- 非 modal、不 alwaysOnTop；放右側，框選時不擋住角色附近的地面；框架有 opaqueWindow 時不透明（Client.windowOpts）。
    -- 這次遊戲拖過就開在上次關掉的位置（使用者 2026-10-13：1280×720 時右側預設位置會蓋到預檢的範圍），超出畫面就拉回來
    local x, y = math.max(0, sw - w - 60), 120
    local last = P.lastPos
    if last ~= nil then
        x = math.max(0, math.min(last.x, sw - w))
        y = math.max(0, math.min(last.y, getCore():getScreenHeight() - 200))
    end
    local win = UI.Window.new(MSH.Client.windowOpts(UI, { x = x, y = y, width = w, height = 200,
        icon = "house", theme = theme,
        title = getText(m.upgradeFrom and "IGUI_MSH_Create_UpgradeTitle"
            or m.mode == "redraw" and "IGUI_MSH_Create_RedrawTitle" or "IGUI_MSH_Create_Title") }))
    v.win, v.top = win, win:contentTop()
    local body = bodyClass():new(0, v.top, w, 100)
    body.background = false
    body.view = v
    body:initialise()
    win:addChild(body)
    v.body = body
    buildButtons(v, m, UI, theme)
    hookInput(v, win, m)
    m.view = v
    m.onChange = function() V.layout(v) end
    V.layout(v)
    win:addToUIManager()
    return v
end

-- 框架不合或建窗失敗：最小直角 vanilla 面板（ISPanel.lua:96、ISButton.lua:479），只有一句話與〔關閉〕
function P.fallback()
    local ok, err = pcall(function()
        local tm = getTextManager()
        local text = getText("IGUI_MSH_Create_NeedFramework")
        local fh = tm:getFontHeight(UIFont.Small)
        local w = math.max(320, tm:MeasureStringX(UIFont.Small, text) + PAD * 2)
        local h = PAD + fh + PAD + fh + 6 + PAD
        local panel = ISPanel:new(math.floor((getCore():getScreenWidth() - w) / 2),
            math.floor((getCore():getScreenHeight() - h) / 2), w, h)
        panel:initialise()
        panel.render = function(self) self:drawText(text, PAD, PAD, 1, 1, 1, 1, UIFont.Small) end
        local btn = ISButton:new(w - 100 - PAD, h - PAD - fh - 6, 100, fh + 6, getText("IGUI_MSH_Create_Close"), panel,
            function(target)
                target:setVisible(false)
                target:removeFromUIManager()
            end)
        btn:initialise()
        panel:addChild(btn)
        panel:addToUIManager()
        P.fallbackPanel = panel
    end)
    if not ok then MSH.log("create panel fallback failed: " .. tostring(err)) end
end

-- 關窗；從管理視窗開的把管理視窗開回來（建立成功時由 P.succeed 開到新的那間，這裡不重複開）
function P.close(m)
    if m.closed then return end
    m.closed = true
    if m.sel ~= nil then Sel.stop(m.sel) end
    if P.model == m then P.model = nil end
    local v = m.view
    m.view, m.onChange = nil, nil
    if v ~= nil then clearTint(v) end   -- 地板上的框選與標紅跟著收掉
    if v ~= nil and v.win ~= nil then
        local win = v.win
        v.win = nil
        pcall(function()
            if win:getIsVisible() then win:close() end
            win:removeFromUIManager()
            P.lastPos = { x = win:getX(), y = win:getY() }   -- 下次照這裡開（V.build）
        end)
    end
    if m.fromManager and m.phase ~= P.DONE then openManager({}) end
end

local function openUnsafe(opts)
    local prev = P.model
    if prev ~= nil then
        -- 一次一個；待定中的建立不會因此取消。前一個是從管理視窗開的：關掉後開回管理視窗的事交給新的這個
        opts.fromManager = opts.fromManager or prev.fromManager
        prev.fromManager = false
        P.close(prev)
    end
    -- 禁建區面板和這裡共用框選的地面圖層與 OnMouseDown：一次只開一個（它關掉時照常開回管理員面板）
    local ZP = MSH.ZonePanel
    if ZP ~= nil and ZP.model ~= nil then ZP.close(ZP.model) end
    local UI = MSH.Client.ui({ "window", "controls", "focus" })
    if UI == nil then
        MSH.log("create panel needs MinidoracatUI rev " .. tostring(MSH.Client.MIN_REV) .. " with window/controls/focus")
        return P.fallback()
    end
    local m = P.newModel(opts, opts.playerNum)
    MSH.Client.ensureZones()   -- 預檢的道路那一項要寫「在道路豁免區內」（P.exemptCover）
    P.model = m
    V.build(m, UI)
    if m.playerNum == 0 then
        P.refreshSlots(m)
        MSH.Client.refreshList()   -- 送出時要用最新的「我的安全屋」認新屋
    end
    return m
end

function P.open(opts)
    local ok, res = pcall(openUnsafe, opts or {})
    if ok then return res end
    MSH.log("create panel failed: " .. tostring(res))
    if P.model ~= nil then P.close(P.model) end   -- 半建好的視窗一起收掉
    P.fallback()
    return nil
end

-- ===== 地契右鍵「使用地契」=====
-- items：InventoryItem 或疊在一起的 { items = { ... } }（ISInventoryPaneContextMenu.lua:128-137；事件 :935）
function P.onInventoryMenu(playerNum, context, items)
    for _, v in ipairs(items) do
        local item = v
        if not instanceof(v, "InventoryItem") then item = type(v) == "table" and v.items and v.items[1] or nil end
        local ft = item ~= nil and item.getFullType ~= nil and item:getFullType() or nil   -- InventoryItem.java:1661
        if MSH.tierOfDeed(ft) ~= nil then
            -- ISContextMenu:addOption(name, target, onSelect, param1)（ISContextMenu.lua:873）
            local opt = context:addOption(getText("IGUI_MSH_Deed_Use"), ft, P.onUseDeed, playerNum)
            if playerNum ~= 0 and opt ~= nil then
                -- 分割畫面次玩家沒有身分，不能建（§1.1 第 11 點）；不可用選項＋說明照原版 :410-413
                opt.notAvailable = true
                if ISInventoryPaneContextMenu ~= nil and ISInventoryPaneContextMenu.addToolTip ~= nil then
                    local tip = ISInventoryPaneContextMenu.addToolTip()
                    tip.description = getText("IGUI_MSH_Create_Reason_SPLIT")
                    opt.toolTip = tip
                end
            end
            return
        end
    end
end

function P.onUseDeed(fullType, playerNum)
    if playerNum ~= 0 then return end
    P.open({ deedType = fullType, playerNum = playerNum })
end

if first then
    Events.OnTick.Add(function() MSH.CreatePanel.onTick() end)
    Events.OnMouseDown.Add(function() MSH.CreatePanel.onWorldMouseDown() end)
    Events.OnFillInventoryObjectContextMenu.Add(function(playerNum, context, items)
        MSH.CreatePanel.onInventoryMenu(playerNum, context, items)
    end)
    MSH.Client.on("slots", "CreatePanel", function(res)
        local m = MSH.CreatePanel.model
        if m ~= nil then MSH.CreatePanel.onSlots(m, res) end
    end)
    -- 區域清單變了：停在預檢畫面就重新預檢（P.onZones）；其餘只重排預檢的道路那一項
    MSH.Client.on("zones", "CreatePanel", function(z)
        local P = MSH.CreatePanel
        local m = P.model
        if m == nil or P.onZones(m, z) then return end
        if m.checks ~= nil and m.onChange ~= nil then m.onChange(m) end
    end)
end
