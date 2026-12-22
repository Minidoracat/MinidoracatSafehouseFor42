-- MinidoracatSafehouse/Registry.lua：canonical registry（Global ModData，公開）與伺服器私有儲存（檔案）。
-- registry 是 managed／legacy 安全屋的唯一真相，伺服器是唯一寫入者（計畫 §4.2）：
--   任何已登入的客戶端都能 ModData.request 整張表（GlobalModData.java:180-197；本 MOD 自己不抓，查屋主走 owners），
--   所以只放刻意公開的資料；
--   客戶端 transmit 同 tag 時 Java 只觸發 OnReceiveGlobalModData、不寫回（GlobalModDataPacket.java:45-55），本 MOD 不聽這個事件。
-- 私有資料（個人上限、離線分享名冊、重生點）不進 Global ModData 也不進沙盒，
-- 私有檔按行追加；42.23 起逐檔核對來源與提交結果，不把讀得到的舊檔當成追加目標。

if isClient() then return end

require "MinidoracatSafehouse/Contract"
require "MinidoracatSafehouse/Audit"

local MSH = MinidoracatSafehouse
local R = MSH.Registry or {}
MSH.Registry = R

local LC = MSH.LIFECYCLE
local Rect = MSH.Rect

local VALID_LIFECYCLE = {}
for _, v in pairs(LC) do VALID_LIFECYCLE[v] = true end
local VALID_SOURCE = {}
for _, v in pairs(MSH.SOURCE) do VALID_SOURCE[v] = true end

-- ===== 公開 registry =====

local function validGrants(g)
    if type(g) ~= "table" then return false end
    for i = 1, #g do
        local e = g[i]
        if type(e) ~= "table" or type(e.user) ~= "string" or not MSH.isInt(e.bits) then return false end
    end
    return true
end

-- 範圍的每一塊 { x, y, w, h, created }：created 是那塊原生的 getDatetimeCreated（指紋，§4.2；沒有就是 nil）
local function validPieces(rects)
    if type(rects) ~= "table" then return false end
    local n = #rects
    if n < 1 or n > MSH.LIMIT.MAX_PIECES then return false end
    for i = 1, n do
        local p = rects[i]
        if not Rect.valid(p) or (p.created ~= nil and not MSH.isFinite(p.created)) then return false end
    end
    return true
end

function R.copyPieces(rects)
    local out = {}
    for i, p in ipairs(rects) do out[i] = { x = p.x, y = p.y, w = p.w, h = p.h, created = p.created } end
    return out
end

-- schema 2 的單筆檢查；不合格的整筆轉 quarantined（不當 foreign、不當 released，§4.2）。
-- malformed（沒有合法範圍）的 quarantined 本身合格：不然每次開機都會被再包一層 raw
function R.validRecord(id, rec)
    if type(rec) ~= "table" then return false end
    if not MSH.isInt(id) or id < 1 or rec.claimId ~= id then return false end
    if not MSH.isInt(rec.revision) or rec.revision < 0 then return false end
    if not VALID_LIFECYCLE[rec.lifecycle] then return false end
    if rec.malformed then
        if rec.lifecycle ~= LC.QUARANTINED or rec.rects ~= nil then return false end
    elseif not validPieces(rec.rects) then
        return false
    end
    if type(rec.title) ~= "string" then return false end
    if not MSH.isInt(rec.deedTier) or rec.deedTier < 1 or rec.deedTier > MSH.MAX_TIER then return false end
    if not VALID_SOURCE[rec.source] then return false end
    if rec.owner == nil then
        if rec.lifecycle ~= LC.QUARANTINED then return false end
    elseif type(rec.owner) ~= "string" then
        return false
    end
    if not validGrants(rec.grants) then return false end
    if rec.factionShare ~= nil and type(rec.factionShare) ~= "table" then return false end
    if rec.operation ~= nil and type(rec.operation) ~= "table" then return false end
    if not MSH.isInt(rec.bootSeen) then return false end
    if not MSH.isFinite(rec.createdAt) then return false end
    return true
end

-- 不合格的紀錄：原內容整份搬到 raw（不猜、不刪），本體換成欄位齊全的 quarantined，讓其他模組照常運作；
-- 沒有合法範圍的標 malformed，不佔範圍、不進 R.list()，只在 R.listAll() 給管理員 targeted recovery（§4.2）
local function quarantineMalformed(md, id, rec)
    if not MSH.isInt(id) or id < 1 then
        MSH.Audit.write("QUARANTINE", { claimId = id, code = "MALFORMED_KEY" })
        return
    end
    local raw = type(rec) == "table" and rec or { value = tostring(rec) }
    local rects = type(rec) == "table" and validPieces(rec.rects) and R.copyPieces(rec.rects) or nil
    md.claims[id] = {
        claimId = id,
        revision = (type(rec) == "table" and MSH.isInt(rec.revision) and rec.revision >= 0) and rec.revision or 0,
        lifecycle = LC.QUARANTINED,
        quarantineReason = "MALFORMED",
        malformed = rects == nil or nil,
        rects = rects,
        title = "",
        deedTier = 1,
        owner = type(raw.owner) == "string" and raw.owner or nil,
        source = MSH.SOURCE.DEED,
        grants = {},
        bootSeen = md.bootSeq,
        createdAt = MSH.isFinite(raw.createdAt) and raw.createdAt or 0,
        raw = raw,
    }
    MSH.Audit.write("QUARANTINE", { claimId = id, code = "MALFORMED" })
end

