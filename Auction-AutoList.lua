--[[
    Auction Auto-List Secret Gear — Anime Pixel Legends
    ============================================================
    Jalan di FARHATNIH. List semua gear Secret ke auction,
    satu per satu (maks 1 listing aktif), harga minimal p=1
    biar bid yang naikin, durasi 15 menit (h=0.25).
    Habis berhasil list, nunggu 16 menit baru gear berikutnya.
    Selesai semua, scan ulang (gear baru dari farm ikut ke-list).

    Rarity gear (field r di data.gear):
      r >= 8  Divine   (TIDAK di-list)
      r == 7  Secret   (ini yang di-list)
      r == 6  Limited
      r == 5  Mythic
    Gear yang lagi dipakai / di smith / nggak tradeable di-skip.

    Cara rebut slot: spam Auction "list" paralel burst
    sampai ok=true, biar ngalahin autoclicker UI.
    Kalau server balas "Wait a moment" (throttle),
    spam jeda sebentar terus gas lagi.

    Inventory dibaca dari Remotes.Data, di-refresh
    pakai Remotes.Resync.
]]

-- ===== CONFIG =====
local SECRET_RARITY = 7       -- r == 7 itu Secret
local PRICE = 1
local HOURS = 0.25            -- 15 menit
local WAIT_AFTER_SUCCESS = 16 * 60  -- detik
local FIRE_INTERVAL = 0.01    -- detik antar burst tembakan list
local BURST = 2               -- tembakan paralel per burst
local THROTTLE_PAUSE = 0.1    -- jeda singkat kalau kena "Wait a moment"
local RESCAN_WAIT = 30        -- detik nunggu sebelum scan ulang
-- ==================

-- Execute ulang mengganti versi lama (generation token),
-- jadi update lewat loadstring yang sama langsung kepakai.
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

-- Module Meta buat cek gear dipakai / tradeable / nama
local Meta = nil
do
    local shared = ReplicatedStorage:FindFirstChild("Shared")
    local metaMod = shared and shared:FindFirstChild("Meta")
    if metaMod and metaMod:IsA("ModuleScript") then
        local ok, result = pcall(require, metaMod)
        if ok and type(result) == "table" then
            Meta = result
        end
    end
    print("[AutoList] Meta module: " .. (Meta and "ketemu" or "nggak ketemu"))
end

local latestData = nil
if getgenv().AuctionAutoListDataConn then
    pcall(function() getgenv().AuctionAutoListDataConn:Disconnect() end)
end
getgenv().AuctionAutoListDataConn = DataRemote.OnClientEvent:Connect(function(data)
    if type(data) == "table" and type(data.gear) == "table" then
        latestData = data
    end
end)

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

local function isListableSecret(data, gearId, gearData)
    if type(gearData) ~= "table" then return false end
    if tonumber(gearData.r) ~= SECRET_RARITY then return false end
    -- skip gear yang lagi dipakai
    if Meta and Meta.Wearer then
        local ok, wearer = pcall(Meta.Wearer, data, gearId)
        if ok and wearer ~= nil then return false end
    end
    -- skip gear yang lagi di smith
    if data.smithPending and data.smithPending.id == gearId then
        return false
    end
    -- skip gear yang nggak tradeable
    if Meta and Meta.GearTradeable then
        local ok, canTrade = pcall(Meta.GearTradeable, gearData)
        if ok and not canTrade then return false end
    end
    return true
end

local function scanSecretGear()
    refreshData()
    task.wait(1)
    local data = waitForData(10)
    if not data then
        print("[AutoList] data belum diterima.")
        return {}
    end
    local allGear = {}
    local queue = {}
    for gearId, gearData in pairs(data.gear) do
        if type(gearData) == "table" then
            allGear[#allGear + 1] = tostring(gearId) .. "="
                .. tostring(gearData.t) .. " r=" .. tostring(gearData.r)
            if isListableSecret(data, gearId, gearData) then
                queue[#queue + 1] = {
                    id = gearId,
                    t = gearData.t,
                    name = gearName(gearData),
                }
            end
        end
    end
    table.sort(allGear)
    print("[AutoList] semua gear (" .. #allGear .. "): "
        .. table.concat(allGear, " | "))
    local names = {}
    for _, item in ipairs(queue) do
        names[#names + 1] = item.id .. "(" .. item.name .. ")"
    end
    print("[AutoList] gear Secret antri list (" .. #queue .. "): "
        .. table.concat(names, ", "))
    return queue
end

-- Spam list satu gear sampai berhasil.
local function spamList(item)
    print("[AutoList] mulai spam list " .. item.id
        .. " (" .. item.name .. ") p=" .. PRICE .. " h=" .. HOURS)
    local success = false
    local aborted = false
    local attempts = 0
    local unknownErrors = 0
    local throttleUntil = 0

    local function oneAttempt()
        attempts = attempts + 1
        local ok, result = pcall(function()
            return Auction:InvokeServer("list",
                { id = item.id, k = "gear", n = 1 },
                { p = PRICE, h = HOURS })
        end)
        if success or aborted then return end
        if ok and type(result) == "table" and result.ok == true then
            success = true
            print("[AutoList] BERHASIL list " .. item.id
                .. " (" .. item.name .. ") setelah "
                .. attempts .. " percobaan.")
            return
        end
        local msg = ""
        if ok and type(result) == "table" and result.msg then
            msg = string.lower(tostring(result.msg))
        end
        if string.find(msg, "wait", 1, true) then
            unknownErrors = 0
            throttleUntil = os.clock() + THROTTLE_PAUSE
        elseif string.find(msg, "full", 1, true) then
            unknownErrors = 0
            -- auction full = lanjut spam
        else
            unknownErrors = unknownErrors + 1
            throttleUntil = os.clock() + THROTTLE_PAUSE
            if unknownErrors >= 30 then
                aborted = true
                print("[AutoList] BERHENTI spam " .. item.id
                    .. ": error tak dikenal 30x, terakhir: "
                    .. tostring(ok and result and result.msg or result))
            end
        end
    end

    while not success and not aborted and stillCurrent() do
        if os.clock() < throttleUntil then
            task.wait(0.02)
        else
            for _ = 1, BURST do
                task.spawn(oneAttempt)
            end
            task.wait(FIRE_INTERVAL)
        end
    end
    return success
end

print("[AutoList] jalan. Secret = r=" .. SECRET_RARITY
    .. ", Divine r>=8 di-skip.")

task.spawn(function()
    while stillCurrent() do
        local queue = scanSecretGear()
        if not stillCurrent() then break end
        if #queue == 0 then
            print("[AutoList] nggak ada gear Secret. scan ulang "
                .. RESCAN_WAIT .. " detik lagi.")
            waitWhileCurrent(RESCAN_WAIT)
        else
            local completedAll = true
            for i, item in ipairs(queue) do
                if not stillCurrent() then
                    completedAll = false
                    break
                end
                local okListed = spamList(item)
                if not stillCurrent() then
                    completedAll = false
                    break
                end
                if not okListed then
                    print("[AutoList] list " .. item.id
                        .. " gagal/abort, scan ulang "
                        .. RESCAN_WAIT .. " detik lagi.")
                    completedAll = false
                    waitWhileCurrent(RESCAN_WAIT)
                    break
                end
                if i < #queue then
                    print("[AutoList] nunggu " .. WAIT_AFTER_SUCCESS
                        .. " detik sebelum gear berikutnya...")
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
