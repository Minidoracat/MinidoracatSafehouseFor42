-- MinidoracatSafehouse/Admin.lua：管理員指令（計畫 §10.6）與沙盒選項寫回／每分鐘比對（§7.1）。
-- 全部指令 admin = true（分派器以 Capability.CanSetupSafehouses 判斷）；mutation 都標 whenBlocked：
-- blocked mode 照常修設定、代為放棄與 targeted recovery（§5、§6.2）。
-- 沙盒寫回照 VehicleManager writeSandbox／saveSandbox（MinidoracatVehicleManager_Server.lua:307-331）：
--   全部 set 完只 toLua＋存一次檔；存檔不是 true 就還原舊值、回 SAVE_FAILED；成功才把整份快照 sandboxSync 給在線玩家。
-- 原版伺服器設定畫面直接改 SandboxVars 沒有 Lua 事件（VM :270-273 註解），所以每分鐘比對一次（VM S.watchSandbox :285-305）。
-- 玩家清單（§10.6「玩家」）：名單平時照小寫名字排好，有變動才補插入；查詢只篩選、切頁，不排序。

if isClient() then return end

require "MinidoracatSafehouse/Contract"
require "MinidoracatSafehouse/Settings"
require "MinidoracatSafehouse/Audit"
require "MinidoracatSafehouse/Registry"
require "MinidoracatSafehouse/Native"
require "MinidoracatSafehouse/Health"
require "MinidoracatSafehouse/Lifecycle"
require "MinidoracatSafehouse/Server"
require "MinidoracatSafehouse/Journal"
require "MinidoracatSafehouse/Claims"

local MSH = MinidoracatSafehouse
local A = MSH.Admin or {}
MSH.Admin = A

local S = MSH.Srv
local Settings = MSH.Settings
local CODE = MSH.CODE
local LC = MSH.LIFECYCLE

A.PAGE_ROWS = 50          -- 每頁 50 列（Economy Id.LOGINS_PAGE；最壞一頁約 25 KB，§10.6）
A.BULK_INSERT = 64        -- 一次新增超過這麼多名字就整份重排一次，不逐筆二分插入
A.FILTERS = { all = true, owners = true, overrides = true }

-- ===== 沙盒選項 =====

-- 送整份快照給每位在線玩家（getOnlinePlayers LuaManager.java:4474；sendServerCommand(player, ...) :8902-8906）
function A.pushSync(snapshot)
    local list = getOnlinePlayers()
    for i = 0, list:size() - 1 do
        sendServerCommand(list:get(i), MSH.MODULE, "sandboxSync", snapshot)
    end
end

-- SandboxOptions.set（未知選項名或 nil 值丟 IllegalArgumentException，SandboxOptions.java:568-578）→ toLua（:279-285）→
-- saveServerLuaFile（:679-681，I/O 錯誤回 false）；getSandboxOptions LuaManager.java:5836、getServerName :4116
local function writeAll(opts, values)
    for k, v in pairs(values) do opts:set(Settings.optionName(k), v) end
    opts:toLua()
    return opts:saveServerLuaFile(getServerName())
end

