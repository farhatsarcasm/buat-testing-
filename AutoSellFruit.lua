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

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local plr = Players.LocalPlayer

local Market = RS:WaitForChild("EggGame"):WaitForChild("Remotes"):WaitForChild("Market")

-- ===== CONFIG (boleh dioverride lewat getgenv sebelum loadstring) =====
local CFG = {
	Mutations = getgenv().AutoSellMutations or { Astral = true }, -- Shady 21:21: fokus Astral doang, selain Astral gaboleh
	GiantMin = getgenv().AutoSellGiantMin or math.huge, -- Giant dimatikan: Astral doang
	FallbackPrice = getgenv().AutoSellFallback or 1500,
	FloorPrice = getgenv().AutoSellFloor or 100,
	RelistAfterSec = getgenv().AutoSellRelistSec or 1800, -- 30 menit
	MaxSlots = 10,
	CheckEverySec = 60,
}
local PRIORITY = { Glitch = 1, Divine = 2, Nebula = 3, Astral = 4 }

local function log(...)
	print("[AutoSellFruit]", ...)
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

-- groups kena "Later" di luar pasar / rate limit: retry sabar, JANGAN fallback harga.
local groupsCache = {}
local function getGroups(fruitName)
	local cached = groupsCache[fruitName]
	if cached and os.time() - cached.at < 50 then
		return cached.groups
	end
	for attempt = 1, 6 do
		local res = invoke("groups", "Fruit", "Points", fruitName)
		if type(res) == "table" and res.ok and type(res.groups) == "table" then
			groupsCache[fruitName] = { at = os.time(), groups = res.groups }
			return res.groups
		end
		if type(res) == "table" and res.code == "Later" then
			log("groups", fruitName, "Later (dekat pasar?), retry", attempt)
			task.wait(10)
		else
			log("groups", fruitName, "gagal:", res and res.code or res)
			return nil
		end
	end
	return nil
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
	local groups = getGroups(fruitName)
	if not groups then
		return nil -- browse gagal: jangan jual, jangan fallback
	end
	local lowest = competitorLowest(groups, mutation, giant)
	if not lowest then
		return CFG.FallbackPrice, "fallback (pasar kosong)"
	end
	local price = math.max(CFG.FloorPrice, lowest - 1)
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
		task.wait(1)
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
