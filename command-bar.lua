local serverSource = [=[
local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = {
	StartingCoins = 500,
	MaxEquipped = 3,
	SaveInterval = 120,
	DailyInterval = 86400,
	QuestInterval = 86400,
	RebirthHatches = 25,
	RebirthBonus = 0.10,
	DaycareCap = 28800,
	DaycareRate = 0.05,
	DailyCoins = 250,
	DailyDiamonds = 1,
	Rarities = {
		Common = { Multiplier = 1 },
		Rare = { Multiplier = 2 },
		Epic = { Multiplier = 4 },
		Legendary = { Multiplier = 8 },
		Mythic = { Multiplier = 16 },
	},
	Pets = {
		Dog = { Name = "Dog", Rarity = "Common", Power = 10 },
		Cat = { Name = "Cat", Rarity = "Common", Power = 12 },
		Panda = { Name = "Panda", Rarity = "Rare", Power = 30 },
		Tiger = { Name = "Tiger", Rarity = "Rare", Power = 35 },
		Dragon = { Name = "Dragon", Rarity = "Epic", Power = 80 },
		Phoenix = { Name = "Phoenix", Rarity = "Epic", Power = 90 },
		Unicorn = { Name = "Unicorn", Rarity = "Legendary", Power = 200 },
		GalaxyWhale = { Name = "Galaxy Whale", Rarity = "Mythic", Power = 500 },
	},
	Eggs = {
		StarterEgg = {
			Name = "Starter Egg",
			Cost = 100,
			Currency = "Coins",
			Pool = { { "Dog", 70 }, { "Cat", 30 } },
		},
		GalaxyEgg = {
			Name = "Galaxy Egg",
			Cost = 1000,
			Currency = "Coins",
			Pool = { { "Panda", 40 }, { "Tiger", 30 }, { "Dragon", 20 }, { "Phoenix", 10 } },
		},
		MythicEgg = {
			Name = "Mythic Egg",
			Cost = 25,
			Currency = "Diamonds",
			Pool = { { "Unicorn", 80 }, { "GalaxyWhale", 20 } },
		},
	},
	Worlds = {
		Home = { Cost = 0, Currency = "Coins" },
		CrystalCave = { Cost = 500, Currency = "Coins" },
		Nebula = { Cost = 10, Currency = "Diamonds" },
	},
	Quests = {
		{ Id = "HatchPets", Name = "Hatch 3 pets", Goal = 3, Coins = 500, Diamonds = 0 },
		{ Id = "EarnCoins", Name = "Earn 1,000 coins", Goal = 1000, Coins = 750, Diamonds = 0 },
		{ Id = "EquipPet", Name = "Equip a pet", Goal = 1, Coins = 0, Diamonds = 1 },
	},
}

local store = DataStoreService:GetDataStore("PetSimulatorCommandBarV1")
local cache = {}
local autoTokens = {}
local random = Random.new()

local remotesFolder = ReplicatedStorage:FindFirstChild("PetSimulatorRemotes")
if not remotesFolder then
	remotesFolder = Instance.new("Folder")
	remotesFolder.Name = "PetSimulatorRemotes"
	remotesFolder.Parent = ReplicatedStorage
end

local function getRemote(name)
	local remote = remotesFolder:FindFirstChild(name)
	if not remote then
		remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = remotesFolder
	end
	return remote
end

local Action = getRemote("Action")
local State = getRemote("State")
local Notify = getRemote("Notify")
local HatchResult = getRemote("HatchResult")
local TradeUpdate = getRemote("TradeUpdate")

local function copy(value)
	if type(value) ~= "table" then
		return value
	end
	local result = {}
	for key, item in pairs(value) do
		result[key] = copy(item)
	end
	return result
end

local function merge(defaults, saved)
	if type(saved) ~= "table" then
		return copy(defaults)
	end
	local result = copy(defaults)
	for key, value in pairs(saved) do
		if type(defaults[key]) == "table" and type(value) == "table" then
			result[key] = merge(defaults[key], value)
		elseif defaults[key] == nil or type(defaults[key]) == type(value) then
			result[key] = copy(value)
		end
	end
	return result
end

local function contains(list, value)
	for _, item in ipairs(list) do
		if item == value then
			return true
		end
	end
	return false
end

local function stringArray(value)
	local result = {}
	if type(value) ~= "table" then
		return result
	end
	for _, item in ipairs(value) do
		if type(item) == "string" then
			table.insert(result, item)
		end
	end
	return result
end

local function cleanPets(pets)
	local result = {}
	if type(pets) ~= "table" then
		return result
	end
	for _, pet in ipairs(pets) do
		if type(pet) == "table" and type(pet.Id) == "string" and type(pet.PetId) == "string" and Config.Pets[pet.PetId] then
			pet.Level = math.max(1, math.floor(tonumber(pet.Level) or 1))
			pet.DepositedAt = tonumber(pet.DepositedAt)
			table.insert(result, pet)
		end
	end
	return result
end

local function findPet(data, petId)
	for index, pet in ipairs(data.Inventory) do
		if pet.Id == petId then
			return pet, index
		end
	end
	return nil
end

local function normalize(data)
	data.Coins = math.max(0, math.floor(tonumber(data.Coins) or Config.StartingCoins))
	data.Diamonds = math.max(0, math.floor(tonumber(data.Diamonds) or 0))
	data.Rebirths = math.max(0, math.floor(tonumber(data.Rebirths) or 0))
	data.RebirthProgress = math.max(0, math.floor(tonumber(data.RebirthProgress) or 0))
	data.Inventory = cleanPets(data.Inventory)
	data.Daycare = type(data.Daycare) == "table" and data.Daycare or { Pets = {}, LastClaim = os.time() }
	data.Daycare.Pets = cleanPets(data.Daycare.Pets)
	data.Daycare.LastClaim = tonumber(data.Daycare.LastClaim) or os.time()
	data.Indexed = type(data.Indexed) == "table" and data.Indexed or {}
	data.QuestProgress = type(data.QuestProgress) == "table" and data.QuestProgress or {}
	data.ClaimedQuests = type(data.ClaimedQuests) == "table" and data.ClaimedQuests or {}
	data.Settings = type(data.Settings) == "table" and data.Settings or {}
	data.Settings.AutoHatch = data.Settings.AutoHatch == true
	data.Settings.TripleHatch = data.Settings.TripleHatch == true
	data.Lifetime = type(data.Lifetime) == "table" and data.Lifetime or {}
	data.Lifetime.Hatched = math.max(0, math.floor(tonumber(data.Lifetime.Hatched) or 0))
	data.Lifetime.CoinsEarned = math.max(0, math.floor(tonumber(data.Lifetime.CoinsEarned) or 0))
	data.Lifetime.Trades = math.max(0, math.floor(tonumber(data.Lifetime.Trades) or 0))
	data.LastDaily = tonumber(data.LastDaily) or 0
	data.LastQuestReset = tonumber(data.LastQuestReset) or os.time()
	data.CurrentWorld = type(data.CurrentWorld) == "string" and data.CurrentWorld or "Home"

	local equipped = {}
	local seenEquipped = {}
	for _, petId in ipairs(stringArray(data.Equipped)) do
		if findPet(data, petId) and not seenEquipped[petId] and #equipped < Config.MaxEquipped then
			table.insert(equipped, petId)
			seenEquipped[petId] = true
		end
	end
	data.Equipped = equipped

	local worlds = { "Home" }
	local seenWorlds = { Home = true }
	for _, worldName in ipairs(stringArray(data.UnlockedWorlds)) do
		if Config.Worlds[worldName] and not seenWorlds[worldName] then
			table.insert(worlds, worldName)
			seenWorlds[worldName] = true
		end
	end
	data.UnlockedWorlds = worlds

	for _, pet in ipairs(data.Inventory) do
		data.Indexed[pet.PetId] = true
	end
	for _, pet in ipairs(data.Daycare.Pets) do
		data.Indexed[pet.PetId] = true
	end
	return data
end

local function defaultData()
	local now = os.time()
	return {
		Version = 1,
		Coins = Config.StartingCoins,
		Diamonds = 0,
		Rebirths = 0,
		RebirthProgress = 0,
		Inventory = {},
		Equipped = {},
		Indexed = {},
		UnlockedWorlds = { "Home" },
		CurrentWorld = "Home",
		LastDaily = 0,
		LastQuestReset = now,
		QuestProgress = {},
		ClaimedQuests = {},
		Daycare = { Pets = {}, LastClaim = now },
		Settings = { AutoHatch = false, TripleHatch = false },
		Lifetime = { Hatched = 0, CoinsEarned = 0, Trades = 0 },
	}
end

local function ensureDaily(data)
	local now = os.time()
	if now - data.LastQuestReset >= Config.QuestInterval then
		local periods = math.floor((now - data.LastQuestReset) / Config.QuestInterval)
		data.LastQuestReset += periods * Config.QuestInterval
		data.QuestProgress = {}
		data.ClaimedQuests = {}
	end
end

local function loadData(player)
	local userId = player.UserId
	if cache[userId] then
		return cache[userId]
	end
	local saved
	local ok, result = pcall(function()
		return store:GetAsync(tostring(userId))
	end)
	if ok and type(result) == "table" then
		saved = result
	end
	local data = normalize(merge(defaultData(), saved))
	cache[userId] = data
	ensureDaily(data)
	return data
end

local function getData(player)
	return cache[player.UserId]
end

local function saveData(player)
	local data = cache[player.UserId]
	if not data then
		return
	end
	local ok, err = pcall(function()
		store:SetAsync(tostring(player.UserId), data)
	end)
	if not ok then
		warn("Pet Simulator save failed for " .. player.Name .. ": " .. tostring(err))
	end
end

local function saveAll()
	for _, player in ipairs(Players:GetPlayers()) do
		saveData(player)
	end
end

local function petPower(data, pet)
	local definition = Config.Pets[pet.PetId]
	if not definition then
		return 0
	end
	local rarity = Config.Rarities[definition.Rarity]
	local level = math.max(1, tonumber(pet.Level) or 1)
	local rebirthMultiplier = 1 + data.Rebirths * Config.RebirthBonus
	return math.floor(definition.Power * rarity.Multiplier * (1 + (level - 1) * 0.25) * rebirthMultiplier)
end

local function petSnapshot(data, pet)
	local definition = Config.Pets[pet.PetId]
	if not definition then
		return nil
	end
	return {
		Id = pet.Id,
		PetId = pet.PetId,
		Name = definition.Name,
		Rarity = definition.Rarity,
		Level = pet.Level,
		Power = petPower(data, pet),
		DepositedAt = pet.DepositedAt,
	}
end

local function makeSnapshot(data)
	local inventory = {}
	for _, pet in ipairs(data.Inventory) do
		local snapshot = petSnapshot(data, pet)
		if snapshot then
			table.insert(inventory, snapshot)
		end
	end
	local daycarePets = {}
	for _, pet in ipairs(data.Daycare.Pets) do
		local snapshot = petSnapshot(data, pet)
		if snapshot then
			table.insert(daycarePets, snapshot)
		end
	end
	return {
		Config = Config,
		Coins = data.Coins,
		Diamonds = data.Diamonds,
		Rebirths = data.Rebirths,
		RebirthProgress = data.RebirthProgress,
		Inventory = inventory,
		Equipped = data.Equipped,
		Indexed = data.Indexed,
		UnlockedWorlds = data.UnlockedWorlds,
		CurrentWorld = data.CurrentWorld,
		Daycare = { Pets = daycarePets, LastClaim = data.Daycare.LastClaim },
		Settings = data.Settings,
		QuestProgress = data.QuestProgress,
		ClaimedQuests = data.ClaimedQuests,
		LastDaily = data.LastDaily,
		LastQuestReset = data.LastQuestReset,
		ServerTime = os.time(),
		Lifetime = data.Lifetime,
	}
end

local function notify(player, message)
	Notify:FireClient(player, message)
end

local function sendState(player)
	local data = getData(player)
	if data then
		State:FireClient(player, makeSnapshot(data))
	end
end

local function addQuestProgress(data, questId, amount)
	ensureDaily(data)
	data.QuestProgress[questId] = (data.QuestProgress[questId] or 0) + amount
end

local function rewardCoins(data, amount)
	data.Coins += amount
	data.Lifetime.CoinsEarned += amount
	addQuestProgress(data, "EarnCoins", amount)
end

local function addPet(data, petId)
	if not Config.Pets[petId] then
		return nil
	end
	local pet = {
		Id = HttpService:GenerateGUID(false),
		PetId = petId,
		Level = 1,
		CreatedAt = os.time(),
	}
	table.insert(data.Inventory, pet)
	data.Indexed[petId] = true
	data.Lifetime.Hatched += 1
	data.RebirthProgress += 1
	return pet
end

local function removePet(data, petId)
	local pet, index = findPet(data, petId)
	if not pet then
		return nil
	end
	table.remove(data.Inventory, index)
	for index = #data.Equipped, 1, -1 do
		if data.Equipped[index] == petId then
			table.remove(data.Equipped, index)
		end
	end
	return pet
end

local function givePet(data, pet)
	pet.DepositedAt = nil
	table.insert(data.Inventory, pet)
	data.Indexed[pet.PetId] = true
end

local function selectPet(pool)
	local total = 0
	for _, entry in ipairs(pool) do
		total += entry[2]
	end
	local roll = random:NextInteger(1, total)
	for _, entry in ipairs(pool) do
		roll -= entry[2]
		if roll <= 0 then
			return entry[1]
		end
	end
	return pool[1][1]
end

local function hatchEgg(player, eggId)
	local data = getData(player)
	local egg = Config.Eggs[eggId]
	if not data or not egg then
		return
	end
	local count = data.Settings.TripleHatch and 3 or 1
	local totalCost = egg.Cost * count
	if data[egg.Currency] < totalCost then
		notify(player, "Not enough " .. egg.Currency .. ".")
		return
	end
	data[egg.Currency] -= totalCost
	local pets = {}
	for _ = 1, count do
		local pet = addPet(data, selectPet(egg.Pool))
		addQuestProgress(data, "HatchPets", 1)
		table.insert(pets, petSnapshot(data, pet))
	end
	HatchResult:FireClient(player, { EggId = eggId, Pets = pets })
	sendState(player)
end

local function autoHatchLoop(player, token)
	while token == autoTokens[player.UserId] do
		task.wait(5)
		local data = getData(player)
		if not data or not data.Settings.AutoHatch then
			break
		end
		local count = data.Settings.TripleHatch and 3 or 1
		if data.Coins >= Config.Eggs.StarterEgg.Cost * count then
			hatchEgg(player, "StarterEgg")
		end
	end
end

local function restartAutoHatch(player)
	local userId = player.UserId
	autoTokens[userId] = {}
	local data = getData(player)
	if data and data.Settings.AutoHatch then
		task.spawn(autoHatchLoop, player, autoTokens[userId])
	end
end

local function equipPet(player, petId, equipped)
	local data = getData(player)
	if not data or not findPet(data, petId) then
		return
	end
	if equipped then
		if not contains(data.Equipped, petId) then
			if #data.Equipped >= Config.MaxEquipped then
				notify(player, "You can equip up to " .. Config.MaxEquipped .. " pets.")
				return
			end
			table.insert(data.Equipped, petId)
			addQuestProgress(data, "EquipPet", 1)
		end
	else
		for index = #data.Equipped, 1, -1 do
			if data.Equipped[index] == petId then
				table.remove(data.Equipped, index)
			end
		end
	end
	sendState(player)
end

local function upgradePet(player, petId)
	local data = getData(player)
	local pet = data and findPet(data, petId)
	if not data or not pet then
		return
	end
	if pet.Level >= 100 then
		notify(player, "This pet is already max level.")
		return
	end
	local cost = math.max(50, math.floor(Config.Pets[pet.PetId].Power * 20 * pet.Level))
	if data.Coins < cost then
		notify(player, "Upgrade costs " .. cost .. " coins.")
		return
	end
	data.Coins -= cost
	pet.Level += 1
	sendState(player)
end

local function unlockWorld(player, worldName)
	local data = getData(player)
	local world = Config.Worlds[worldName]
	if not data or not world then
		return
	end
	if contains(data.UnlockedWorlds, worldName) then
		return
	end
	if data[world.Currency] < world.Cost then
		notify(player, "Unlock costs " .. world.Cost .. " " .. world.Currency .. ".")
		return
	end
	data[world.Currency] -= world.Cost
	table.insert(data.UnlockedWorlds, worldName)
	sendState(player)
end

local function teleportWorld(player, worldName)
	local data = getData(player)
	if not data or not Config.Worlds[worldName] then
		return
	end
	if not contains(data.UnlockedWorlds, worldName) then
		notify(player, "Unlock this world first.")
		return
	end
	local checkpoint
	if worldName == "Home" then
		checkpoint = workspace:FindFirstChild("SpawnLocation")
	end
	if not checkpoint then
		local worldsFolder = workspace:FindFirstChild("Worlds")
		local worldFolder = worldsFolder and worldsFolder:FindFirstChild(worldName)
		checkpoint = worldFolder and (worldFolder:FindFirstChild("Checkpoint") or worldFolder:FindFirstChild("SpawnLocation"))
	end
	if not checkpoint then
		notify(player, "Add a Part named Checkpoint inside workspace.Worlds." .. worldName .. ".")
		return
	end
	local character = player.Character
	if character and character:FindFirstChild("HumanoidRootPart") then
		character:PivotTo(checkpoint.CFrame)
		data.CurrentWorld = worldName
		sendState(player)
	end
end

local function claimDaily(player)
	local data = getData(player)
	if not data then
		return
	end
	local now = os.time()
	local remaining = Config.DailyInterval - (now - data.LastDaily)
	if remaining > 0 then
		notify(player, "Daily reward available in " .. math.ceil(remaining / 3600) .. "h.")
		return
	end
	data.LastDaily = now
	data.Coins += Config.DailyCoins
	data.Diamonds += Config.DailyDiamonds
	data.Lifetime.CoinsEarned += Config.DailyCoins
	addQuestProgress(data, "EarnCoins", Config.DailyCoins)
	notify(player, "Daily reward claimed: " .. Config.DailyCoins .. " coins and " .. Config.DailyDiamonds .. " diamond.")
	sendState(player)
end

local function claimQuest(player, questId)
	local data = getData(player)
	if not data then
		return
	end
	ensureDaily(data)
	for _, quest in ipairs(Config.Quests) do
		if quest.Id == questId then
			if data.ClaimedQuests[questId] then
				notify(player, "Quest already claimed today.")
				return
			end
			if (data.QuestProgress[questId] or 0) < quest.Goal then
				notify(player, "Quest not completed yet.")
				return
			end
			data.ClaimedQuests[questId] = true
			data.Coins += quest.Coins
			data.Diamonds += quest.Diamonds
			data.Lifetime.CoinsEarned += quest.Coins
			addQuestProgress(data, "EarnCoins", quest.Coins)
			notify(player, "Quest reward claimed.")
			sendState(player)
			return
		end
	end
end

local function depositPet(player, petId)
	local data = getData(player)
	if not data or not findPet(data, petId) then
		return
	end
	local pet = removePet(data, petId)
	pet.DepositedAt = os.time()
	table.insert(data.Daycare.Pets, pet)
	sendState(player)
end

local function withdrawPet(player, petId)
	local data = getData(player)
	if not data then
		return
	end
	for index, pet in ipairs(data.Daycare.Pets) do
		if pet.Id == petId then
			table.remove(data.Daycare.Pets, index)
			pet.DepositedAt = nil
			table.insert(data.Inventory, pet)
			break
		end
	end
	sendState(player)
end

local function claimDaycare(player)
	local data = getData(player)
	if not data then
		return
	end
	if #data.Daycare.Pets == 0 then
		notify(player, "Daycare has no pets.")
		return
	end
	local now = os.time()
	local total = 0
	for _, pet in ipairs(data.Daycare.Pets) do
		local startTime = math.max(pet.DepositedAt or now, data.Daycare.LastClaim or now)
		local elapsed = math.min(now - startTime, Config.DaycareCap)
		if elapsed > 0 then
			total += math.floor((elapsed / 60) * petPower(data, pet) * Config.DaycareRate)
		end
	end
	data.Daycare.LastClaim = now
	if total <= 0 then
		notify(player, "No daycare rewards yet.")
	else
		rewardCoins(data, total)
		notify(player, "Daycare reward: " .. total .. " coins.")
	end
	sendState(player)
end

local function rebirth(player)
	local data = getData(player)
	if not data then
		return
	end
	if data.RebirthProgress < Config.RebirthHatches then
		notify(player, "Hatch " .. Config.RebirthHatches .. " pets before rebirthing.")
		return
	end
	data.Rebirths += 1
	data.RebirthProgress = 0
	data.Coins = Config.StartingCoins
	data.Diamonds = 0
	data.Inventory = {}
	data.Equipped = {}
	data.UnlockedWorlds = { "Home" }
	data.CurrentWorld = "Home"
	data.Daycare = { Pets = {}, LastClaim = os.time() }
	notify(player, "Rebirth complete. Permanent power bonus: +" .. math.floor(data.Rebirths * Config.RebirthBonus * 100) .. "%.")
	sendState(player)
end

local tradesByPlayer = {}
local tradesById = {}

local function tradeSnapshot(trade, recipient)
	local other = trade.Initiator == recipient and trade.Target or trade.Initiator
	local function offersFor(player)
		local result = {}
		local data = getData(player)
		if not data then
			return result
		end
		for petId in pairs(trade.Offers[player.UserId] or {}) do
			local pet = findPet(data, petId)
			if pet then
				table.insert(result, petSnapshot(data, pet))
			end
		end
		return result
	end
	return {
		Id = trade.Id,
		Status = trade.Status,
		OtherPlayer = other.Name,
		IsInitiator = trade.Initiator == recipient,
		CanAccept = trade.Status == "Pending" and trade.Target == recipient,
		YourOffer = offersFor(recipient),
		TheirOffer = offersFor(other),
		YourConfirmed = trade.Confirmed[recipient.UserId] or false,
		TheirConfirmed = trade.Confirmed[other.UserId] or false,
	}
end

local function updateTrade(trade)
	for _, player in ipairs({ trade.Initiator, trade.Target }) do
		if player.Parent == Players then
			TradeUpdate:FireClient(player, tradeSnapshot(trade, player))
		end
	end
end

local function clearTrade(trade, status)
	for _, player in ipairs({ trade.Initiator, trade.Target }) do
		tradesByPlayer[player.UserId] = nil
		if player.Parent == Players then
			TradeUpdate:FireClient(player, { Id = trade.Id, Status = status })
		end
	end
	tradesById[trade.Id] = nil
end

local function cancelTrade(trade, message)
	for _, player in ipairs({ trade.Initiator, trade.Target }) do
		if player.Parent == Players then
			notify(player, message)
		end
	end
	clearTrade(trade, "Cancelled")
end

local function tradeInvite(player, payload)
	local targetName = type(payload) == "table" and payload.PlayerName or payload
	local target = type(targetName) == "string" and Players:FindByName(targetName) or nil
	if not target or target == player then
		notify(player, "Player not found.")
		return
	end
	if tradesByPlayer[player.UserId] or tradesByPlayer[target.UserId] or not getData(target) then
		notify(player, "That player is unavailable.")
		return
	end
	local trade = {
		Id = HttpService:GenerateGUID(false),
		Initiator = player,
		Target = target,
		Status = "Pending",
		Offers = { [player.UserId] = {}, [target.UserId] = {} },
		Confirmed = { [player.UserId] = false, [target.UserId] = false },
	}
	tradesByPlayer[player.UserId] = trade
	tradesByPlayer[target.UserId] = trade
	tradesById[trade.Id] = trade
	updateTrade(trade)
end

local function tradeRespond(player, action)
	local trade = tradesByPlayer[player.UserId]
	if not trade then
		return
	end
	if action == "TradeAccept" then
		if trade.Target == player and trade.Status == "Pending" then
			trade.Status = "Active"
			updateTrade(trade)
		end
	elseif action == "TradeDecline" or action == "TradeCancel" then
		cancelTrade(trade, "Trade closed.")
	end
end

local function tradeOffer(player, petId)
	local trade = tradesByPlayer[player.UserId]
	local data = getData(player)
	if not trade or trade.Status ~= "Active" or not data or type(petId) ~= "string" then
		return
	end
	local pet = findPet(data, petId)
	if not pet then
		return
	end
	if contains(data.Equipped, petId) then
		notify(player, "Unequip the pet before offering it.")
		return
	end
	local offers = trade.Offers[player.UserId]
	if offers[petId] then
		offers[petId] = nil
	else
		offers[petId] = true
	end
	local other = trade.Initiator == player and trade.Target or trade.Initiator
	trade.Confirmed[player.UserId] = false
	trade.Confirmed[other.UserId] = false
	updateTrade(trade)
end

local function completeTrade(trade)
	local initiator = trade.Initiator
	local target = trade.Target
	local initiatorData = getData(initiator)
	local targetData = getData(target)
	local initiatorPetIds = {}
	local targetPetIds = {}
	for petId in pairs(trade.Offers[initiator.UserId]) do
		table.insert(initiatorPetIds, petId)
	end
	for petId in pairs(trade.Offers[target.UserId]) do
		table.insert(targetPetIds, petId)
	end
	if #initiatorPetIds == 0 or #targetPetIds == 0 then
		cancelTrade(trade, "Both players must offer a pet.")
		return
	end
	for _, petId in ipairs(initiatorPetIds) do
		local pet = initiatorData and findPet(initiatorData, petId)
		if not pet or contains(initiatorData.Equipped, petId) then
			cancelTrade(trade, "Trade cancelled because an offered pet changed.")
			return
		end
	end
	for _, petId in ipairs(targetPetIds) do
		local pet = targetData and findPet(targetData, petId)
		if not pet or contains(targetData.Equipped, petId) then
			cancelTrade(trade, "Trade cancelled because an offered pet changed.")
			return
		end
	end
	local toTarget = {}
	local toInitiator = {}
	for _, petId in ipairs(initiatorPetIds) do
		table.insert(toTarget, removePet(initiatorData, petId))
	end
	for _, petId in ipairs(targetPetIds) do
		table.insert(toInitiator, removePet(targetData, petId))
	end
	for _, pet in ipairs(toTarget) do
		givePet(targetData, pet)
	end
	for _, pet in ipairs(toInitiator) do
		givePet(initiatorData, pet)
	end
	initiatorData.Lifetime.Trades += 1
	targetData.Lifetime.Trades += 1
	clearTrade(trade, "Completed")
	notify(initiator, "Trade completed.")
	notify(target, "Trade completed.")
	sendState(initiator)
	sendState(target)
end

local function tradeConfirm(player)
	local trade = tradesByPlayer[player.UserId]
	if not trade or trade.Status ~= "Active" then
		return
	end
	for _, participant in ipairs({ trade.Initiator, trade.Target }) do
		if next(trade.Offers[participant.UserId]) == nil then
			notify(player, "Both players must offer a pet.")
			return
		end
	end
	trade.Confirmed[player.UserId] = true
	local other = trade.Initiator == player and trade.Target or trade.Initiator
	if trade.Confirmed[other.UserId] then
		completeTrade(trade)
	else
		updateTrade(trade)
	end
end

Action.OnServerEvent:Connect(function(player, action, payload)
	if type(action) ~= "string" then
		return
	end
	local data = getData(player)
	if not data then
		return
	end
	ensureDaily(data)
	if action == "HatchEgg" then
		hatchEgg(player, payload)
	elseif action == "SetAutoHatch" and type(payload) == "boolean" then
		data.Settings.AutoHatch = payload
		restartAutoHatch(player)
		sendState(player)
	elseif action == "SetTripleHatch" and type(payload) == "boolean" then
		data.Settings.TripleHatch = payload
		sendState(player)
	elseif action == "EquipPet" then
		equipPet(player, payload, true)
	elseif action == "UnequipPet" then
		equipPet(player, payload, false)
	elseif action == "UpgradePet" then
		upgradePet(player, payload)
	elseif action == "UnlockWorld" then
		unlockWorld(player, payload)
	elseif action == "TeleportWorld" then
		teleportWorld(player, payload)
	elseif action == "ClaimDaily" then
		claimDaily(player)
	elseif action == "ClaimQuest" then
		claimQuest(player, payload)
	elseif action == "DepositPet" then
		depositPet(player, payload)
	elseif action == "WithdrawPet" then
		withdrawPet(player, payload)
	elseif action == "ClaimDaycare" then
		claimDaycare(player)
	elseif action == "Rebirth" then
		rebirth(player)
	elseif action == "TradeInvite" then
		tradeInvite(player, payload)
	elseif action == "TradeAccept" or action == "TradeDecline" or action == "TradeCancel" then
		tradeRespond(player, action)
	elseif action == "TradeOffer" then
		tradeOffer(player, payload)
	elseif action == "TradeConfirm" then
		tradeConfirm(player)
	end
end)

local function onPlayerAdded(player)
	task.spawn(function()
		loadData(player)
		restartAutoHatch(player)
		sendState(player)
	end)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
end

Players.PlayerRemoved:Connect(function(player)
	local trade = tradesByPlayer[player.UserId]
	if trade then
		cancelTrade(trade, "The other player left.")
	end
	saveData(player)
	cache[player.UserId] = nil
	autoTokens[player.UserId] = nil
end)

RunService:BindToClose("PetSimulatorCommandBarSave", saveAll)
task.spawn(function()
	while true do
		task.wait(Config.SaveInterval)
		saveAll()
	end
end)
]=]