-- 兩份快照中值不同的鍵（照 OPTIONS 固定順序，不必排序）
local function changedKeys(old, new)
    local keys = {}
    for _, o in ipairs(Settings.OPTIONS) do
        if old[o.key] ~= new[o.key] then keys[#keys + 1] = o.key end
    end
    return keys
end

-- 每分鐘：原版設定畫面改過就寫 audit 並重送快照（自己的寫入已先更新 seen，不會重複 audit）
function A.sandboxWatch()
    local cur = Settings.snapshot()
    local old = A.seen
    A.seen = cur
    if old == nil then return end
    local keys = changedKeys(old, cur)
    if #keys == 0 then return end
    MSH.Audit.write("SANDBOX_CHANGED", { actor = "SANDBOX", detail = table.concat(keys, ",") })
    A.pushSync(cur)
end

-- ===== 全服用量（卡 #484）=====

-- registry 唯讀時回 nil：沒驗過的資料不解讀（tombs 可能不是表），而且復原唯讀的名單投影不快取、會一間一間重掃原生清單
function A.usage()
    local R = MSH.Registry
    if not R.ready() then return nil end
    return { CLAIMS = R.liveCount(), NAMES = MSH.Claims.rosterNames(nil), RECORDS = R.tombstoneCount() }
end

-- 每分鐘（排在 tombstoneGc 之後）：到 CAPACITY_WARN 和 100% 各寫一行稽核、各提示一次。沒有管理員在線就留到有人在線；
-- 比門檻低 CAPACITY_REARM 個百分點才重新計（滿了又空一間、再滿，不會一直提示）。只記在記憶體，重開伺服器後會再提示一次
A.CAPACITY_REARM = 5
A.capacity = A.capacity or {}      -- id → { level＝已到的門檻, told＝已提示的門檻 }
function A.capacityWatch()
    local used = A.usage()
    if used == nil then return end
    for _, c in ipairs(MSH.CAPACITY) do
        local n, limit = used[c.id], MSH.LIMIT[c.limit]
        local pct = n * 100 / limit
        local st = A.capacity[c.id] or { level = 0, told = 0 }
        A.capacity[c.id] = st
        local level = 0
        for _, t in ipairs({ MSH.CAPACITY_WARN, 100 }) do
            if pct >= t or (st.level >= t and pct > t - A.CAPACITY_REARM) then level = t end
        end
        if level > st.level then
            MSH.Audit.write("CAPACITY", { code = c.id .. "_" .. level, detail = n .. "/" .. limit })
        end
        st.level, st.told = level, math.min(st.told, level)
        if level > st.told and MSH.Audit.alertAdmins("CAPACITY_" .. c.id, n .. "," .. limit) > 0 then st.told = level end
    end
end

local function exclusionStatus()
    local ex = MSH.Exclusions
    local st = ex and ex.status and ex.status() or {}
    return st.resourceApi == true, st.parkingApi == true
end

-- health detail（§12.4）：收斂健康度（Reconcile.health，有就併入）、被節流壓下的 audit 數、最後一次 recovery、
--   每個伺服器設定的目前值與要改成的值（Health.current／wants；面板「設定｜目前值｜建議值｜原因」表、
--   〔修正伺服器設定〕與逐項〔套用〕）
S.define("adminOptions", { kind = "query", admin = true, fields = {}, run = function()
    local H = MSH.Health
    local resourceApi, parkingApi = exclusionStatus()
    local health = { blocked = H.blocked(), blockers = H.state.blockers, warnings = H.state.warnings, hostile = H.isHostile(),
        wants = H.wants(), current = H.current(), suppressed = MSH.Audit.suppressed, lastRecovery = A.lastRecovery }
    local Rc = MSH.Reconcile
    if Rc and Rc.health then
        for k, v in pairs(Rc.health()) do health[k] = v end
    end
    return S.ok({
        values = Settings.snapshot(),
        settingsWarnings = H.state.settingsWarnings,
        health = health,
        resourceApi = resourceApi,
        parkingApi = parkingApi,
    })
end })

S.define("adminSetOptions", { kind = "mutation", admin = true, whenBlocked = true, fields = { changes = "changes" },
    run = function(ctx)
        local changes = ctx.args.changes
        local ok, key, reason = Settings.validateChanges(changes)
        if not ok then return S.fail(CODE.BAD_OPTION, { key = key, reason = reason }) end
        local old = Settings.snapshot()
        local opts = getSandboxOptions()
        local wrote, saved = pcall(writeAll, opts, changes)
        if not wrote or saved ~= true then
            local back = {}
            for k in pairs(changes) do back[k] = old[k] end   -- 舊值是 nil 的鍵（選項檔缺）無法 set，只能略過
            local restored, persisted = pcall(writeAll, opts, back)
            MSH.log("sandbox save failed: " .. tostring(saved) .. " restored=" .. tostring(restored and persisted == true))
            return S.fail(CODE.SAVE_FAILED)
        end
        local snapshot = Settings.snapshot()
        A.seen = snapshot   -- 先更新比對基準：每分鐘比對不把自己的寫入當成外部改動
        local keys = {}
        for _, o in ipairs(Settings.OPTIONS) do
            if changes[o.key] ~= nil then keys[#keys + 1] = o.key end
        end
        MSH.Audit.write("ADMIN_OPTIONS", { actor = ctx.who, detail = table.concat(keys, ",") })
        ctx.defer(function() A.pushSync(snapshot) end)
        return S.ok({ values = snapshot })
    end })

-- ===== 玩家清單 =====
-- 名單＝knownNames ∪ 佔位中 claim 的屋主 ∪ overrides；entry = { name, lower }。
-- R.namesVersion（名冊／上限寫入）或 registry generation（claim 變動）有變才重算；
-- 第一次（或大量新增）用 sortSafe 排一次，之後新名字二分插入，消失的名字原地刪除（保持順序）。
-- owned[name]＝該玩家佔位中的屋（不含 tombstone 與 malformed，照 claimId 小到大），給玩家頁〔查看〕〔代為放棄…〕；
--   全服受 MAX_CLAIMS 限制，一頁 50 列的回覆不會因此變大太多。

A.names = A.names or { list = {}, at = {}, used = {}, owned = {} }

local function before(a, b)
    if a.lower ~= b.lower then return a.lower < b.lower end
    return a.name < b.name
end

local function insertSorted(list, e)
    local lo, hi = 1, #list + 1
    while lo < hi do
        local mid = math.floor((lo + hi) / 2)
        if before(list[mid], e) then lo = mid + 1 else hi = mid end
    end
    table.insert(list, lo, e)
end

function A.refreshNames()
    local R = MSH.Registry
    local ix = A.names
    local ver, gen = R.namesVersion or 0, R.md.generation
    if ix.version == ver and ix.generation == gen and ix.owned ~= nil then return ix end
    local want, used, owned = {}, {}, {}
    for name in pairs(R.knownNames) do want[name] = true end
    for name in pairs(R.overrides) do want[name] = true end
    -- 直接走 claims（R.list 會排序；這裡只計數）
    for id, rec in pairs(R.md.claims) do
        if MSH.isInt(id) and type(rec) == "table" and R.isLive(rec) and type(rec.owner) == "string" then
            want[rec.owner] = true
            used[rec.owner] = (used[rec.owner] or 0) + 1
            if rec.rects ~= nil then
                local list = owned[rec.owner] or {}
                owned[rec.owner] = list
                local row = { claimId = rec.claimId, title = rec.title, revision = rec.revision, lifecycle = rec.lifecycle,
                    tier = rec.deedTier }
                local i = #list
                while i >= 1 and list[i].claimId > row.claimId do list[i + 1] = list[i]; i = i - 1 end
                list[i + 1] = row
            end
        end
    end
    local kept, dropped = {}, false
    for _, e in ipairs(ix.list) do
        if want[e.name] then kept[#kept + 1] = e else dropped = true; ix.at[e.name] = nil end
    end
    if dropped then ix.list = kept end
    local fresh = {}
    for name in pairs(want) do
        if ix.at[name] == nil then fresh[#fresh + 1] = { name = name, lower = string.lower(name) } end
    end
    if #ix.list == 0 or #fresh > A.BULK_INSERT then
        for _, e in ipairs(fresh) do ix.list[#ix.list + 1] = e; ix.at[e.name] = e end
        MSH.sortSafe(ix.list, before)
    else
        for _, e in ipairs(fresh) do insertSorted(ix.list, e); ix.at[e.name] = e end
    end
    ix.used, ix.owned, ix.version, ix.generation = used, owned, ver, gen
    return ix
end

S.define("adminPlayers", { kind = "query", admin = true, cooldownMs = 500,
    fields = { query = "query?", filter = "word?", page = "page?" },
    run = function(ctx)
        local filter = ctx.args.filter or "all"
        if not A.FILTERS[filter] then return S.fail(CODE.BAD_ARGS) end
        local R = MSH.Registry
        local ix = A.refreshNames()
        local q = ctx.args.query
        local needle = (q ~= nil and q ~= "") and string.lower(q) or nil
        local hits = {}
        for _, e in ipairs(ix.list) do
            if (needle == nil or string.find(e.lower, needle, 1, true))
                and (filter == "all" or (filter == "owners" and (ix.used[e.name] or 0) > 0)
                    or (filter == "overrides" and R.overrides[e.name] ~= nil)) then
                hits[#hits + 1] = e
            end
        end
        local total = #hits
        local pages = math.max(1, math.ceil(total / A.PAGE_ROWS))
        local page = math.min(ctx.args.page or 1, pages)
        local cfg = Settings.get()
        local rows = {}
        for i = (page - 1) * A.PAGE_ROWS + 1, math.min(total, page * A.PAGE_ROWS) do
            local e = hits[i]
            local o = R.override(e.name)
            rows[#rows + 1] = { name = e.name, used = ix.used[e.name] or 0, free = o or cfg.tiers[1].freeSlots, override = o or -1,
                claims = ix.owned[e.name] or {} }
        end
        return S.ok({ rows = rows, page = page, pages = pages, total = total })
    end })

S.define("adminSetOverride", { kind = "mutation", admin = true, whenBlocked = true,
    fields = { targetUsername = "username", n = "count" },
    run = function(ctx)
        local name, n = ctx.args.targetUsername, ctx.args.n
        local value = n >= 0 and n or nil
        if not MSH.Registry.setOverride(name, value) then return S.fail(CODE.SAVE_FAILED) end
        MSH.Audit.write("ADMIN_OVERRIDE", { actor = ctx.who, code = tostring(n), detail = name })
        -- 對方在線就推 changed：客戶端重抓清單，開著的名額視窗、建立面板跟著重抓名額（不帶 claimId，管理視窗不重載詳情）
        ctx.defer(function()
            local p = MSH.Native.onlinePlayer(name)
            if p then sendServerCommand(p, MSH.MODULE, "changed", {}) end   -- LuaManager.java:8898-8902
        end)
        return S.ok({ targetUsername = name, n = n })
    end })

-- ===== 代為放棄、targeted recovery =====

-- 佔位中的紀錄；已放棄（只剩 tombstone）回 WRONG_LIFECYCLE，從沒有過回 NOT_FOUND
local function liveRecord(id)
    local R = MSH.Registry
    local rec = R.get(id)
    if rec ~= nil then return rec end
    return nil, S.fail(R.tomb(id) ~= nil and CODE.WRONG_LIFECYCLE or CODE.NOT_FOUND)
end

S.define("adminRelease", { kind = "mutation", admin = true, whenBlocked = true,
    fields = { claimId = "claimId", expectedRevision = "revision?" },
    run = function(ctx)
        local rec, fail = liveRecord(ctx.args.claimId)
        if rec == nil then return fail end
        if rec.lifecycle == LC.RELEASING then return S.fail(CODE.WRONG_LIFECYCLE) end
        if ctx.args.expectedRevision ~= nil and ctx.args.expectedRevision ~= rec.revision then
            return S.fail(CODE.STALE_REVISION, { revision = rec.revision })
        end
        local owner = rec.owner
        local ok, code = MSH.Lifecycle.release(rec, "ADMIN_RELEASE", ctx.args.requestId, ctx.now, ctx.defer)
        if not ok then return S.fail(code, { claimId = rec.claimId }) end
        MSH.Audit.write("ADMIN_RELEASE", { actor = ctx.who, claimId = rec.claimId, detail = owner })
        return S.ok({ claimId = rec.claimId })
    end })

-- 原生名單收斂成紀錄應有的人（不用 kick：收斂路徑不傳送真實玩家，§6.2）；
-- SafeHouse.removePlayer／addPlayer（SafeHouse.java:299、292）
local function fixRoster(house, rec)
    local desired = MSH.Native.desiredPlayers(rec)
    local want = {}
    for _, u in ipairs(desired) do want[u] = true end
    for _, u in ipairs(MSH.Native.players(house)) do
        if not want[u] then house:removePlayer(u) end
    end
    for _, u in ipairs(desired) do house:addPlayer(u) end
end

-- rebind：quarantined → active。同標記的每個原生都要對得上紀錄的某一塊（範圍相同；採用它的建立時間當指紋並修名單），
-- 對不上或同一塊有兩個 → 留在 quarantined；缺的塊照紀錄補建（補建失敗就還原 owner、不轉 active）。
-- malformed（沒有合法範圍）沒有東西可以對或重建，只能 release。
local function rebind(ctx, rec)
    local N, R = MSH.Native, MSH.Registry
    if rec.rects == nil then
        return S.fail(CODE.WRONG_LIFECYCLE, { claimId = rec.claimId, reason = "MALFORMED" })
    end
    local owner = ctx.args.targetUsername or rec.owner
    if owner == nil then return S.fail(CODE.BAD_USER, { claimId = rec.claimId }) end
    local idx = N.index()
    local entries, missing = {}, false
    for i = 1, #rec.rects do entries[i] = false end
    for _, e in ipairs(idx.byClaim[rec.claimId] or {}) do
        local hit = nil
        for i, p in ipairs(rec.rects) do
            if MSH.Rect.equals(p, e.rect) then
                hit = i
                break
            end
        end
        if hit == nil or entries[hit] then
            return S.fail(CODE.WRONG_LIFECYCLE, { claimId = rec.claimId, reason = "NATIVE_MISMATCH" })
        end
        entries[hit] = e
    end
    for i = 1, #entries do
        if not entries[i] then missing = true end
    end
    local oldOwner = rec.owner
    rec.owner = owner
    if missing then
        local ok, why = MSH.Lifecycle.rebuild(rec, idx, ctx.defer, entries)
        if not ok then
            rec.owner = oldOwner
            local code = why == CODE.NATIVE_FAILED and CODE.NATIVE_FAILED or CODE.WRONG_LIFECYCLE
            return S.fail(code, { claimId = rec.claimId, reason = why })
        end
    end
    for i, e in ipairs(entries) do
        if e then
            local house = e.house
            rec.rects[i].created = house:getDatetimeCreated()   -- SafeHouse.java:681
            fixRoster(house, rec)
            ctx.defer(function() N.broadcast(house) end)
        end
    end
    rec.lifecycle = LC.ACTIVE
    rec.quarantineReason, rec.recovered, rec.candidates = nil, nil, nil
    R.touch(rec)
    return S.ok({ claimId = rec.claimId, revision = rec.revision })
end

-- release 走 forceRelease：不看指紋，連 DUPLICATE／MISMATCH／malformed 的原生一起移除（§6 狀態圖 quarantined → released）
S.define("adminRecover", { kind = "mutation", admin = true, whenBlocked = true,
    fields = { claimId = "claimId", action = "word", targetUsername = "username?" },
    run = function(ctx)
        local action = ctx.args.action
        if action ~= "release" and action ~= "rebind" then return S.fail(CODE.BAD_ARGS) end
        local rec, fail = liveRecord(ctx.args.claimId)
        if rec == nil then return fail end
        if rec.lifecycle ~= LC.QUARANTINED then return S.fail(CODE.WRONG_LIFECYCLE) end
        local res
        if action == "release" then
            local ok, code = MSH.Lifecycle.forceRelease(rec, "ADMIN_RECOVER", ctx.args.requestId, ctx.now, ctx.defer)
            res = ok and S.ok({ claimId = rec.claimId }) or S.fail(code, { claimId = rec.claimId })
        else
            res = rebind(ctx, rec)
        end
        A.lastRecovery = { claimId = rec.claimId, action = action, code = res.code, at = ctx.now }
        if res.ok then
            MSH.Audit.write("ADMIN_RECOVER", { actor = ctx.who, claimId = rec.claimId, code = action, detail = rec.owner })
        end
        return res
    end })

-- 不是 active 的紀錄（quarantined 含 malformed／recovered、lapsed、releasing），給 targeted recovery 挑對象；
-- 筆數以 MAX_CLAIMS＋malformed 為上限，不分頁。crash＝這次開機當機補回的間數（Journal.lua）
S.define("adminClaims", { kind = "query", admin = true, fields = {}, run = function()
    local rows = {}
    for _, rec in ipairs(MSH.Registry.listAll()) do
        if rec.lifecycle ~= LC.ACTIVE then
            rows[#rows + 1] = { claimId = rec.claimId, lifecycle = rec.lifecycle, quarantineReason = rec.quarantineReason,
                owner = rec.owner, rects = rec.rects and MSH.Rect.copyList(rec.rects) or nil,
                candidates = rec.candidates }
        end
    end
    return S.ok({ claims = rows, crash = MSH.Journal.status(), usage = A.usage() })
end })

S.hook("startup", "adminSandboxSeen", function() A.seen = Settings.snapshot() end)
S.hook("minute", "sandboxWatch", function() A.sandboxWatch() end)
S.hook("minute", "capacity", function() A.capacityWatch() end, 60)
