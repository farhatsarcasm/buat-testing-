--[[
    Auction Auto-List Secret Gear + Unit — Anime Pixel Legends
    ============================================================
    Jalan di FARHATNIH. List gear Secret + unit Secret ke
    auction, satu per satu (maks 1 listing aktif), durasi
    15 menit (h=0.25). Habis berhasil list, nunggu 16 menit
    baru item berikutnya. Selesai semua, scan ulang.

    PRIORITAS (yang paling atas di-list duluan):
      1. Scythe gear        (r=7, type mengandung "scythe")
      2. Gun Maw gear       (r=7, type mengandung "maw")
      3. Jewel Staff gear   (r=7, type mengandung "staff")
      4. sc_herox unit      (Number One Hero)
      5. sc_moonfang unit   (Final Moon Fang)
      6. sc_lioness unit    (Crimson Lioness)
      7. Gear Secret lain   (r=7, type lain)
    Kalau item prioritas lebih tinggi masuk tengah spam
    item prioritas rendah, spam dibatalkan dan pindah ke
    yang prioritasnya lebih tinggi.

    Harga: gear p=1 (minimal, biar bid naik),
    unit p=110 (sesuai list manual sebelumnya).

    Rarity gear (field r): 7=Secret, >=8=Divine (skip),
    6=Limited, 5=Mythic. Gear dipakai/di-smith/non-tradeable
    di-skip. Soul King / unit lain nggak di-list.

    Cara rebut slot: spam Auction "list" sekuensial rapat
    sampai ok=true. Server nolak panggilan paralel
    ("One thing at a time"), jadi paralel nggak nambah cepat.

    Ketahanan: relog/rejoin aman kalau loadstring ini di
    auto-execute Delta (restart bersih, cek "mine", lanjut).
    Listing aktif ditunggu, gear hilang tengah spam berhenti
    + scan ulang, panggilan hang >10 detik coba lagi,
    error tak dikenal 30x berhenti + scan ulang, execute
    dobel nggak jalan dobel (generation token).

    Jalan bersamaan dengan auto-accept trade: spam list
    jeda selama jendela trade terbuka (pantau TradeEv),
    lanjut lagi begitu trade selesai, biar nggak tabrakan
    sama proses accept/ready trade.
]]

-- ===== CONFIG =====
local SECRET_RARITY = 7
local GEAR_PRICE = 1
local UNIT_PRICE = 110
local HOURS = 0.25
local WAIT_AFTER_SUCCESS = 16 * 60
local THROTTLE_PAUSE = 0.1
local RESCAN_WAIT = 30
local INVOKE_TIMEOUT = 10
local RELIST_GUARD = 20 * 60
local UNIT_PRIORITY = {
    { key = "sc_herox",    rank = 4, name = "Number One Hero" },
    { key = "sc_moonfang", rank = 5, name = "Final Moon Fang" },
    { key = "sc_lioness",  rank = 6, name = "Crimson Lioness" },
}
-- ==================

getgenv().AuctionAutoListGen = (getgenv().AuctionAutoListGen or 0) + 1
local myGen = getgenv().AuctionAutoListGen
local function stillCurrent()
    return getgenv().AuctionAutoListGen == myGen
end
local function waitWhileCurrent(seconds)
    local waited = 0
    while waited < seconds and stillCurrent() do
        local step = math.min(5, seconds - waited)
        task.wait(step)
        waited = waited + step
    end
end

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Auction = Remotes:WaitForChild("Auction")
local DataRemote = Remotes:WaitForChild("Data")
local Resync = Remotes:FindFirstChild("Resync")

local function requireShared(name)
    local shared = ReplicatedStorage:FindFirstChild("Shared")
    local mod = shared and shared:FindFirstChild(name)
    if mod and mod:IsA("ModuleScript") then
        local ok, result = pcall(require, mod)
        if ok and type(result) == "table" then
            return result
        end
    end
    return nil
end

local Meta = requireShared("Meta")
local Pets = requireShared("Pets")
print("[AutoList] Meta module: " .. (Meta and "ketemu" or "nggak ketemu")
    .. ", Pets module: " .. (Pets and "ketemu" or "nggak ketemu"))