local clientSource = [=[
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local remotes = ReplicatedStorage:WaitForChild("PetSimulatorRemotes")
local Action = remotes:WaitForChild("Action")
local State = remotes:WaitForChild("State")
local Notify = remotes:WaitForChild("Notify")
local HatchResult = remotes:WaitForChild("HatchResult")
local TradeUpdate = remotes:WaitForChild("TradeUpdate")

local function create(className, properties, parent)
	local instance = Instance.new(className)
	for key, value in pairs(properties or {}) do
		instance[key] = value
	end
	instance.Parent = parent
	return instance
end

local function corner(parent, radius)
	return create("UICorner", { CornerRadius = UDim.new(0, radius or 8) }, parent)
end

local existing = playerGui:FindFirstChild("PetSimulatorUi")
if existing then
	existing:Destroy()
end

local screen = create("ScreenGui", { Name = "PetSimulatorUi", ResetOnSpawn = false }, playerGui)
local main = create("Frame", {
	Name = "Main",
	Position = UDim2.new(0.5, -360, 0.5, -230),
	Size = UDim2.new(0, 720, 0, 460),
	BackgroundColor3 = Color3.fromRGB(24, 26, 32),
	BorderSize = 0,
}, screen)
corner(main, 12)

create("TextLabel", {
	Position = UDim2.new(0, 14, 0, 10),
	Size = UDim2.new(0, 280, 0, 30),
	BackgroundTransparency = 1,
	Text = "Pet Simulator",
	TextColor3 = Color3.fromRGB(255, 255, 255),
	Font = Enum.Font.GothamBold,
	TextSize = 22,
	TextXAlignment = Enum.TextXAlignment.Left,
}, main)

local coinsLabel = create("TextLabel", {
	Position = UDim2.new(0, 300, 0, 12),
	Size = UDim2.new(0, 130, 0, 26),
	BackgroundTransparency = 1,
	Text = "Coins: 0",
	TextColor3 = Color3.fromRGB(255, 215, 90),
	Font = Enum.Font.Gotham,
	TextSize = 16,
}, main)
local diamondsLabel = create("TextLabel", {
	Position = UDim2.new(0, 440, 0, 12),
	Size = UDim2.new(0, 130, 0, 26),
	BackgroundTransparency = 1,
	Text = "Diamonds: 0",
	TextColor3 = Color3.fromRGB(120, 210, 255),
	Font = Enum.Font.Gotham,
	TextSize = 16,
}, main)
local rebirthsLabel = create("TextLabel", {
	Position = UDim2.new(0, 580, 0, 12),
	Size = UDim2.new(0, 130, 0, 26),
	BackgroundTransparency = 1,
	Text = "Rebirths: 0",
	TextColor3 = Color3.fromRGB(220, 160, 255),
	Font = Enum.Font.Gotham,
	TextSize = 16,
}, main)

local currentState
local currentTrade
local currentTab = "Inventory"
local tradeName = ""
local refresh

local function fireAction(action, payload)
	return function()
		Action:FireServer(action, payload)
	end
end

local function makeButton(text, position, size, parent, callback)
	local button = create("TextButton", {
		Position = position,
		Size = size,
		BackgroundColor3 = Color3.fromRGB(55, 65, 81),
		Text = text,
		TextColor3 = Color3.fromRGB(255, 255, 255),
		Font = Enum.Font.Gotham,
		TextSize = 14,
	}, parent)
	corner(button, 6)
	button.MouseButton1Click:Connect(callback)
	return button
end

local tabs = { "Inventory", "Egg Shop", "Worlds", "Quests", "Daycare", "Trade" }
local function selectTab(tabName)
	return function()
		currentTab = tabName
		if refresh then
			refresh()
		end
	end
end
for index, tabName in ipairs(tabs) do
	makeButton(tabName, UDim2.new(0, 10 + (index - 1) * 117, 0, 48), UDim2.new(0, 110, 0, 32), main, selectTab(tabName))
end

local scroll = create("ScrollingFrame", {
	Position = UDim2.new(0, 10, 0, 90),
	Size = UDim2.new(1, -20, 0, 280),
	BackgroundColor3 = Color3.fromRGB(18, 20, 25),
	BorderSize = 0,
	ScrollBarThickness = 6,
}, main)
corner(scroll, 8)
local content = create("Frame", {
	Size = UDim2.new(1, 0, 0, 0),
	BackgroundTransparency = 1,
}, scroll)
local listLayout = create("UIListLayout", { Padding = UDim.new(0, 6) }, content)
listLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
	scroll.CanvasSize = UDim2.new(0, 0, 0, listLayout.AbsoluteContentSize.Y)
end)

local dailyButton = makeButton("Daily Reward", UDim2.new(0, 10, 0, 382), UDim2.new(0, 160, 0, 54), main, function()
	Action:FireServer("ClaimDaily")
end)
local rebirthButton = makeButton("Rebirth", UDim2.new(0, 180, 0, 382), UDim2.new(0, 160, 0, 54), main, function()
	Action:FireServer("Rebirth")
end)
local autoButton = makeButton("Auto Hatch: Off", UDim2.new(0, 350, 0, 382), UDim2.new(0, 160, 0, 54), main, function()
	if currentState then
		Action:FireServer("SetAutoHatch", not currentState.Settings.AutoHatch)
	end
end)
local tripleButton = makeButton("Triple Hatch: Off", UDim2.new(0, 520, 0, 382), UDim2.new(0, 190, 0, 54), main, function()
	if currentState then
		Action:FireServer("SetTripleHatch", not currentState.Settings.TripleHatch)
	end
end)

local function clearContent()
	for _, child in ipairs(content:GetChildren()) do
		if not child:IsA("UIListLayout") then
			child:Destroy()
		end
	end
end

local function addRow(text, buttons)
	buttons = buttons or {}
	local row = create("Frame", {
		Size = UDim2.new(1, -8, 0, 46),
		BackgroundColor3 = Color3.fromRGB(38, 42, 52),
		BorderSize = 0,
	}, content)
	corner(row, 6)
	create("TextLabel", {
		Position = UDim2.new(0, 8, 0, 4),
		Size = UDim2.new(1, -16 - (#buttons * 88), 1, -8),
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = Color3.fromRGB(240, 240, 240),
		Font = Enum.Font.Gotham,
		TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, row)
	for index, definition in ipairs(buttons) do
		local offset = 8 + (#buttons - index) * 88
		makeButton(definition.Text, UDim2.new(1, -offset - 82, 0.5, -14), UDim2.new(0, 82, 0, 28), row, definition.Callback)
	end
	return row
end

local function contains(list, value)
	for _, item in ipairs(list) do
		if item == value then
			return true
		end
	end
	return false
end

local function formatPets(pets)
	if #pets == 0 then
		return "None"
	end
	local names = {}
	for _, pet in ipairs(pets) do
		table.insert(names, pet.Name)
	end
	return table.concat(names, ", ")
end

refresh = function()
	if not currentState then
		return
	end
	coinsLabel.Text = "Coins: " .. currentState.Coins
	diamondsLabel.Text = "Diamonds: " .. currentState.Diamonds
	rebirthsLabel.Text = "Rebirths: " .. currentState.Rebirths
	rebirthButton.Text = "Rebirth " .. currentState.RebirthProgress .. "/" .. currentState.Config.RebirthHatches
	autoButton.Text = "Auto Hatch: " .. (currentState.Settings.AutoHatch and "On" or "Off")
	tripleButton.Text = "Triple Hatch: " .. (currentState.Settings.TripleHatch and "On" or "Off")
	clearContent()

	if currentTab == "Inventory" then
		for _, pet in ipairs(currentState.Inventory) do
			local equipped = contains(currentState.Equipped, pet.Id)
			local buttons = {
				{ Text = equipped and "Unequip" or "Equip", Callback = fireAction(equipped and "UnequipPet" or "EquipPet", pet.Id) },
				{ Text = "Upgrade", Callback = fireAction("UpgradePet", pet.Id) },
				{ Text = "Deposit", Callback = fireAction("DepositPet", pet.Id) },
			}
			if currentTrade and currentTrade.Status == "Active" then
				table.insert(buttons, { Text = "Offer", Callback = fireAction("TradeOffer", pet.Id) })
			end
			addRow(string.format("%s [%s] Power %d Lv %d%s", pet.Name, pet.Rarity, pet.Power, pet.Level, equipped and " | Equipped" or ""), buttons)
		end
	elseif currentTab == "Egg Shop" then
		for eggId, egg in pairs(currentState.Config.Eggs) do
			local count = currentState.Settings.TripleHatch and 3 or 1
			addRow(string.format("%s - %d %s%s", egg.Name, egg.Cost * count, egg.Currency, count == 3 and " (x3)" or ""), {
				{ Text = "Hatch", Callback = fireAction("HatchEgg", eggId) },
			})
		end
	elseif currentTab == "Worlds" then
		for worldName, world in pairs(currentState.Config.Worlds) do
			local unlocked = contains(currentState.UnlockedWorlds, worldName)
			local buttons = {}
			if not unlocked then
				table.insert(buttons, { Text = "Unlock", Callback = fireAction("UnlockWorld", worldName) })
			end
			table.insert(buttons, { Text = "Teleport", Callback = fireAction("TeleportWorld", worldName) })
			addRow(string.format("%s - %s%s", worldName, unlocked and "Unlocked" or (world.Cost .. " " .. world.Currency), currentState.CurrentWorld == worldName and " | Current" or ""), buttons)
		end
	elseif currentTab == "Quests" then
		for _, quest in ipairs(currentState.Config.Quests) do
			local progress = currentState.QuestProgress[quest.Id] or 0
			local claimed = currentState.ClaimedQuests[quest.Id] == true
			local buttons = claimed and {} or {
				{ Text = "Claim", Callback = fireAction("ClaimQuest", quest.Id) },
			}
			addRow(string.format("%s %d/%d | %s", quest.Name, math.min(progress, quest.Goal), quest.Goal, claimed and "Claimed" or "Open"), buttons)
		end
	elseif currentTab == "Daycare" then
		addRow("Collect coins for pets left in daycare.", {
			{ Text = "Claim", Callback = fireAction("ClaimDaycare") },
		})
		for _, pet in ipairs(currentState.Daycare.Pets) do
			addRow(string.format("%s [%s] Power %d", pet.Name, pet.Rarity, pet.Power), {
				{ Text = "Withdraw", Callback = fireAction("WithdrawPet", pet.Id) },
			})
		end
	elseif currentTab == "Trade" then
		if not currentTrade then
			local row = create("Frame", { Size = UDim2.new(1, -8, 0, 46), BackgroundColor3 = Color3.fromRGB(38, 42, 52), BorderSize = 0 }, content)
			corner(row, 6)
			local box = create("TextBox", {
				Position = UDim2.new(0, 8, 0, 8),
				Size = UDim2.new(1, -110, 1, -16),
				PlaceholderText = "Player name",
				Text = tradeName,
				TextColor3 = Color3.fromRGB(255, 255, 255),
				Font = Enum.Font.Gotham,
				TextSize = 15,
			}, row)
			box.FocusLost:Connect(function(enterPressed)
				if enterPressed then
					tradeName = box.Text
				end
			end)
			makeButton("Invite", UDim2.new(1, -92, 0.5, -14), UDim2.new(0, 82, 0, 28), row, function()
				tradeName = box.Text
				Action:FireServer("TradeInvite", { PlayerName = tradeName })
			end)
		else
			local buttons = {}
			if currentTrade.CanAccept then
				table.insert(buttons, { Text = "Accept", Callback = fireAction("TradeAccept") })
				table.insert(buttons, { Text = "Decline", Callback = fireAction("TradeDecline") })
			elseif currentTrade.Status == "Active" then
				table.insert(buttons, { Text = "Confirm", Callback = fireAction("TradeConfirm") })
			end
			table.insert(buttons, { Text = "Cancel", Callback = fireAction("TradeCancel") })
			local confirmation = currentTrade.Status == "Active" and (" | You: " .. (currentTrade.YourConfirmed and "Ready" or "Waiting") .. " | Them: " .. (currentTrade.TheirConfirmed and "Ready" or "Waiting")) or ""
			addRow("Trade with " .. currentTrade.OtherPlayer .. " - " .. currentTrade.Status .. confirmation, buttons)
			addRow("Your offer: " .. formatPets(currentTrade.YourOffer), {})
			addRow("Their offer: " .. formatPets(currentTrade.TheirOffer), {})
			if currentTrade.Status == "Active" then
				for _, pet in ipairs(currentState.Inventory) do
					addRow(pet.Name .. " Power " .. pet.Power, {
						{ Text = "Offer", Callback = fireAction("TradeOffer", pet.Id) },
					})
				end
			end
		end
	end
end

local followers = {}
local rarityColors = {
	Common = Color3.fromRGB(180, 180, 180),
	Rare = Color3.fromRGB(80, 150, 255),
	Epic = Color3.fromRGB(180, 90, 255),
	Legendary = Color3.fromRGB(255, 170, 60),
	Mythic = Color3.fromRGB(255, 80, 120),
}

local function findPetSnapshot(petId)
	if not currentState then
		return nil
	end
	for _, pet in ipairs(currentState.Inventory) do
		if pet.Id == petId then
			return pet
		end
	end
	return nil
end

local function syncFollowers()
	local seen = {}
	if currentState then
		for _, petId in ipairs(currentState.Equipped) do
			seen[petId] = true
			if not followers[petId] then
				local pet = findPetSnapshot(petId)
				if pet then
					local model = Instance.new("Model")
					model.Name = "PetFollower"
					local part = Instance.new("Part")
					part.Name = "PetPart"
					part.Size = Vector3.new(1, 1, 1)
					part.Color = rarityColors[pet.Rarity] or Color3.fromRGB(255, 255, 255)
					part.Anchored = true
					part.CanCollide = false
					part.CanQuery = false
					part.CanTouch = false
					part.Parent = model
					model.PrimaryPart = part
					model.Parent = workspace
					followers[petId] = model
				end
			end
		end
	end
	for petId, model in pairs(followers) do
		if not seen[petId] then
			model:Destroy()
			followers[petId] = nil
		end
	end
end

RunService.Heartbeat:Connect(function()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not currentState then
		return
	end
	local index = 0
	for _, petId in ipairs(currentState.Equipped) do
		local model = followers[petId]
		if model and model.PrimaryPart then
			index += 1
			local angle = os.clock() * 1.5 + (index - 1) * (2 * math.pi / math.max(1, #currentState.Equipped))
			local target = root.Position + Vector3.new(math.cos(angle) * 3, 2 + index * 0.4, math.sin(angle) * 3)
			model.PrimaryPart.Position = model.PrimaryPart.Position:Lerp(target, 0.15)
		end
	end
end)

player.CharacterAdded:Connect(function()
	task.wait(0.5)
	syncFollowers()
end)

State.OnClientEvent:Connect(function(state)
	currentState = state
	refresh()
	syncFollowers()
end)

TradeUpdate.OnClientEvent:Connect(function(trade)
	if trade.Status == "Completed" or trade.Status == "Cancelled" then
		currentTrade = nil
	else
		currentTrade = trade
	end
	if currentTab == "Trade" then
		refresh()
	end
end)

Notify.OnClientEvent:Connect(function(message)
	local label = create("TextLabel", {
		Position = UDim2.new(0.5, -200, 0, 20),
		Size = UDim2.new(0, 400, 0, 50),
		BackgroundColor3 = Color3.fromRGB(30, 30, 30),
		Text = tostring(message),
		TextColor3 = Color3.fromRGB(255, 255, 255),
		Font = Enum.Font.GothamBold,
		TextSize = 18,
		ZIndex = 100,
	}, playerGui)
	corner(label, 8)
	local tween = TweenService:Create(label, TweenInfo.new(0.25), { Position = UDim2.new(0.5, -200, 0, 80) })
	tween:Play()
	task.delay(2.5, function()
		local out = TweenService:Create(label, TweenInfo.new(0.5), { BackgroundTransparency = 1, TextTransparency = 1 })
		out.Completed:Connect(function()
			label:Destroy()
		end)
		out:Play()
	end)
end)

HatchResult.OnClientEvent:Connect(function(result)
	local label = create("TextLabel", {
		Position = UDim2.new(0.5, -150, 0.5, -30),
		Size = UDim2.new(0, 300, 0, 60),
		BackgroundColor3 = Color3.fromRGB(60, 40, 100),
		Text = "Hatching " .. #result.Pets .. " pet(s)...",
		TextColor3 = Color3.fromRGB(255, 255, 255),
		Font = Enum.Font.GothamBold,
		TextSize = 20,
		ZIndex = 100,
	}, playerGui)
	corner(label, 10)
	local tween = TweenService:Create(label, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = UDim2.new(0, 340, 0, 70) })
	tween:Play()
	task.delay(1.5, function()
		label:Destroy()
	end)
end)
]=]

local function install(parent, name, className, source)
	local existing = parent:FindFirstChild(name)
	if existing then
		existing:Destroy()
	end
	local script = Instance.new(className)
	script.Name = name
	script.Source = source
	script.Parent = parent
end

install(game.ServerScriptService, "PetSimulatorServer", "Script", serverSource)
install(game.StarterGui, "PetSimulatorClient", "LocalScript", clientSource)
print("Pet Simulator installed. Save the place and select Play.")
