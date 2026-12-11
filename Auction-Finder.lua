--[[
    Auction Finder — Anime Pixel Legends
    ============================================================
    TUJUAN: nangkep data yang dibutuhin buat bikin auto-list
    auction gear Secret di FARHATNIH, tanpa capture manual
    berkali-kali pakai SimpleSpy.

    Script ini NGGAK nge-list apa-apa sendiri. Dia cuma:
      1. Print daftar semua remote di ReplicatedStorage.Remotes
         (buat nyari remote inventory kalau ada).
      2. Panggil Auction "browse" SEKALI, print return-nya.
      3. Pasang hook: setiap Auction:InvokeServer yang terjadi
         setelahnya (browse/list dari UI game) di-log args +
         return-nya.

    CARA PAKAI:
      1. Execute di FARHATNIH via Delta.
      2. Buka menu auction di game (biar "browse" dari UI ke-log).
      3. Coba list 1 gear Secret manual seperti biasa.
         - Kalau auction full, return gagalnya ke-log.
         - Kalau berhasil, return suksesnya ke-log.
      4. Screenshot / salin semua log [AuctionFinder] dari
         console, kirim ke Muse.

    Dari log itu ketahuan: struktur return browse, beda return
    list full vs berhasil, dan format args list yang asli.
]]

if getgenv().AuctionFinderLoaded then
    print("[AuctionFinder] udah jalan, nggak di-execute ulang.")
    return
end
getgenv().AuctionFinderLoaded = true

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Auction = Remotes:WaitForChild("Auction")

local MAX_DEPTH = 4
local MAX_ENTRIES = 40

local function dump(value, depth, seen)
    depth = depth or 0
    seen = seen or {}
    local t = typeof(value)
    if t == "string" then
        if #value > 200 then
            return string.format("%q...(%d chars)", value:sub(1, 200), #value)
        end
        return string.format("%q", value)
    elseif t ~= "table" then
        return tostring(value)
    end
    if seen[value] then
        return "<cycle>"
    end
    if depth >= MAX_DEPTH then
        return "<table, depth limit>"
    end
    seen[value] = true
    local parts = {}
    local count = 0
    for k, v in pairs(value) do
        count = count + 1
        if count > MAX_ENTRIES then
            parts[#parts + 1] = "...(dipotong, masih ada lagi)"
            break
        end
        parts[#parts + 1] = "[" .. dump(k, depth + 1, seen) .. "] = "
            .. dump(v, depth + 1, seen)
    end
    seen[value] = nil
    if count == 0 then
        return "{}"
    end
    return "{ " .. table.concat(parts, ", ") .. " }"
end

local function logCall(label, args, returns)
    print("[AuctionFinder] " .. label .. " args: " .. dump(args))
    if returns then
        for i = 1, returns.n do
            print("[AuctionFinder] " .. label .. " return[" .. i .. "]: "
                .. dump(returns[i]))
        end
        if returns.n == 0 then
            print("[AuctionFinder] " .. label .. " return: (kosong)")
        end
    end
end

-- 1. Daftar remote (cari kandidat remote inventory)
local remoteNames = {}
for _, child in ipairs(Remotes:GetChildren()) do
    remoteNames[#remoteNames + 1] = child.Name .. " (" .. child.ClassName .. ")"
end
table.sort(remoteNames)
print("[AuctionFinder] remotes (" .. #remoteNames .. "): "
    .. table.concat(remoteNames, ", "))

-- 2. Hook Auction:InvokeServer biar aksi manual dari UI ke-log
local hooked = false
if type(hookmetamethod) == "function" and type(getnamecallmethod) == "function" then
    local oldNamecall
    local ok, err = pcall(function()
        oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
            local method = getnamecallmethod()
            if self == Auction and method == "InvokeServer" then
                local args = table.pack(...)
                local returns = table.pack(oldNamecall(self, ...))
                local action = tostring(args[1])
                logCall("Auction:" .. action, args, returns)
                return table.unpack(returns, 1, returns.n)
            end
            return oldNamecall(self, ...)
        end)
    end)
    hooked = ok
    if not ok then
        print("[AuctionFinder] hook gagal (" .. tostring(err)
            .. "), lanjut tanpa hook. browse manual dari UI nggak ke-log, "
            .. "tapi browse sekali di bawah tetap jalan.")
    end
else
    print("[AuctionFinder] hookmetamethod nggak tersedia di executor ini, "
        .. "lanjut tanpa hook.")
end

-- 3. Browse sekali (args persis dari capture Shady 2026-12-11)
task.spawn(function()
    local browseArgs = { "browse", {
        q = "",
        cat = "all",
        sort = "end",
        page = 1,
        buy = false,
    } }
    local ok, returns = pcall(function()
        return table.pack(Auction:InvokeServer(table.unpack(browseArgs)))
    end)
    if ok then
        if not hooked then
            -- kalau hook jalan, call ini udah ke-log sama hook
            logCall("Auction:browse (manual)", browseArgs, returns)
        end
    else
        print("[AuctionFinder] browse error: " .. tostring(returns))
    end
    print("[AuctionFinder] siap. Sekarang: buka menu auction, "
        .. "terus coba list 1 gear Secret manual. "
        .. "Semua log [AuctionFinder] kirim ke Muse.")
end)
