-- MinidoracatSafehouse/Economy.lua：Economy 選用整合——按地契等級的付費名額（計畫 §1.3、§7.1、§10.6 付費頁、§10.7）。
-- 偵測與註冊照 VehicleManager（MinidoracatVehicleManager_Economy.lua:29-104）：只在專用伺服器、開服偵測一次；
--   狀態 OFF｜ABSENT｜UNSUPPORTED｜FAILED｜READY。不 require Economy（它不在 mod.info require=）。
-- 一個來源 8 個產品 tier1…tier8（instant：名額只是 ModData 計數）；名額只讀 entitlement.usable，
--   寬限中的租用仍算 usable，但不能拿來建新的（Claims.checkQuota 扣掉）。
-- 停用照 VM RentLock（MinidoracatVehicleManager_RentLock.lua:79-147）改成「只在寬限結束時」：
--   每個租約到期（租約 id＋paidUntil）在第一次看到寬限結束時算一次，記在 Global ModData（重開不重算）；
--   該級停用數＝min(超額, 已停用間數＋這次新結束的名額)，停用該屋主該級最新的付費間
--   （lifecycle＝lapsed；保留期內原生照留、照樣保護，使用者 2026-11-15）；退款與管理員調低（沒有新結束的名額）只擋新增。
--   續租或名額空出 → 由舊到新恢復（只改 lifecycle，原生本來就在）；
--   lapsedAt＋lapseKeepDays 期滿才釋出（解除保護）。ABSENT：全部恢復、不釋出；UNSUPPORTED／FAILED／查詢失敗：什麼都不改。
-- 觸發：onEntitlementChanged（排到下個 tick 持鎖處理）、每分鐘、開服。
-- Economy 出處（D:/github/MinidoracatEconomyFor42/…/42/media/lua/server/MinidoracatEconomy/，下稱 ECE＝ECEntitlements.lua、
--   ECP＝ECEntitlementPlans.lua、ECI＝ECIntegration.lua）：facade 能力 ECE:1857-1865；registerSource ECI:174-212；
--   registerProduct ECP:180-224；validatePurchase 呼叫 ECE:854-870（報價 :991、付款 :1032、自動續租 :1421）；
--   getEntitlement ECE:688-763（usable＝permanent＋live rental :707）；setPlan／getPlan ECP:253；onEntitlementChanged ECE:1375-1390。

if isClient() then return end

require "MinidoracatSafehouse/Contract"
require "MinidoracatSafehouse/Settings"
require "MinidoracatSafehouse/Audit"
require "MinidoracatSafehouse/Registry"
require "MinidoracatSafehouse/Native"
require "MinidoracatSafehouse/Health"
require "MinidoracatSafehouse/Lifecycle"
require "MinidoracatSafehouse/Server"
require "MinidoracatSafehouse/Claims"

local MSH = MinidoracatSafehouse
-- 熱重載只換函式：S.hook 以名字登記（重載覆寫同一筆）、Economy 拿到的是轉呼叫用的固定函式（下方 validator／listener）
local E = MSH.Economy or { status = "OFF" }
MSH.Economy = E

local S = MSH.Srv
local CODE = MSH.CODE
local LC = MSH.LIFECYCLE
local SRC = MSH.SOURCE
local DAY_MS = 86400000

E.SOURCE = MSH.MOD_ID
E.REASON_CODES = { "entitlement_purchase", "entitlement_renewal", "entitlement_refund" }
E.PLAN_FIELDS = { "permanentEnabled", "permanentCurrency", "permanentPrice", "permanentLimit",
    "rentalEnabled", "rentalCurrency", "rentalPrice", "rentalLimit", "rentalDays",
    "graceHours", "reminderHours", "autoRenewAllowed" }
E.RENT_DEFAULT = { 100, 300, 700 }   -- 月租預設照各級預設面積比例；4–8 級同 3 級（§1.3 第 57 行）
-- 閒置保險每日價預設＝月租 ÷ 10（保險比租名額貴；管理員在付費頁逐級改）；4–8 級同 3 級
E.INSURE_DEFAULT = { 10, 30, 70 }
E.INSURE_MAX_DAYS = 365   -- 一次最多買幾天＝Economy RENTAL_PERIODS_MAX
-- 經濟中心方案的每人上限只當天花板：每級可買、可租幾個由本 MOD 判（validatePurchase，沙盒 Tier<N>BuySlots／RentSlots），
-- 所以方案的 permanentLimit／rentalLimit 固定拉到這兩個選項的最大值（租用 10＝經濟中心每帳號每產品最多 10 張租約）
E.PERMANENT_CEIL = MSH.Settings.BY_KEY.Tier1BuySlots.max
E.RENTAL_CEIL = MSH.Settings.BY_KEY.Tier1RentSlots.max

E.currencies = E.currencies or {}
E.pending = E.pending or {}     -- onEntitlementChanged 排隊：owner → { [tier] = true }（下個 tick 持鎖處理）
E.watch = E.watch or {}         -- owner → tier → leaseId → { q, untilMs, key }：看過的寬限或已到期租約（RAM；onChanged 快照裡的 expired 截止記 0）
E.SPENT_TAG = MSH.TAG .. "_EconomySpent"
E.readErrorAt = E.readErrorAt or {}

function E.product(t)
    return "tier" .. tostring(t)
end

function E.tierOf(productId)
    if type(productId) ~= "string" then return nil end
    local n = tonumber(string.match(productId, "^tier(%d)$"))
    if n == nil or n < 1 or n > MSH.MAX_TIER then return nil end
    return n
end

-- 閒置保險（使用者 2026-10-14）：一級一個產品 insure<N>，租一期＝保一天；一次付多期要 Economy 的 periods（rentalPeriods 能力）
function E.insureProduct(t)
    return "insure" .. tostring(t)
end

