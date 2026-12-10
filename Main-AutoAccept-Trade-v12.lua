--[[
    Main Auto-Accept Trade v12 — Anime Pixel Legends
    BARU dari v11: gambar unit Secret muncul di embed.
    Tiap item Secret yang kedeteksi (Soul King, Final Moon Fang,
    Number One Hero, Crimson Lioness) dikirim sebagai embed
    tambahan dengan gambar unit-nya, jadi di embed keliatan
    kayak kartu unit di game, bukan cuma kode item.
    Gambar di-host di repo ini juga (folder images/), jadi
    nggak butuh host gambar pihak ketiga.
    Accept / ready / antrian / webhook terenkripsi SAMA kayak v11.

    ============================================================
    FIX dari v8: main cuma pencet ready sekali/duakali, padahal
    trade belum selesai. Penyebab: partner nambah item / belum
    ready pas main pencet ready pertama, jadi ready-nya main
    ke-reset / nggak cukup. Solusi: pencet ready BERULANG
    sampai trade beneran selesai:
      1. pencet ready pertama 4 dtk setelah "yes" (kayak biasa)
      2. tiap event "update" dan partner udah ready
         (themReady=true) tapi main belum / offer berubah,
         pencet ready LAGI (throttle 1.5 dtk)
      3. watchdog: selama trade masih kebuka, tiap 2 dtk cek —
         kalau partner ready, pencet ready lagi. Berhenti kalau
         trade ketutup ("closed") / dua-duanya ready 3 dtk /
         timeout 30 dtk.
    Webhook cuma dikirim kalau trade beneran selesai (ketutup
    atau dua-duanya ready). Kalau timeout masih kebuka, webhook
    nggak dikirim + log warning.

    Trigger / accept / CD / antrian / webhook / nama item
    SAMA kayak v8: TradeEv "request" -> worker -> 1 dtk -> "yes"
    -> 4 dtk -> "ready". Worker terpisah proses antrian FIFO.
    Nama item diambil dari `them` di event "update".
]]

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Trade = Remotes:WaitForChild("Trade")
local TradeEv = Remotes:WaitForChild("TradeEv")

