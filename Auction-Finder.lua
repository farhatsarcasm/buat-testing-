--[[
    Auction Finder v3 — Anime Pixel Legends
    ============================================================
    TUJUAN: nangkep struktur data inventory gear FARHATNIH.

    Dari finder v2: ada Remotes.Data (RemoteEvent) — dugaan
    kuat server ngirim data player (termasuk inventory gear)
    lewat event ini. Ada juga Remotes.Resync (RemoteFunction)
    yang mungkin micu server ngirim ulang datanya.

    Script ini:
      1. Hook Remotes.Data.OnClientEvent, log struktur payload.
         Fokus ke key yang mengandung gear/inventory/item/equip.
      2. Panggil Resync sekali (pcall) buat micu data dikirim.
      3. Coba require Client.InventoryUI, print key-nya saja.

    NGGAK nge-list / ngubah item apa-apa. Cuma baca data.

    CARA PAKAI: execute di FARHATNIH, tunggu beberapa detik,
    kirim semua log [AuctionFinder3] ke Muse. Kalau log data
    nggak muncul, buka menu inventory/gear di game biar data
    ke-refresh, terus kirim log-nya.
]]

if getgenv().AuctionFinder3Loaded then
    print("[AuctionFinder3] udah jalan, nggak di-execute ulang.")
    return
end
getgenv().AuctionFinder3Loaded = true

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local MAX_DEPTH = 5
local MAX_ENTRIES = 60

local function dump(value, depth, seen)
    depth = depth or 0
    seen = seen or {}
    local t = typeof(value)
    if t == "string" then
        if #value > 120 then
            return string.format("%q...(%d chars)", value:sub(1, 120), #value)
        end
        return string.format("%q", value)
    elseif t ~= "table" then
        return tostring(value)
    end
    if seen[value] then return "<cycle>" end
    if depth >= MAX_DEPTH then return "<table, depth limit>" end
    seen[value] = true
    local parts = {}
    local count = 0
    for k, v in pairs(value) do
        count = count + 1
        if count > MAX_ENTRIES then
            parts[#parts + 1] = "...(dipotong)"
            break
        end
        parts[#parts + 1] = "[" .. dump(k, depth + 1, seen) .. "]="
            .. dump(v, depth + 1, seen)
    end
    seen[value] = nil
    if count == 0 then return "{}" end
    return "{" .. table.concat(parts, ", ") .. "}"
end

local function isInterestingKey(k)
    if type(k) ~= "string" then return false end
    local lower = string.lower(k)
    for _, kw in ipairs({"gear", "inventory", "item", "equip", "unit", "char", "pet", "egg"}) do
        if string.find(lower, kw, 1, true) then return true end
    end
    return false
end

local function logDataPayload(label, ...)
    local args = table.pack(...)
    print("[AuctionFinder3] " .. label .. " jumlah args: " .. args.n)
    for i = 1, args.n do
        local v = args[i]
        if type(v) == "table" then
            -- print top-level keys dulu
            local keys = {}
            for k in pairs(v) do keys[#keys + 1] = tostring(k) end
            table.sort(keys)
            print("[AuctionFinder3] " .. label .. " arg" .. i
                .. " keys (" .. #keys .. "): " .. table.concat(keys, ", "))
            -- dump sub-table yang menarik (gear/inventory/dll)
            for k, sub in pairs(v) do
                if isInterestingKey(k) then
                    print("[AuctionFinder3] " .. label .. " arg" .. i
                        .. "." .. tostring(k) .. " = " .. dump(sub))
                end
            end
        else
            print("[AuctionFinder3] " .. label .. " arg" .. i
                .. " = " .. dump(v))
        end
    end
end

-- 1. Hook Data event
local DataRemote = Remotes:FindFirstChild("Data")
if DataRemote and DataRemote:IsA("RemoteEvent") then
    DataRemote.OnClientEvent:Connect(function(...)
        logDataPayload("Data", ...)
    end)
    print("[AuctionFinder3] hook Remotes.Data aktif.")
else
    print("[AuctionFinder3] Remotes.Data nggak ketemu / bukan RemoteEvent.")
end

-- 2. Coba require InventoryUI, print keys saja
task.spawn(function()
    local client = ReplicatedStorage:FindFirstChild("Client")
    local invUI = client and client:FindFirstChild("InventoryUI")
    if invUI and invUI:IsA("ModuleScript") then
        local ok, result = pcall(require, invUI)
        if ok then
            if type(result) == "table" then
                local keys = {}
                for k in pairs(result) do keys[#keys + 1] = tostring(k) end
                table.sort(keys)
                print("[AuctionFinder3] InventoryUI module keys ("
                    .. #keys .. "): " .. table.concat(keys, ", "))
            else
                print("[AuctionFinder3] InventoryUI module return: "
                    .. typeof(result))
            end
        else
            print("[AuctionFinder3] require InventoryUI error: "
                .. tostring(result))
        end
    else
        print("[AuctionFinder3] Client.InventoryUI nggak ketemu.")
    end
end)

-- 3. Panggil Resync sekali buat micu data dikirim ulang
task.spawn(function()
    task.wait(1)
    local Resync = Remotes:FindFirstChild("Resync")
    if Resync and Resync:IsA("RemoteFunction") then
        local ok, result = pcall(function()
            return Resync:InvokeServer()
        end)
        print("[AuctionFinder3] Resync dipanggil, ok=" .. tostring(ok)
            .. " result=" .. dump(result))
    else
        print("[AuctionFinder3] Remotes.Resync nggak ketemu.")
    end
    print("[AuctionFinder3] siap. Kalau log Data belum muncul, "
        .. "buka menu inventory/gear di game, terus kirim log-nya.")
end)