local latestData = nil
if getgenv().AuctionAutoListDataConn then
    pcall(function() getgenv().AuctionAutoListDataConn:Disconnect() end)
end
getgenv().AuctionAutoListDataConn = DataRemote.OnClientEvent:Connect(function(data)
    if type(data) == "table" and type(data.gear) == "table" then
        latestData = data
    end
end)

-- Pantau jendela trade (auto-accept jalan bersamaan):
-- spam list jeda selama trade terbuka.
local tradeOpen = false
local TradeEv = Remotes:FindFirstChild("TradeEv")
if TradeEv and TradeEv:IsA("RemoteEvent") then
    if getgenv().AuctionAutoListTradeConn then
        pcall(function() getgenv().AuctionAutoListTradeConn:Disconnect() end)
    end
    getgenv().AuctionAutoListTradeConn = TradeEv.OnClientEvent:Connect(
        function(evName)
            if evName == "open" then
                tradeOpen = true
            elseif evName == "closed" or evName == "done"
                or evName == "failed" or evName == "declined" then
                tradeOpen = false
            end
        end)
    print("[AutoList] pantau TradeEv aktif (jeda spam pas trade).")
else
    print("[AutoList] TradeEv nggak ketemu, spam tanpa jeda trade.")
end

-- Tunggu jendela trade tutup, maks 120 detik.
local function waitForTradeClosed()
    if not tradeOpen then return end
    print("[AutoList] trade terbuka, jeda spam list...")
    local waited = 0
    while tradeOpen and waited < 120 and stillCurrent() do
        task.wait(0.5)
        waited = waited + 0.5
    end
    if tradeOpen then
        print("[AutoList] trade masih terbuka >120 detik, lanjut spam.")
        tradeOpen = false
    else
        print("[AutoList] trade selesai, lanjut spam list.")
    end
end

local listedAt = {}

local function refreshData()
    if Resync and Resync:IsA("RemoteFunction") then
        pcall(function() return Resync:InvokeServer() end)
    end
end

local function waitForData(timeout)
    local start = os.clock()
    while not latestData and os.clock() - start < timeout do
        task.wait(0.2)
    end
    return latestData
end

local function gearName(gearData)
    if Meta and Meta.GearName then
        local ok, name = pcall(Meta.GearName, gearData)
        if ok and name then return tostring(name) end
    end
    return tostring(gearData.t)
end

local function gearRank(gearData)
    local t = string.lower(tostring(gearData.t))
    if string.find(t, "scythe", 1, true) then return 1 end
    if string.find(t, "maw", 1, true) then return 2 end
    if string.find(t, "staff", 1, true) then return 3 end
    return 7
end

local function isListableSecretGear(data, gearId, gearData)
    if type(gearData) ~= "table" then return false end
    if tonumber(gearData.r) ~= SECRET_RARITY then return false end
    if Meta and Meta.Wearer then
        local ok, wearer = pcall(Meta.Wearer, data, gearId)
        if ok and wearer ~= nil then return false end
    end
    if data.smithPending and data.smithPending.id == gearId then
        return false
    end
    if Meta and Meta.GearTradeable then
        local ok, canTrade = pcall(Meta.GearTradeable, gearData)
        if ok and not canTrade then return false end
    end
    local lastListed = listedAt[gearId]
    if lastListed and os.time() - lastListed < RELIST_GUARD then
        return false
    end
    return true
end

local function unitOwned(data, key)
    if not Pets or not Pets.Eggs then return 0 end
    local ok, owned = pcall(Pets.Eggs, data, key)
    if ok and type(owned) == "number" then
        return owned
    end
    return 0
end