-- webhook URL terenkripsi (byte-shift) — plaintext-nya
-- NGGAK ADA di file ini, jadi bot scanner / deobfuscator sederhana
-- nggak bisa nemuin URL-nya dari baca file doang.
local _enc = {
    190, 173, 223, 188, 165, 167, 128, 103, 220, 187, 167, 215,
    200, 200, 157, 153, 175, 161, 218, 128, 153, 232, 187, 99,
    235, 190, 184, 161, 218, 187, 157, 224, 128, 105, 173, 136,
    100, 169, 137, 140, 110, 163, 124, 101, 165, 129, 110, 176,
    138, 104, 170, 142, 133, 174, 222, 174, 162, 195, 146, 175,
    236, 188, 169, 222, 142, 141, 105, 214, 182, 127, 157, 188,
    172, 234, 133, 162, 165, 164, 175, 127, 220, 155, 171, 216,
    131, 143, 189, 148, 166, 226, 156, 185, 166, 215, 190, 158,
    183, 153, 107, 188, 165, 102, 170, 208, 168, 125, 217, 130,
    118, 180, 153, 128, 200, 168, 107, 216, 139, 140, 172, 190,
    157,
}
local _key = string.char(86, 57, 107, 76, 50, 109, 81, 56, 120, 82, 52, 116, 89)
local function _dec(t, k)
    local out = {}
    for i, b in ipairs(t) do
        local kb = string.byte(k, ((i - 1) % #k) + 1)
        out[i] = string.char((b - kb) % 256)
    end
    return table.concat(out)
end
local WEBHOOK_URL = _dec(_enc, _key)

-- gambar unit Secret, di-host di Discord (link dari Shady).
-- Satu embed cuma bisa 1 gambar, jadi tiap unit
-- Secret dikirim sebagai embed tambahan (1 embed = 1 gambar).
-- NOTE: link Discord ini ada masa berlakunya (signed, ~24 jam).
-- Kalau gambar berhenti muncul, upload ulang + kirim link baru.
local UNIT_IMAGES = {
    -- key = nama item dinormalisasi (huruf kecil, tanpa spasi/_/-)
    soulking = {url = "https://cdn.discordapp.com/attachments/1412628426132557956/1580448283082363020/image0.jpg?ex=6b1b82a9&is=6b1a3129&hm=7308d93054e48c81bf256b5bca29a158938876bb5ac205ed844d560113ddb83d&", title = "Soul King", soul = true},
    scsoulking = {url = "https://cdn.discordapp.com/attachments/1412628426132557956/1580448283082363020/image0.jpg?ex=6b1b82a9&is=6b1a3129&hm=7308d93054e48c81bf256b5bca29a158938876bb5ac205ed844d560113ddb83d&", title = "Soul King", soul = true},
    moonfang = {url = "https://cdn.discordapp.com/attachments/1412628426132557956/1580448352473055373/image0.jpg?ex=6b1b82ba&is=6b1a313a&hm=6dfc489cbdcef6c025b4a8c8f839d2ecc9e939183b3a7b335d408265cfa2aab5&", title = "Final Moon Fang"},
    finalmoonfang = {url = "https://cdn.discordapp.com/attachments/1412628426132557956/1580448352473055373/image0.jpg?ex=6b1b82ba&is=6b1a313a&hm=6dfc489cbdcef6c025b4a8c8f839d2ecc9e939183b3a7b335d408265cfa2aab5&", title = "Final Moon Fang"},
    scmoonfang = {url = "https://cdn.discordapp.com/attachments/1412628426132557956/1580448352473055373/image0.jpg?ex=6b1b82ba&is=6b1a313a&hm=6dfc489cbdcef6c025b4a8c8f839d2ecc9e939183b3a7b335d408265cfa2aab5&", title = "Final Moon Fang"},
    herox = {url = "https://cdn.discordapp.com/attachments/1412628426132557956/1580448388007334051/image0.jpg?ex=6b1b82c3&is=6b1a3143&hm=479d361017d44dbe37b3379a727e33ba821b31e127243a2fe91c151cf5243215&", title = "Number One Hero"},
    numberonehero = {url = "https://cdn.discordapp.com/attachments/1412628426132557956/1580448388007334051/image0.jpg?ex=6b1b82c3&is=6b1a3143&hm=479d361017d44dbe37b3379a727e33ba821b31e127243a2fe91c151cf5243215&", title = "Number One Hero"},
    scherox = {url = "https://cdn.discordapp.com/attachments/1412628426132557956/1580448388007334051/image0.jpg?ex=6b1b82c3&is=6b1a3143&hm=479d361017d44dbe37b3379a727e33ba821b31e127243a2fe91c151cf5243215&", title = "Number One Hero"},
    lioness = {url = "https://cdn.discordapp.com/attachments/1412628426132557956/1580448439366451260/image0.jpg?ex=6b1b82cf&is=6b1a314f&hm=0db1709a1b4d05d90ce2597a288b01aa11eb600824164856984b2f02180bfb09&", title = "Crimson Lioness"},
    crimsonlioness = {url = "https://cdn.discordapp.com/attachments/1412628426132557956/1580448439366451260/image0.jpg?ex=6b1b82cf&is=6b1a314f&hm=0db1709a1b4d05d90ce2597a288b01aa11eb600824164856984b2f02180bfb09&", title = "Crimson Lioness"},
    sclioness = {url = "https://cdn.discordapp.com/attachments/1412628426132557956/1580448439366451260/image0.jpg?ex=6b1b82cf&is=6b1a314f&hm=0db1709a1b4d05d90ce2597a288b01aa11eb600824164856984b2f02180bfb09&", title = "Crimson Lioness"},
}
-- mention buat Soul King: baca dari getgenv (ID nggak pernah
-- ditulis di file publik). Pakai TradeSoulKingMention, fallback
-- ke DragonTDSummonMention (sama kayak webhook summon DragonTD).
local function soulKingMention()
    local g = getgenv and getgenv()
    if not g then return nil end
    local id = g.TradeSoulKingMention or g.DragonTDSummonMention
    if type(id) == "number" then return tostring(id) end
    if type(id) == "string" and #id > 0 then return id end
    return nil
end
local function unitImageFor(name)
    if type(name) ~= "string" then return nil end
    local key = string.lower(name):gsub("[%s_%-]", "")
    return UNIT_IMAGES[key]
end

local READY_DELAY = 4
local ACCEPT_DELAY = 1
local DEDUP_WINDOW = 5
local READY_REPRESS_GAP = 1.5
local WATCHDOG_TIMEOUT = 30
local lastFrom = {}
local queue = {}
local latestThem = nil

-- state trade yang lagi jalan
local tradeOpen = false
local tradeOpened = false
local youReady = false
local themReady = false
local lastReadyPress = 0
local readyPressedAt = 0

local function log(...)
    print("[AutoAccept]", ...)
end



local function serialize(v, depth)
    depth = depth or 0
    if depth > 4 then
        return "..."
    end
    local t = type(v)
    if t == "table" then
        local parts = {}
        for k, val in pairs(v) do
            table.insert(parts, tostring(k) .. "=" .. serialize(val, depth + 1))
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    elseif t == "string" then
        return '"' .. v .. '"'
    else
        return tostring(v)
    end
end

local function timeNow()
    return os.date("%H:%M:%S")
end

-- ambil nama item dari `them` (tawaran partner di event "update")
local function extractItemNames(them)
    local names = {}
    if type(them) ~= "table" then
        return names
    end
    local function addName(v)
        if type(v) == "string" then
            if v ~= "" then
                table.insert(names, v)
            end
        elseif type(v) == "table" then
            local n = v.name or v.Name or v.displayName
            if type(n) == "string" and n ~= "" then
                table.insert(names, n)
            else
                for _, val in pairs(v) do
                    if type(val) == "string" and val ~= "" then
                        table.insert(names, val)
                        break
                    end
                end
            end
        elseif typeof(v) == "Instance" then
            table.insert(names, v.Name)
        elseif type(v) == "number" then
            table.insert(names, "ID:" .. tostring(v))
        end
    end
    for _, cat in ipairs({"gear", "chars", "pets", "eggs"}) do
        local t = them[cat]
        if type(t) == "table" then
            for _, item in pairs(t) do
                pcall(function()
                    addName(item)
                end)
            end
        end
    end
    return names
end

local function sendWebhook(fromName, fromId)
    task.spawn(function()
        local ok, err = pcall(function()
            local names = extractItemNames(latestThem)
            local itemLine = #names > 0 and table.concat(names, ", ") or "(belum terdeteksi)"
            local itemField = #names > 0 and table.concat(names, "\n") or "(belum terdeteksi)"
            local ts = DateTime.now():ToIsoDate()
            local fromText = tostring(fromName) .. " (" .. tostring(fromId) .. ")"
            -- khusus Soul King: ngetag owner (ping). Tetap diawali
            -- "Trade Diterima" biar bridge tetap bisa baca.
            local hasSoulKing = false
            for _, n in ipairs(names) do
                local u = unitImageFor(n)
                if u and u.soul then hasSoulKing = true break end
            end
            local ping = ""
            if hasSoulKing then
                local mid = soulKingMention()
                if mid then ping = " <@" .. mid .. ">" end
            end
            -- content polos (biar bridge tetap bisa baca)
            local content = "Trade Diterima" .. ping .. "\nDari: " .. fromText .. "\nItem: " .. itemLine .. "\nWaktu: " .. ts
            -- embed GUI: item keliatan + kerender rapi, tanpa kode/log
            local embed = {
                title = "Trade Diterima ✅",
                color = 5763327,
                fields = {
                    {name = "Dari", value = fromText, inline = true},
                    {name = "Item", value = itemField, inline = true},
                    {name = "Waktu", value = ts, inline = false},
                },
                footer = {text = "Anime Pixel Legends • Auto-Accept"},
                timestamp = ts,
            }
            -- embed tambahan: 1 gambar per unit Secret yang kedeteksi
            local embeds = {embed}
            local seenImg = {}
            for _, n in ipairs(names) do
                local u = unitImageFor(n)
                if u and not seenImg[u.url] then
                    seenImg[u.url] = true
                    table.insert(embeds, {
                        title = u.title,
                        color = 16766720,
                        image = {url = u.url},
                    })
                end
            end
            local body = HttpService:JSONEncode({content = content, embeds = embeds})
            local req = request or http_request or (syn and syn.request)
            if req then
                req({Url = WEBHOOK_URL, Method = "POST", Headers = {["Content-Type"] = "application/json"}, Body = body})
            else
                HttpService:PostAsync(WEBHOOK_URL, body, Enum.HttpContentType.ApplicationJson)
            end
        end)
        if not ok then
            warn("[AutoAccept] webhook gagal:", err)
        end
        latestThem = nil
    end)
end

-- pencet ready, throttle 1.5 dtk (pencet ready 2x itu aman, nggak ngaruh)
local function pressReady()
    local now = tick()
    if now - lastReadyPress < READY_REPRESS_GAP then
        return false
    end
    lastReadyPress = now
    log(timeNow() .. " ready -> true")
    local ok, err = pcall(function()
        Trade:InvokeServer("ready", true)
    end)
    if not ok then
        warn("[AutoAccept] Invoke 'ready' gagal:", err)
        return false
    end
    readyPressedAt = now
    return true
end

-- accept SATU trade, ready dipencet BERULANG sampai selesai
local function acceptOne(fromId, fromName)
    -- reset state trade
    tradeOpen = false
    tradeOpened = false
    youReady = false
    themReady = false
    readyPressedAt = 0
    log("trade request dari", fromName, "UserId", fromId, "- accept...")
    task.wait(ACCEPT_DELAY)
    log(timeNow() .. " yes -> " .. tostring(fromId))
    local ok, err = pcall(function()
        Trade:InvokeServer("yes", fromId)
    end)
    if not ok then
        warn("[AutoAccept] Invoke 'yes' gagal:", err)
        return
    end
    task.wait(READY_DELAY)
    pressReady()
    -- watchdog: pencet ready terus sampai trade selesai
    local waited = 0
    local bothReadySince = nil
    while waited < WATCHDOG_TIMEOUT do
        if not tradeOpen then
            break
        end
        if themReady and readyPressedAt > 0 then
            if not bothReadySince then
                bothReadySince = tick()
            end
            if tick() - bothReadySince >= 3 then
                break
            end
        else
            bothReadySince = nil
        end
        task.wait(2)
        waited = waited + 2
        if tradeOpen and themReady then
            pressReady()
        end
    end
    local completed = tradeOpened and (not tradeOpen or (themReady and readyPressedAt > 0))
    if completed then
        log("trade selesai dari", fromName)
        sendWebhook(fromName, fromId)
    else
        log("trade dari", fromName, "GAGAL selesai (timeout, masih kebuka) — webhook tidak dikirim")
    end
    task.wait(1)
end

-- WORKER: background loop, proses antrian satu per satu (FIFO)
task.spawn(function()
    while true do
        if #queue > 0 then
            local item = table.remove(queue, 1)
            acceptOne(item.fromId, item.fromName)
        else
            task.wait(0.2)
        end
    end
end)

-- event handler: masukin antrian + pantau state trade + pencet ready ulang
TradeEv.OnClientEvent:Connect(function(action, data)
    pcall(function()
        log(timeNow() .. " TradeEv " .. tostring(action) .. " " .. serialize(data))
    end)
    if action == "open" then
        tradeOpen = true
        tradeOpened = true
        youReady = false
        themReady = false
    elseif action == "closed" then
        tradeOpen = false
        youReady = false
        themReady = false
    elseif action == "update" and type(data) == "table" then
        if type(data.them) == "table" then
            latestThem = data.them
        end
        if data.youReady ~= nil then youReady = data.youReady end
        if data.themReady ~= nil then themReady = data.themReady end
        -- partner udah ready tapi main belum / offer berubah -> pencet ready lagi
        local changed = data.changed
        if tradeOpen and themReady and (not youReady or changed) then
            task.spawn(function()
                task.wait(0.5)
                pressReady()
            end)
        end
    end
    if action ~= "request" then
        return
    end
    if type(data) ~= "table" then
        return
    end
    local fromId = data.fromId
    local fromName = data.from or "?"
    if type(fromId) ~= "number" then
        return
    end
    -- dedup: request ulang dari pengirim yang sama dalam 5 detik diabaikan
    local now = tick()
    if lastFrom[fromId] and now - lastFrom[fromId] < DEDUP_WINDOW then
        return
    end
    lastFrom[fromId] = now
    -- masukin antrian, worker yang proses berurutan (FIFO)
    table.insert(queue, {fromId = fromId, fromName = fromName})
end)

log("jalan. nunggu trade request masuk via TradeEv...")
