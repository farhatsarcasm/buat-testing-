-- AutoSellFruit v1 (2026-12-21)
-- Konsep Shady: jual fruit otomatis paling murah dari pasar (terendah-1),
-- kalau tidak ada harga pasar fallback 1500 P. Listing 30 menit tidak laku
-- (atau hidden/kesalip) -> cancel + relist harga termurah.
-- Remote terverifikasi dari capture Shady:
--   Market = ReplicatedStorage.EggGame.Remotes.Market
--   groups: ("groups","Fruit","Points",<nama buah>) -> {ok,more,code="Groups",groups={{Name,Key,Count,Tier,Lowest,Giant,Mine,Mutation}},now}
--           di luar pasar return {ok=false,code="Later"} -> wajib dekat pasar + retry sabar
--   sell:   ("sell",<Tool>,"Fruit","Points",<harga>)
--   mine:   ("mine",true) -> {ok,history,pending,inbox,listings={{Id,Price,Shown,Ahead,YouGet,EndsAt,Item{Name,Mutation,Kind,Giant}}}}
--   cancel: ("cancel",<listing Id>)
-- Tool fruit attribute: Uid, Mutation, Fruit, XP, Giant, Secured.

print("[AutoSellFruit] loading")
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local plr = Players.LocalPlayer

local Market = RS:WaitForChild("EggGame"):WaitForChild("Remotes"):WaitForChild("Market")

-- ===== CONFIG (boleh dioverride lewat getgenv sebelum loadstring) =====
local CFG = {
	Mutations = getgenv().AutoSellMutations or { Astral = true }, -- Shady 21:21: fokus Astral doang, selain Astral gaboleh
	GiantMin = getgenv().AutoSellGiantMin or math.huge, -- Giant dimatikan: Astral doang
	FallbackPrice = getgenv().AutoSellFallback or 1200 -- Shady 22:27: harga pasar ga kebaca -> otomatis 1.2k,
	FloorPrice = getgenv().AutoSellFloor or 100,
	RelistAfterSec = getgenv().AutoSellRelistSec or 1800, -- 30 menit
	MaxSlots = 10,
	CheckEverySec = 60,
}
local PRIORITY = { Glitch = 1, Divine = 2, Nebula = 3, Astral = 4 }

local function log(...)
	print("[AutoSellFruit]", ...)
end

-- Webhook dari getgenv Shady sendiri, tidak pernah di-embed di script.
local HttpService = game:GetService("HttpService")
local function webhook(title, desc)
	local url = getgenv().AutoSellWebhookURL or getgenv().TradeWebhookURL
	if not url or url == "" then
		log("webhook: URL kosong, set getgenv().TradeWebhookURL dulu")
		return
	end
	local req = (syn and syn.request) or (http and http.request) or request or http_request
	if not req then
		log("webhook: fungsi request tidak ada di executor ini")
		return
	end
	local okReq, resReq = pcall(function()
		return req({
			Url = url,
			Method = "POST",
			Headers = { ["Content-Type"] = "application/json" },
			Body = HttpService:JSONEncode({
				content = title .. " [" .. plr.Name .. "]",
				embeds = { {
					title = title,
					description = desc,
					color = 5763327,
					footer = { text = "AutoSellFruit | " .. plr.Name },
				} },
			}),
		})
	end)
	if not okReq then
		log("webhook error:", resReq)
	elseif type(resReq) == "table" then
		log("webhook status:", resReq.StatusCode or resReq.Status, resReq.Body)
	end
end

local function invoke(...)
	local args = { ... }
	local ok, res = pcall(function()
		return Market:InvokeServer(unpack(args))
	end)
	if not ok then
		return nil, tostring(res)
	end
	return res
end

-- groups kena "Later" di luar pasar / cooldown panjang (bukti 21:24 sukses,
-- 21:29 ditolak lagi): beri jarak antar panggilan, backoff kalau Later,
-- JANGAN fallback harga. Return: groups, more (more=true = ada halaman lain,
-- grup mutasi yang dicari bisa ada di halaman berikutnya).
local groupsCache = {}
local groupsFailUntil = {}
local lastGroupsAt = 0
local function getGroups(fruitName)
	local cached = groupsCache[fruitName]
	if cached and os.time() - cached.at < 50 then
		return cached.groups, cached.more
	end
	if groupsFailUntil[fruitName] and os.time() < groupsFailUntil[fruitName] then
		return nil
	end
	for attempt = 1, 3 do
		local sinceLast = os.time() - lastGroupsAt
		if sinceLast < 8 then
			task.wait(8 - sinceLast)
		end
		lastGroupsAt = os.time()
		local res = invoke("groups", "Fruit", "Points", fruitName)
		if type(res) == "table" and res.ok and type(res.groups) == "table" then
			groupsCache[fruitName] = { at = os.time(), groups = res.groups, more = res.more }
			return res.groups, res.more
		end
		if type(res) == "table" and res.code == "Later" then
			log("groups", fruitName, "Later (cooldown/dekat pasar?), retry", attempt)
			task.wait(20)
		else
			log("groups", fruitName, "gagal:", res and res.code or res)
			groupsFailUntil[fruitName] = os.time() + 120
			return nil
		end
	end
	groupsFailUntil[fruitName] = os.time() + 120
	return nil