-- ===== released tombstone：精簡成一個字串，放 md.tombs[claimId] =====
-- 「bootSeen,releasedAt;x,y,w,h,created;x,y,w,h,created…」（每塊一段），沒有的值寫 -1，一塊約 30 bytes。
-- 每間、每筆都用滿硬上限 LIMIT.MAX_PIECES 塊時，1,024 筆加上 384 間佔位中的紀錄（不算分享名單）約 802 KB，放得進 LIMIT.REGISTRY_BYTES（§4.2）；
-- 整筆紀錄當 tombstone 一筆約 400 bytes，放不下。
-- tombstone 只用來判斷「同一代原生是否重現」（每塊的範圍＋建立時間）與 GC（bootSeen、releasedAt），§6.2。
local function num(v)
    if MSH.isFinite(v) then return tostring(v) end
    return "-1"
end

local function encodeTomb(rects, bootSeen, releasedAt)
    local parts = { num(bootSeen) .. "," .. num(releasedAt) }
    for _, p in ipairs(rects or {}) do
        parts[#parts + 1] = table.concat({ num(p.x), num(p.y), num(p.w), num(p.h), num(p.created) }, ",")
    end
    return table.concat(parts, ";")
end

local function decodeTomb(id, s)
    if type(s) ~= "string" then return nil end
    local head, rects = nil, {}
    for part in string.gmatch(s, "[^;]+") do
        local f = {}
        for v in string.gmatch(part, "[^,]+") do f[#f + 1] = tonumber(v) end
        if head == nil then
            if #f ~= 2 then return nil end
            head = f
        else
            local p = #f == 5 and { x = f[1], y = f[2], w = f[3], h = f[4], created = f[5] >= 0 and f[5] or nil } or nil
            if p == nil or not Rect.valid(p) then return nil end
            rects[#rects + 1] = p
        end
    end
    if head == nil then return nil end
    return {
        claimId = id,
        rects = #rects > 0 and rects or nil,
        bootSeen = head[1] >= 0 and head[1] or nil,
        releasedAt = head[2] >= 0 and head[2] or nil,
    }
end

-- schema 1 → 2（一間多塊）：紀錄的 rect＋nativeCreatedAt 變成 rects 的第一塊，releasing 的 operation 同樣換；
-- 舊 tombstone「x,y,w,h,nativeCreatedAt,bootSeen,releasedAt」換成新格式（沒有範圍的只留 bootSeen,releasedAt）。
-- 換不了的（欄位壞掉）照舊交給後面的檢查：紀錄轉 quarantined、tombstone 丟掉並記 audit
local function upgradeFrom1(md)
    for _, rec in pairs(md.claims) do
        if type(rec) == "table" and rec.rects == nil and type(rec.rect) == "table" then
            local r = rec.rect
            rec.rects = { { x = r.x, y = r.y, w = r.w, h = r.h, created = rec.nativeCreatedAt } }
            rec.rect, rec.nativeCreatedAt = nil, nil
            local op = rec.operation
            if type(op) == "table" and type(op.rect) == "table" then
                local o = op.rect
                op.rects = { { x = o.x, y = o.y, w = o.w, h = o.h, created = op.nativeCreatedAt } }
                op.rect, op.nativeCreatedAt = nil, nil
            end
        end
    end
    for id, s in pairs(md.tombs or {}) do
        if type(s) == "string" and not string.find(s, ";", 1, true) then
            local f = {}
            for part in string.gmatch(s, "[^,]+") do f[#f + 1] = part end
            if #f == 7 then
                local head = f[6] .. "," .. f[7]
                md.tombs[id] = f[1] == "-1" and head or (head .. ";" .. table.concat({ f[1], f[2], f[3], f[4], f[5] }, ","))
            end
        end
    end
    MSH.log("registry upgraded from schema 1")
end

-- OnInitGlobalModData：載入或建立 registry。不在這裡判 native 缺漏（native 還沒載入，§6 啟動時序）。
function R.init()
    local md = ModData.getOrCreate(MSH.TAG)
    R.md = md
    R.readOnly, R.recoveryBlocked = false, false
    R.bothRoots, R.blockedBoth, R.storeFault = {}, false, false
    if md.schemaVersion == nil and md.claims == nil then
        md.schemaVersion = MSH.SCHEMA
        md.protocolVersion = MSH.PROTOCOL
        md.generation = 0
        md.nextClaimId = 1
        md.bootSeq = 0
        md.claims = {}
        md.tombs = {}
    end
    -- 比目前新的 schema：整份唯讀、health blocked、不改寫（fail closed，§4.2）
    if not MSH.isInt(md.schemaVersion) or md.schemaVersion > MSH.SCHEMA or type(md.claims) ~= "table"
        or not MSH.isInt(md.nextClaimId) or not MSH.isInt(md.generation) or not MSH.isInt(md.bootSeq)
        or (md.tombs ~= nil and type(md.tombs) ~= "table") then
        R.readOnly = true
        MSH.Audit.write("REGISTRY_READONLY", { detail = "schema " .. tostring(md.schemaVersion) })
        MSH.log("registry is read-only (schema " .. tostring(md.schemaVersion) .. ")")
        return
    end
    if md.schemaVersion == 1 then upgradeFrom1(md) end
    md.schemaVersion = MSH.SCHEMA
    md.protocolVersion = MSH.PROTOCOL
    md.tombs = md.tombs or {}
    local maxId, bad, released, badTombs = 0, {}, {}, {}
    for id, rec in pairs(md.claims) do
        if MSH.isInt(id) and id > maxId then maxId = id end
        if type(rec) == "table" and rec.lifecycle == LC.RELEASED and MSH.isInt(id) then
            released[#released + 1] = id
        elseif not R.validRecord(id, rec) then
            bad[#bad + 1] = id
        end
    end
    -- 舊格式的 released 整筆紀錄 → 精簡 tombstone
    for _, id in ipairs(released) do
        local rec = md.claims[id]
        md.tombs[id] = encodeTomb(type(rec.rects) == "table" and rec.rects or nil, rec.bootSeen, rec.releasedAt)
        md.claims[id] = nil
    end
    for _, id in ipairs(bad) do quarantineMalformed(md, id, md.claims[id]) end
    for id, s in pairs(md.tombs) do
        if MSH.isInt(id) and id > maxId then maxId = id end
        if not MSH.isInt(id) or decodeTomb(id, s) == nil then badTombs[#badTombs + 1] = id end
    end
    for _, id in ipairs(badTombs) do
        md.tombs[id] = nil
        MSH.Audit.write("TOMBSTONE_DROPPED", { claimId = id, code = "MALFORMED" })
    end
    -- claimId 永不重用：nextClaimId 至少是現有最大 id＋1（含 tombstone）
    if md.nextClaimId <= maxId then md.nextClaimId = maxId + 1 end
end

function R.ready()
    return R.md ~= nil and not R.readOnly
end

function R.get(id)
    if R.md == nil or not MSH.isInt(id) then return nil end
    local rec = R.md.claims[id]
    if type(rec) ~= "table" then return nil end
    return rec
end

-- 依 claimId 由小到大走訪佔位中的紀錄；沒有合法 rect 的 malformed 紀錄不在內（見 listAll）
-- 每次呼叫照樣走訪 md.claims 數出符合的紀錄、逐筆確認上一次排好的結果裡有它（claimId 也沒變）；同一批就回同一份陣列，
-- 省掉每次整份排序（指令、名額與每分鐘的工作都會叫，byOwner 也走這裡）。回傳的陣列呼叫端只讀；有變動時換新陣列，
-- 不改舊的（手上拿著舊陣列走訪的呼叫端不受影響）。
local listCache = { md = nil, at = nil, list = nil }

function R.list()
    local md = R.md
    if md == nil then return {} end
    local c = listCache
    local at = c.md == md and c.at or nil
    local n, same = 0, at ~= nil
    for id, rec in pairs(md.claims) do
        if MSH.isInt(id) and type(rec) == "table" and not rec.malformed then
            n = n + 1
            if same and at[rec] ~= rec.claimId then same = false end
        end
    end
    if same and n == #c.list then return c.list end
    local out, pos = {}, {}
    for id, rec in pairs(md.claims) do
        if MSH.isInt(id) and type(rec) == "table" and not rec.malformed then out[#out + 1] = rec end
    end
    MSH.sortSafe(out, function(a, b) return a.claimId < b.claimId end)
    for _, rec in ipairs(out) do pos[rec] = rec.claimId end
    c.md, c.at, c.list = md, pos, out
    return out
end

-- 全部紀錄（含 malformed），給管理員 targeted recovery 與遷移核對
function R.listAll()
    local out = {}
    if R.md == nil then return out end
    for id, rec in pairs(R.md.claims) do
        if MSH.isInt(id) and type(rec) == "table" then out[#out + 1] = rec end
    end
    MSH.sortSafe(out, function(a, b) return a.claimId < b.claimId end)
    return out
end

-- claimId 單調遞增、不重用；交易失敗也會用掉（§4.2、§7.4）
function R.allocId()
    local id = R.md.nextClaimId
    -- 原生標記與網路指令只接受九位編號，耗盡也不能繞回重用。
    if not R.ready() or id > 999999999 then return nil end
    R.md.nextClaimId = id + 1
    return id
end

-- 高水位回復：看到 native 標記的 id 時把 nextClaimId 抬到它之後（recovery matrix，§6.2）
function R.raiseNextId(id)
    if MSH.isInt(id) and R.md.nextClaimId <= id then R.md.nextClaimId = id + 1 end
end

function R.bumpGeneration()
    R.md.generation = R.md.generation + 1
end

function R.newRecord(f)
    return {
        claimId = f.claimId,
        revision = 1,
        lifecycle = f.lifecycle or LC.ACTIVE,
        rects = R.copyPieces(f.rects),
        title = f.title or "",
        deedTier = f.deedTier or 1,
        owner = f.owner,
        source = f.source,
        grants = f.grants or {},
        factionShare = f.factionShare,
        operation = nil,
        bootSeen = R.md.bootSeq,
        createdAt = f.createdAt,
    }
end

function R.put(rec)
    R.md.claims[rec.claimId] = rec
    R.bumpGeneration()
end

-- 移除剛加入、尚未 commit 的紀錄（交易反序回滾，§7.4 第 6 步）
function R.unput(id)
    R.md.claims[id] = nil
    R.bumpGeneration()
end

-- domain 變更：revision＋1（純 native 重建不加，§4.2）
function R.touch(rec)
    rec.revision = rec.revision + 1
    R.bumpGeneration()
end

function R.isLive(rec)
    return rec.lifecycle ~= LC.RELEASED
end

-- 佔位的紀錄：released 已搬到 tombstone，claims 裡全部佔位（lapsed 照樣擋別人，§1.3）；malformed 也算一筆
-- （＝#listAll()，只數不排序）
function R.liveCount()
    local n = 0
    if R.md == nil then return n end
    for id, rec in pairs(R.md.claims) do
        if MSH.isInt(id) and type(rec) == "table" then n = n + 1 end
    end
    return n
end

function R.tombstoneCount()
    local n = 0
    if R.md == nil then return n end
    for _ in pairs(R.md.tombs) do n = n + 1 end
    return n
end

function R.tomb(id)
    if R.md == nil or not MSH.isInt(id) then return nil end
    return decodeTomb(id, R.md.tombs[id])
end

-- 依 claimId 由小到大的 tombstone 清單（解碼後）
function R.tombList()
    local out = {}
    if R.md == nil then return out end
    for id, s in pairs(R.md.tombs) do
        local t = MSH.isInt(id) and decodeTomb(id, s) or nil
        if t then out[#out + 1] = t end
    end
    MSH.sortSafe(out, function(a, b) return a.claimId < b.claimId end)
    return out
end

function R.dropTomb(id)
    R.md.tombs[id] = nil
    R.bumpGeneration()
end

-- 屋主名下佔位中的 claim，照 createdAt（同時間再照 claimId）由舊到新（名額分配順序，§1.3）
function R.byOwner(owner)
    local out = {}
    for _, rec in ipairs(R.list()) do
        if rec.owner == owner and R.isLive(rec) then out[#out + 1] = rec end
    end
    MSH.sortSafe(out, function(a, b)
        if a.createdAt ~= b.createdAt then return a.createdAt < b.createdAt end
        return a.claimId < b.claimId
    end)
    return out
end

-- 生命週期轉移（放棄與收斂共用；都寫 audit）。operation 記下要移除的每一塊（範圍＋指紋），中途當機時對得上
function R.markReleasing(rec, opId)
    rec.lifecycle = LC.RELEASING
    rec.operation = { opId = opId, revision = rec.revision, rects = rec.rects and R.copyPieces(rec.rects) or nil }
    R.touch(rec)
end

-- 寫 released：整筆紀錄換成精簡 tombstone（本筆 Lua 物件照樣標 released，呼叫端還拿得到欄位）
function R.markReleased(rec, reason, now)
    if MSH.Journal and not MSH.Journal.released(rec, reason) then
        rec.operation = nil
        R.markQuarantined(rec, rec.quarantineReason or "SAVE_FAILED")
        return false
    end
    rec.lifecycle = LC.RELEASED
    rec.releasedAt = now
    rec.releaseReason = reason
    rec.operation = nil
    rec.revision = rec.revision + 1
    R.md.tombs[rec.claimId] = encodeTomb(rec.rects, R.md.bootSeq, now)
    R.md.claims[rec.claimId] = nil
    R.bumpGeneration()
    MSH.Audit.write("RELEASED", { actor = rec.owner, claimId = rec.claimId, code = reason })
    return true
end

-- 撤回 released（同一次指令內的反序回滾用，例：重畫的新屋建不起來時把舊屋寫回 active）
function R.unrelease(rec)
    R.md.tombs[rec.claimId] = nil
    rec.lifecycle = LC.ACTIVE
    rec.releasedAt, rec.releaseReason = nil, nil
    R.md.claims[rec.claimId] = rec
    R.touch(rec)
end

function R.markQuarantined(rec, reason)
    rec.lifecycle = LC.QUARANTINED
    rec.quarantineReason = reason
    R.touch(rec)
    MSH.Audit.write("QUARANTINE", { actor = rec.owner, claimId = rec.claimId, code = reason })
end

-- 序列化大小估算，照 KahluaTableImpl.save（se/krka/kahlua/j2se/KahluaTableImpl.java）：
-- table＝4 bytes 筆數＋每筆（鍵型別 1＋鍵）＋（值型別 1＋值）；字串＝2 bytes 長度＋UTF-8；數字 8；布林 1。
-- Kahlua 的 #s 是 UTF-16 單位，含非 ASCII 字元時一律以 3 bytes 計（寧可高估）。registry 上限見 LIMIT.REGISTRY_BYTES（§4.2）。
local function estimate(v, depth)
    local t = type(v)
    if t == "string" then
        local n = #v
        if string.find(v, "[^\1-\127]") then n = n * 3 end
        return n + 3
    end
    if t == "number" then return 9 end
    if t == "boolean" then return 2 end
    if t ~= "table" or depth > 8 then return 1 end
    local n = 5
    for k, x in pairs(v) do n = n + estimate(k, depth + 1) + estimate(x, depth + 1) end
    return n
end

function R.estimateBytes(extra)
    return estimate(R.md, 0) + (extra and estimate(extra, 0) or 0)
end

-- ===== 伺服器私有儲存 =====
-- TAB 分隔：1 seen 名字；1 over 名字 上限（-1 刪除）；1 spawn 名字 x y z（或 - 刪除）。
-- 名額和重生點各以同名最後一行為準，名冊不授予房屋權限。
R.knownNames = R.knownNames or {}
R.overrides = R.overrides or {}
R.spawns = R.spawns or {}
R.spawnSeen = R.spawnSeen or {}   -- 名字 → true：私有檔出現過這個名字的 spawn 行（含刪除行；Respawn.migrateLegacy 用）
R.bothRoots = R.bothRoots or {}   -- 相對路徑 → true：新舊兩根都有、兩邊都沒有提交記號（openLog 擋下）
-- 私檔停用的原因（Health 據此列 BothRoots／PrivateStore）：blockedBoth＝停用是某個私檔兩根都有造成的；storeFault＝有其他原因。
-- 道路檔兩根都有只停道路紀錄（Exclusions.roadWritable），不算在這裡。
R.blockedBoth, R.storeFault = R.blockedBoth or false, R.storeFault or false

local function serverKey()
    local name = getServerName and getServerName() or nil
    if type(name) ~= "string" or name == "" then name = "default" end
    return (string.gsub(name, "[^%w_%-]", "_"))
end

function R.privatePath()
    return "MinidoracatSafehouse/" .. serverKey() .. "/private.txt"
end

-- 歷史檔只檢查名稱結構；禁詞清單改動不能讓其他帳號停用。授權時仍用 validUsername。
function R.storedName(s)
    if type(s) ~= "string" or #s > MSH.LIMIT.USERNAME_CHARS or MSH.hasControl(s) then return false end
    local name = MSH.trim(s)
    return #name >= 2 and not string.find(s, "[;@%$,\\/%.'%?\"]")
        and (name == "admin" or string.sub(string.lower(name), 1, 5) ~= "admin")
end

-- spawn 行的欄位（已切好的 f）：回 名字, 點 或 名字, false（刪除行）；不合格回 nil
local function parseSpawn(f)
    if f[2] ~= "spawn" or not R.storedName(f[3]) then return nil end
    if #f == 4 then
        if f[4] ~= "-" then return nil end
        return f[3], false
    end
    if #f ~= 6 then return nil end
    local x, y, z = tonumber(f[4]), tonumber(f[5]), tonumber(f[6])
    if not (MSH.isInt(x) and MSH.isInt(y) and MSH.isInt(z)) then return nil end
    return f[3], { x = x, y = y, z = z }
end

-- 舊 bind 和未發版的 init／move 只提供曾登入的名字。只驗行格式，不比對或保存帳號數值。
local function field(s)
    return not MSH.hasControl(s) and string.find(s, "%S") ~= nil
end

local function receiptNumber(s)
    return #s == 17 and string.find(s, "^%d+$") ~= nil
end

local function ticket(s)
    return #s <= 64 and string.find(s, "^[A-Za-z0-9_%-]+$") ~= nil
end

local function applyLine(state, line)
    local f = R.splitTabs(line)
    local version, kind, name = f[1], f[2], f[3]
    if not R.storedName(name) then return false end
    if version == "2" then
        if kind == "move" and #f == 10 then
            local at = tonumber(f[8])
            if not receiptNumber(f[4]) or not receiptNumber(f[5]) or not ticket(f[6])
                or (f[7] ~= "" and not ticket(f[7])) or not MSH.isInt(at) or at <= 0
                or not field(f[9]) or not field(f[10]) then return false end
        elseif kind == "init" and #f == 6 then
            local at = tonumber(f[6])
            if not receiptNumber(f[4]) or not field(f[5]) or not MSH.isInt(at) or at <= 0 then return false end
        else
            return false
        end
    elseif version ~= "1" then
        return false
    elseif kind == "over" and #f == 4 then
        local n = tonumber(f[4])
        if not MSH.isInt(n) or n < -1 then return false end
        if n < 0 then state.overrides[name] = nil else state.overrides[name] = n end
        return true
    elseif kind == "spawn" then
        local user, pt = parseSpawn(f)
        if user == nil then return false end
        state.spawns[user] = pt or nil
        state.spawnSeen[user] = true
        return true
    elseif kind == "bind" and #f == 6 then
        if #f[4] > 19 or not string.find(f[4], "^%d+$") or not string.find(f[4], "[1-9]")
            or not field(f[5]) or not MSH.isFinite(tonumber(f[6])) then return false end
    elseif kind ~= "seen" or #f ~= 3 then
        return false
    end
    state.knownNames[name] = true
    return true
end

-- 給 R.appended：整份合格才合併；時間取自 bind 行（名額、重生點行沒有時間）
local function privateCheck(lines)
    local state, first, last = { knownNames = {}, overrides = {}, spawns = {}, spawnSeen = {} }, nil, nil
    for _, line in ipairs(lines) do
        if not applyLine(state, line) then return false end
        local f = R.splitTabs(line)
        local at = f[2] == "bind" and tonumber(f[6]) or nil
        if at then first, last = math.min(first or at, at), math.max(last or at, at) end
    end
    return true, first, last
end

-- 整份通過才採用，不讓前半份的名額或重生點在壞檔時生效。
function R.loadPrivate()
    R.privateUnreadable, R.privateBad = true, 0
    R.namesVersion = (R.namesVersion or 0) + 1
    local path = R.privatePath()
    local lines = R.openLog(path, 200000, not R.readOnly and R.appended(privateCheck) or nil)   -- 世界格式不支援時不動檔
    if lines and #lines <= 200000 then
        local state = { knownNames = {}, overrides = {}, spawns = {}, spawnSeen = {} }
        for _, line in ipairs(lines) do
            if not applyLine(state, line) then R.privateBad = R.privateBad + 1 end
        end
        if R.privateBad == 0 then
            R.knownNames, R.overrides, R.spawns, R.spawnSeen = state.knownNames, state.overrides, state.spawns, state.spawnSeen
            R.privateUnreadable = false
            return
        end
    end
    R.knownNames, R.overrides, R.spawns, R.spawnSeen = {}, {}, {}, {}
    if lines == false and R.bothRoots[path] then R.blockedBoth = true else R.storeFault = true end
    MSH.log("private store unreadable or damaged: " .. path)
end

local function appendLines(lines)
    return not R.privateUnreadable and R.writeLog(R.privatePath(), lines, true)
end

function R.remember(name)
    if R.knownNames[name] then return true end
    if not R.storedName(name) or not appendLines({ "1\tseen\t" .. name }) then return false end
    R.knownNames[name] = true
    R.namesVersion = (R.namesVersion or 0) + 1
    return true
end

function R.override(name)
    return R.overrides[name]
end

-- n＝nil 刪除個人上限（回到全服預設）
function R.setOverride(name, n)
    if not MSH.validUsername(name) then return false end
    if n ~= nil and (not MSH.isInt(n) or n < 0) then return false end
    local line = table.concat({ "1", "over", name, tostring(n or -1) }, "\t")
    if not appendLines({ line }) then return false end
    R.overrides[name] = n
    R.namesVersion = (R.namesVersion or 0) + 1
    return true
end

-- 重生點 { x, y, z }（整數格；Respawn.lua）；沒有回 nil
function R.spawn(name)
    return R.spawns[name]
end

-- 私有檔出現過這個名字的 spawn 行（設過或刪過）
function R.spawnKnown(name)
    return R.spawnSeen[name] == true
end

-- 重新讀私有檔，回 名字 → 點（最後一行為準；刪除後是 false）；讀不到回 nil。只讀不改記憶體：
-- getFileWriter 的 PrintWriter 寫失敗不丟錯（Respawn.migrateLegacy 用它確認真的寫進去了）
function R.fileSpawns()
    if R.privateUnreadable then return nil end
    local lines = R.readLines(R.privatePath(), 200001)
    if not lines or #lines > 200000 then return nil end
    local out = {}
    for _, line in ipairs(lines) do
        local f = R.splitTabs(line)
        if f[1] == "1" then
            local name, pt = parseSpawn(f)
            if name ~= nil then out[name] = pt end
        end
    end
    return out
end

-- pt＝nil 刪除重生點；先寫檔、成功才改記憶體
function R.setSpawn(name, pt)
    if not MSH.validUsername(name) then return false end
    local fields = { "1", "spawn", name, "-" }
    if pt ~= nil then
        if not (MSH.isInt(pt.x) and MSH.isInt(pt.y) and MSH.isInt(pt.z)) then return false end
        fields = { "1", "spawn", name, tostring(pt.x), tostring(pt.y), tostring(pt.z) }
    end
    if not appendLines({ table.concat(fields, "\t") }) then return false end
    R.spawns[name] = pt and { x = pt.x, y = pt.y, z = pt.z } or nil
    R.spawnSeen[name] = true
    return true
end

-- ===== 私有目錄：區域設定整份存；四種追加檔另走 openLog / writeLog =====
local ROOT = "mod_storage/minidoracatsafehousefor42/"

local function present(root, path)
    return fileExists(getMyDocumentFolder() .. "/" .. root .. path)
end

-- 只回傳管理員可用的相對路徑。沒有檔案時顯示新建的位置。
function R.displayPath(path)
    if present(ROOT, path) == false and present("Lua/", path) == true then return "Lua/" .. path end
    return ROOT .. path
end

function R.privateFile(name)
    return (string.gsub(R.privatePath(), "private%.txt$", name))
end

-- PrintWriter 會吞寫入錯誤；呼叫端另核對磁碟，close 不等於 fsync。
function R.writeLines(path, lines, append)
    local opened, writer = pcall(function()
        if append then return getModStorage():appender(path) end
        return getModStorage():writer(path)
    end)
    if not opened or writer == nil then return false end
    local written = pcall(function()
        for _, line in ipairs(lines) do writer:writeln(line) end
    end)
    local closed = pcall(function() writer:close() end)
    return written and closed
end

-- Kahlua MethodCaller 吞掉 Java 例外時沒有回傳值；正常 EOF 是一個 nil。
local function checkedLine(...)
    if select("#", ...) ~= 1 then error("readLine failed") end
    return ...
end

-- 回傳行陣列（最多 max 行）；檔案不存在回 nil；存在卻讀不開回 false。選填第三個參數＝字數預算：累計（每行加換行 1）
-- 超過就停止讀、關檔、回 false（手改的檔不必整份讀進記憶體才知道太大）。預算以行為單位：沒有換行的超大單行仍會先整行
-- 讀進來；用到預算的檔都只有主機寫得到，不再細分
function R.readLines(path, max, ...)
    local maxChars = ...
    local opened, reader = pcall(function() return getModStorage():reader(path) end)
    if not opened then return false end
    if reader == nil then
        local ok, exists = pcall(function() return getModStorage():exists(path) end)
        if ok and exists == false then return nil end
        return false
    end
    local lines, chars, over = {}, 0, false
    -- readLine 也會丟 IOException：讀到一半壞掉一樣回 false（讀不開），不讓例外中斷開服的載入、留下讀了一半當成讀完的資料
    local read = pcall(function()
        while #lines < max do
            local line = checkedLine(reader:readLine())
            if line == nil then break end
            if maxChars ~= nil then
                chars = chars + #line + 1
                if chars > maxChars + 1 then
                    over = true
                    break
                end
            end
            lines[#lines + 1] = line
        end
    end)
    pcall(function() reader:close() end)
    if not read or over then return false end
    return lines
end

local function atDestination(path)
    return present(ROOT, path)
end

-- 位元組數，且最後一個位元組必須是 LF（沒寫完的尾行不算提交）。
local function fileSize(path)
    local input = getModStorage():dataInput(path)
    if not input then return nil end
    local ok, size = pcall(function()
        local n = input:available()
        if not n or n < 1 or input:skipBytes(n - 1) ~= n - 1 or input:read() ~= 10 then return nil end
        return n
    end)
    local closed = pcall(function() input:close() end)
    if ok and closed then return size end
    return nil
end

local logs = {}
local function statePath(path) return path .. ".state.txt" end

-- 未寫過的新根可以從 Lua 讀；兩根都有、新根沒有提交記號就不可信（兩根都沒有記號的情況 openLog 先擋下並另外報）。
local function inspect(path, lines)
    local current = atDestination(path)
    local legacy = present("Lua/", path)
    if type(current) ~= "boolean" or type(legacy) ~= "boolean" or (current or legacy) ~= (lines ~= nil) then return nil end
    local marker = statePath(path)
    local state = R.readLines(marker, 2)
    if state == false then return nil end
    local committed = atDestination(marker)
    if type(committed) ~= "boolean" or (committed and not state) then return nil end
    if not lines then
        if not state then return { size = 0 } end
        return nil
    end
    local size = fileSize(path)
    if not size then return nil end
    if state then
        if committed ~= current or #state ~= 1 or state[1] ~= "ok:" .. size or not fileSize(marker) then return nil end
    elseif current and legacy then
        return nil
    end
    return { size = size, legacy = not current, marked = committed }
end

-- 兩根都有主檔、兩邊都沒有提交記號：可能是舊版 MOD 在 42.23 寫的（追加或整份改寫，含寫到一半的空檔、半行），
-- 能確定怎麼合的由 mergeRoots 合成一份，其餘停寫，由管理員離線核對後移走不採用的那一份（README「兩處都有資料」）。
function R.bothUnmarked(path)
    local ok, both = pcall(function()
        local marker = statePath(path)
        return atDestination(path) == true and present("Lua/", path) == true
            and atDestination(marker) == false and present("Lua/", marker) == false
    end)
    return ok and both
end

-- 兩根的 path 自動合成過、也提交了（mergeRoots 沒合成時會刪掉備份）
function R.merged(path)
    local state = R.readLines(statePath(path), 2)
    return state and #state == 1 and string.sub(state[1], 1, 3) == "ok:" and R.readLines(path .. ".premerge.txt", 1) and true or false
end

local function same(a, b)
    if #a ~= #b then return false end
    for i, line in ipairs(a) do if line ~= b[i] then return false end end
    return true
end

local function verified(path, lines)
    if not R.writeLines(path, lines, false) or atDestination(path) ~= true then return false end
    local back = R.readLines(path, #lines + 1)
    return back and same(lines, back) or false
end

-- 追加檔的合併規則（給 openLog 的 combine）：舊檔接新檔。check(lines) 回 合不合格, 最早時間, 最晚時間（沒有時間回 nil）。
-- 舊檔有比新檔更晚的紀錄＝中途退回 42.22 寫過，先後不明就不合；沒有時間的行看不出來，照追加順序。
-- 有人手動複製過：新檔開頭就是整份舊檔時它已經完整，不再接一次；新檔只是舊檔的前段（連時間都一樣）就不合。
function R.appended(check)
    return function(new, old)
        local ok, first = check(new)
        if not ok or old == nil then return ok end
        local good, _, last = check(old)
        if not good then return nil end
        local n, k = #old, 0
        while k < n and old[k + 1] == new[k + 1] do k = k + 1 end
        if k == n then return new end
        if first and (k == #new or (last and last > first)) then return nil end
        for i, line in ipairs(new) do old[n + i] = line end
        return old
    end
end

-- 刪掉新根才讀得到舊根（delete 只碰新根）。先另存新根原樣（.premerge.txt），再寫未完成記號：之後任何一步中斷，下次開服
-- inspect 都因記號對不上而停寫，不會只讀到舊檔或半份。combine(new, nil) 先看新根合不合格，combine(new, old) 回合併後的行；
-- 不能確定就回 nil，把新根寫回去、刪掉備份、照舊停下。舊根全程不動。成不成功由呼叫端看磁碟（bothUnmarked、inspect）。
local function mergeRoots(path, max, combine)
    local storage, marker, backup = getModStorage(), statePath(path), path .. ".premerge.txt"
    local function whole(p, limit)
        local lines = R.readLines(p, limit + 1)
        if not lines or #lines == 0 or #lines > limit or not fileSize(p) then return nil end
        return lines
    end
    local function save(p, lines) return verified(p, lines) and fileSize(p) end
    local function undo()   -- 主檔是原樣時才叫
        storage:delete(marker)
        if atDestination(marker) == false then storage:delete(backup) end   -- 記號刪不掉就留著備份給人核對
    end
    local new = whole(path, max)
    if not new or not combine(new, nil) then return end   -- Kahlua 不補 nil
    if atDestination(backup) ~= false then
        local kept = whole(backup, max)
        if not kept or not same(kept, new) then   -- 別次留下的備份不覆蓋
            MSH.log("storage merge skipped, move this older backup away first: " .. ROOT .. backup)
            return
        end
    elseif not save(backup, new) then
        return undo()
    end
    if not save(marker, { "merge-pending" }) then return undo() end
    storage:delete(path)
    local left = atDestination(path)
    if left ~= false then
        if left == true then undo() end   -- 刪不掉：兩份都還是原樣
        return
    end
    local old = whole(path, max)
    local count = old and #old
    local ok, merged = pcall(function() return old and combine(new, old) end)
    if not ok then MSH.log("storage merge failed: " .. path .. ": " .. tostring(merged)) end
    if not ok or not merged or #merged > max then
        if save(path, new) then undo() end
        return
    end
    local size = save(path, merged)
    if not size or not save(marker, { "ok:" .. size }) then return end
    MSH.log("storage merged: " .. ROOT .. path .. " (Lua/ " .. count .. " lines + " .. #new .. " newer lines -> " .. #merged
        .. "); Lua/ copy left untouched, previous new copy kept as .premerge.txt")
    MSH.Audit.write("STORAGE_MERGED", { detail = path .. " old=" .. count .. " new=" .. #new .. " now=" .. #merged })
end

-- 缺檔回空表；不可信回 false；超限多回一行供稽核，但不開放寫入。combine：兩根都有時的合併規則（mergeRoots），不給就停寫。
function R.openLog(path, max, combine)
    logs[path] = nil
    R.bothRoots[path] = nil
    if combine and R.bothUnmarked(path) then
        local ok, err = pcall(mergeRoots, path, max, combine)
        if not ok then MSH.log("storage merge failed: " .. path .. ": " .. tostring(err)) end
    end
    if R.bothUnmarked(path) then
        R.bothRoots[path] = true
        MSH.log("storage conflict: " .. ROOT .. path .. " and Lua/" .. path
            .. " both exist without a commit marker; writes stopped. Stop the server, back up both, check offline and keep one copy")
        MSH.Audit.write("STORAGE_CONFLICT", { code = "BOTH_ROOTS", detail = path })
        return false
    end
    local lines = R.readLines(path, max + 1)
    if lines == false or (lines and #lines == 0) then return false end
    local ok, log = pcall(inspect, path, lines)
    if not ok or not log then
        MSH.log("storage conflict or incomplete write; check both roots and " .. statePath(path))
        return false
    end
    if lines and #lines > max then return lines end
    log.count, log.max = lines and #lines or 0, max
    logs[path] = log
    return lines or {}
end

function R.writeGuard(path, value)
    local ok, saved = pcall(verified, path .. ".guard.txt", { value })
    return ok and saved
end

-- .state.txt 先存這一批（非 ok 即未提交），讀回後才碰主檔；中斷保留現場，不刪新檔露出舊紀錄。
-- 新舊根第一次切換才整份核對。平時用同一 writer 寫出的批次位元組數驗追加，避免每筆重掃五十萬行道路。
local function commitLog(log, path, lines, append)
    local marker = statePath(path)
    if log.size == 0 then
        if atDestination(path) ~= false or present("Lua/", path) ~= false then return false end
    else
        if atDestination(path) ~= (not log.legacy) then return false end
        local size = fileSize(path)
        if not size then return false, true end
        if size ~= log.size then return false end
    end
    if log.marked then
        local state = R.readLines(marker, 2)
        if state == false then return false, true end
        if not state or #state ~= 1 or state[1] ~= "ok:" .. log.size or atDestination(marker) ~= true then return false end
    elseif atDestination(marker) ~= false then
        return false
    end
    if not append and log.size > 0 and not log.legacy then
        -- 清 H 前新根可能是唯一副本，驗過備份才准截斷。
        local before = R.readLines(path, log.count + 1)
        if not before or #before ~= log.count or not verified(path .. ".before.txt", before) then return false end
    end
    if not verified(marker, lines) then
        -- 主檔還沒動，且舊提交仍完整或從未建立標記，才可重試。
        local state = R.readLines(marker, 2)
        if log.marked then
            return false, atDestination(marker) == true and state and #state == 1 and state[1] == "ok:" .. log.size
        end
        -- 升級前就有提交標記時，讀到的是未動過的舊根，仍須對得上原主檔。
        local intact = state == nil or (log.legacy and state and #state == 1 and state[1] == "ok:" .. log.size)
        return false, atDestination(marker) == false and intact
    end
    local batch = fileSize(marker)
    if not batch then return false end
    local base = 0
    if append and log.legacy then
        local history = R.readLines(path, log.count + 1)
        if not history or #history ~= log.count or not verified(path, history) then return false end
        base = fileSize(path)
        if not base then return false end
    elseif append then
        base = log.size
    end
    if not R.writeLines(path, lines, append) or atDestination(path) ~= true then return false end
    local size = fileSize(path)
    if size ~= base + batch then return false end
    if not verified(marker, { "ok:" .. size }) or not fileSize(marker) then return false end
    log.legacy, log.size, log.marked = false, size, true
    return true
end

function R.writeLog(path, lines, append)
    local log = logs[path]
    if not log then return false end
    local count = (append and log.count or 0) + #lines
    if count > log.max then return false end
    local ok, saved, retry = pcall(commitLog, log, path, lines, append)
    if not ok or not saved then
        if ok and retry then return false, true end
        logs[path] = nil
        MSH.log("storage write not confirmed; writes stopped: " .. path)
        if path == R.privatePath() then
            R.privateUnreadable, R.storeFault = true, true
            MSH.Health.evaluate(getTimestampMs())
        end
        return false
    end
    log.count = count
    return true
end

-- 高水位不明時連接管與孤屋修復都不能先拿號碼。path：讀不開而停用的檔（兩根都有時 Health 列 BothRoots）。
function R.blockRecovery(path)
    if path ~= nil and R.bothRoots[path] then R.blockedBoth = true else R.storeFault = true end
    R.recoveryBlocked, R.readOnly = true, true
    MSH.Health.evaluate(getTimestampMs())
end

-- 一行切成欄位（tab 分隔、保留空欄）
function R.splitTabs(line)
    local out, pos = {}, 1
    while true do
        local s = string.find(line, "\t", pos, true)
        if s == nil then
            out[#out + 1] = string.sub(line, pos)
            return out
        end
        out[#out + 1] = string.sub(line, pos, s - 1)
        pos = s + 1
    end
end

-- 檔案欄位不能含 tab／換行
function R.fileField(v)
    return (string.gsub(tostring(v), "%c", " "))
end