function E.insureTierOf(productId)
    if type(productId) ~= "string" then return nil end
    local n = tonumber(string.match(productId, "^insure(%d)$"))
    if n == nil or n < 1 or n > MSH.MAX_TIER then return nil end
    return n
end

-- 等級可用：TiersEnabled 之內；免費建立模式只有 1 級（§1.3 第 67 行）
function E.tierEnabled(cfg, t)
    return cfg.tiers[t].enabled and (cfg.createMode ~= MSH.Settings.CREATE.FREE or t == 1)
end

-- 世界第一次看到產品時的方案（之後改值全走 setPlan）：兩種販售都關，買斷＝月租 × 12（§1.3 第 57 行）；寬限 72 小時（使用者 2026-11-16，原本 24）
function E.defaults(t)
    local rent = E.RENT_DEFAULT[t] or E.RENT_DEFAULT[3]
    return {
        permanentEnabled = false, permanentCurrency = "survivor", permanentPrice = rent * 12, permanentLimit = E.PERMANENT_CEIL,
        rentalEnabled = false, rentalCurrency = "survivor", rentalPrice = rent, rentalLimit = E.RENTAL_CEIL, rentalDays = 30,
        graceHours = 72, reminderHours = 24, autoRenewAllowed = true,
    }
end

-- 保險方案除了每日價與幣別都固定：每期 1 天、每人一張、沒有寬限與提醒、不自動續租、不賣買斷。
-- 開不開賣（rentalEnabled）照沙盒 IdleInsure（syncSwitches），這裡沿用 values 的值
function E.insureFixed(values)
    values.permanentEnabled, values.permanentLimit = false, 0
    values.permanentCurrency, values.permanentPrice = values.rentalCurrency, values.rentalPrice
    values.rentalLimit, values.rentalDays, values.graceHours, values.reminderHours = 1, 1, 0, 0
    values.autoRenewAllowed = false
    return values
end

function E.insureDefaults(t)
    local price = E.INSURE_DEFAULT[t] or E.INSURE_DEFAULT[3]
    return E.insureFixed({ rentalEnabled = false, rentalCurrency = "survivor", rentalPrice = price })
end

function E.planOf(p)
    local out = {}
    for _, k in ipairs(E.PLAN_FIELDS) do out[k] = p[k] end
    return out
end

-- ===== 偵測與註冊（VM-Econ:29-104）=====

function E.api()
    if type(MinidoracatEconomy) ~= "table" then return nil end
    local api = MinidoracatEconomy.v1
    if type(api) ~= "table" then return nil end
    local caps = api.CAPABILITIES
    if api.API_MAJOR == 1 and MSH.isInt(api.API_REVISION) and api.API_REVISION >= 2
        and type(caps) == "table" and caps.loginNameOnly == true
        and caps.entitlements == true and caps.subscriptions == true and caps.rentals == true and caps.setPlan == true
        and type(api.registerSource) == "function" then
        return api
    end
    return nil
end

local function failed(err)
    E.status, E.error, E.src = "FAILED", tostring(err), nil
    MSH.log("Economy paid slots unavailable: " .. E.error .. ". Free slots still apply.")
end

-- 熱重載後 Economy 手上的函式仍轉呼叫最新的實作；同一個函式重複加監聽是 idempotent（ECE:1382）
E.validator = E.validator or function(...) return MSH.Economy.validatePurchase(...) end
E.listener = E.listener or function(u, p, snap) MSH.Economy.onChanged(u, p, snap) end

-- 全域尚未出現不等於沒安裝；只有載入清單能確定缺席。
local function absent()
    local list = getActivatedMods()
    for i = 0, list:size() - 1 do
        local id = string.gsub(tostring(list:get(i)), "^\\", "")
        if id == "MinidoracatEconomyFor42" then return false end
    end
    return true
end

-- 啟動後若 API 消失或被換掉，查詢也不能沿用先前的 READY。
function E.effectiveStatus()
    if E.status == "READY" and (not E.registered or E.api() ~= E.registered) then return "FAILED" end
    return E.status
end