end

-- Jalan cadangan: baca teks "Terendah ..." dari UI pasar (PlayerGui).
-- Hanya dipakai kalau konteks label di sekitarnya menyebut buah/mutasi yang
-- sama, biar tidak salah ambil harga fruit lain yang lagi kepilih di UI.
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
	for _, evName in ipairs({ "Activated", "MouseButton1Down", "MouseButton1Click" }) do
		local ev = btn[evName]
		if ev then
			if getconnections then
				for _, c in ipairs(getconnections(ev)) do
					if c.Function then pcall(c.Function) end
				end
			end
			if firesignal then pcall(firesignal, ev) end
		end
	end
end

-- Jalan utama harga Astral: pilih Bag.Item berkunci "Buah|Astral|Giant|..."
-- di SellPage, lalu baca Card.Lowest...Money.Amount (bukti scan 21:58-22:00).
local function uiLowest(fruitName, mutation, giant)
	local gui = plr:FindFirstChild("PlayerGui")
	local menu = gui and gui:FindFirstChild("MarketMenu")
	local sellPage = menu and menu.Window and menu.Window:FindFirstChild("SellPage")
	if not sellPage then
		log("SellPage tidak ketemu, buka pasar dulu")
		return nil
	end
	local bag = sellPage:FindFirstChild("Bag")
	local card = sellPage:FindFirstChild("Card")
	if not bag or not card then return nil end
	local wantPrefix = fruitName .. "|" .. mutation .. "|" .. tostring(giant or 0) .. "|"
	local target = nil
	for _, o in ipairs(sellPage:GetDescendants()) do
		local key = o:GetAttribute("Key")
		if key and key:sub(1, #wantPrefix) == wantPrefix then
			target = o
			break
		end
	end
	if not target then
		log("Bag.Item tidak ketemu:", wantPrefix)
		return nil
	end
	clickButton(target)
	task.wait(1)
	local nameLabel = card.Item and card.Item:FindFirstChild("Name")
	local detail = card.Item and card.Item:FindFirstChild("Detail")
	if nameLabel and nameLabel.Text ~= fruitName then
		log("Card bukan", fruitName, "tapi", nameLabel.Text, "- klik Bag.Item gagal")
		return nil
	end
	if detail and not detail.Text:lower():find(mutation:lower(), 1, true) then
		log("Card detail bukan", mutation, ":", detail.Text)
		return nil
	end
	local amount = card.Lowest and card.Lowest.Button and card.Lowest.Button.Content
		and card.Lowest.Button.Content.Money and card.Lowest.Button.Content.Money:FindFirstChild("Amount")
	if not amount then return nil end
	local price = parseUiPrice(amount.Text)
	log("UI Lowest", fruitName, mutation, "=", amount.Text, "->", price)
	return price
end

-- Harga terendah kompetitor untuk buah+mutasi+giant yang sama persis.
-- Return: lowest (angka) / nil kalau memang tidak ada listing kompetitor.
local function competitorLowest(groups, mutation, giant)
	local best = nil
	for _, g in ipairs(groups) do
		if g.Mutation == mutation and (g.Giant or 0) == (giant or 0) then
			local count = g.Count or 0
			local mine = g.Mine or 0
			if count > mine and type(g.Lowest) == "number" then
				-- Catatan: kalau Lowest ternyata listing sendiri tapi masih ada
				-- kompetitor lain, harga kompetitor sebenarnya >= Lowest.
				-- Undercut dari Lowest tetap aman (paling murah), cuma bisa
				-- sedikit lebih murah dari perlu. Tidak akan undercut diri
				-- sendiri berulang karena relist hanya kalau hidden/30mnt.
				if not best or g.Lowest < best then
					best = g.Lowest
				end
			end
		end
	end
	return best
end

local function priceFor(fruitName, mutation, giant)
	local uiPrice = uiLowest(fruitName, mutation, giant)
	if uiPrice then
		return math.max(CFG.FloorPrice, uiPrice), "terendah dari UI " .. uiPrice
	end
	local groups, more = getGroups(fruitName)
	if not groups then
		return CFG.FallbackPrice, "fallback 1.2k (harga pasar ga kebaca)"
	end
	local lowest = competitorLowest(groups, mutation, giant)
	if not lowest and more then
		-- Grup mutasi ini tidak ada di halaman pertama tapi masih ada
		-- halaman lain (bukti Mango: 43 grup Normal, more=true, Astral
		-- tidak kebaca). Pasar BELUM tentu kosong: coba baca UI dulu,
		-- dan kalau gagal JANGAN fallback 1500 (bisa banting harga).
		lowest = uiLowest(fruitName, mutation, giant)
		if not lowest then
			return CFG.FallbackPrice, "fallback 1.2k (harga pasar ga kebaca)"
		end
		local price = math.max(CFG.FloorPrice, lowest) -- Shady 21:50: harga sama dengan terendah juga gapapa
		return price, "terendah dari UI " .. lowest
	end
	if not lowest then
		return CFG.FallbackPrice, "fallback (pasar kosong)"
	end
	local price = math.max(CFG.FloorPrice, lowest) -- Shady 21:50: harga sama dengan terendah juga gapapa
	return price, "terendah pasar " .. lowest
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
					if fruit and mutation and (CFG.Mutations[mutation] or giant >= CFG.GiantMin) then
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
local function findMarketPos()
	if marketPos then return marketPos end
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
	log("mine gagal:", res and res.code or res)
	return nil
end

local function cancelListing(id)
	local res = invoke("cancel", id)
	log("cancel", id, "->", type(res) == "table" and (res.ok and "ok" or res.code) or res)
	return type(res) == "table" and res.ok
end

-- Listing sendiri yang hidden atau sudah 30 menit: cancel biar bisa relist.
-- Umur listing dihitung dari EndsAt (durasi listing 24 jam).
local listingFirstSeen = {}
local function sweepOwnListings(mine)
	local now = os.time()
	local cancelled = 0
	for _, l in ipairs(mine.listings) do
		if not listingFirstSeen[l.Id] then
			listingFirstSeen[l.Id] = now
		end
		local age = now - listingFirstSeen[l.Id]
		local hidden = l.Shown == false
		local stale = age >= CFG.RelistAfterSec
		if hidden or stale then
			log("listing", l.Id, l.Item and l.Item.Name, l.Item and l.Item.Mutation,
				"harga", l.Price, hidden and "HIDDEN" or "", stale and ("umur " .. math.floor(age / 60) .. "mnt") or "")
			if cancelListing(l.Id) then
				cancelled = cancelled + 1
				webhook("Listing Di-cancel Buat Relist", (l.Item and l.Item.Mutation or "?") .. " " .. (l.Item and l.Item.Name or "?") .. " harga lama " .. tostring(l.Price) .. " P")
				task.wait(2)
			end
		end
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
	for _, item in ipairs(tools) do
		if free <= 0 then
			break
		end
		if item.tool.Parent then
			local price, why = priceFor(item.fruit, item.mutation, item.giant)
			if price then
				local res = invoke("sell", item.tool, "Fruit", "Points", price)
				local okSell = type(res) == "table" and res.ok
				log("sell", item.mutation, item.fruit, "harga", price, "(" .. why .. ") ->",
					okSell and "ok" or (type(res) == "table" and res.code or res))
				if okSell then
					free = free - 1
					webhook("Fruit Terjual Listing", item.mutation .. " " .. item.fruit .. " harga " .. price .. " P (" .. why .. ")")
				end
				task.wait(2)
			else
				log("skip", item.mutation, item.fruit, "- harga pasar tidak kebaca")
				task.wait(5)
			end
		end
	end
end

getgenv().AutoSellFruitGen = (getgenv().AutoSellFruitGen or 0) + 1
local myGen = getgenv().AutoSellFruitGen
getgenv().AutoSellFruitEnabled = true
log("start. matikan dengan getgenv().AutoSellFruitEnabled = false")

-- Watchdog: selalu stay di pasar + UI pasar selalu kebuka (Shady 22:29,
-- kadang kepencet nutup). Cek tiap 5 detik, bukan nunggu loop utama.
task.spawn(function()
	while getgenv().AutoSellFruitEnabled and getgenv().AutoSellFruitGen == myGen do
		pcall(ensureAtMarket)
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
