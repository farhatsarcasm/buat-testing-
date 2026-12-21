-- AutoSellFruit v2 (2026-12-21)
-- Konsep Shady: jual fruit otomatis di harga terendah pasar (sama persis),
-- harga pasar ga muncul penuh 3 detik -> fallback 800 P. Listing 1 jam tidak laku
-- (atau hidden/kesalip) -> cancel + relist harga termurah.
-- Remote terverifikasi dari capture Shady:
--   Market = ReplicatedStorage.EggGame.Remotes.Market
--   mine:   ("mine",true) -> {ok,history,pending,inbox,listings={{Id,Price,Shown,Ahead,YouGet,EndsAt,Item{Name,Mutation,Kind,Giant}}}}
--   sell:   ("sell",<Tool>,"Fruit","Points",<harga>)
--   cancel: ("cancel",<listing Id>)
-- Tool fruit attribute: Uid, Mutation, Fruit, XP, Giant, Secured.
--
-- v2 changelog:
--   - unpack sekarang fallback ke table.unpack (unpack global bisa gak ada di executor baru)
--   - WaitForChild Market pakai timeout + log jelas, gak nge-yield selamanya
--   - webhook() jadi fire-and-forget (task.spawn), gak nge-block tick loop lagi
--   - webhook: retry 429 + truncate title/desc biar gak kena 400 dari Discord
--   - uiLowest: semua chain pakai FindFirstChild, gak ada dot-index ke child optional
--   - listingFirstSeen di-prune tiap sweep biar gak growing forever
--   - groups/competitorLowest (dead code, gak kepake sejak pricing full UI-only) dibuang

print("[AutoSellFruit] loading")

local unpack = table.unpack or unpack

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local plr = Players.LocalPlayer

local function log(...)
	print("[AutoSellFruit]", ...)
end

local function waitChild(parent, name, timeout)
	local obj = parent:WaitForChild(name, timeout)
	if not obj then
		log("TIMEOUT nunggu", name, "di", parent:GetFullName(), "- cek nama/struktur remote")
	end
	return obj
end

local EggGame = waitChild(RS, "EggGame", 15)
local RemotesFolder = EggGame and waitChild(EggGame, "Remotes", 15)
local Market = RemotesFolder and waitChild(RemotesFolder, "Market", 15)
if not Market then
	log("Market remote gak ketemu, stop.")
	return
end

-- ===== CONFIG (boleh dioverride lewat getgenv sebelum loadstring) =====
local CFG = {
	Mutations = getgenv().AutoSellMutations or { Astral = true }, -- Shady 21:21: fokus Astral doang
	GiantMin = getgenv().AutoSellGiantMin or math.huge, -- Giant dimatikan: Astral doang
	FallbackPrice = getgenv().AutoSellFallback or 800, -- Shady 23:24: fallback 800 (Shady 2026-12-22 01:58)
	FloorPrice = getgenv().AutoSellFloor or 100,
	RelistAfterSec = getgenv().AutoSellRelistSec or 3600, -- Shady 23:23: relist sejam, 30 menit kecepetan
	MaxSlots = 10,
	CheckEverySec = 60,
}
for _, k in ipairs({ "FallbackPrice", "FloorPrice", "RelistAfterSec", "GiantMin" }) do
	if type(CFG[k]) ~= "number" or CFG[k] ~= CFG[k] then CFG[k] = ({ FallbackPrice = 800, FloorPrice = 100, RelistAfterSec = 3600, GiantMin = math.huge })[k] end
end
if type(CFG.Mutations) ~= "table" then CFG.Mutations = { Astral = true } end
local PRIORITY = { Glitch = 1, Divine = 2, Nebula = 3, Astral = 4 }