function E.init()
    E.src, E.error, E.currencies, E.insureReady = nil, nil, {}, false
    E.registered = nil
    if MinidoracatEconomy == nil then
        local ok, missing = pcall(absent)
        if ok and missing then E.status = "ABSENT" return end
        return failed("not_ready")
    end
    local api = E.api()
    if api == nil then
        E.status = "UNSUPPORTED"
        MSH.log("Economy requires loginNameOnly and entitlement API rev 2 (subscriptions, rentals, setPlan): paid slots paused.")
        return
    end
    if type(MinidoracatEconomy.CURRENCIES) ~= "table" then return failed("no_currencies") end
    local currencies = {}
    for id in pairs(MinidoracatEconomy.CURRENCIES) do
        if type(id) == "string" then currencies[#currencies + 1] = id end
    end
    MSH.sortSafe(currencies, function(a, b) return a < b end)
    E.currencies = currencies
    local ok, src, err = pcall(api.registerSource, { modId = E.SOURCE, nameKey = "IGUI_MSH_SourceName",
        displayName = { EN = "Safehouse" }, currencies = currencies, reasonCodes = E.REASON_CODES })
    if not ok then return failed(src) end
    if type(src) ~= "table" or type(src.registerProduct) ~= "function" or type(src.getEntitlement) ~= "function"
        or type(src.setPlan) ~= "function" or type(src.getPlan) ~= "function" then
        return failed(err or "no_entitlement_methods")
    end
    -- freezeWhenAbsent 要 rev 4＋freeze 能力；舊 Economy 不帶，租約照絕對時間走（§1.3 第 56 行）
    local canFreeze = (api.API_REVISION or 0) >= 4 and api.CAPABILITIES.freeze == true
    for t = 1, MSH.MAX_TIER do
        local okP, res = pcall(src.registerProduct, { id = E.product(t), nameKey = "IGUI_MSH_Product_tier" .. t,
            instant = true, freezeWhenAbsent = canFreeze or nil, defaults = E.defaults(t), validatePurchase = E.validator })
        if not okP then return failed(res) end
        if type(res) ~= "table" or res.ok ~= true then
            return failed(type(res) == "table" and tostring(res.error) .. ":" .. tostring(res.field) or "register_failed")
        end
    end
    -- 閒置保險：Economy 能一次付多期才賣（rentalPeriods）；註冊失敗只關保險、付費名額照常
    if api.CAPABILITIES.rentalPeriods == true then
        local insured = true
        for t = 1, MSH.MAX_TIER do
            local okP, res = pcall(src.registerProduct, { id = E.insureProduct(t), nameKey = "IGUI_MSH_Product_insure" .. t,
                instant = true, freezeWhenAbsent = canFreeze or nil, defaults = E.insureDefaults(t),
                validatePurchase = E.validator })
            if not okP or type(res) ~= "table" or res.ok ~= true then
                insured = false
                MSH.log("Economy insurance product insure" .. t .. " not registered: "
                    .. tostring(okP and type(res) == "table" and res.error or res) .. ". Idle insurance disabled.")
                break
            end
        end
        E.insureReady = insured
    end
    if type(src.onEntitlementChanged) == "function" then
        local okC, e = pcall(src.onEntitlementChanged, E.listener)
        if not okC then return failed(e) end
    end
    E.src, E.registered, E.status = src, api, "READY"
    MSH.log("Economy paid slots registered (" .. E.SOURCE .. "/tier1-" .. MSH.MAX_TIER .. ").")
end

-- pcall 包住並把非 table 的回覆正規化（VM-PS:241）
function E.call(name, ...)
    if E.effectiveStatus() ~= "READY" or type(E.src[name]) ~= "function" then return { ok = false, error = "unavailable" } end
    local ok, res = pcall(E.src[name], ...)
    if not ok or type(res) ~= "table" then return { ok = false, error = ok and "invalid_response" or "exception" } end
    return res
end

-- ===== 權益讀取 =====

local function count(v) return MSH.isInt(v) and v >= 0 end

-- 一個產品的 getEntitlement 回覆；只信 usable 是非負整數（VM-Econ:110-127）。失敗回 nil（每產品每分鐘最多一行 log）
function E.readProduct(owner, product)
    if E.effectiveStatus() ~= "READY" or type(owner) ~= "string" then return nil end
    local res = E.call("getEntitlement", owner, product)
    if res.ok == true and type(res.entitlement) == "table" and count(res.entitlement.usable) then return res end
    local now = getTimestampMs()
    if E.readErrorAt[product] == nil or now - E.readErrorAt[product] >= 60000 then
        E.readErrorAt[product] = now
        MSH.log("Economy getEntitlement failed product=" .. product .. " owner=" .. MSH.logSafe(owner)
            .. ": " .. tostring(res.error or "invalid_usable"))
    end
    return nil
end

function E.read(owner, t)
    return E.readProduct(owner, E.product(t))
end

local function decimal(v)
    local hi = math.floor(v / 1e9)
    local lo = v - hi * 1e9
    if lo < 0 then hi, lo = hi - 1, lo + 1e9 elseif lo >= 1e9 then hi, lo = hi + 1, lo - 1e9 end
    local low = tostring(math.floor(lo))
    if hi <= 0 then return low end
    return tostring(math.floor(hi)) .. string.rep("0", 9 - #low) .. low
end

-- 一次到期的識別：租約 id＋paidUntil（續租後再到期是新的一次）。paidUntil 用整數十進位字串，不走 tostring（13 位數會變科學記號）
local function leaseKey(id, paidUntil)
    if MSH.isFinite(paidUntil) and paidUntil >= 0 then return id .. "@" .. decimal(math.floor(paidUntil)) end
    return id
end

-- 租約分項（VM-RL:17-35）；任何一筆不合（不是 table、quantity 不是非負整數）回 nil，呼叫端什麼都不改。
-- hold＝有待確認、系統暫停或凍結的租約：結果未定，不據以停用
local function leases(ent)
    if type(ent.rentals) ~= "table" then return nil end
    local l = { grace = 0, expired = 0, hold = false, graceById = {}, stateById = {}, expiredList = {} }
    for i, x in ipairs(ent.rentals) do
        if type(x) ~= "table" or not count(x.quantity) then return nil end
        local id = x.id ~= nil and tostring(x.id) or ("#" .. i)
        l.stateById[id] = x.state
        if x.state == "grace" then
            l.grace = l.grace + x.quantity
            l.graceById[id] = { q = x.quantity, untilMs = MSH.isFinite(x.graceUntil) and x.graceUntil or nil,
                key = leaseKey(id, x.paidUntil) }
        elseif x.state == "expired" then
            l.expired = l.expired + x.quantity
            l.expiredList[#l.expiredList + 1] = { id = id, q = x.quantity, key = leaseKey(id, x.paidUntil) }
        elseif x.state == "pending" or x.state == "paused_system" or x.state == "frozen" then
            l.hold = true
        end
    end
    return l
end

-- 這位屋主這一級能拿來建新屋的名額、已買與已租幾個，以及價格（使用者 2026-10-15：每級可買、可租各有上限）。
-- buyPrice／rentPrice＝這一級有在賣就帶（名額視窗畫停用的按鈕）；buy／rent＝還沒到上限才帶（QUOTA_FULL 與〔前往付費〕）；
-- full＝讀得到權益、而且可買與可租都到上限（上限 0 也算）。不是 READY、查詢失敗或租約欄位不合＝0、沒有價格、沒有 full
function E.offer(owner, t, cfg)
    local out = { usable = 0, grace = 0, bought = 0, rented = 0 }
    local res = E.read(owner, t)
    local l = res and leases(res.entitlement)
    if l == nil then return out end
    local ent, tc = res.entitlement, cfg.tiers[t]
    out.usable, out.grace = ent.usable, l.grace
    out.bought = count(ent.permanent) and ent.permanent or 0
    -- 付款待確認的租約也算（rentalCommitted），付款還沒完成時再按一次也不會超過上限
    out.rented = count(ent.rentalCommitted) and ent.rentalCommitted or (count(ent.rental) and ent.rental or 0)
    local canBuy, canRent = out.bought < tc.buySlots, out.rented < tc.rentSlots
    out.full = not canBuy and not canRent
    local plan = res.plan
    if type(plan) == "table" and E.tierEnabled(cfg, t) then
        if tc.buy and plan.permanentEnabled == true then
            out.buyPrice = { amount = plan.permanentPrice, currency = plan.permanentCurrency }
            if canBuy then out.buy = out.buyPrice end
        end
        if tc.rent and plan.rentalEnabled == true then
            out.rentPrice = { amount = plan.rentalPrice, currency = plan.rentalCurrency, days = plan.rentalDays }
            if canRent then out.rent = out.rentPrice end
        end
    end
    return out
end

-- 閒置收回用（Idle.lua）：這位屋主這一級的付費名額 { rent = 租用中（含寬限）的名額, buy = 買斷名額 }。
-- 讀不到、欄位不合或有結果未定的租約（待確認、系統暫停、凍結）回 nil：呼叫端當成不知道、不收
function E.coverage(owner, t)
    local res = E.read(owner, t)
    local ent = res and res.entitlement
    local l = ent and leases(ent)
    if l == nil or l.hold or not count(ent.permanent) or not count(ent.rental) then return nil end
    return { rent = ent.rental, buy = ent.permanent }
end

-- 保險租約的讀法（getEntitlement 回覆或 onEntitlementChanged 的快照）：{ ok, paidUntil?, lease?, plan? }；
-- ok=false 讀不到，沒有租約時 paidUntil、lease 是 nil。方案 rentalLimit 1：同時最多一張，保險起見取最晚的 paidUntil
function E.insuranceOf(res)
    local ent = type(res) == "table" and res.entitlement or nil
    if type(ent) ~= "table" or type(ent.rentals) ~= "table" then return { ok = false } end
    local out = { ok = true, plan = type(res.plan) == "table" and res.plan or nil }
    for _, x in ipairs(ent.rentals) do
        if type(x) ~= "table" then return { ok = false } end
        if MSH.isFinite(x.paidUntil) and (out.paidUntil == nil or x.paidUntil > out.paidUntil) then
            out.paidUntil, out.lease = x.paidUntil, x.id ~= nil and tostring(x.id) or nil
        end
    end
    return out
end

-- 這位屋主這一級的保險（現在讀一次）
function E.insurance(owner, t)
    if not E.insureReady then return { ok = false } end
    return E.insuranceOf(E.readProduct(owner, E.insureProduct(t)))
end

-- detail 給屋主的購買資訊（idle.insure）；現在不能買回 nil。ins 是 E.insurance 的回覆
function E.insureOffer(t, cfg, ins)
    if not cfg.idleInsure or not E.insureReady or E.effectiveStatus() ~= "READY" or not ins.ok then return nil end
    local plan = ins.plan
    if type(plan) ~= "table" or plan.rentalEnabled ~= true or not count(plan.rentalPrice) then return nil end
    return { product = E.insureProduct(t), tier = t, price = plan.rentalPrice, currency = plan.rentalCurrency,
        lease = ins.lease, maxDays = E.INSURE_MAX_DAYS }
end

-- ===== validatePurchase（§1.3 第 67 行；使用者 2026-10-15 改成每級上限）=====
-- 名額數不變（續租仍有效的租約）或付款後總數不超過該級付費間數（含 lapsed，恢復停用的屋）→ 放行；其餘照該級可買、
-- 可租的上限（Tier<N>BuySlots／RentSlots），上限是 0＝這種不賣。調低上限前已經買、租的照常可用與續租，只擋新的。
-- 不看 health：設定出錯時不能連自動續租也擋掉。保險產品交給 Idle.canInsure。
function E.validatePurchase(username, productId, kind, quantity, projected)
    if E.effectiveStatus() ~= "READY" then return false, CODE.ECONOMY_UNAVAILABLE end
    local p = type(projected) == "table" and projected or {}
    local perm = count(p.permanent) and p.permanent or 0
    local rent = count(p.rental) and p.rental or 0
    local it = E.insureTierOf(productId)
    if it ~= nil then
        if MSH.Idle == nil or type(username) ~= "string" then return false, CODE.INSURE_CLOSED end
        return MSH.Idle.canInsure(username, it, kind)
    end
    local t = E.tierOf(productId)
    if t == nil or type(username) ~= "string" then return false, "TIER_DISABLED" end
    local cfg = MSH.Settings.get()
    local tc = cfg.tiers[t]
    -- 續租還有效的租約時名額數不變：projection 的 usable 是付款前的（ECEntitlements.lua:850-858）
    if count(p.usable) and perm + rent <= p.usable then return true end
    -- 私檔只影響 1 級新增名額的認列；有效租約按原額續租不依賴個人免費上限。
    if t == 1 and MSH.Registry.privateUnreadable then return false, CODE.ECONOMY_UNAVAILABLE end
    local by = MSH.Claims.paidClaims(username, cfg)
    if perm + rent <= #(by[t] or {}) then return true end
    if not E.tierEnabled(cfg, t) then return false, CODE.TIER_DISABLED end
    local cap = kind == "permanent" and tc.buySlots or tc.rentSlots
    if cap > 0 and (kind == "permanent" and perm or rent) <= cap then return true end
    return false, cap > 0 and CODE.TIER_FULL or CODE.KIND_CLOSED
end

-- ===== 停用、恢復、釋出 =====

local function notify(rec, sends)
    local id, owner = rec.claimId, rec.owner
    sends[#sends + 1] = function()
        local p = MSH.Native.onlinePlayer(owner)
        if p then sendServerCommand(p, MSH.MODULE, "changed", { claimId = id }) end   -- LuaManager.java:8898-8902
    end
end

local function lapse(rec, now, sends)
    rec.lifecycle, rec.lapsedAt = LC.LAPSED, now
    MSH.Registry.touch(rec)
    MSH.Audit.write("LAPSED", { actor = rec.owner, claimId = rec.claimId, code = "RENT_EXPIRED" })
    notify(rec, sends)
end

local function restore(rec, why, sends)
    rec.lifecycle, rec.lapsedAt = LC.ACTIVE, nil
    MSH.Registry.touch(rec)
    MSH.Audit.write("RESTORED", { actor = rec.owner, claimId = rec.claimId, code = why })
    notify(rec, sends)
end

local function isEmpty(t)
    for _ in pairs(t) do return false end
    return true
end

-- 已算過的到期：Global ModData（GlobalModData.java:112-205），owner → tier → { [leaseKey] = 名額 }
function E.spentOf(owner, t)
    local md = ModData.getOrCreate(E.SPENT_TAG)
    md.owners = md.owners or {}
    local o = md.owners[owner]
    if o == nil then
        o = {}
        md.owners[owner] = o
    end
    local s = o[t]
    if s == nil then
        s = {}
        o[t] = s
    end
    return s, o, md
end

-- 這一輪新結束寬限、還沒算過的名額：現在列為 expired 的，加上看過寬限（或 onChanged 快照裡的 expired）、
-- 寬限截止已過、現在已經不在的（Economy 到期後可能同一次排程就移除，VM-RL:142-143 註解）。寬限截止前消失（退款）不算。
-- 同一次到期只算一次（記在 Global ModData，重開機與 Economy 連續幾輪列著都不重算）；不再列著的租約記錄就刪（每人每級 ≤ 10 張）。
-- hold 時結果未定：不算、不記，看過的寬限租約留到下一輪。
-- ponytail: 看過的寬限租約只記在 RAM；停機期間寬限結束又被 Economy 移除的租約，重開後只擋新增、不停用
local function newlyEnded(owner, t, l, now)
    local w = E.watch[owner] or {}
    E.watch[owner] = w
    local old = w[t] or {}
    if l.hold then
        for id, g in pairs(l.graceById) do old[id] = g end
        w[t] = not isEmpty(old) and old or nil
        return 0
    end
    local spent, o, md = E.spentOf(owner, t)
    local n = 0
    local function take(key, q)
        local used = spent[key] or 0
        if q > used then
            n = n + q - used
            spent[key] = q
        end
    end
    for _, x in ipairs(l.expiredList) do take(x.key, x.q) end
    for id, g in pairs(old) do
        if l.stateById[id] == nil and g.untilMs ~= nil and now >= g.untilMs then take(g.key, g.q) end
    end
    local drop = {}
    for key in pairs(spent) do
        if l.stateById[string.match(key, "^(.-)@") or key] == nil then drop[#drop + 1] = key end
    end
    for _, key in ipairs(drop) do spent[key] = nil end
    if isEmpty(spent) then o[t] = nil end
    if isEmpty(o) then md.owners[owner] = nil end
    w[t] = not isEmpty(l.graceById) and l.graceById or nil
    return n
end

-- 一位屋主一個等級（呼叫端持鎖）。list＝該級付費 claim 由舊到新（含 lapsed；可能是空的：只為了記下結束的名額）。
-- 停用數＝min(超額, 已停用＋新結束)（VM-RL:95-98 的 want，改成相加）；多停用的由舊到新恢復；剩下的停用期滿釋出
function E.evaluateTier(owner, t, list, now, cfg, sends)
    local res = E.read(owner, t)
    local l = res and leases(res.entitlement)
    if l == nil then return end
    local ended = newlyEnded(owner, t, l, now)
    local active, lapsed = {}, {}
    for _, rec in ipairs(list) do
        if rec.lifecycle == LC.LAPSED then lapsed[#lapsed + 1] = rec
        elseif rec.lifecycle == LC.ACTIVE then active[#active + 1] = rec end
    end
    local deficit = #list - res.entitlement.usable
    local want = math.max(0, math.min(deficit, #lapsed + ended))
    local i = #active
    local n = #lapsed
    while n < want and i >= 1 do
        lapse(active[i], now, sends)
        i, n = i - 1, n + 1
    end
    local back = #lapsed - want
    for k = 1, #lapsed do
        local rec = lapsed[k]
        if k <= back then
            restore(rec, "RENEWED", sends)
        elseif MSH.isFinite(rec.lapsedAt) and rec.lapsedAt + cfg.lapseKeepDays * DAY_MS <= now then
            MSH.Lifecycle.release(rec, "LAPSE_EXPIRED", "lapse-" .. rec.claimId, now,
                function(fn) sends[#sends + 1] = fn end)
        end
    end
end

-- 一位屋主；legacy 或已分到免費位的 lapsed 直接恢復（不需要付費名額）。
-- 評估有付費屋的等級、觀察中的等級，以及 extra（通知點名的等級：沒有付費屋也要把結束的名額記下，之後不再算）
function E.evaluate(owner, now, sends, extra)
    if E.effectiveStatus() ~= "READY" then return end
    local cfg = MSH.Settings.get()
    local unknownFree = MSH.Registry.privateUnreadable
    local by, s = MSH.Claims.paidClaims(owner, cfg)
    for _, rec in ipairs(MSH.Registry.byOwner(owner)) do
        if rec.lifecycle == LC.LAPSED and (rec.source == SRC.LEGACY or (s.ids[rec.claimId] and not (unknownFree and rec.deedTier == 1))) then
            restore(rec, "FREE_SLOT", sends)
        end
    end
    local w = E.watch[owner]
    -- 個人免費上限未知時，不能把 1 級屋當付費屋停用，也不能把到期事件記為已處理。
    for t = unknownFree and 2 or 1, MSH.MAX_TIER do
        if by[t] or (extra and extra[t]) or (w and w[t]) then E.evaluateTier(owner, t, by[t] or {}, now, cfg, sends) end
    end
    w = E.watch[owner]
    if w and isEmpty(w) then E.watch[owner] = nil end
end

function E.restoreAll(sends)
    for _, rec in ipairs(MSH.Registry.list()) do
        if rec.lifecycle == LC.LAPSED then restore(rec, "ECONOMY_ABSENT", sends) end
    end
end

-- 持全域鎖跑 fn(sends)，放鎖後才送網路。BUSY 回 false（呼叫端下次再來）
function E.locked(fn)
    if not S.ready or not MSH.Registry.ready() then return false end
    local sends = {}
    local res = S.withLock(function()
        fn(sends)
        return S.ok()
    end)
    for _, f in ipairs(sends) do
        local ok, err = pcall(f)
        if not ok then MSH.log("economy send failed: " .. tostring(err)) end
    end
    return res.code ~= CODE.BUSY
end

-- 屋主集合：all＝全部有非 legacy claim 的屋主（開服）；否則只看觀察中與有 lapsed 的
local function owners(all)
    local set, list = {}, {}
    for owner in pairs(E.watch) do set[owner] = true end
    for _, rec in ipairs(MSH.Registry.list()) do
        if rec.owner ~= nil and (rec.lifecycle == LC.LAPSED or (all and rec.source ~= SRC.LEGACY)) then
            set[rec.owner] = true
        end
    end
    for owner in pairs(set) do list[#list + 1] = owner end
    return list
end

function E.sweep(now, all)
    if E.status == "ABSENT" then
        E.locked(function(sends) E.restoreAll(sends) end)
        return
    end
    if E.effectiveStatus() ~= "READY" then return end
    local list = owners(all)
    E.locked(function(sends)
        for _, owner in ipairs(list) do E.evaluate(owner, now, sends) end
    end)
end

-- Economy 在權益提交完成後通知（進入寬限、到期、租約移除也會）；在它的 commit 裡，不在這裡改紀錄。
-- 保險帶當下的快照給 Idle（照通知的順序套用：退回上一期之後馬上被移除的租約，上一期的結束時間才不會漏掉）
function E.onChanged(username, productId, snap)
    if E.effectiveStatus() ~= "READY" then return end
    local it = E.insureTierOf(productId)
    if it ~= nil then
        if type(username) == "string" and MSH.Idle then MSH.Idle.noteInsurance(username, it, snap) end
        return
    end
    local t = E.tierOf(productId)
    if type(username) ~= "string" or t == nil then return end
    -- 寬限 0 的租約 Economy 同一次走訪就通知 expired 又移除，下個 tick 讀權益時已經不在：快照裡寬限中與已到期的
    -- 先記進觀察（只動 RAM，不改紀錄），newlyEnded 看到它截止後不在了照樣算；expired＝寬限已過，截止記 0。
    -- 截止前就不在快照裡的是退款：當下丟掉，之後讀取失敗或 hold 拖過截止也不會被當成自然到期
    local l = type(snap) == "table" and type(snap.entitlement) == "table" and leases(snap.entitlement) or nil
    if l ~= nil then
        local w = E.watch[username] or {}
        local seen = w[t] or {}
        local now, refunded = getTimestampMs(), {}
        for id, g in pairs(seen) do
            if l.stateById[id] == nil and g.untilMs ~= nil and now < g.untilMs then refunded[#refunded + 1] = id end
        end
        for _, id in ipairs(refunded) do seen[id] = nil end
        for id, g in pairs(l.graceById) do seen[id] = g end
        for _, x in ipairs(l.expiredList) do seen[x.id] = { q = x.q, untilMs = 0, key = x.key } end
        w[t] = not isEmpty(seen) and seen or nil
        E.watch[username] = not isEmpty(w) and w or nil
    end
    local p = type(E.pending[username]) == "table" and E.pending[username] or {}
    p[t] = true
    E.pending[username] = p
    E.dirty = true
end

function E.tick(now)
    if not E.dirty or E.effectiveStatus() ~= "READY" then return end
    local list = {}
    for owner, tiers in pairs(E.pending) do list[#list + 1] = { owner = owner, tiers = tiers } end
    local done = E.locked(function(sends)
        for _, x in ipairs(list) do E.evaluate(x.owner, now, sends, x.tiers) end
    end)
    if done then
        E.pending, E.dirty = {}, false
    end
end

local function samePlan(a, b)
    for _, k in ipairs(E.PLAN_FIELDS) do
        if a[k] ~= b[k] then return false end
    end
    return true
end

-- 可買／可租大於 0 而方案那種販售關著 → setPlan 打開（開服與每分鐘；改回 0 不關，§1.3 第 58 行），同時把方案的
-- permanentLimit／rentalLimit 拉到天花板：每級上限由本 MOD 判，經濟中心的上限只往上調（調低會讓已經超過的人連續租都被擋，
-- entitlements-api.md「調低 rentalLimit」）。IdleInsure 開著時保險方案照固定欄位開賣；關掉也不改回（已買的照用，新的由
-- validatePurchase 擋）
function E.syncSwitches()
    if E.effectiveStatus() ~= "READY" then return end
    local cfg = MSH.Settings.get()
    for t = 1, MSH.MAX_TIER do
        local tc = cfg.tiers[t]
        if tc.buy or tc.rent then
            local res = E.call("getPlan", E.product(t))
            local plan = res.ok == true and type(res.plan) == "table" and res.plan or nil
            local low = plan and ((plan.permanentLimit or 0) < E.PERMANENT_CEIL or (plan.rentalLimit or 0) < E.RENTAL_CEIL)
            if plan and (low or (tc.buy and plan.permanentEnabled ~= true) or (tc.rent and plan.rentalEnabled ~= true)) then
                local values = E.planOf(plan)
                if tc.buy then values.permanentEnabled = true end
                if tc.rent then values.rentalEnabled = true end
                values.permanentLimit = math.max(values.permanentLimit or 0, E.PERMANENT_CEIL)
                values.rentalLimit = math.max(values.rentalLimit or 0, E.RENTAL_CEIL)
                local r = E.call("setPlan", E.product(t), values,
                    { actor = "source", origin = "source", reason = "Tier" .. t .. " slots" })
                if r.ok == true then
                    MSH.Audit.write("PLAN_SWITCH", { actor = "source", code = E.product(t), detail = tostring(r.revision) })
                else
                    MSH.Audit.throttled("PLAN_SWITCH|" .. t, 3600000, "PLAN_SWITCH_FAILED",
                        { code = E.product(t), detail = tostring(r.error) .. ":" .. tostring(r.field) }, getTimestampMs())
                end
            end
        end
    end
    if not (cfg.idleInsure and E.insureReady) then return end
    for t = 1, MSH.MAX_TIER do
        local res = E.call("getPlan", E.insureProduct(t))
        local plan = res.ok == true and type(res.plan) == "table" and res.plan or nil
        local values = plan and E.insureFixed(E.planOf(plan))
        if values then values.rentalEnabled = true end
        if values and not samePlan(values, plan) then
            local r = E.call("setPlan", E.insureProduct(t), values,
                { actor = "source", origin = "source", reason = "IdleInsure switch" })
            if r.ok == true then
                MSH.Audit.write("PLAN_SWITCH", { actor = "source", code = E.insureProduct(t), detail = tostring(r.revision) })
            else
                MSH.Audit.throttled("PLAN_SWITCH|insure" .. t, 3600000, "PLAN_SWITCH_FAILED",
                    { code = E.insureProduct(t), detail = tostring(r.error) .. ":" .. tostring(r.field) }, getTimestampMs())
            end
        end
    end
end

-- ===== 給其他模組 =====

-- detail 用：{ paid, tier, lapsedAt?, releaseAt? }；沒有屋主（quarantined 孤兒）回 nil
function E.claimInfo(rec)
    if type(rec) ~= "table" or rec.owner == nil then return nil end
    local cfg = MSH.Settings.get()
    local paid = rec.source ~= SRC.LEGACY and not MSH.Claims.slots(rec.owner, cfg).ids[rec.claimId]
    local out = { paid = paid, tier = rec.deedTier }
    if rec.lifecycle == LC.LAPSED and MSH.isFinite(rec.lapsedAt) then
        out.lapsedAt = rec.lapsedAt
        out.releaseAt = rec.lapsedAt + cfg.lapseKeepDays * DAY_MS
    end
    return out
end

-- ===== 指令 =====

local PLAN_TYPES = {
    permanentEnabled = "boolean", permanentCurrency = "string", permanentPrice = "number", permanentLimit = "number",
    rentalEnabled = "boolean", rentalCurrency = "string", rentalPrice = "number", rentalLimit = "number",
    rentalDays = "number", graceHours = "number", reminderHours = "number", autoRenewAllowed = "boolean",
}

S.TYPES.tier = function(v) return MSH.isInt(v) and v >= 1 and v <= MSH.MAX_TIER end
-- 方案：只收 12 個已知欄位、型別對、數字有限、幣別 ^[%w_]+$ ≤ 32；範圍與缺欄由 Economy 判（invalid_plan＋field）
S.TYPES.plan = function(v)
    if type(v) ~= "table" then return false end
    for k, x in pairs(v) do
        local want = PLAN_TYPES[k]
        if want == nil or type(x) ~= want then return false end
        if want == "number" and not MSH.isFinite(x) then return false end
        if want == "string" and (#x > 32 or string.find(x, "^[%w_]+$") == nil) then return false end
    end
    return true
end
S.TYPES.reason = function(v) return type(v) == "string" and #v >= 1 and #v <= 256 and not MSH.hasControl(v) end

-- 建立面板閒置時先顯示的伺服器閘門（第一個符合的）
local function blockedCode(player)
    if MSH.Registry.readOnly or MSH.Health.blocked() then return CODE.HEALTH_BLOCKED end
    if SafeHouse.hasNotSurvivedEnoughToClaim(player) then return CODE.NOT_SURVIVED end   -- SafeHouse.java:852-859
    return nil
end

-- 名額視窗與建立面板的摘要，每一級一筆（使用者 2026-10-15）：免費 n／used、可買與可租的上限和已有幾個、佔名額的間數
-- （owned＝免費＋付費）與最多幾間（max＝免費＋可買＋可租；之前已買、已租超過上限的照實算）。
-- 關閉的等級（TiersEnabled 調低、改成免費建立）還有付費屋時照樣列出：validatePurchase 放行續租，名額視窗是玩家
-- 唯一能續租、開關自動續租的地方，不列出來租約就只能到期（2026-10-12 使用者問移除等級的影響時查到）。
-- 這種等級 offer 不帶價格，畫面上沒有買斷／租用新名額的按鈕；不能再建新的，最多就是已有的間數
function E.slots(ctx)
    local cfg = MSH.Settings.get()
    local by, s = MSH.Claims.paidClaims(ctx.who, cfg)
    local tiers = {}
    for t = 1, MSH.MAX_TIER do
        local enabled, paid = E.tierEnabled(cfg, t), #(by[t] or {})
        if enabled or paid > 0 then
            local tc, f = cfg.tiers[t], s.tiers[t]
            local o = E.offer(ctx.who, t, cfg)
            tiers[#tiers + 1] = { tier = t, enabled = enabled,
                free = { n = f.n, used = f.used },
                buy = { n = tc.buySlots, have = o.bought, open = o.buy ~= nil },
                rent = { n = tc.rentSlots, have = o.rented, open = o.rent ~= nil },
                owned = f.used + paid,
                max = enabled and (f.n + math.max(tc.buySlots, o.bought) + math.max(tc.rentSlots, o.rented))
                    or (f.used + paid),
                usable = o.usable, paid = paid, grace = o.grace, full = o.full == true,
                buyPrice = o.buyPrice, rentPrice = o.rentPrice }
        end
    end
    return S.ok({ economy = E.effectiveStatus(), blocked = blockedCode(ctx.player), tiers = tiers })
end

-- 付費頁只列 Economy 啟用中的幣別（使用者 2026-10-11）：停用的幣別付款會被拒（currency_disabled，Economy
-- ECEntitlements.lua:791-792）。讀伺服器 facade MinidoracatEconomy.v1.currencies()：回 { id, enabled, ... } 陣列、
-- 照 Economy 的排序（ECIntegration.lua:451-454、:547-557，ECConfig.lua:300-326）。讀不到或 Economy 資料還沒載入
-- （回空表）時退回開服時讀的全部幣別；全部停用時回空表，付費頁照樣顯示目前的幣別已停用。
function E.enabledCurrencies()
    local api = E.api()
    local ok, list = false, nil
    if api ~= nil and type(api.currencies) == "function" then ok, list = pcall(api.currencies) end
    if not ok or type(list) ~= "table" or #list == 0 then return E.currencies end
    local out = {}
    for _, c in ipairs(list) do
        if type(c) == "table" and type(c.id) == "string" and c.enabled ~= false then out[#out + 1] = c.id end
    end
    return out
end

function E.adminPlans()
    local out = { economy = E.effectiveStatus(), currencies = E.currencies, tiers = {}, insureReady = false }
    if out.economy ~= "READY" then return S.ok(out) end
    out.currencies = E.enabledCurrencies()
    out.insureReady = E.insureReady == true
    local function view(res)
        local lc = res.lastChange
        return { plan = E.planOf(res.plan), revision = res.plan.revision, provisional = res.plan.provisional == true,
            lastChange = type(lc) == "table" and { actor = lc.actor, origin = lc.origin, at = lc.at, reason = lc.reason,
                revision = lc.revision } or nil }
    end
    for t = 1, MSH.MAX_TIER do
        local res = E.call("getPlan", E.product(t))
        if res.ok ~= true or type(res.plan) ~= "table" then return S.fail(CODE.ECONOMY_UNAVAILABLE) end
        local row = view(res)
        row.tier = t
        if out.insureReady then
            local ri = E.call("getPlan", E.insureProduct(t))
            if ri.ok ~= true or type(ri.plan) ~= "table" then return S.fail(CODE.ECONOMY_UNAVAILABLE) end
            row.insure = view(ri)
        end
        out.tiers[#out.tiers + 1] = row
    end
    return S.ok(out)
end

-- 錯誤對應照 VM-PS:345-351
-- product＝"insure"：保險方案只收每日價與幣別，開賣照 IdleInsure（syncSwitches），其餘欄位固定（E.insureFixed）
function E.adminSetPlan(ctx)
    local a = ctx.args
    if E.effectiveStatus() ~= "READY" then return S.fail(CODE.ECONOMY_UNAVAILABLE) end
    local product, values = E.product(a.tier), E.planOf(a.values)
    -- 每人上限由本 MOD 判，方案的上限固定是天花板（付費頁不再給改；舊客戶端送來小的也拉回去）
    values.permanentLimit = math.max(MSH.isFinite(values.permanentLimit) and values.permanentLimit or 0, E.PERMANENT_CEIL)
    values.rentalLimit = math.max(MSH.isFinite(values.rentalLimit) and values.rentalLimit or 0, E.RENTAL_CEIL)
    if a.product == "insure" then
        if not E.insureReady then return S.fail(CODE.ECONOMY_UNAVAILABLE) end
        product = E.insureProduct(a.tier)
        local cur = E.call("getPlan", product)
        if cur.ok ~= true or type(cur.plan) ~= "table" then return S.fail(CODE.ECONOMY_UNAVAILABLE) end
        values.rentalEnabled = cur.plan.rentalEnabled == true
        values = E.insureFixed(values)
    end
    local res = E.call("setPlan", product, values,
        { actor = ctx.who, origin = "admin", reason = a.reason, expectedRevision = a.expectedRevision })
    if res.ok ~= true then
        if res.error == "stale_revision" then return S.fail(CODE.STALE_REVISION) end
        if res.error == "invalid_plan" or res.error == "unknown_fields" then
            return S.fail(CODE.INVALID_PLAN, { field = res.field })
        end
        return S.fail(CODE.ECONOMY_UNAVAILABLE)
    end
    local changed = type(res.changed) == "table" and res.changed or {}
    MSH.Audit.write("ADMIN_PLAN", { actor = ctx.who, code = product,
        detail = table.concat(changed, ",") .. " " .. tostring(a.reason or "-") })
    return S.ok({ tier = a.tier, product = a.product or "tier", revision = res.revision, changed = changed })
end

S.define("slots", { kind = "query", cooldownMs = 500, fields = {}, run = function(ctx) return MSH.Economy.slots(ctx) end })
S.define("adminPlans", { kind = "query", admin = true, fields = {}, run = function() return MSH.Economy.adminPlans() end })
S.TYPES.productKind = function(v) return v == "tier" or v == "insure" end
S.define("adminSetPlan", { kind = "mutation", admin = true, whenBlocked = true,
    fields = { tier = "tier", values = "plan", expectedRevision = "revision", reason = "reason?", product = "productKind?" },
    run = function(ctx) return MSH.Economy.adminSetPlan(ctx) end })

S.hook("serverStarted", "economy", function()
    local E2 = MSH.Economy
    E2.init()
    E2.syncSwitches()
    E2.sweep(getTimestampMs(), true)
end)
S.hook("tick", "economy", function(now) MSH.Economy.tick(now) end)
S.hook("minute", "economy", function(now)
    MSH.Economy.syncSwitches()
    MSH.Economy.sweep(now, false)
end)
