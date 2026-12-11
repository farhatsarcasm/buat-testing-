--[[
    Main Auto-Accept Trade — versi bersih (antrian)
    Anime Pixel Legends
    ============================================================
    Script khusus akun MAIN / RECEIVER. Jalan via Delta.

    Cara kerja:
      - Dengerin trade request masuk (TradeEv "request").
      - Request dimasukin ANTRIAN (FIFO), diproses satu per satu.
        Jadi kalau dua trade masuk barengan, yang kedua nggak
        ke-skip — dia nunggu giliran.
      - Tunggu 1 detik, accept request ("yes").
      - Tunggu 4 detik, pencet ready.
      - Ready dipencet berulang kalau partner udah ready tapi
        kita belum / offer berubah, sampai trade beneran selesai.
      - Watchdog nggak pencet ready lagi kalau dua-duanya udah
        ready, biar countdown 3-2-1 nggak ke-reset.

    Akun ini NGGAK ngasih apa-apa, cuma accept + confirm kosong.
    Pengirim boleh siapa aja (rotasi farm), nggak ada UserId
    yang di-hardcode.

    Versi ini BERSIH: nggak ada webhook, nggak ada ping,
    nggak ada fungsi tersembunyi. Cuma auto-accept + antrian.
    Aman dibagikan.

    Trigger / accept (terverifikasi di game):
      ReplicatedStorage.Remotes.TradeEv (RemoteEvent)
        OnClientEvent("request", {fromId=..., time=30, from="..."})
      ReplicatedStorage.Remotes.Trade (RemoteFunction)
        Trade:InvokeServer("yes", fromId)
        Trade:InvokeServer("ready", true)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Trade = Remotes:WaitForChild("Trade")
local TradeEv = Remotes:WaitForChild("TradeEv")

local ACCEPT_DELAY = 1        -- detik setelah request sebelum accept
local READY_DELAY = 4         -- detik setelah accept sebelum ready pertama
local DEDUP_WINDOW = 5        -- abaikan request ulang dari pengirim sama
local READY_REPRESS_GAP = 1.5 -- jeda minimum antar pencet ready
local WATCHDOG_TIMEOUT = 30   -- batas nunggu trade selesai

local lastFrom = {}
local queue = {}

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

-- pencet ready, throttle 1.5 dtk. Caller harus cek youReady dulu:
-- jangan pencet pas udah ready, itu yang bikin countdown ke-reset.
local function pressReady()
    local now = tick()
    if now - lastReadyPress < READY_REPRESS_GAP then
        return false
    end
    lastReadyPress = now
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

-- accept SATU trade, ready dipencet berulang sampai selesai
local function acceptOne(fromId, fromName)
    tradeOpen = false
    tradeOpened = false
    youReady = false
    themReady = false
    readyPressedAt = 0
    log("trade request dari", fromName, "UserId", fromId, "- accept...")
    task.wait(ACCEPT_DELAY)
    local ok, err = pcall(function()
        Trade:InvokeServer("yes", fromId)
    end)
    if not ok then
        warn("[AutoAccept] Invoke 'yes' gagal:", err)
        return
    end
    task.wait(READY_DELAY)
    pressReady()
    -- watchdog: pencet ready terus sampai trade selesai,
    -- tapi cuma kalau kita BELUM ready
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
        if tradeOpen and themReady and not youReady then
            pressReady()
        end
    end
    local completed = tradeOpened and (not tradeOpen or (themReady and readyPressedAt > 0))
    if completed then
        log("trade selesai dari", fromName)
    else
        log("trade dari", fromName, "belum selesai (timeout)")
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

-- event handler: masukin antrian + pantau state trade
TradeEv.OnClientEvent:Connect(function(action, data)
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
        if data.youReady ~= nil then youReady = data.youReady end
        if data.themReady ~= nil then themReady = data.themReady end
        -- partner udah ready tapi kita belum / offer berubah -> ready lagi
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
    -- dedup: request ulang dari pengirim sama dalam 5 detik diabaikan
    local now = tick()
    if lastFrom[fromId] and now - lastFrom[fromId] < DEDUP_WINDOW then
        return
    end
    lastFrom[fromId] = now
    -- masukin antrian, worker yang proses berurutan (FIFO)
    table.insert(queue, {fromId = fromId, fromName = fromName})
end)

log("jalan. nunggu trade request masuk via TradeEv...")