-- ===== Webhook: fire-and-forget, retry 429, truncate buat Discord limit =====
local function webhookRaw(title, desc)
	local url = getgenv().AutoSellWebhookURL or getgenv().TradeWebhookURL
	if type(url) ~= "string" or url == "" then
		log("webhook: URL kosong, set getgenv().TradeWebhookURL dulu")
		return
	end
	local req = (syn and syn.request) or (http and http.request) or request or http_request
	if not req then
		log("webhook: fungsi request tidak ada di executor ini")
		return
	end

	title = tostring(title):sub(1, 250)
	desc = tostring(desc):sub(1, 3900)
	local body = HttpService:JSONEncode({
		content = title .. " [" .. plr.Name .. "]",
		embeds = { {
			title = title,
			description = desc,
			color = 5763327,
			footer = { text = "AutoSellFruit | " .. plr.Name },
		} },
	})

	for attempt = 1, 3 do
		local okReq, resReq = pcall(function()
			return req({
				Url = url,
				Method = "POST",
				Headers = { ["Content-Type"] = "application/json" },
				Body = body,
			})
		end)
		if not okReq then
			log("webhook error:", resReq)
			return
		end

		local status = type(resReq) == "table" and (resReq.StatusCode or resReq.Status)
		if status == 429 then
			local retryAfter = 2
			local okBody, parsed = pcall(function()
				return HttpService:JSONDecode(resReq.Body or "{}")
			end)
			if okBody and type(parsed) == "table" and parsed.retry_after then
				retryAfter = parsed.retry_after + 0.5
			end
			log("webhook rate-limited, retry dalam", retryAfter, "detik")
			task.wait(retryAfter)
		elseif status and status >= 200 and status < 300 then
			log("webhook ok", status)
			return
		else
			log("webhook status:", status, resReq and resReq.Body)
			return
		end
	end
	log("webhook gagal setelah retry (rate limit terus)")
end

local function webhook(title, desc)
	task.spawn(webhookRaw, title, desc)
end

local function invoke(...)
	local args = { ... }
	local done, ok, res = false, false, nil
	task.spawn(function()
		ok, res = pcall(function()
			return Market:InvokeServer(unpack(args))
		end)
		done = true
	end)
	local deadline = os.clock() + 10
	while not done and os.clock() < deadline do
		task.wait(0.1)
	end
	if not done then
		return nil, "timeout 10 detik"
	end
	if not ok then
		return nil, tostring(res)
	end
	return res
end

-- Jalan cadangan: baca teks "Terendah ..." dari UI pasar (PlayerGui).
local function parseUiPrice(text)
	local num, suffix = text:match("([%d][%d%.,]*)%s*([KkMm]?)")
	if not num then
		return nil
	end
	if suffix ~= "" then
		local n = tonumber((num:gsub(",", ".")))
		if not n then
			return nil
		end
		return math.floor(n * (suffix:lower() == "m" and 1000000 or 1000) + 0.5)
	end
	local digits = num:gsub("[^%d]", "")
	return tonumber(digits)
end

local function clickButton(btn)
	-- SATU jalur saja: handler Function ATAU firesignal, jangan dua-duanya.
	-- Dua-duanya = Activated ke-fire 2x, pilihan bisa ke-toggle balik.
	local ok, ev = pcall(function() return btn.Activated end)
	if not ok or not ev then return end
	local called = 0
	if getconnections then
		for _, c in ipairs(getconnections(ev)) do
			if c.Function then
				pcall(c.Function)
				called = called + 1
			end
		end
	end
	if called == 0 and firesignal then pcall(firesignal, ev) end
end

-- Jalan utama harga Astral: klik Bag.Item berkunci "Buah|Astral|Giant|..."
-- SEKALI, lalu polling Card.Lowest...Money.Amount tiap 0,25 detik sampai
-- 3 detik penuh (Shady 23:28). Klik TIDAK diulang: klik ulang item yang sama
-- berisiko ngebatalin pilihan (toggle) sebelum harga sempat muncul.
-- Return: harga, atau nil + state ("no-price" = Card sudah benar tapi harga
-- kosong/0/placeholder selama 3 detik; state lain = UI/pilihan gagal, harga
-- pasar belum terbukti kosong jadi jangan fallback buta).
local function readCardPrice(card, fruitName, mutation)
	local item = card:FindFirstChild("Item")
	local nameLabel = item and item:FindFirstChild("Name")
	local detail = item and item:FindFirstChild("Detail")
	if not nameLabel or nameLabel.Text ~= fruitName then
		return nil, "wrong-card:" .. tostring(nameLabel and nameLabel.Text)
	end
	if not detail or not detail.Text:lower():find(mutation:lower(), 1, true) then
		return nil, "wrong-detail:" .. tostring(detail and detail.Text)
	end
	local lowest = card:FindFirstChild("Lowest")
	local button = lowest and lowest:FindFirstChild("Button")
	local content = button and button:FindFirstChild("Content")
	local money = content and content:FindFirstChild("Money")
	local amount = money and money:FindFirstChild("Amount")
	if not amount then return nil, "no-price" end
	local price = parseUiPrice(amount.Text)
	if not price or price <= 0 then return nil, "no-price" end
	return price, "ok", amount.Text
