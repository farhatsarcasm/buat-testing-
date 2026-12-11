--[[
    Auction Auto-List Secret Gear — Anime Pixel Legends
    ============================================================
    Jalan di FARHATNIH. List semua gear Secret ke auction,
    satu per satu (maks 1 listing aktif), harga minimal p=1
    biar bid yang naikin, durasi 15 menit (h=0.25).
    Habis berhasil list, nunggu 16 menit baru gear berikutnya.
    Selesai semua, scan ulang (gear baru dari farm ikut ke-list).

    Gear Secret dikenali dari type-nya mengandung:
    scythe / gun / maw  (+1 lagi yang belum ketahuan,
    lihat log daftar gear buat nambahin).

    Cara rebut slot: spam Auction "list" paralel sampai
    ok=true. Kalau server balas "Wait a moment" (throttle),
    spam otomatis melambat sebentar.

    Inventory dibaca dari Remotes.Data (data.gear),
    di-refresh pakai Remotes.Resync.
]]

-- ===== CONFIG =====
local SECRET_TYPES = { "scythe", "gun", "maw" }
local PRICE = 1
local HOURS = 0.25            -- 15 menit
local WAIT_AFTER_SUCCESS = 16 * 60  -- detik
local FIRE_INTERVAL = 0.01    -- detik antar burst tembakan list
local BURST = 2               -- tembakan paralel per burst (ngalahin autoclicker)
local THROTTLE_PAUSE = 0.1    -- jeda singkat kalau kena "Wait a moment"
local RESCAN_WAIT = 30        -- detik nunggu sebelum scan ulang
-- ==================

if getgenv().AuctionAutoListLoaded then
    print("[AutoList] udah jalan, nggak di-execute ulang.")
    return
end
getgenv().AuctionAutoListLoaded = true

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Auction = Remotes:WaitForChild("Auction")
local DataRemote = Remotes:WaitForChild("Data")
local Resync = Remotes:FindFirstChild("Resync")

local latestGear = nil
DataRemote.OnClientEvent:Connect(function(data)
    if type(data) == "table" and type(data.gear) == "table" then
        latestGear = data.gear
    end
end)

local function refreshData()
    if Resync and Resync:IsA("RemoteFunction") then
        pcall(function() return Resync:InvokeServer() end)
    end
end

local function waitForGear(timeout)
    local start = os.clock()
    while not latestGear and os.clock() - start < timeout do
        task.wait(0.2)
    end
    return latestGear
end

local function isSecretGear(g)
    if type(g) ~= "table" or type(g.t) ~= "string" then
        return false
    end
    local t = string.lower(g.t)
    for _, kw in ipairs(SECRET_TYPES) do
        if string.find(t, kw, 1, true) then
            return true
        end
    end
    return false
end

local function scanSecretGear()
    refreshData()
    task.wait(1)
    local gear = waitForGear(10)
    if not gear then
        print("[AutoList] data gear belum diterima.")
        return {}
    end
    local allTypes = {}
    local queue = {}
    for id, g in pairs(gear) do
        if type(g) == "table" then
            allTypes[#allTypes + 1] = tostring(id) .. "=" .. tostring(g.t)
                .. " r=" .. tostring(g.r)
            if isSecretGear(g) then
                queue[#queue + 1] = { id = id, t = g.t }
            end
        end
    end
    table.sort(allTypes)
    print("[AutoList] semua gear (" .. #allTypes .. "): "
        .. table.concat(allTypes, " | "))
    local names = {}
    for _, item in ipairs(queue) do
        names[#names + 1] = item.id .. "(" .. tostring(item.t) .. ")"
    end
    print("[AutoList] gear Secret antri list (" .. #queue .. "): "
        .. table.concat(names, ", "))
    return queue
end

-- Spam list satu gear sampai berhasil. Return true kalau ok=true.
local function spamList(item)
    print("[AutoList] mulai spam list " .. item.id
        .. " (" .. tostring(item.t) .. ") p=" .. PRICE
        .. " h=" .. HOURS)
    local success = false
    local attempts = 0
    local throttleUntil = 0

    local function oneAttempt()
        attempts = attempts + 1
        local ok, result = pcall(function()
            return Auction:InvokeServer("list",
                { id = item.id, k = "gear", n = 1 },
                { p = PRICE, h = HOURS })
        end)
        if success then return end
        if ok and type(result) == "table" then
            if result.ok == true then
                success = true
                print("[AutoList] BERHASIL list " .. item.id
                    .. " setelah " .. attempts .. " percobaan.")
            elseif result.msg and string.find(
                string.lower(tostring(result.msg)), "wait", 1, true) then
                throttleUntil = os.clock() + THROTTLE_PAUSE
            end
            -- msg "full" = lanjut spam
        end
    end

    while not success do
        if os.clock() < throttleUntil then
            task.wait(0.02)
        else
            for _ = 1, BURST do
                task.spawn(oneAttempt)
            end
            task.wait(FIRE_INTERVAL)
        end
    end
    return true
end

print("[AutoList] jalan. Secret types: "
    .. table.concat(SECRET_TYPES, ", "))

task.spawn(function()
    while true do
        local queue = scanSecretGear()
        if #queue == 0 then
            print("[AutoList] nggak ada gear Secret. scan ulang "
                .. RESCAN_WAIT .. " detik lagi.")
            task.wait(RESCAN_WAIT)
        else
            for i, item in ipairs(queue) do
                spamList(item)
                if i < #queue then
                    print("[AutoList] nunggu " .. WAIT_AFTER_SUCCESS
                        .. " detik sebelum gear berikutnya...")
                    task.wait(WAIT_AFTER_SUCCESS)
                end
            end
            print("[AutoList] antrian selesai. nunggu "
                .. WAIT_AFTER_SUCCESS .. " detik, terus scan ulang.")
            task.wait(WAIT_AFTER_SUCCESS)
        end
    end
end)
