--[[
    Auction Finder v2 — Anime Pixel Legends
    ============================================================
    TUJUAN: cari cara baca inventory gear FARHATNIH, biar
    auto-list tau gear Secret apa aja yang dia punya.

    Script ini NGGAK nge-list / ngubah apa-apa. Dia cuma:
      1. Print semua remote di ReplicatedStorage.Remotes,
         5 per baris biar nggak kepotong di console.
      2. Cari kandidat sumber data inventory: folder/module
         di ReplicatedStorage + PlayerGui + player yang
         namanya mengandung data/inventory/gear/profile/dll.
      3. Print isi folder data yang ketemu (nama + class),
         tanpa manggil remote apapun.

    CARA PAKAI:
      1. Execute di FARHATNIH via Delta (loadstring).
      2. Screenshot / salin semua log [AuctionFinder2].
      3. Kirim ke Muse.
]]

if getgenv().AuctionFinder2Loaded then
    print("[AuctionFinder2] udah jalan, nggak di-execute ulang.")
    return
end
getgenv().AuctionFinder2Loaded = true

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LocalPlayer = Players.LocalPlayer

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

-- 1. Semua remote, 5 per baris
local remoteNames = {}
for _, child in ipairs(Remotes:GetChildren()) do
    remoteNames[#remoteNames + 1] = child.Name .. "(" .. child.ClassName .. ")"
end
table.sort(remoteNames)
print("[AuctionFinder2] total remotes: " .. #remoteNames)
for i = 1, #remoteNames, 5 do
    local chunk = {}
    for j = i, math.min(i + 4, #remoteNames) do
        chunk[#chunk + 1] = remoteNames[j]
    end
    print("[AuctionFinder2] remotes " .. i .. "-"
        .. math.min(i + 4, #remoteNames) .. ": "
        .. table.concat(chunk, ", "))
end

-- 2. Cari kandidat sumber data inventory
local keywords = {
    "data", "inventory", "gear", "profile", "player",
    "item", "equip", "collection", "save", "stats",
}
local function matchesKeyword(name)
    local lower = string.lower(name)
    for _, kw in ipairs(keywords) do
        if string.find(lower, kw, 1, true) then
            return true
        end
    end
    return false
end

local function scanContainer(container, label, maxDepth)
    if not container then return end
    local found = {}
    local function walk(inst, depth)
        if depth > maxDepth then return end
        for _, child in ipairs(inst:GetChildren()) do
            if matchesKeyword(child.Name) then
                found[#found + 1] = child:GetFullName()
                    .. " (" .. child.ClassName .. ")"
            end
            walk(child, depth + 1)
        end
    end
    local ok, err = pcall(walk, container, 1)
    if not ok then
        print("[AuctionFinder2] scan " .. label .. " error: " .. tostring(err))
        return
    end
    print("[AuctionFinder2] kandidat di " .. label .. ": " .. #found)
    for i = 1, #found, 3 do
        local chunk = {}
        for j = i, math.min(i + 2, #found) do
            chunk[#chunk + 1] = found[j]
        end
        print("[AuctionFinder2] " .. label .. " " .. i .. "-"
            .. math.min(i + 2, #found) .. ": "
            .. table.concat(chunk, " | "))
    end
end

scanContainer(ReplicatedStorage, "ReplicatedStorage", 3)
scanContainer(LocalPlayer, "LocalPlayer", 3)
local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
scanContainer(playerGui, "PlayerGui", 2)

print("[AuctionFinder2] selesai. Kirim semua log [AuctionFinder2] ke Muse.")