-- Bangun antrian terurut prioritas. quiet=true tanpa log.
local function scanQueue(quiet)
    if not quiet then
        refreshData()
        task.wait(1)
    end
    local data = waitForData(10)
    if not data then
        if not quiet then
            print("[AutoList] data belum diterima.")
        end
        return {}
    end
    local queue = {}
    local allGear = {}
    for gearId, gearData in pairs(data.gear) do
        if type(gearData) == "table" then
            allGear[#allGear + 1] = tostring(gearId) .. "="
                .. tostring(gearData.t) .. " r=" .. tostring(gearData.r)
            if isListableSecretGear(data, gearId, gearData) then
                queue[#queue + 1] = {
                    kind = "gear",
                    id = gearId,
                    name = gearName(gearData),
                    rank = gearRank(gearData),
                    price = GEAR_PRICE,
                }
            end
        end
    end
    local unitLog = {}
    for _, unit in ipairs(UNIT_PRIORITY) do
        local owned = unitOwned(data, unit.key)
        unitLog[#unitLog + 1] = unit.key .. " x" .. owned
        if owned > 0 then
            queue[#queue + 1] = {
                kind = "stack",
                id = unit.key,
                name = unit.name,
                rank = unit.rank,
                price = UNIT_PRICE,
            }
        end
    end
    table.sort(queue, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return tostring(a.id) < tostring(b.id)
    end)
    if not quiet then
        table.sort(allGear)
        print("[AutoList] semua gear (" .. #allGear .. "): "
            .. table.concat(allGear, " | "))
        print("[AutoList] unit Secret dimiliki: "
            .. table.concat(unitLog, ", "))
        local names = {}
        for _, item in ipairs(queue) do
            names[#names + 1] = item.rank .. "." .. item.id
                .. "(" .. item.name .. ")"
        end
        print("[AutoList] antrian prioritas (" .. #queue .. "): "
            .. table.concat(names, ", "))
    end
    return queue
end

local function dumpSmall(value, depth)
    depth = depth or 0
    if type(value) ~= "table" then return tostring(value) end
    if depth >= 3 then return "<table>" end
    local parts = {}
    local count = 0
    for k, v in pairs(value) do
        count = count + 1
        if count > 20 then
            parts[#parts + 1] = "..."
            break
        end
        parts[#parts + 1] = tostring(k) .. "=" .. dumpSmall(v, depth + 1)
    end
    return "{" .. table.concat(parts, ", ") .. "}"
end

local function getMine()
    local ok, mine = pcall(function()
        return Auction:InvokeServer("mine")
    end)
    if ok and type(mine) == "table" then
        return mine
    end
    return nil
end

local function hasActiveListing(mine)
    if not mine then return false end
    for k, v in pairs(mine) do
        if k ~= "ok" and type(v) == "table" and next(v) ~= nil then
            return true
        end
        if k ~= "ok" and type(v) == "number" and v > 0 then
            return true
        end
    end
    return false
end

local function waitForNoActiveListing()
    local waited = 0
    while stillCurrent() do
        local mine = getMine()
        print("[AutoList] mine: " .. dumpSmall(mine))
        if not hasActiveListing(mine) then
            return
        end
        if waited >= 20 * 60 then
            print("[AutoList] listing aktif >20 menit, lanjut spam aja.")
            return
        end
        print("[AutoList] masih ada listing aktif, nunggu 60 detik...")
        waitWhileCurrent(60)
        waited = waited + 60
    end
end

local function invokeList(item)
    local done, ok, result = false, nil, nil
    task.spawn(function()
        ok, result = pcall(function()
            return Auction:InvokeServer("list",
                { id = item.id, k = item.kind, n = 1 },
                { p = item.price, h = HOURS })
        end)
        done = true
    end)
    local start = os.clock()
    while not done and os.clock() - start < INVOKE_TIMEOUT
        and stillCurrent() do
        task.wait(0.05)
    end
    if not done then
        return false, "timeout"
    end
    return ok, result
end

local function itemStillOwned(item)
    if not latestData then return true end
    if item.kind == "gear" then
        return latestData.gear[item.id] ~= nil
    else
        return unitOwned(latestData, item.id) > 0
    end
end

-- Return true (ke-list), false (abort/hilang), "preempted"
-- (ada item prioritas lebih tinggi masuk).
local function spamList(item)
    print("[AutoList] mulai spam list " .. item.id
        .. " (" .. item.name .. ") p=" .. item.price
        .. " h=" .. HOURS)
    waitForNoActiveListing()
    if not stillCurrent() then return false end

    local attempts = 0
    local unknownErrors = 0
    local throttleSince = nil
    local startedAt = os.clock()
    local lastProgressLog = os.clock()
    local lastInventoryCheck = os.clock()

    while stillCurrent() do
        waitForTradeClosed()
        if not stillCurrent() then return false end
        attempts = attempts + 1
        local ok, result = invokeList(item)
        if ok and type(result) == "table" and result.ok == true then
            listedAt[item.id] = os.time()
            print("[AutoList] BERHASIL list " .. item.id
                .. " (" .. item.name .. ") setelah "
                .. attempts .. " percobaan, "
                .. math.floor(os.clock() - startedAt) .. " detik.")
            return true
        end

        local msg = ""
        if ok and type(result) == "table" and result.msg then
            msg = string.lower(tostring(result.msg))
        end

        if string.find(msg, "full", 1, true) then
            unknownErrors = 0
            throttleSince = nil
        elseif result == "timeout"
            or string.find(msg, "wait", 1, true)
            or string.find(msg, "one thing", 1, true) then
            unknownErrors = 0
            if not throttleSince then
                throttleSince = os.clock()
            end
            if os.clock() - throttleSince > 60 then
                print("[AutoList] throttle terus >60 detik, "
                    .. "cek listing aktif + jeda 60 detik.")
                waitForNoActiveListing()
                waitWhileCurrent(60)
                throttleSince = nil
            else
                task.wait(THROTTLE_PAUSE)
            end
        else
            unknownErrors = unknownErrors + 1
            if unknownErrors >= 30 then
                print("[AutoList] BERHENTI spam " .. item.id
                    .. ": error tak dikenal 30x, terakhir: "
                    .. tostring(ok and result and result.msg or result))
                return false
            end
            task.wait(THROTTLE_PAUSE)
        end

        if os.clock() - lastProgressLog >= 30 then
            lastProgressLog = os.clock()
            print("[AutoList] masih spam " .. item.id .. ": "
                .. attempts .. " percobaan, "
                .. math.floor(os.clock() - startedAt) .. " detik.")
        end

        if os.clock() - lastInventoryCheck >= 60 then
            lastInventoryCheck = os.clock()
            refreshData()
            task.wait(1)
            if not itemStillOwned(item) then
                print("[AutoList] item " .. item.id
                    .. " hilang dari inventory, berhenti spam.")
                return false
            end
            -- Prioritas lebih tinggi masuk? Pindah ke dia.
            local queueNow = scanQueue(true)
            for _, queued in ipairs(queueNow) do
                if queued.rank < item.rank then
                    print("[AutoList] item prioritas lebih tinggi masuk: "
                        .. queued.id .. " (" .. queued.name
                        .. "), pindah dari " .. item.id .. ".")
                    return "preempted"
                end
            end
        end
    end
    return false
end

print("[AutoList] jalan. Prioritas: scythe > gun maw > jewel staff"
    .. " > sc_herox > sc_moonfang > sc_lioness > gear Secret lain.")

task.spawn(function()
    while stillCurrent() do
        local queue = scanQueue(false)
        if not stillCurrent() then break end
        if #queue == 0 then
            print("[AutoList] nggak ada item buat di-list. scan ulang "
                .. RESCAN_WAIT .. " detik lagi.")
            waitWhileCurrent(RESCAN_WAIT)
        else
            local completedAll = true
            for i, item in ipairs(queue) do
                if not stillCurrent() then
                    completedAll = false
                    break
                end
                local result = spamList(item)
                if not stillCurrent() then
                    completedAll = false
                    break
                end
                if result == "preempted" then
                    completedAll = false
                    break  -- langsung scan ulang, tanpa nunggu
                end
                if result ~= true then
                    print("[AutoList] list " .. item.id
                        .. " gagal/abort, scan ulang "
                        .. RESCAN_WAIT .. " detik lagi.")
                    completedAll = false
                    waitWhileCurrent(RESCAN_WAIT)
                    break
                end
                if i < #queue then
                    print("[AutoList] nunggu " .. WAIT_AFTER_SUCCESS
                        .. " detik sebelum item berikutnya...")
                    waitWhileCurrent(WAIT_AFTER_SUCCESS)
                end
            end
            if completedAll and stillCurrent() then
                print("[AutoList] antrian selesai. nunggu "
                    .. WAIT_AFTER_SUCCESS .. " detik, terus scan ulang.")
                waitWhileCurrent(WAIT_AFTER_SUCCESS)
            end
        end
    end
    print("[AutoList] versi lama berhenti (diganti execute baru).")
end)
