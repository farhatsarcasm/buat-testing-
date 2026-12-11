--[[
    Auction Finder v4 — Anime Pixel Legends
    ============================================================
    TUJUAN: dump semua gear FARHATNIH secara ringkas
    (id + type + r) biar ketahuan nilai r mana yang Secret
    dan mana yang Divine. Sekali dump, terus berhenti.

    Dari finder v3: data.gear itu table keyed by id gear
    (g14, g27, ...), tiap gear punya t (type) dan r
    (diduga rarity). Dump kemarin kepotong, cuma keliatan
    2 gear. Versi ini print semua gear, 10 per baris.

    NGGAK nge-list / ngubah apa-apa. Cuma baca data.

    CARA PAKAI: execute di FARHATNIH, tunggu log muncul,
    kirim semua log [AuctionFinder4] ke Muse.
]]

if getgenv().AuctionFinder4Loaded then
    print("[AuctionFinder4] udah jalan, nggak di-execute ulang.")
    return
end
getgenv().AuctionFinder4Loaded = true

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local dumped = false

local function dumpGear(data)
    if dumped then return end
    if type(data) ~= "table" then return end
    local gear = data.gear
    if type(gear) ~= "table" then return end
    dumped = true

    local lines = {}
    local rCounts = {}
    for id, g in pairs(gear) do
        if type(g) == "table" then
            local t = tostring(g.t)
            local r = tostring(g.r)
            lines[#lines + 1] = tostring(id) .. " t=" .. t .. " r=" .. r
            rCounts[r] = (rCounts[r] or 0) + 1
        else
            lines[#lines + 1] = tostring(id) .. " (bukan table: "
                .. typeof(g) .. ")"
        end
    end
    table.sort(lines)
    print("[AuctionFinder4] total gear: " .. #lines)
    local rParts = {}
    for r, c in pairs(rCounts) do
        rParts[#rParts + 1] = "r=" .. r .. " x" .. c
    end
    table.sort(rParts)
    print("[AuctionFinder4] sebaran r: " .. table.concat(rParts, ", "))
    for i = 1, #lines, 10 do
        local chunk = {}
        for j = i, math.min(i + 9, #lines) do
            chunk[#chunk + 1] = lines[j]
        end
        print("[AuctionFinder4] gear " .. i .. "-"
            .. math.min(i + 9, #lines) .. ": "
            .. table.concat(chunk, " | "))
    end
    print("[AuctionFinder4] selesai. Kirim semua log ini ke Muse.")
end

local DataRemote = Remotes:FindFirstChild("Data")
if DataRemote and DataRemote:IsA("RemoteEvent") then
    DataRemote.OnClientEvent:Connect(function(data)
        dumpGear(data)
    end)
    print("[AuctionFinder4] hook Data aktif, nunggu data...")
else
    print("[AuctionFinder4] Remotes.Data nggak ketemu.")
end

task.spawn(function()
    task.wait(1)
    local Resync = Remotes:FindFirstChild("Resync")
    if Resync and Resync:IsA("RemoteFunction") then
        pcall(function() return Resync:InvokeServer() end)
        print("[AuctionFinder4] Resync dipanggil.")
    end
end)