end

local function uiLowest(fruitName, mutation, giant)
	local gui = plr:FindFirstChild("PlayerGui")
	local menu = gui and gui:FindFirstChild("MarketMenu")
	local window = menu and menu:FindFirstChild("Window")
	local sellPage = window and window:FindFirstChild("SellPage")
	if not sellPage then
		log("SellPage tidak ketemu, buka pasar dulu")
		return nil, "no-sellpage"
	end
	local bag = sellPage:FindFirstChild("Bag")
	local card = sellPage:FindFirstChild("Card")
	if not bag or not card then return nil, "no-bag-card" end

	local wantPrefix = fruitName .. "|" .. mutation .. "|" .. tostring(giant or 0) .. "|"
	local target = nil
	for _, o in ipairs(sellPage:GetDescendants()) do
		local key = o:GetAttribute("Key")
		if key and key:sub(1, #wantPrefix) == wantPrefix then
			-- Utamakan tombol yang beneran kelihatan, bukan template hidden.
			if o:IsA("GuiButton") and o.Visible then
				target = o
				break
			end
			target = target or o
		end
	end
	if not target then
		log("Bag.Item tidak ketemu:", wantPrefix)
		return nil, "no-bag-item"
	end

	clickButton(target)
	-- 1 detik pertama jangan terima harga: Amount bisa masih sisa pilihan
	-- sebelumnya. Setelah itu polling sampai genap 3 detik dari klik.
	local clickedAt = os.clock()
	local deadline = clickedAt + 3
	local state = "no-price"
	while true do
		local price, amountText
		price, state, amountText = readCardPrice(card, fruitName, mutation)
		if price and os.clock() >= clickedAt + 1 then
			log("UI Lowest", fruitName, mutation, "=", amountText, "->", price)
			return price, state
		end
		if os.clock() >= deadline then break end
		task.wait(0.25)
	end
	log("harga pasar", fruitName, mutation, "ga muncul 3 detik, state:", state)
	return nil, state
end

local function priceFor(fruitName, mutation, giant)
	local uiPrice, state = uiLowest(fruitName, mutation, giant)
	if uiPrice then
		return math.max(CFG.FloorPrice, uiPrice), "terendah dari UI " .. uiPrice
	end
	if state == "no-price" then
		return CFG.FallbackPrice, "fallback 800 (Card benar, harga pasar kosong 3 detik)"
	end
	return nil, "skip, harga belum terbukti kosong (" .. tostring(state) .. ")"
end

local function sellableTools()
	local tools = {}
	local containers = { plr:FindFirstChild("Backpack"), plr.Character }
	for _, c in ipairs(containers) do
		if c then
			for _, t in ipairs(c:GetChildren()) do
				if t:IsA("Tool") then
					local mutation = t:GetAttribute("Mutation")
					local fruit = t:GetAttribute("Fruit")
					local giant = t:GetAttribute("Giant") or 0
					if fruit and mutation and not t:GetAttribute("Secured") and (CFG.Mutations[mutation] or giant >= CFG.GiantMin) then
						table.insert(tools, {
							tool = t,
							fruit = fruit,
							mutation = mutation,
							giant = giant,
							xp = t:GetAttribute("XP") or 0,
						})
					end
				end
			end
		end
	end
	table.sort(tools, function(a, b)
		local pa, pb = PRIORITY[a.mutation] or 9, PRIORITY[b.mutation] or 9
		if pa ~= pb then
			return pa < pb
		end
		return a.xp > b.xp
	end)
	return tools
end

-- Karakter dibawa ke pasar sendiri: groups/sell kena "Later" kalau jauh.
local marketPos = nil
local marketScanAt = 0
local function findMarketPos()
	if marketPos then return marketPos end
	if os.clock() - marketScanAt < 60 then return nil end
	marketScanAt = os.clock()
	local best, bestScore = nil, -1
	for _, obj in ipairs(workspace:GetDescendants()) do
		local name = string.lower(obj.Name)
		if obj:IsA("BasePart") and (name:find("market") or name:find("pasar") or name:find("stall")) then
			local score = name:find("marketspot") and 3 or (name:find("market") and 2 or 1)
			if score > bestScore then
				best, bestScore = obj, score
			end
		end
	end
	if best then
		marketPos = best.Position
		log("pasar ketemu:", best:GetFullName(), tostring(marketPos))
	else
		log("pasar tidak ketemu di workspace, jalan manual ke pasar dulu")
	end
	return marketPos
end

local function ensureAtMarket()
	local pos = findMarketPos()
	local char = plr.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not pos or not hrp then return end
	if (hrp.Position - pos).Magnitude > 30 then
		log("teleport ke pasar")
		hrp.CFrame = CFrame.new(pos + Vector3.new(0, 3, 6))
		task.wait(2)
	end
	-- Buka UI pasar + tab Jual sendiri biar SellPage/Bag/Card kebaca.
	local gui = plr:FindFirstChild("PlayerGui")
	local menu = gui and gui:FindFirstChild("MarketMenu")
	if menu then
		if menu:IsA("ScreenGui") then menu.Enabled = true end
		local window = menu:FindFirstChild("Window")
		if window and window:IsA("GuiObject") then window.Visible = true end
		local sellPage = window and window:FindFirstChild("SellPage")
		if sellPage and sellPage:IsA("GuiObject") then sellPage.Visible = true end
	end
end

local function getMine()
	local res = invoke("mine", true)
	if type(res) == "table" and res.ok and type(res.listings) == "table" then
		return res
	end
	log("mine gagal:", type(res) == "table" and res.code or res)
	return nil
end

local function cancelListing(id)
	local res = invoke("cancel", id)
	log("cancel", id, "->", type(res) == "table" and (res.ok and "ok" or res.code) or res)
	return type(res) == "table" and res.ok
end

-- Listing sendiri yang hidden atau sudah 1 jam: cancel biar bisa relist.
-- Umur listing dihitung dari kapan pertama kali kelihatan (listingFirstSeen),
-- dan di-prune tiap sweep biar gak growing forever selama sesi panjang.
local listingFirstSeen = {}
-- Signature listing hidden yang sudah pernah di-cancel buat relist.
-- Kalau relist di harga yang sama dan hidden lagi (mis. harga UI rounded
-- 1.4K masih di atas lowest asli 1350), cancel lagi cuma bakar fee 2%
-- tiap putaran. Tunggu sampai stale 1 jam baru cancel lagi.
local hiddenCancelledAt = {}
local function sweepOwnListings(mine)
	local now = os.time()
	local cancelled = 0
	local seenIds = {}
	for _, l in ipairs(mine.listings) do
		if not getgenv().AutoSellFruitEnabled then break end
		seenIds[l.Id] = true
		if not listingFirstSeen[l.Id] then
			listingFirstSeen[l.Id] = now
		end
		local age = now - listingFirstSeen[l.Id]
		local hidden = l.Shown == false
		local stale = age >= CFG.RelistAfterSec
		local mineAstral = l.Item and CFG.Mutations[l.Item.Mutation]
		local sig = l.Item and (tostring(l.Item.Name) .. "|" .. tostring(l.Item.Mutation) .. "|" .. tostring(l.Price))
		local hiddenRepeat = hidden and not stale and sig and hiddenCancelledAt[sig]
			and (now - hiddenCancelledAt[sig] < CFG.RelistAfterSec)
		if hiddenRepeat then
			log("listing hidden lagi di harga sama, skip cancel biar ga bakar fee:", sig)
		elseif mineAstral and (hidden or stale) then
			log("listing", l.Id, l.Item and l.Item.Name, l.Item and l.Item.Mutation,
				"harga", l.Price, hidden and "HIDDEN" or "", stale and ("umur " .. math.floor(age / 60) .. "mnt") or "")
			if cancelListing(l.Id) then
				if hidden and sig then hiddenCancelledAt[sig] = now end
				cancelled = cancelled + 1
				webhook("Listing Di-cancel Buat Relist", (l.Item and l.Item.Mutation or "?") .. " " .. (l.Item and l.Item.Name or "?") .. " harga lama " .. tostring(l.Price) .. " P")
				task.wait(2)
			end
		end
	end
	for id in pairs(listingFirstSeen) do
		if not seenIds[id] then
			listingFirstSeen[id] = nil
		end
	end
	for sig, at in pairs(hiddenCancelledAt) do
		if now - at >= CFG.RelistAfterSec then hiddenCancelledAt[sig] = nil end
	end
	return cancelled
end

local function fillSlots(mine)
	local free = CFG.MaxSlots - #mine.listings
	if free <= 0 then
		log("slot penuh", #mine.listings, "/", CFG.MaxSlots, "- pantau saja")
		return
	end
	local tools = sellableTools()
	log("slot kosong", free, "| fruit bisa dijual", #tools)
	local failedKeys = {}
	local priceCache = {}
	for _, item in ipairs(tools) do
		if free <= 0 or not getgenv().AutoSellFruitEnabled then
			break
		end
		local key = item.fruit .. "|" .. item.mutation .. "|" .. tostring(item.giant)
		if item.tool.Parent and not failedKeys[key] then
			local cached = priceCache[key]
			local price, why
			if cached then
				price, why = cached[1], cached[2]
			else
				price, why = priceFor(item.fruit, item.mutation, item.giant)
				if price then priceCache[key] = { price, why } end
			end
			if not price then
				failedKeys[key] = true
				log("skip", item.mutation, item.fruit, "-", why)
			else
			local res = invoke("sell", item.tool, "Fruit", "Points", price)
			local okSell = type(res) == "table" and res.ok
			log("sell", item.mutation, item.fruit, "harga", price, "(" .. why .. ") ->",
				okSell and "ok" or (type(res) == "table" and res.code or res))
			if okSell then
				free = free - 1
				webhook("Fruit Ke-listing", item.mutation .. " " .. item.fruit .. " harga " .. price .. " P (" .. why .. ")")
			else
				-- Sell gagal: jangan hammer fruit sejenis terus di ronde ini.
				failedKeys[key] = true
			end
			task.wait(2)
			end
		end
	end
end

getgenv().AutoSellFruitGen = (getgenv().AutoSellFruitGen or 0) + 1
local myGen = getgenv().AutoSellFruitGen
getgenv().AutoSellFruitEnabled = true
log("start. matikan dengan getgenv().AutoSellFruitEnabled = false")

-- Watchdog: selalu stay di pasar + UI pasar selalu kebuka. Cek tiap 5 detik,
-- bukan nunggu loop utama.
-- Watchdog cuma jaga posisi, TIDAK maksa UI kebuka terus: UI pasar yang
-- dipaksa Visible tiap 5 detik ngelock layar/kamera (Shady 23:13).
-- UI dibuka sekali per putaran loop utama saja.
task.spawn(function()
	while getgenv().AutoSellFruitEnabled and getgenv().AutoSellFruitGen == myGen do
		pcall(function()
			local pos = findMarketPos()
			local char = plr.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if pos and hrp and (hrp.Position - pos).Magnitude > 60 then
				log("teleport balik ke pasar")
				hrp.CFrame = CFrame.new(pos + Vector3.new(0, 3, 6))
			end
		end)
		task.wait(5)
	end
end)

while getgenv().AutoSellFruitEnabled and getgenv().AutoSellFruitGen == myGen do
	local ok, err = pcall(function()
		ensureAtMarket()
		local mine = getMine()
		if mine then
			sweepOwnListings(mine)
			task.wait(2)
			local mine2 = getMine() or mine
			fillSlots(mine2)
		end
	end)
	if not ok then
		log("error:", err)
	end
	task.wait(CFG.CheckEverySec)
end

log("stop")
