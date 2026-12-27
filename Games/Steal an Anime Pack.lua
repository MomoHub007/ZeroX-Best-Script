if not game:IsLoaded() then
    repeat
        game.Loaded:Wait()
    until game:IsLoaded()
end

-- Cleanup previous instance if re-executed
local env = (type(getgenv) == "function" and getgenv()) or _G
if type(env.__KaiTanCleanup) == "function" then
	pcall(env.__KaiTanCleanup)
	env.__KaiTanCleanup = nil
end

-- ============================================================================
-- [0] SERVICES
-- ============================================================================
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")
local VirtualUser = game:GetService("VirtualUser")
local TeleportService = game:GetService("TeleportService")
local GuiService = game:GetService("GuiService")
local CoreGui = game:GetService("CoreGui")
local Lighting = game:GetService("Lighting")
local UserInputService = game:GetService("UserInputService")
local VirtualInputManager = (function()
	local ok, svc = pcall(function() return game:GetService("VirtualInputManager") end)
	return ok and svc or nil
end)()

local LocalPlayer = Players.LocalPlayer

-- ============================================================================
-- [1] CONFIG & DEFAULTS
-- ============================================================================
local DefaultConfig = {
	Enabled = true,
	Debug = false,
	LoopInterval = 0.35,
	MaxConsecutiveFailures = 8,

	-- Movement & Boss Avoidance (character normal speed, never raw-teleporting)
	BossAvoidRadius = 28,       -- Start steering around boss (studs)
	BossEmergencyRadius = 14,   -- Immediate retreat toward SafeZone (studs)
	BossCampRadius = 20,        -- Skip packs camped by a boss closer than this (studs)
	BossPredictSeconds = 0.4,   -- Look-ahead prediction using boss velocity
	MoveStepInterval = 0.05,    -- Steering update cadence (seconds)
	StuckTimeout = 1.2,         -- Jump + sidestep toward lane center if stuck longer than this
	PickupDistance = 2.0,       -- Distance to stand from StealPrompt before pressing collect
	MaxGrabRetries = 4,         -- Retry grabbing the same pack/gift if hit by a boss mid-grab

	-- Performance & Safety
	Disable3DRender = false,
	FpsCap = 10,                -- Lock FPS (0 or false to disable); re-applied periodically to prevent bounce-back
	PotatoMode = true,          -- Ultra-low graphics FPS boost (SmoothPlastic, no textures/shadows/VFX/particles)
	SkipCutscenes = true,       -- Skip all cinematics, intros, pack-open animations, and camera hijacks
	LowGraphics = true,
	AntiAfk = true,
	AutoRejoinOnDisconnect = true,

	-- Core Kai Tan Modules
	AutoTutorial = true,        -- Auto skip Intro cinematic & complete all 15 Tutorial steps on fresh accounts
	AutoFreebies = true,
	AutoTreadmill = true,
	AutoTreadmillBoost = true,  -- Auto-hit Treadmill.Boost combo popups immediately
	AutoFarmPacks = true,
	AutoPlaceAndOpen = true,    -- Auto-equip pack tool -> PlaceOwned -> OpenOwned
	AutoEquipUnits = true,      -- Auto Packs.EquipBest & Items.EquipBest
	AutoBuyShops = true,        -- Auto buy & equip best Auras, Coaches, and SkillTree nodes
	AutoUpgrades = true,        -- Auto BaseUpgrade, Treadmill.Upgrade, LuckMachine.Upgrade
	AutoRebirth = true,
	AutoChristmasGifts = true,      -- Auto collect Christmas Event gifts from Workspace.ChristmasGifts
	AutoOpenChristmasGifts = true,  -- Auto open owned Christmas gifts via Christmas.OpenGift
	AutoClaimIndex = true,          -- Auto claim ALL Index rewards (Normal + all Mutation tabs)
	AutoRedeemCodes = true,         -- Auto redeem all unredeemed game codes
	Codes = {
		"SAAPFOREVER", "DIVINITYGIFT", "KAIDOBOSSBUG", "GEMSPLEASE", "BUUBLES",
		"SORRY", "GOODGRADES", "PLSGOODGRADES", "DUGEONSUMMON", "GEMSHARD",
		"GOODTRAITS", "CRAFTTIME", "RICHAGAIN", "3MMEMBERS", "SANTALUCK",
		"BYEBUUBLES", "DUGEONLUCK", "THANKSFOR60K", "DUGEONSGRINDERS", "TRIPLESPEED",
		"WELOVEGEMS", "UPDATE5", "ONEMOREGAME", "ADMINABUSE2",
	},
	TopRaritiesPerStage = 3,    -- Only collect top N rarities in the best recommended stage
	TrainWhenSpeedBelowStage = false, -- Set true to prioritize treadmill until next stage RecommendedSpeed

	-- Smart Auto Use Potion (Highest multiplier first + Smart Auto-Pause)
	AutoPotions = {
		Enabled = true,
		SmartPause = true,          -- Pause potions when not doing their activity
		PreferHighest = true,       -- Drink highest multiplier first (X3 -> X2.5 -> X2)
		Types = {
			Speed = true,
			Cash = true,
			Luck = true,
			Mutation = true,
			GiftLuck = true,
			DungeonGems = true,
			DungeonDrops = true,
			DungeonSpeed = true,
		},
	},

	-- Auto Dungeon (DungeonParty rotation: finish dungeon -> delay 5 min -> next dungeon -> loop)
	AutoDungeon = {
		Enabled = true,
		Mode = "Hybrid",            -- "Hybrid" (farm between dungeons) or "DungeonOnly"
		MinSpeed = 50e9,            -- Minimum Speed required before entering Dungeon (50B)
		IntervalMinutes = 5,        -- Delay 5 minutes after finishing a dungeon/burst before running the next one
		Rotation = { "Krampus Raid", "Valley Of The End", "Ghoul's Playground", "Infinite Train" },
		RunCounts = {               -- Consecutive runs per Raid/Dungeon before advancing to next entry in Rotation
			["Krampus Raid"] = 5,
			["Infinite Train"] = 1,
			["Valley Of The End"] = 1,
			["Ghoul's Playground"] = 1,
		},
		RaidHighestDifficulty = true, -- Auto-select highest unlocked Raid difficulty (Nightmare -> Hard -> Normal)
		ExitAtFloor = 0,            -- 0 = fight until finished/defeated, >0 = exit at this floor
		MaxRunSeconds = 240,        -- Safety time cap per dungeon run
		AutoBestTeam = true,        -- Automatically select top 4/5 units
		AutoFight = true,           -- Auto StartNow, SetAuto(true), and target enemies inside dungeon
		AutoUlt = true,             -- Auto SetAutoUlt(true) + direct Towers.Ult(unitId) firing
		AutoTrainInDungeon = true,  -- Auto spawn & run Dungeon Treadmill + Auto Boost inside dungeon
	},

	-- Auto Roll Grade & Trait for top 5 dungeon team units (Divinity+ -> Blessed only; below Divinity -> Blessed/Lucky)
	AutoRoll = {
		Enabled = true,
		RollGrade = true,
		RollTrait = true,
		TopCount = 5,
		MinGrade = "Z",             -- Stop rolling Grade at Z or higher (Z, Z+, God, Infinity, Omega, Dragon, Emperor, Demon, Sigma)
		DivinityMinRarity = "Divinity",
		DivinityTargetTraits = {
			Blessed = true,
		},
		TargetTraits = {
			Blessed = true,
			Lucky = true,
		},
		MaxRollsPerPass = 0,        -- 0 = roll continuously until target reached or out of Gems/TraitRerolls
	},

	-- Auto Syringes (Permafrost Blue + Demonic Red via MutateMachine) for top 5 dungeon team units
	AutoSyringe = {
		Enabled = true,
		TopCount = 5,
	},

	-- Auto Buy Gamepasses & 5th Dungeon Slot with Essence (4 Dungeon passes -> 5th Unit Slot -> remaining passes)
	AutoEssencePasses = {
		Enabled = true,
		UnlockFifthUnit = true, -- Unlock 5th dungeon team slot (15 Essence) after Dungeon passes (or immediately if pass cooldown active)
	},

	-- Auto Buy Divinity+ Rotation / Admin Restock units with Golden Seal when in stock
	AutoGoldenSeal = {
		Enabled = true,
		MinRarity = "Divinity",       -- Buys Divinity (and Above All if in stock) on Rotation or Admin Restock
		IncludeVariants = true,       -- Also buy offers with a Divinity+ variant (e.g. Ben 10 -> Alien X, Albedo -> Negative Heatblast)
		BuyPassesAboveReserve = true, -- When GoldenSealCount > ReserveForUnits, spend excess seals on Gamepasses / 5th Slot
		ReserveForUnits = 2,          -- Always keep at least 2 Golden Seals reserved for Divinity+ units
	},

	-- Auto Summon Star Shards (x10 on Normal tier whenever StarShardCount >= 50, until depleted)
	AutoSummon = {
		Enabled = true,
		Banner = "Starfall",
		Tier = "Normal",
		Count = 10,
		MinShards = 50,
		MaxRollsPerPass = 20,
	},

	-- Auto Craft Machine (craft using fragments until owning Luffy Sun God (Gear 6), then stop)
	AutoCraft = {
		Enabled = true,
		TargetUnit = "Luffy Sun God (Gear 6)",
		MaxSpinsPerPass = 15,
	},

	-- Auto Dragon Bolls (grab #1 & #2 on Lobby map + auto summon Shenran when holding all 7)
	AutoDragonBalls = {
		Enabled = true,
		CollectMapBalls = true,
		AutoSummon = true,
	},

	-- Auto Summon Krampus (when holding all 6 body parts and 3-day cooldown is ready)
	AutoKrampusSummon = {
		Enabled = true,
	},

	-- Inventory & Protection
	AutoLockRare = true,
	LockMinRarity = "Mythical",
	AutoSellTrash = true,
	SellWhenCapCount = 40,      -- Trigger sell when backpack count >= this
	TieredPurge = {
		Enabled = true,
		SupremeThreshold = 10,  -- If Supreme+ count (Placed + Backpack) > 10, unlock & sell ALL units below Supreme
		DivinityThreshold = 10, -- If Divinity+ count (Placed + Backpack) > 10, unlock & sell ALL units below Divinity
	},

	-- Cooldowns (seconds)
	Cooldowns = {
		Freebies = 60,
		Upgrades = 6,
		Shops = 10,
		Rebirth = 15,
		EquipBest = 8,
		Inventory = 12,
		TreadmillUpgrade = 8,
		AutoRoll = 5,
		EssencePasses = 15,
		GoldenSeal = 3,
		AutoSummon = 6,
		AutoCraft = 8,
		AutoSyringe = 8,
		DragonBallSummon = 10,
		KrampusSummon = 10,
	},

	-- Optional Discord Webhook
	Webhook = {
		Enabled = false,
		Url = "",
		IntervalMinutes = 15,
		NotifyOnRebirth = true,
		NotifyOnRarePull = true,
	},
}

local function isArrayTable(t)
	if type(t) ~= "table" then
		return false
	end
	local count = 0
	for k in pairs(t) do
		if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then
			return false
		end
		count += 1
	end
	return count > 0 and count == #t
end

local function deepMerge(defaults, overrides)
	if isArrayTable(defaults) then
		local src = type(overrides) == "table" and overrides or defaults
		local arr = {}
		for i = 1, #src do
			arr[i] = src[i]
		end
		return arr
	end

	local out = {}
	for k, v in pairs(defaults) do
		if type(v) == "table" then
			out[k] = deepMerge(v, type(overrides) == "table" and overrides[k] or nil)
		else
			if type(overrides) == "table" and overrides[k] ~= nil then
				out[k] = overrides[k]
			else
				out[k] = v
			end
		end
	end
	if type(overrides) == "table" then
		for k, v in pairs(overrides) do
			if out[k] == nil then
				if type(v) == "table" then
					out[k] = deepMerge({}, v)
				else
					out[k] = v
				end
			end
		end
	end
	return out
end

local Config = deepMerge(DefaultConfig, _G.KaiTanConfig)

local RarityRank = {
	Common = 1,
	Uncommon = 2,
	Rare = 3,
	Epic = 4,
	Legendary = 5,
	Mythic = 6,
	Mythical = 6,
	Cosmic = 7,
	Divine = 8,
	Omniversal = 9,
	Eternal = 10,
	Primordial = 11,
	Exclusive = 12,
	Godlike = 13,
	Absolute = 14,
	["???"] = 15,
	Immortal = 16,
	Supreme = 17,
	Divinity = 18,
	["Above All"] = 19,
	Boundless = 20,
}

-- ============================================================================
-- [2] CORE UTILITIES (Maid, Logger, Formatters)
-- ============================================================================
local Maid = {}
Maid.__index = Maid

function Maid.new()
	return setmetatable({ _items = {} }, Maid)
end

function Maid:Give(item)
	if item ~= nil then
		table.insert(self._items, item)
	end
	return item
end

function Maid:Clean()
	local items = self._items
	self._items = {}
	for _, item in ipairs(items) do
		local kind = typeof(item)
		if kind == "RBXScriptConnection" then
			pcall(function() item:Disconnect() end)
		elseif kind == "Instance" then
			pcall(function() item:Destroy() end)
		elseif kind == "thread" then
			if item ~= coroutine.running() then
				pcall(task.cancel, item)
			end
		elseif kind == "function" then
			pcall(item)
		end
	end
end

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
local function formatNum(n)
	if type(n) ~= "number" or n ~= n then
		return "0"
	end
	local abs = math.abs(n)
	if abs < 1000 then
		return tostring(math.floor(n + 0.5))
	end
	local idx = 1
	while abs >= 1000 and idx < #SUFFIXES do
		abs /= 1000
		idx += 1
	end
	return string.format("%.2f%s", (n < 0 and -abs or abs), SUFFIXES[idx])
end

local function formatDuration(seconds)
	local s = math.max(0, math.floor(seconds))
	local h = math.floor(s / 3600)
	local m = math.floor((s % 3600) / 60)
	local sec = s % 60
	return string.format("%02d:%02d:%02d", h, m, sec)
end

local function getRarityRank(rarity)
	if type(rarity) ~= "string" then
		return 0
	end
	return RarityRank[rarity] or 0
end

local function getCharacterParts()
	local char = LocalPlayer.Character
	if not char or not char.Parent then
		return nil, nil, nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hum or hum.Health <= 0 or not hrp or not hrp:IsA("BasePart") then
		return nil, nil, nil
	end
	return char, hum, hrp
end

-- ============================================================================
-- [3] GAME BRIDGE (Verified Live Game Interfaces)
-- ============================================================================
local GameBridge = {
	Remotes = nil,
	PlayerData = nil,
	ServerData = nil,
	SafeZoneUtil = nil,
	PlacementUtil = nil,
	Configs = {},
	_cachedPlot = nil,
}

local function safeRequire(inst)
	if not inst then
		return nil
	end
	local ok, mod = pcall(require, inst)
	if ok then
		return mod
	end
	return nil
end

function GameBridge.Init()
	local shared = ReplicatedStorage:WaitForChild("Shared", 15)
	if not shared then
		error("[KaiTan] ReplicatedStorage.Shared not found")
	end
	local modules = shared:FindFirstChild("Modules")
	local utilities = shared:FindFirstChild("Utilities")
	local configs = shared:FindFirstChild("Configs")

	GameBridge.Remotes = safeRequire(modules and modules:FindFirstChild("Remotes"))
	local dr = modules and modules:FindFirstChild("DataReceiver")
	GameBridge.PlayerData = safeRequire(dr and dr:FindFirstChild("PlayerData"))
	GameBridge.ServerData = safeRequire(dr and dr:FindFirstChild("ServerData"))
	GameBridge.SafeZoneUtil = safeRequire(utilities and utilities:FindFirstChild("SafeZoneUtil"))
	GameBridge.PlacementUtil = safeRequire(utilities and utilities:FindFirstChild("PlacementUtil"))
	GameBridge.TowerUtil = safeRequire(utilities and utilities:FindFirstChild("TowerUtil"))

	local dataFolder = shared:FindFirstChild("Data")
	if dataFolder then
		GameBridge.Configs.SkillConfig = safeRequire(dataFolder:FindFirstChild("SkillConfig"))
	end

	if configs then
		for _, name in ipairs({
			"StageConfig",
			"RebirthConfig",
			"LuckMachineConfig",
			"TreadmillConfig",
			"BaseUpgradeConfig",
			"PacksConfig",
			"SellConfig",
			"DailyRewardsConfig",
			"BackpackCapConfig",
			"SpeedConfig",
			"CharacterConfig",
			"CoachConfig",
			"AurasConfig",
			"TutorialConfig",
			"TowerConfig",
			"MutationConfig",
			"GradeConfig",
			"TraitConfig",
			"DungeonShopConfig",
			"RobuxShopConfig",
			"SummonConfig",
			"CraftMachineConfig",
			"RaidMenuConfig",
			"RaidModes",
			"KrampusConfig",
			"ShenronConfig",
		}) do
			GameBridge.Configs[name] = safeRequire(configs:FindFirstChild(name))
		end
	end

	-- Sync live official RarityRank from PacksConfig if available
	local packsCfg = GameBridge.Configs.PacksConfig
	if packsCfg and type(packsCfg.RarityRank) == "table" then
		for k, v in pairs(packsCfg.RarityRank) do
			if type(k) == "string" and type(v) == "number" then
				RarityRank[k] = v
			end
		end
	end
end

function GameBridge.GetRemote(namespace, name)
	if GameBridge.Remotes and type(GameBridge.Remotes.Get) == "function" then
		local ok, rem = pcall(GameBridge.Remotes.Get, namespace, name)
		if ok and rem then
			return rem
		end
	end
	local remRoot = ReplicatedStorage:FindFirstChild("Remotes")
	local folder = remRoot and remRoot:FindFirstChild(namespace)
	return folder and folder:FindFirstChild(name) or nil
end

function GameBridge.Invoke(namespace, name, ...)
	local rem = GameBridge.GetRemote(namespace, name)
	if not rem then
		return false, "REMOTE_NOT_FOUND:" .. namespace .. "." .. name
	end
	local args = { ... }
	return pcall(function()
		if type(rem) == "table" and type(rem.Invoke) == "function" then
			return rem:Invoke(table.unpack(args))
		elseif typeof(rem) == "Instance" and rem:IsA("RemoteFunction") then
			return rem:InvokeServer(table.unpack(args))
		end
		error("Unsupported invoke target")
	end)
end

function GameBridge.Fire(namespace, name, ...)
	local rem = GameBridge.GetRemote(namespace, name)
	if not rem then
		return false, "REMOTE_NOT_FOUND:" .. namespace .. "." .. name
	end
	local args = { ... }
	return pcall(function()
		if type(rem) == "table" and type(rem.Fire) == "function" then
			rem:Fire(table.unpack(args))
		elseif typeof(rem) == "Instance" and rem:IsA("RemoteEvent") then
			rem:FireServer(table.unpack(args))
		else
			error("Unsupported fire target")
		end
	end)
end

function GameBridge.GetData(key)
	if GameBridge.PlayerData and type(GameBridge.PlayerData.Get) == "function" then
		local ok, val = pcall(GameBridge.PlayerData.Get, key)
		if ok then
			return val
		end
	end
	return nil
end

function GameBridge.GetOwnPlot()
	if GameBridge._cachedPlot and GameBridge._cachedPlot.Parent then
		local pm = GameBridge._cachedPlot:FindFirstChild("PlotModel")
		if pm and pm:GetAttribute("PlotOwnerUserId") == LocalPlayer.UserId then
			return GameBridge._cachedPlot
		end
	end
	local plots = workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	for _, plot in ipairs(plots:GetChildren()) do
		local pm = plot:FindFirstChild("PlotModel")
		if pm and pm:GetAttribute("PlotOwnerUserId") == LocalPlayer.UserId then
			GameBridge._cachedPlot = plot
			return plot
		end
	end
	return nil
end

function GameBridge.GetSafeZonePart()
	local g = workspace:FindFirstChild("Game")
	return g and g:FindFirstChild("SafeZone") or nil
end

-- Computes real corridor doorway & Z-wall bounds from Stage1.Area so movement never hits BorderWalls
function GameBridge.GetCorridorBounds()
	local g = workspace:FindFirstChild("Game")
	local st1 = g and g:FindFirstChild("Packs") and g.Packs:FindFirstChild("Stage1")
	local area = st1 and st1:FindFirstChild("Area")
	if area and area:IsA("BasePart") then
		local centerZ = area.Position.Z
		local halfZ = math.max(20, area.Size.Z * 0.5 - 7)
		local gateX = area.Position.X - area.Size.X * 0.5 - 6
		return {
			GateX = gateX,
			CenterZ = centerZ,
			MinZ = centerZ - halfZ,
			MaxZ = centerZ + halfZ,
		}
	end
	return {
		GateX = 1212,
		CenterZ = -364.5,
		MinZ = -428,
		MaxZ = -302,
	}
end

function GameBridge.IsInSafeZone(pos)
	if GameBridge.SafeZoneUtil then
		local char = LocalPlayer.Character
		if not pos and char and type(GameBridge.SafeZoneUtil.ContainsCharacter) == "function" then
			local ok, inside = pcall(GameBridge.SafeZoneUtil.ContainsCharacter, char)
			if ok then
				return inside == true
			end
		elseif pos and type(GameBridge.SafeZoneUtil.ContainsPosition) == "function" then
			local ok, inside = pcall(GameBridge.SafeZoneUtil.ContainsPosition, pos)
			if ok then
				return inside == true
			end
		end
	end
	local sz = GameBridge.GetSafeZonePart()
	if sz and sz:IsA("BasePart") then
		local checkPos = pos
		if not checkPos then
			local _, _, hrp = getCharacterParts()
			checkPos = hrp and hrp.Position or nil
		end
		if checkPos then
			local rel = sz.CFrame:PointToObjectSpace(checkPos)
			local half = sz.Size * 0.5
			return math.abs(rel.X) <= half.X and math.abs(rel.Z) <= half.Z
		end
	end
	return false
end

function GameBridge.IsCarryingGift()
	return LocalPlayer:GetAttribute("CarryingGift") ~= nil
end

function GameBridge.IsCarryingDragonBall()
	if LocalPlayer:GetAttribute("CarryingDragonBall") ~= nil then
		return true
	end
	local char = LocalPlayer.Character
	if not char then
		return false
	end
	local gameFolder = workspace:FindFirstChild("Game")
	if not gameFolder then
		return false
	end
	for _, child in ipairs(gameFolder:GetChildren()) do
		if child:IsA("Model") and child:GetAttribute("DragonBall") ~= nil then
			local part = child.PrimaryPart or child:FindFirstChild("Ball")
			if part and part:IsA("BasePart") and not part.Anchored then
				local weld = part:FindFirstChildOfClass("WeldConstraint")
				if weld and weld.Part0 and weld.Part0:IsDescendantOf(char) then
					return true
				end
			end
		end
	end
	return false
end

function GameBridge.IsCarryingPack()
	if GameBridge.ServerData and type(GameBridge.ServerData.Get) == "function" then
		local ok, stealing = pcall(GameBridge.ServerData.Get, "Stealing")
		if ok and type(stealing) == "table" then
			local mine = stealing[tostring(LocalPlayer.UserId)]
			if mine ~= nil and mine ~= false then
				return true
			end
		end
	end
	return false
end

function GameBridge.IsBeingChased()
	local stageCfg = GameBridge.Configs.StageConfig
	local attrName = stageCfg and stageCfg.EnemyAudio and stageCfg.EnemyAudio.ChaseAttribute
	if type(attrName) == "string" then
		return LocalPlayer:GetAttribute(attrName) == true
	end
	return false
end

function GameBridge.IsTrainingTreadmill()
	if LocalPlayer:GetAttribute("DungeonTreadmill") ~= nil then
		return true
	end
	local tmCfg = GameBridge.Configs.TreadmillConfig
	local attrName = tmCfg and tmCfg.Training and tmCfg.Training.PlayerAttributeName
	if type(attrName) == "string" then
		return LocalPlayer:GetAttribute(attrName) ~= nil
	end
	return false
end

function GameBridge.GetCharacterWalkSpeed()
	local speedCfg = GameBridge.Configs.SpeedConfig
	if speedCfg and type(speedCfg.ToWalkSpeed) == "function" then
		local speed = tonumber(GameBridge.GetData("Speed")) or 0
		local slowMode = GameBridge.GetData(speedCfg.SlowModeDataName or "SlowMode") == true
		local ok, ws = pcall(speedCfg.ToWalkSpeed, speed, slowMode)
		if ok and type(ws) == "number" and ws > 0 then
			return ws
		end
	end
	return nil
end

function GameBridge.GetOrderedStages()
	local stageCfg = GameBridge.Configs.StageConfig
	local list = {}
	local packsRoot = workspace:FindFirstChild("Game") and workspace.Game:FindFirstChild("Packs")
	if not packsRoot then
		return list
	end
	for i = 1, 15 do
		local name = "Stage" .. tostring(i)
		local folder = packsRoot:FindFirstChild(name)
		if folder then
			local info = nil
			if stageCfg then
				if type(stageCfg.Get) == "function" then
					local ok, res = pcall(stageCfg.Get, name)
					if ok and type(res) == "table" then
						info = res
					end
				elseif type(stageCfg.Stages) == "table" then
					info = stageCfg.Stages[name]
				end
			end
			table.insert(list, {
				Index = i,
				Name = name,
				Folder = folder,
				RecommendedSpeed = (info and tonumber(info.RecommendedSpeed)) or 0,
				RuntimeEnabled = not info or info.RuntimeEnabled ~= false,
			})
		end
	end
	return list
end

-- Cache of top N rarities per stage name: { [stageName]: { set = { [rarity]: rank }, names = { string } } }
local _stageTopRarityCache = {}

function GameBridge.GetCharacterRarity(charName)
	if type(charName) ~= "string" then
		return nil
	end
	local charCfg = GameBridge.Configs.CharacterConfig
	if type(charCfg) == "table" then
		local def = (type(charCfg.Get) == "function" and charCfg.Get(charName))
			or (type(charCfg.Characters) == "table" and charCfg.Characters[charName])
			or charCfg[charName]
		if type(def) == "table" and type(def.Rarity) == "string" then
			return def.Rarity
		end
	end
	return nil
end

function GameBridge.GetCharacterIcon(charName)
	if type(charName) ~= "string" or charName == "" then
		return ""
	end
	local charCfg = GameBridge.Configs.CharacterConfig
	if type(charCfg) == "table" then
		local def = (type(charCfg.Get) == "function" and charCfg.Get(charName))
			or (type(charCfg.Characters) == "table" and charCfg.Characters[charName])
			or charCfg[charName]
		if type(def) == "table" then
			local icon = def.IconId or def.Icon or def.Image
			if type(icon) == "number" and icon > 0 then
				return "rbxassetid://" .. string.format("%.0f", icon)
			elseif type(icon) == "string" and icon ~= "" then
				return icon:find("rbxassetid://") and icon or ("rbxassetid://" .. icon)
			end
		end
	end
	return ""
end

function GameBridge.GetStageTopRarities(stageName, topN)
	topN = topN or Config.TopRaritiesPerStage or 3
	local cacheKey = stageName .. ":" .. tostring(topN)
	if _stageTopRarityCache[cacheKey] then
		return _stageTopRarityCache[cacheKey]
	end

	local packsCfg = GameBridge.Configs.PacksConfig
	local unique = {}
	if packsCfg and type(packsCfg.GetPacksForStage) == "function" then
		local ok, packs = pcall(packsCfg.GetPacksForStage, stageName)
		if ok and type(packs) == "table" then
			for _, entry in ipairs(packs) do
				local rarity = nil
				if type(entry) == "table" then
					rarity = entry.Rarity or GameBridge.GetCharacterRarity(entry.Name or entry.PackName)
				elseif type(entry) == "string" then
					rarity = GameBridge.GetCharacterRarity(entry)
				end
				if type(rarity) == "string" then
					unique[rarity] = getRarityRank(rarity)
				end
			end
		end
	end

	local sorted = {}
	for r, rank in pairs(unique) do
		table.insert(sorted, { Rarity = r, Rank = rank })
	end
	table.sort(sorted, function(a, b)
		return a.Rank > b.Rank
	end)

	local allowedSet = {}
	local allowedNames = {}
	for i = 1, math.min(topN, #sorted) do
		allowedSet[sorted[i].Rarity] = sorted[i].Rank
		table.insert(allowedNames, sorted[i].Rarity)
	end

	local result = { Set = allowedSet, Names = allowedNames }
	_stageTopRarityCache[cacheKey] = result
	return result
end

function GameBridge.GetBestRecommendedStage(speed)
	local stages = GameBridge.GetOrderedStages()
	local best = nil
	local stage1 = nil
	for _, st in ipairs(stages) do
		if st.Index == 1 then
			stage1 = st
		end
		if st.RuntimeEnabled and st.RecommendedSpeed > 0 and speed >= st.RecommendedSpeed then
			if not best or st.Index > best.Index then
				best = st
			end
		end
	end
	return best, stage1
end

function GameBridge.GetSnapshot()
	local cash = tonumber(GameBridge.GetData("Cash")) or 0
	local speed = tonumber(GameBridge.GetData("Speed")) or 0
	local rebirths = tonumber(GameBridge.GetData("Rebirths")) or 0
	local inv = GameBridge.GetData("Inventory")
	local placed = (type(inv) == "table" and type(inv.Packs) == "table" and type(inv.Packs.Placed) == "table") and inv.Packs.Placed or {}
	local backpack = (type(inv) == "table" and type(inv.Packs) == "table" and type(inv.Packs.Backpack) == "table") and inv.Packs.Backpack or {}

	local ls = LocalPlayer:FindFirstChild("leaderstats")
	local moneyPerSec = (ls and ls:FindFirstChild("Money/s") and tostring(ls["Money/s"].Value)) or "-"

	return {
		Cash = cash,
		Speed = speed,
		Rebirths = rebirths,
		MoneyPerSec = moneyPerSec,
		Placed = placed,
		Backpack = backpack,
		PlacedCount = #placed,
		BackpackCount = #backpack,
		TreadmillLevel = tostring(GameBridge.GetData("TreadmillLevel") or "Level1"),
		InSafeZone = GameBridge.IsInSafeZone(),
		BeingChased = GameBridge.IsBeingChased(),
		Training = GameBridge.IsTrainingTreadmill(),
	}
end

-- ============================================================================
-- [4] BOSS TRACKER & CHARACTER-SPEED STEERING MOVEMENT (NO BOSS COLLISION)
-- ============================================================================
local BossTracker = {
	_enemies = {}, -- { [Model]: BasePart (HumanoidRootPart) }
}

function BossTracker.Init(maid)
	table.clear(BossTracker._enemies)
	local packsRoot = workspace:FindFirstChild("Game") and workspace.Game:FindFirstChild("Packs")
	if not packsRoot then
		return
	end

	local function registerStage(stageFolder)
		local function checkChild(child)
			if child.Name == "Enemy" and child:IsA("Model") then
				local hrp = child:FindFirstChild("HumanoidRootPart") or child.PrimaryPart or child:FindFirstChildWhichIsA("BasePart")
				if hrp then
					BossTracker._enemies[child] = hrp
				end
			end
		end
		for _, c in ipairs(stageFolder:GetChildren()) do
			checkChild(c)
		end
		maid:Give(stageFolder.ChildAdded:Connect(checkChild))
		maid:Give(stageFolder.ChildRemoved:Connect(function(child)
			BossTracker._enemies[child] = nil
		end))
	end

	for _, stage in ipairs(packsRoot:GetChildren()) do
		registerStage(stage)
	end
	maid:Give(packsRoot.ChildAdded:Connect(registerStage))
end

function BossTracker.GetBossSnapshots(predictSeconds)
	local list = {}
	local dt = predictSeconds or Config.BossPredictSeconds
	for model, hrp in pairs(BossTracker._enemies) do
		if model.Parent and hrp.Parent then
			local pos = hrp.Position
			local vel = hrp.AssemblyLinearVelocity
			local flatVel = Vector3.new(vel.X, 0, vel.Z)
			table.insert(list, {
				Model = model,
				Pos = pos,
				PredictedPos = pos + flatVel * dt,
			})
		else
			BossTracker._enemies[model] = nil
		end
	end
	return list
end

function BossTracker.GetNearestBossDistance(point, bosses)
	local minDist = math.huge
	local nearestPos = nil
	for _, b in ipairs(bosses) do
		local d1 = Vector3.new(point.X - b.Pos.X, 0, point.Z - b.Pos.Z).Magnitude
		local d2 = Vector3.new(point.X - b.PredictedPos.X, 0, point.Z - b.PredictedPos.Z).Magnitude
		local d = math.min(d1, d2)
		if d < minDist then
			minDist = d
			nearestPos = b.Pos
		end
	end
	return minDist, nearestPos
end

-- Pure 2D segment-to-point distance on XZ plane
local function pointToSegmentDistXZ(p, a, b)
	local abx, abz = b.X - a.X, b.Z - a.Z
	local apx, apz = p.X - a.X, p.Z - a.Z
	local abLenSq = abx * abx + abz * abz
	if abLenSq < 1e-4 then
		return math.sqrt(apx * apx + apz * apz), 0
	end
	local t = math.clamp((apx * abx + apz * abz) / abLenSq, 0, 1)
	local cx, cz = a.X + abx * t, a.Z + abz * t
	local dx, dz = p.X - cx, p.Z - cz
	return math.sqrt(dx * dx + dz * dz), t
end

-- Pure steering function: ONLY avoids bosses IN FRONT of the movement direction (ignores bosses chasing from behind)
local function computeSafeWaypoint(myPos, goalPos, bosses, safeZonePos, avoidRadius, emergencyRadius)
	local toGoal = Vector3.new(goalPos.X - myPos.X, 0, goalPos.Z - myPos.Z)
	local goalDist = toGoal.Magnitude
	if goalDist < 0.5 then
		return goalPos, "ARRIVED", math.huge
	end
	local goalDir = toGoal / goalDist

	local nearestFrontDist = math.huge
	local frontBossPos = nil
	local repulsion = Vector3.zero

	-- Filter to ONLY bosses ahead of us along our movement direction (forwardDot > 0.15)
	local frontBosses = {}
	for _, b in ipairs(bosses) do
		local toCur = Vector3.new(b.Pos.X - myPos.X, 0, b.Pos.Z - myPos.Z)
		local toPred = Vector3.new(b.PredictedPos.X - myPos.X, 0, b.PredictedPos.Z - myPos.Z)
		local curDot = toCur.Magnitude > 0.01 and (toCur.Unit:Dot(goalDir)) or 1
		local predDot = toPred.Magnitude > 0.01 and (toPred.Unit:Dot(goalDir)) or 1

		-- Ignore bosses behind us (chasing from behind)
		if curDot > 0.15 or predDot > 0.15 then
			table.insert(frontBosses, b)
			for _, bPos in ipairs({ b.Pos, b.PredictedPos }) do
				local toB = Vector3.new(bPos.X - myPos.X, 0, bPos.Z - myPos.Z)
				local dist = toB.Magnitude
				local dot = dist > 0.01 and (toB.Unit:Dot(goalDir)) or 1
				if dot > 0.15 then
					if dist < nearestFrontDist then
						nearestFrontDist = dist
						frontBossPos = bPos
					end
					if dist < avoidRadius and dist > 0.01 then
						local strength = ((avoidRadius - dist) / avoidRadius) ^ 2
						repulsion += (-toB / dist) * (strength * 2.5)
					end
				end
			end
		end
	end

	-- No boss ahead of us -> run straight to goal
	if #frontBosses == 0 then
		return goalPos, "DIRECT", math.huge
	end

	-- Check if any forward boss blocks our path corridor
	local lookAheadDist = math.min(goalDist, avoidRadius * 1.6)
	local lookAheadPoint = Vector3.new(myPos.X + goalDir.X * lookAheadDist, myPos.Y, myPos.Z + goalDir.Z * lookAheadDist)

	local blockingBoss = nil
	local blockingDist = math.huge
	for _, b in ipairs(frontBosses) do
		local dCur = pointToSegmentDistXZ(b.Pos, myPos, lookAheadPoint)
		local dPred = pointToSegmentDistXZ(b.PredictedPos, myPos, lookAheadPoint)
		local d = math.min(dCur, dPred)
		if d < avoidRadius and d < blockingDist then
			blockingDist = d
			blockingBoss = (dPred < dCur) and b.PredictedPos or b.Pos
		end
	end

	-- If a boss ahead is right in front of us (emergency distance), sidestep hard around it
	if nearestFrontDist < emergencyRadius and frontBossPos then
		local toBoss = Vector3.new(frontBossPos.X - myPos.X, 0, frontBossPos.Z - myPos.Z)
		local fwd = toBoss.Magnitude > 0.01 and toBoss.Unit or goalDir
		local leftTangent = Vector3.new(-fwd.Z, 0, fwd.X)
		local rightTangent = Vector3.new(fwd.Z, 0, -fwd.X)
		local leftCand = Vector3.new(myPos.X + leftTangent.X * 18, myPos.Y, myPos.Z + leftTangent.Z * 18)
		local rightCand = Vector3.new(myPos.X + rightTangent.X * 18, myPos.Y, myPos.Z + rightTangent.Z * 18)
		local leftClear = BossTracker.GetNearestBossDistance(leftCand, frontBosses)
		local rightClear = BossTracker.GetNearestBossDistance(rightCand, frontBosses)
		local side = (leftClear >= rightClear) and leftTangent or rightTangent
		local dodgeDir = (side * 0.85 + goalDir * 0.25).Unit
		return Vector3.new(myPos.X + dodgeDir.X * 18, myPos.Y, myPos.Z + dodgeDir.Z * 18), "EMERGENCY_DODGE", nearestFrontDist
	end

	if blockingBoss or repulsion.Magnitude > 0.05 then
		local refBoss = blockingBoss or frontBossPos
		local toBoss = Vector3.new(refBoss.X - myPos.X, 0, refBoss.Z - myPos.Z)
		local fwd = toBoss.Magnitude > 0.01 and toBoss.Unit or goalDir
		local leftTangent = Vector3.new(-fwd.Z, 0, fwd.X)
		local rightTangent = Vector3.new(fwd.Z, 0, -fwd.X)

		local stepDist = math.min(18, math.max(10, goalDist))
		local leftCand = Vector3.new(myPos.X + (leftTangent.X * 0.75 + goalDir.X * 0.25) * stepDist, myPos.Y, myPos.Z + (leftTangent.Z * 0.75 + goalDir.Z * 0.25) * stepDist)
		local rightCand = Vector3.new(myPos.X + (rightTangent.X * 0.75 + goalDir.X * 0.25) * stepDist, myPos.Y, myPos.Z + (rightTangent.Z * 0.75 + goalDir.Z * 0.25) * stepDist)

		local leftClear = BossTracker.GetNearestBossDistance(leftCand, frontBosses)
		local rightClear = BossTracker.GetNearestBossDistance(rightCand, frontBosses)

		local leftScore = leftClear - (Vector3.new(leftCand.X - goalPos.X, 0, leftCand.Z - goalPos.Z).Magnitude * 0.15)
		local rightScore = rightClear - (Vector3.new(rightCand.X - goalPos.X, 0, rightCand.Z - goalPos.Z).Magnitude * 0.15)
		local chosenTangent = (leftScore >= rightScore) and leftTangent or rightTangent

		local steerDir = (goalDir * 0.50 + chosenTangent * 0.80 + repulsion)
		if steerDir.Magnitude < 0.01 then
			steerDir = chosenTangent
		else
			steerDir = steerDir.Unit
		end

		local waypoint = Vector3.new(myPos.X + steerDir.X * stepDist, myPos.Y, myPos.Z + steerDir.Z * stepDist)
		return waypoint, "AVOIDING_BOSS", nearestFrontDist
	end

	return goalPos, "DIRECT", nearestFrontDist
end

local Movement = {
	LastBossDist = math.huge,
	LastSteerMode = "IDLE",
}

local function isCharacterDisabled(char, hum)
	if not char or not hum or hum.Health <= 0 then
		return true
	end
	if hum.PlatformStand or char:GetAttribute("Ragdolled") == true or char:GetAttribute("Trapped") == true then
		return true
	end
	return false
end

-- Waits cleanly if knocked back / ragdolled / respawning after a boss hit
local function waitUntilRecovered(isActiveFn, maxWait)
	local deadline = os.clock() + (maxWait or 6)
	while isActiveFn() and os.clock() < deadline do
		local char, hum, hrp = getCharacterParts()
		if char and hum and hrp and not isCharacterDisabled(char, hum) then
			return true
		end
		task.wait(0.12)
	end
	return false
end

-- Horizontal wall raycast to slide around obstacles instead of pushing into walls
local wallRayParams = RaycastParams.new()
wallRayParams.FilterType = Enum.RaycastFilterType.Exclude
wallRayParams.IgnoreWater = true

local function avoidWallObstacle(myPos, waypoint, bounds)
	local dirXZ = Vector3.new(waypoint.X - myPos.X, 0, waypoint.Z - myPos.Z)
	local dist = dirXZ.Magnitude
	if dist < 1.5 then
		return waypoint
	end
	local unit = dirXZ / dist
	local checkDist = math.min(10, dist)

	local filterList = {}
	if LocalPlayer.Character then
		table.insert(filterList, LocalPlayer.Character)
	end
	local g = workspace:FindFirstChild("Game")
	if g then
		local packs = g:FindFirstChild("Packs")
		if packs then table.insert(filterList, packs) end
	end
	local xmas = workspace:FindFirstChild("ChristmasGifts")
	if xmas then table.insert(filterList, xmas) end
	wallRayParams.FilterDescendantsInstances = filterList

	local origin = myPos + Vector3.new(0, 1.2, 0)
	local hit = workspace:Raycast(origin, unit * checkDist, wallRayParams)
	if hit and hit.Instance and hit.Instance.CanCollide then
		local n = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
		if n.Magnitude > 0.05 then
			n = n.Unit
			local t1 = Vector3.new(-n.Z, 0, n.X)
			local t2 = Vector3.new(n.Z, 0, -n.X)
			-- Pick tangent that moves closer to goal (or toward corridor center)
			local chosen = (t1:Dot(unit) >= t2:Dot(unit)) and t1 or t2
			local slid = myPos + (chosen * 12) + (n * 4)
			if bounds and myPos.X >= bounds.GateX - 5 then
				slid = Vector3.new(slid.X, myPos.Y, math.clamp(slid.Z, bounds.MinZ, bounds.MaxZ))
			end
			return Vector3.new(slid.X, myPos.Y, slid.Z)
		end
	end
	return waypoint
end

-- Walks normally using Humanoid:MoveTo (character's real WalkSpeed) while routing around walls & forward bosses
function Movement.RunToSafe(getGoalPos, options)
	options = options or {}
	local arriveDist = options.ArriveDist or 6
	local timeout = options.Timeout or 35
	local abortOnEmergency = options.AbortOnEmergency == true
	local isActiveFn = options.IsActive or function() return true end

	local startedAt = os.clock()
	local lastPos = nil
	local stuckSince = os.clock()
	local safeZone = GameBridge.GetSafeZonePart()
	local safeZonePos = safeZone and safeZone.Position or nil
	local bounds = GameBridge.GetCorridorBounds()

	while isActiveFn() do
		if os.clock() - startedAt > timeout then
			return false, "TIMEOUT"
		end

		local char, hum, hrp = getCharacterParts()
		if not char or not hum or not hrp then
			return false, "NO_CHARACTER"
		end
		if isCharacterDisabled(char, hum) then
			return false, "HIT_BY_BOSS"
		end

		local rawGoal = type(getGoalPos) == "function" and getGoalPos() or getGoalPos
		if typeof(rawGoal) ~= "Vector3" then
			return false, "TARGET_LOST"
		end

		local myPos = hrp.Position
		local flatDist = Vector3.new(rawGoal.X - myPos.X, 0, rawGoal.Z - myPos.Z).Magnitude
		if flatDist <= arriveDist then
			hum:MoveTo(myPos)
			-- Zero horizontal momentum so character stops dead-still right at the card/gift without overshooting
			local vel = hrp.AssemblyLinearVelocity
			hrp.AssemblyLinearVelocity = Vector3.new(0, vel.Y, 0)
			Movement.LastSteerMode = "ARRIVED"
			return true, "ARRIVED"
		end

		-- Corridor Gate Routing: never slam into the chokepoint wall at X = GateX when crossing Lobby <-> Stages
		local effectiveGoal = rawGoal
		local crossingOut = (myPos.X < bounds.GateX) and (rawGoal.X > bounds.GateX + 5)
		local crossingIn = (myPos.X > bounds.GateX + 5) and (rawGoal.X < bounds.GateX)
		if crossingOut and (myPos.Z < bounds.MinZ + 4 or myPos.Z > bounds.MaxZ - 4) then
			effectiveGoal = Vector3.new(bounds.GateX - 10, myPos.Y, math.clamp(myPos.Z, bounds.MinZ + 8, bounds.MaxZ - 8))
		elseif crossingIn and (rawGoal.Z < bounds.MinZ + 4 or rawGoal.Z > bounds.MaxZ - 4) then
			effectiveGoal = Vector3.new(bounds.GateX - 14, myPos.Y, math.clamp(rawGoal.Z, bounds.MinZ + 8, bounds.MaxZ - 8))
		end

		-- Speed Control: full character speed at cruise, smooth proportional braking near target to prevent overshooting
		local maxWs = GameBridge.GetCharacterWalkSpeed() or hum.WalkSpeed
		local brakeStartDist = math.clamp(maxWs * 0.22, 16, 75)
		local desiredWs = maxWs
		local inBrakeZone = (effectiveGoal == rawGoal) and (flatDist <= brakeStartDist) and (options.PrecisionStop ~= false)
		if inBrakeZone then
			desiredWs = math.clamp(flatDist * 4.5, 16, maxWs)
		end
		if math.abs(hum.WalkSpeed - desiredWs) > 1 then
			hum.WalkSpeed = desiredWs
		end

		local bosses = BossTracker.GetBossSnapshots(Config.BossPredictSeconds)
		local waypoint, steerMode, bossDist = computeSafeWaypoint(
			myPos,
			effectiveGoal,
			bosses,
			safeZonePos,
			Config.BossAvoidRadius,
			Config.BossEmergencyRadius
		)

		-- Clamp steering waypoint inside stage corridor Z bounds so boss dodging never hits BorderWalls
		if myPos.X >= bounds.GateX - 4 and effectiveGoal.X >= bounds.GateX - 4 then
			waypoint = Vector3.new(waypoint.X, waypoint.Y, math.clamp(waypoint.Z, bounds.MinZ, bounds.MaxZ))
		end

		-- Raycast wall check to slide cleanly around any solid wall/fence
		waypoint = avoidWallObstacle(myPos, waypoint, bounds)

		Movement.LastBossDist = bossDist
		Movement.LastSteerMode = steerMode

		if steerMode == "EMERGENCY_DODGE" and abortOnEmergency then
			hum:MoveTo(waypoint)
			return false, "BOSS_EMERGENCY"
		end

		-- Stuck detection: jump + steer toward corridor center / open side if stationary
		if lastPos and (Vector3.new(myPos.X - lastPos.X, 0, myPos.Z - lastPos.Z).Magnitude < 1.2) then
			if os.clock() - stuckSince >= Config.StuckTimeout then
				hum.Jump = true
				local toCenterZ = (bounds.CenterZ - myPos.Z)
				local escapeZ = math.abs(toCenterZ) > 5 and (math.sign(toCenterZ) * 14) or ((math.random() > 0.5 and 1 or -1) * 12)
				hum:MoveTo(Vector3.new(myPos.X + (rawGoal.X >= myPos.X and 8 or -8), myPos.Y, myPos.Z + escapeZ))
				stuckSince = os.clock()
				task.wait(0.25)
			end
		else
			lastPos = myPos
			stuckSince = os.clock()
		end

		hum:MoveTo(waypoint)
		task.wait(inBrakeZone and 0.025 or Config.MoveStepInterval)
	end

	return false, "CANCELLED"
end

function Movement.RetreatToSafeZone(isActiveFn)
	local sz = GameBridge.GetSafeZonePart()
	if not sz then
		return false
	end
	if GameBridge.IsInSafeZone() then
		return true
	end
	local ok = Movement.RunToSafe(function()
		local _, _, hrp = getCharacterParts()
		if not hrp then
			return sz.Position
		end
		-- Aim for nearest edge inside SafeZone
		local rel = sz.CFrame:PointToObjectSpace(hrp.Position)
		local half = sz.Size * 0.5
		local clamped = Vector3.new(
			math.clamp(rel.X, -math.max(0, half.X - 6), math.max(0, half.X - 6)),
			0,
			math.clamp(rel.Z, -math.max(0, half.Z - 6), math.max(0, half.Z - 6))
		)
		return sz.CFrame:PointToWorldSpace(clamped)
	end, {
		ArriveDist = 8,
		Timeout = 20,
		AbortOnEmergency = false, -- Keep escaping toward SafeZone even during emergency
		PrecisionStop = false,    -- Keep full speed all the way into SafeZone
		IsActive = function()
			return isActiveFn() and not GameBridge.IsInSafeZone()
		end,
	})
	return ok or GameBridge.IsInSafeZone()
end

-- ============================================================================
-- [5] SESSION STATS & RUNTIME STATE
-- ============================================================================
local Session = {
	StartedAt = os.clock(),
	Running = false,
	Paused = false,
	RunId = 0,
	CurrentState = "Init",
	Detail = "Bootstrapping...",
	Render3DEnabled = not Config.Disable3DRender,
	Counts = {
		PacksGrabbed = 0,
		PacksPlaced = 0,
		PacksOpened = 0,
		GiftsGrabbed = 0,
		GiftsOpened = 0,
		DungeonsRun = 0,
		PotionsUsed = 0,
		ItemsSold = 0,
		ShopBuys = 0,
		Upgrades = 0,
		Rebirths = 0,
		TreadmillBoosts = 0,
	},
	Dungeon = {
		Active = false,
		Floor = 0,
		Ended = false,
		LastRunAt = 0,
		RotationIndex = 1,
		RotationRunsDone = 0,
		InBurst = false,
		CurrentName = "",
	},
	LastRun = {}, -- Cooldown tracker by key
}

local function canRunCooldown(key, seconds)
	local now = os.clock()
	if now - (Session.LastRun[key] or 0) >= seconds then
		Session.LastRun[key] = now
		return true
	end
	return false
end

-- ============================================================================
-- [6] WEBHOOK MODULE (Optional)
-- ============================================================================
local Webhook = {}

local function getHttpRequest()
	return request or http_request or (syn and syn.request) or (fluxus and fluxus.request)
end

function Webhook.Send(title, description, color)
	if not (Config.Webhook and Config.Webhook.Enabled and type(Config.Webhook.Url) == "string" and Config.Webhook.Url ~= "") then
		return
	end
	local reqFn = getHttpRequest()
	if not reqFn then
		return
	end
	local payload = {
		embeds = {
			{
				title = title,
				description = description,
				color = color or 5793266,
				footer = { text = string.format("%s | Uptime %s", LocalPlayer.Name, formatDuration(os.clock() - Session.StartedAt)) },
			},
		},
	}
	task.spawn(function()
		pcall(function()
			reqFn({
				Url = Config.Webhook.Url,
				Method = "POST",
				Headers = { ["Content-Type"] = "application/json" },
				Body = HttpService:JSONEncode(payload),
			})
		end)
	end)
end

-- ============================================================================
-- [7] BACKGROUND SERVICES (AntiAFK, PerfBoost, Treadmill Boost Auto-Combo)
-- ============================================================================
local function startBackgroundServices(maid)
	-- Anti-AFK
	if Config.AntiAfk then
		maid:Give(LocalPlayer.Idled:Connect(function()
			pcall(function()
				VirtualUser:CaptureController()
				VirtualUser:ClickButton2(Vector2.new())
			end)
		end))
	end

	-- Auto-Rejoin on disconnect prompt
	if Config.AutoRejoinOnDisconnect then
		maid:Give(GuiService.ErrorMessageChanged:Connect(function(msg)
			if type(msg) == "string" and msg ~= "" then
				task.delay(2, function()
					pcall(function()
						TeleportService:Teleport(game.PlaceId, LocalPlayer)
					end)
				end)
			end
		end))
	end

	-- FPS Cap Lock (anti-bounceback: re-applies on focus change + every 3s, restores on stop)
	if type(Config.FpsCap) == "number" and Config.FpsCap > 0 then
		local targetFps = math.floor(Config.FpsCap)
		local hasSetFpsCap = type(setfpscap) == "function"

		local function applyFpsCap()
			if hasSetFpsCap then
				pcall(setfpscap, targetFps)
			end
		end

		applyFpsCap()

		if hasSetFpsCap then
			maid:Give(UserInputService.WindowFocused:Connect(applyFpsCap))
			maid:Give(UserInputService.WindowFocusReleased:Connect(applyFpsCap))
			maid:Give(task.spawn(function()
				while Session.Running do
					applyFpsCap()
					task.wait(3)
				end
			end))
			maid:Give(function()
				pcall(setfpscap, 0)
			end)
		end
	end

	-- Performance / 3D Render toggle
	pcall(function()
		RunService:Set3dRenderingEnabled(Session.Render3DEnabled)
	end)
	maid:Give(function()
		pcall(function()
			RunService:Set3dRenderingEnabled(true)
		end)
	end)

	-- Apply built-in game settings sequentially (with throttle + skip already-set) so server never rate-limits them
	local function applySettingsBatch(pairsList)
		local cur = GameBridge.GetData("Settings")
		for _, pair in ipairs(pairsList) do
			local id, val = pair[1], pair[2]
			if type(cur) ~= "table" or cur[id] ~= val then
				local ok, res = GameBridge.Invoke("Settings", "Update", { Id = id, Value = val })
				if not ok or res == false then
					task.wait(0.35)
					GameBridge.Invoke("Settings", "Update", { Id = id, Value = val })
				end
				task.wait(0.18)
			end
		end
	end

	task.spawn(function()
		local queue = {}
		if Config.SkipCutscenes then
			table.insert(queue, { "DungeonNoCutscenes", true })
			table.insert(queue, { "RarityCinematics", false })
			table.insert(queue, { "FastOpening", true })
		end
		if Config.PotatoMode or Config.LowGraphics then
			for _, pair in ipairs({
				{ "PerformanceMode", true },
				{ "DungeonPotato", true },
				{ "DungeonVFX", false },
				{ "DungeonOverheads", false },
				{ "DungeonDamageNumbers", false },
				{ "DungeonSkillNames", false },
				{ "HideOthersUnits", true },
				{ "HideOtherAuras", true },
				{ "HideMyAura", true },
				{ "HideOthersPacks", true },
				{ "ViewUnitsAuras", false },
				{ "CameraShake", false },
				{ "Vibrations", false },
			}) do
				table.insert(queue, pair)
			end
		end
		applySettingsBatch(queue)
	end)

	-- Ultra Potato Mode (maximum FPS, stripped visuals/textures/shadows/VFX)
	if Config.PotatoMode or Config.LowGraphics then

		-- Strip Lighting & Terrain
		pcall(function()
			Lighting.GlobalShadows = false
			Lighting.FogEnd = 9e9
			Lighting.FogStart = 9e9
			Lighting.Brightness = 1.5
			Lighting.EnvironmentDiffuseScale = 0
			Lighting.EnvironmentSpecularScale = 0
			for _, eff in ipairs(Lighting:GetChildren()) do
				if eff:IsA("PostEffect") or eff:IsA("Atmosphere") or eff:IsA("Clouds") then
					if eff:IsA("PostEffect") then
						eff.Enabled = false
					else
						pcall(function() eff:Destroy() end)
					end
				end
			end
		end)
		pcall(function()
			local terrain = workspace:FindFirstChildOfClass("Terrain")
			if terrain then
				terrain.WaterWaveSize = 0
				terrain.WaterWaveSpeed = 0
				terrain.WaterReflectance = 0
				terrain.WaterTransparency = 0
				if type(sethiddenproperty) == "function" then
					pcall(sethiddenproperty, terrain, "Decoration", false)
				end
			end
		end)
		pcall(function()
			settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
		end)

		local function stripVisualInstance(inst)
			if inst:IsA("ParticleEmitter") or inst:IsA("Trail") or inst:IsA("Beam")
				or inst:IsA("Fire") or inst:IsA("Smoke") or inst:IsA("Sparkles") then
				inst.Enabled = false
			elseif inst:IsA("PointLight") or inst:IsA("SpotLight") or inst:IsA("SurfaceLight") then
				inst.Enabled = false
			elseif inst:IsA("Decal") or inst:IsA("Texture") then
				inst.Transparency = 1
			elseif inst:IsA("SurfaceAppearance") then
				pcall(function() inst:Destroy() end)
			elseif Config.PotatoMode and inst:IsA("BasePart") then
				inst.CastShadow = false
				inst.Material = Enum.Material.SmoothPlastic
				inst.Reflectance = 0
				if inst:IsA("MeshPart") then
					pcall(function() inst.TextureID = "" end)
				end
			end
		end

		local function safeQueryDescendants(root, selector)
			if type(root.QueryDescendants) == "function" then
				local okQ, resQ = pcall(root.QueryDescendants, root, selector)
				if okQ and type(resQ) == "table" then
					return resQ
				end
			end
			local okD, resD = pcall(root.GetDescendants, root)
			return (okD and type(resD) == "table") and resD or {}
		end

		-- Hide heavy decoration/VFX containers immediately
		for _, folderName in ipairs({ "Decorations", "ClientEffects", "BaseStyleDecor", "BaseStyleVfx", "UltFx", "ChristmasGiftFx" }) do
			local folder = workspace:FindFirstChild(folderName)
			if folder then
				for _, d in ipairs(safeQueryDescendants(folder, "BasePart,ParticleEmitter,Trail,Beam")) do
					if d:IsA("BasePart") then
						d.LocalTransparencyModifier = 1
						d.CastShadow = false
					else
						pcall(stripVisualInstance, d)
					end
				end
			end
		end

		-- Time-budgeted sweep over Workspace so applying Potato Mode never freezes the client
		if Config.PotatoMode then
			maid:Give(task.spawn(function()
				local list = safeQueryDescendants(workspace, "BasePart,ParticleEmitter,Trail,Beam,Fire,Smoke,Sparkles,Decal,Texture,SurfaceAppearance,PointLight,SpotLight,SurfaceLight")
				local t0 = os.clock()
				for _, inst in ipairs(list) do
					if not Session.Running then
						break
					end
					if inst.Parent then
						pcall(stripVisualInstance, inst)
					end
					if os.clock() - t0 >= 0.008 then
						task.wait()
						t0 = os.clock()
					end
				end
			end))
		end

		-- Lightweight DescendantAdded hook to kill newly spawned VFX/particles/lights/textures
		maid:Give(workspace.DescendantAdded:Connect(function(inst)
			if not Session.Running then
				return
			end
			pcall(stripVisualInstance, inst)
		end))
	end

	-- Universal Cutscene / Cinematic Skipper
	if Config.SkipCutscenes then
		task.spawn(function()
			-- Fire all known cinematic finish/skip remotes
			GameBridge.Fire("Intro", "Finished")
			GameBridge.Fire("UpdateCinematic", "Finished")
			GameBridge.Fire("Towers", "IntroDone")
			GameBridge.Fire("Christmas", "IntroSeen")
			GameBridge.Fire("UpdateLog", "Seen")
			pcall(function()
				LocalPlayer:SetAttribute("IntroCinematic", "Skip")
				LocalPlayer:SetAttribute("UpdateCinematic", "Skip")
			end)
		end)

		-- Instant skip pack-open roll animation by immediately acknowledging Packs.Opened
		local packOpenRem = GameBridge.GetRemote("Packs", "Open")
		if packOpenRem then
			local function onPackOpen(data)
				if not Session.Running or not Config.SkipCutscenes then
					return
				end
				if type(data) == "table" and type(data.PackId) == "string" then
					task.defer(function()
						GameBridge.Fire("Packs", "Opened", data.PackId)
					end)
				end
			end
			if type(packOpenRem) == "table" and type(packOpenRem.Connect) == "function" then
				local ok, conn = pcall(function() return packOpenRem:Connect(onPackOpen) end)
				if ok and conn then maid:Give(conn) end
			elseif typeof(packOpenRem) == "Instance" and packOpenRem:IsA("RemoteEvent") then
				maid:Give(packOpenRem.OnClientEvent:Connect(onPackOpen))
			end
		end

		-- Keep camera free if a cinematic hijacks CameraType to Scriptable, and hide fade overlays
		local cam = workspace.CurrentCamera
		if cam then
			maid:Give(cam:GetPropertyChangedSignal("CameraType"):Connect(function()
				if Session.Running and Config.SkipCutscenes and cam.CameraType == Enum.CameraType.Scriptable then
					task.defer(function()
						if cam.CameraType == Enum.CameraType.Scriptable then
							cam.CameraType = Enum.CameraType.Custom
						end
					end)
				end
			end))
		end
		local pg = LocalPlayer:FindFirstChild("PlayerGui")
		if pg then
			local function hideFadeGui(gui)
				if gui:IsA("ScreenGui") and (gui.Name == "DungeonFade" or gui.Name:find("Cinematic")) then
					gui.Enabled = false
				elseif gui:IsA("ScreenGui") and gui:FindFirstChild("ClickAnywhereMSG") then
					-- Auto-close Discover ("Click Anywhere To Continue") popup cleanly
					pcall(function()
						gui.Enabled = false
						gui:Destroy()
					end)
				end
			end
			for _, g in ipairs(pg:GetChildren()) do
				hideFadeGui(g)
			end
			maid:Give(pg.ChildAdded:Connect(hideFadeGui))
		end

		-- Also disable Discover module directly so its own Destroying cleanup unsubscribes & resets FOV
		task.spawn(function()
			local uiFolder = ReplicatedStorage:FindFirstChild("UI")
			local uiMods = uiFolder and uiFolder:FindFirstChild("Modules")
			local discoverMod = safeRequire(uiMods and uiMods:FindFirstChild("Discover"))
			if type(discoverMod) == "table" and typeof(discoverMod.UI) == "Instance" then
				pcall(function()
					discoverMod.UI.Enabled = false
					discoverMod.UI:Destroy()
				end)
			end
		end)
	end

	-- Event-driven Treadmill Boost Auto-Responder (100% combo whenever training)
	local boostRem = GameBridge.GetRemote("Treadmill", "Boost")
	if boostRem then
		local function handleBoostToken(token)
			if not Session.Running or Session.Paused or not Config.AutoTreadmillBoost then
				return
			end
			if type(token) == "string" and token ~= "" and GameBridge.IsTrainingTreadmill() then
				task.delay(0.08, function()
					if Session.Running and not Session.Paused and GameBridge.IsTrainingTreadmill() then
						GameBridge.Fire("Treadmill", "Boost", token)
						Session.Counts.TreadmillBoosts += 1
					end
				end)
			end
		end

		if type(boostRem) == "table" and type(boostRem.Connect) == "function" then
			local ok, conn = pcall(function()
				return boostRem:Connect(handleBoostToken)
			end)
			if ok and conn then
				maid:Give(conn)
			end
		elseif typeof(boostRem) == "Instance" and boostRem:IsA("RemoteEvent") then
			maid:Give(boostRem.OnClientEvent:Connect(handleBoostToken))
		end
	end

	-- Event-driven Towers/Dungeon Event & State Listeners
	local END_EVENT_KINDS = {
		Ended = true,
		End = true,
		Defeat = true,
		Lose = true,
		Lost = true,
		Victory = true,
		Win = true,
		Summary = true,
		Result = true,
		Results = true,
		Finish = true,
		Finished = true,
		GameOver = true,
		Complete = true,
		Completed = true,
	}

	local towerEventRem = GameBridge.GetRemote("Towers", "Event")
	if towerEventRem then
		local function onTowerEvent(ev)
			if type(ev) ~= "table" then
				return
			end
			local kind = ev.Kind
			if kind == "Floor" and ev.Floor ~= nil then
				Session.Dungeon.Floor = tonumber(ev.Floor) or Session.Dungeon.Floor
			elseif kind == "Enter" or kind == "Start" or kind == "Spawn" then
				Session.Dungeon.Active = true
				Session.Dungeon.Ended = false
			elseif (type(kind) == "string" and END_EVENT_KINDS[kind]) or ev.Result ~= nil or ev.Victory ~= nil or ev.Won ~= nil then
				Session.Dungeon.Active = false
				Session.Dungeon.Ended = true
				if game.PlaceId ~= 133151378618377 and Config.AutoDungeon and Config.AutoDungeon.Mode ~= "DungeonOnly" then
					task.defer(function()
						GameBridge.Fire("Towers", "SetAutoReplay", false)
						GameBridge.Fire("Towers", "Exit")
					end)
				end
			end
		end
		if type(towerEventRem) == "table" and type(towerEventRem.Connect) == "function" then
			local ok, conn = pcall(function()
				return towerEventRem:Connect(onTowerEvent)
			end)
			if ok and conn then
				maid:Give(conn)
			end
		elseif typeof(towerEventRem) == "Instance" and towerEventRem:IsA("RemoteEvent") then
			maid:Give(towerEventRem.OnClientEvent:Connect(onTowerEvent))
		end
	end

	local towerStateRem = GameBridge.GetRemote("Towers", "State")
	if towerStateRem then
		local function onTowerState(state)
			if type(state) == "table" then
				local active = state.Active == true or state.InFight == true or state.Running == true
				local ended = state.Ended == true or state.Finished == true or state.Result ~= nil or state.Active == false
				if state.Floor ~= nil then
					Session.Dungeon.Floor = tonumber(state.Floor) or Session.Dungeon.Floor
				end
				if ended then
					Session.Dungeon.Active = false
					Session.Dungeon.Ended = true
				elseif active then
					Session.Dungeon.Active = true
					Session.Dungeon.Ended = false
				end
			elseif state == nil or state == false then
				Session.Dungeon.Active = false
				Session.Dungeon.Ended = true
			end
		end
		if type(towerStateRem) == "table" and type(towerStateRem.Connect) == "function" then
			local ok, conn = pcall(function()
				return towerStateRem:Connect(onTowerState)
			end)
			if ok and conn then
				maid:Give(conn)
			end
		elseif typeof(towerStateRem) == "Instance" and towerStateRem:IsA("RemoteEvent") then
			maid:Give(towerStateRem.OnClientEvent:Connect(onTowerState))
		end
	end

	-- Periodic Webhook thread
	if Config.Webhook.Enabled and (Config.Webhook.IntervalMinutes or 0) > 0 then
		maid:Give(task.spawn(function()
			while Session.Running do
				task.wait(math.max(60, Config.Webhook.IntervalMinutes * 60))
				if not Session.Running then
					break
				end
				local snap = GameBridge.GetSnapshot()
				Webhook.Send(
					"Kai Tan Status Report",
					string.format(
						"**Cash:** %s (%s/s)\n**Speed:** %s\n**Rebirths:** %d\n**Packs Grabbed:** %d | **Opened:** %d | **Sold:** %d",
						formatNum(snap.Cash),
						snap.MoneyPerSec,
						formatNum(snap.Speed),
						snap.Rebirths,
						Session.Counts.PacksGrabbed,
						Session.Counts.PacksOpened,
						Session.Counts.ItemsSold
					),
					3447003
				)
			end
		end))
	end
end

-- ============================================================================
-- [8] FEATURE MODULES
-- ============================================================================

-- 8.0 Smart Auto Use Potion & Smart Auto-Pause Manager
local _potionPausedState = {} -- { [kind]: boolean }

local function parsePotionAttr(attrName)
	-- Matches e.g. "SpeedPotionX3_90Count", "LuckPotionX2.5_30Count", "DungeonGemsPotionX3_150Count"
	if type(attrName) ~= "string" or not attrName:match("Count$") then
		return nil
	end
	local id = attrName:sub(1, #attrName - 5)
	local kind, multStr = id:match("^([A-Za-z]+)PotionX([%d%.]+)_")
	if not kind or not multStr then
		return nil
	end
	return id, kind, tonumber(multStr) or 1
end

local function findBestOwnedPotion(kind, preferHighest)
	local bestId, bestMult = nil, nil
	for attrName, count in pairs(LocalPlayer:GetAttributes()) do
		if type(count) == "number" and count > 0 then
			local id, pKind, mult = parsePotionAttr(attrName)
			if id and pKind == kind then
				if not bestId or (preferHighest and mult > bestMult) or (not preferHighest and mult < bestMult) then
					bestId = id
					bestMult = mult
				end
			end
		end
	end
	return bestId, bestMult
end

local function setPotionPaused(kind, paused)
	if _potionPausedState[kind] == paused then
		return
	end
	local ok = GameBridge.Invoke("Potions", "Pause", { Kind = kind, Paused = paused })
	if ok then
		_potionPausedState[kind] = paused
	end
end

local function syncPotions(activeKinds)
	local cfg = Config.AutoPotions
	if not (cfg and cfg.Enabled) then
		return
	end
	local pdPotions = GameBridge.GetData("Potions")
	local nowServer = workspace:GetServerTimeNow()
	local preferHighest = cfg.PreferHighest ~= false

	for kind, enabled in pairs(cfg.Types or {}) do
		if enabled then
			local wantActive = activeKinds[kind] == true
			local activeEntry = type(pdPotions) == "table" and pdPotions[kind] or nil
			local endsAt = type(activeEntry) == "table" and tonumber(activeEntry.EndsAt) or 0
			local currentMult = type(activeEntry) == "table" and tonumber(activeEntry.Multiplier) or 0
			local isCurrentlyRunning = endsAt > (nowServer + 5)
			local isPaused = type(activeEntry) == "table" and activeEntry.Paused == true

			if wantActive then
				local bestId, bestMult = findBestOwnedPotion(kind, preferHighest)
				local shouldUpgrade = preferHighest and isCurrentlyRunning and bestId ~= nil and (bestMult or 0) > currentMult
				if isPaused then
					setPotionPaused(kind, false)
				end
				if (not isCurrentlyRunning or shouldUpgrade) and bestId then
					local ok, res = GameBridge.Invoke("Items", "Use", bestId)
					if ok and (res == true or (type(res) == "table" and res.Success ~= false)) then
						Session.Counts.PotionsUsed += 1
						_potionPausedState[kind] = false
						task.wait(0.15)
					end
				end
			elseif cfg.SmartPause and isCurrentlyRunning and not isPaused then
				setPotionPaused(kind, true)
			end
		end
	end
end

-- Helper to get exact world position of a ProximityPrompt
local function getPromptWorldPos(prompt, fallbackPart)
	local parent = prompt and prompt.Parent
	if parent then
		if parent:IsA("Attachment") then
			return parent.WorldPosition
		elseif parent:IsA("BasePart") then
			return parent.Position
		elseif parent:IsA("Model") then
			local p = parent.PrimaryPart or parent:FindFirstChildWhichIsA("BasePart")
			if p then
				return p.Position
			end
		end
	end
	return fallbackPart and fallbackPart.Position or nil
end

-- Helper to trigger a simple ProximityPrompt (e.g., Treadmill)
local function triggerPrompt(prompt)
	if not prompt or not prompt.Parent then
		return false
	end
	local hold = tonumber(prompt.HoldDuration) or 0
	if hold <= 0 and type(fireproximityprompt) == "function" then
		local ok = pcall(fireproximityprompt, prompt)
		if ok then
			return true
		end
	end
	local ok = pcall(function()
		prompt:InputHoldBegin()
		task.wait(math.max(0.1, hold + 0.15))
		prompt:InputHoldEnd()
	end)
	return ok
end

-- Holds any grab ProximityPrompt (StealPrompt / GiftPrompt) without touching the camera
local function holdStealPrompt(prompt, fallbackPart, isActiveFn, isSuccessFn)
	if not prompt or not prompt.Parent or not prompt.Enabled then
		return false, "PROMPT_INVALID"
	end

	local checkDone = isSuccessFn or function()
		return GameBridge.IsCarryingPack() or not prompt.Parent or not prompt.Enabled
	end

	local holdDur = tonumber(prompt.HoldDuration) or 1.5
	local maxWait = math.max(0.6, holdDur + 0.75)
	local keyCode = prompt.KeyboardKeyCode or Enum.KeyCode.E

	-- Stop dead-still right at the prompt before starting hold (no overshoot)
	local targetPos = getPromptWorldPos(prompt, fallbackPart)
	local _, hum0, hrp0 = getCharacterParts()
	if hum0 and hrp0 then
		hum0.WalkSpeed = 16
		local v0 = hrp0.AssemblyLinearVelocity
		hrp0.AssemblyLinearVelocity = Vector3.new(0, v0.Y, 0)
		hum0:MoveTo(hrp0.Position)
		if targetPos and Vector3.new(targetPos.X - hrp0.Position.X, 0, targetPos.Z - hrp0.Position.Z).Magnitude > 4 then
			hum0:MoveTo(targetPos)
		end
		task.wait(0.05)
	end

	local beganOk = pcall(function()
		prompt:InputHoldBegin()
	end)
	if VirtualInputManager then
		pcall(function()
			VirtualInputManager:SendKeyEvent(true, keyCode, false, game)
		end)
	end

	local startedAt = os.clock()
	local abortedReason = nil
	while isActiveFn() and (os.clock() - startedAt < maxWait) do
		if checkDone() then
			break
		end
		local char, hum, hrp = getCharacterParts()
		if not char or not hum or not hrp then
			abortedReason = "NO_CHARACTER"
			break
		end
		if isCharacterDisabled(char, hum) then
			abortedReason = "HIT_BY_BOSS"
			break
		end
		-- Hold steady at low WalkSpeed (16) so we never oscillate back and forth around the prompt
		local pPos = getPromptWorldPos(prompt, fallbackPart)
		if pPos then
			local flatDist = Vector3.new(pPos.X - hrp.Position.X, 0, pPos.Z - hrp.Position.Z).Magnitude
			if flatDist > 14 then
				-- Knocked far away (e.g. boss punch launch) -> abort hold so caller immediately retries!
				abortedReason = "HIT_BY_BOSS"
				break
			elseif flatDist > 3.5 then
				hum.WalkSpeed = 16
				hum:MoveTo(pPos)
			else
				local v = hrp.AssemblyLinearVelocity
				if v.X * v.X + v.Z * v.Z > 4 then
					hrp.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
				end
				hum:MoveTo(hrp.Position)
			end
		end
		task.wait(0.05)
	end

	-- Restore full character WalkSpeed immediately after hold finishes
	local _, humEnd = getCharacterParts()
	local fullWs = GameBridge.GetCharacterWalkSpeed()
	if humEnd and fullWs then
		humEnd.WalkSpeed = fullWs
	end

	if VirtualInputManager then
		pcall(function()
			VirtualInputManager:SendKeyEvent(false, keyCode, false, game)
		end)
	end
	if beganOk then
		pcall(function()
			prompt:InputHoldEnd()
		end)
	end

	if abortedReason then
		return false, abortedReason
	end

	if checkDone() then
		return true, "PICKED_UP"
	end

	if type(fireproximityprompt) == "function" and prompt.Parent and prompt.Enabled then
		pcall(fireproximityprompt, prompt)
		task.wait(0.25)
		if checkDone() then
			return true, "PICKED_UP_FALLBACK"
		end
	end

	return false, "NOT_PICKED_UP"
end

-- 8.1 Freebies (Offline Cash, Daily, FreeGift, Claim All Index, Auto Redeem Codes)
local _codesRedeemedThisSession = false

local function runRedeemCodes()
	if not Config.AutoRedeemCodes or _codesRedeemedThisSession then
		return false
	end
	_codesRedeemedThisSession = true
	if type(Config.Codes) ~= "table" or #Config.Codes == 0 then
		return false
	end

	local already = GameBridge.GetData("RedeemedCodes")
	already = type(already) == "table" and already or {}
	local redeemedCount = 0

	for _, code in ipairs(Config.Codes) do
		if type(code) == "string" and code ~= "" and not already[code] and not already[code:upper()] then
			Session.CurrentState = "RedeemCodes"
			Session.Detail = "Redeeming code: " .. code
			local ok, res = GameBridge.Invoke("Codes", "Redeem", code)
			if ok and (res == true or (type(res) == "table" and res.Success)) then
				redeemedCount += 1
			end
			task.wait(0.25)
		end
	end
	return redeemedCount > 0
end

local function runClaimAllIndex()
	if not Config.AutoClaimIndex then
		return false
	end
	Session.CurrentState = "ClaimIndex"
	Session.Detail = "Claiming all Index rewards"

	-- Claim Normal tab (mutation = nil)
	local claimedAny = false
	local okN, rN = GameBridge.Invoke("Index", "ClaimReward", nil, nil, nil)
	if okN and rN == true then
		claimedAny = true
	end

	-- Claim all Mutation tabs from MutationConfig
	local mutCfg = GameBridge.Configs.MutationConfig
	local mutNames = {}
	if type(mutCfg) == "table" then
		local list = mutCfg.Mutations or mutCfg.Order or mutCfg
		for k, v in pairs(list) do
			if type(v) == "table" and (v.Id or v.Name) then
				table.insert(mutNames, v.Id or v.Name)
			elseif type(v) == "string" then
				table.insert(mutNames, v)
			elseif type(k) == "string" and type(v) == "table" then
				table.insert(mutNames, k)
			end
		end
	end
	if #mutNames == 0 then
		mutNames = { "Gold", "Diamond", "Emerald", "Mystic", "Cursed", "Demonic", "Permafrost", "Transcendent", "Glitched" }
	end

	for _, mut in ipairs(mutNames) do
		local okM, rM = GameBridge.Invoke("Index", "ClaimReward", nil, nil, mut)
		if okM and rM == true then
			claimedAny = true
		end
		task.wait(0.1)
	end
	return claimedAny
end

local function runFreebies()
	-- Run one-time Auto Redeem Codes right on startup
	runRedeemCodes()

	if not (Config.AutoFreebies or Config.AutoClaimIndex) then
		return false
	end
	if not canRunCooldown("Freebies", Config.Cooldowns.Freebies) then
		return false
	end

	Session.CurrentState = "ClaimFreebies"
	Session.Detail = "Checking Offline / Daily / FreeGift / Index"

	if Config.AutoFreebies then
		-- Offline Cash
		local plot = GameBridge.GetOwnPlot()
		local chest = plot and plot:FindFirstChild("Chest")
		if chest and chest:GetAttribute("OfflineCashAvailable") == true then
			GameBridge.Invoke("Offline", "Claim")
		end

		-- Daily Rewards
		GameBridge.Invoke("Daily", "Claim")

		-- Free Group Gift (if not already claimed)
		if GameBridge.GetData("GroupRewardClaimed") ~= true then
			GameBridge.Invoke("FreeGift", "Claim")
		end
	end

	-- Claim All Index Rewards (Normal + all Mutation tabs)
	runClaimAllIndex()

	return true
end

-- 8.2 Inventory Manager (Auto-Lock Rare + Tiered Purge + Auto-Sell Trash)
local function getTieredPurgeMinRank(snap)
	local tp = Config.TieredPurge
	if not (type(tp) == "table" and tp.Enabled) then
		return nil
	end
	local supremeRank = getRarityRank("Supreme")
	local divinityRank = getRarityRank("Divinity")
	local supremePlus = 0
	local divinityPlus = 0
	local seen = {}

	local function countFrom(list)
		if type(list) ~= "table" then
			return
		end
		for _, item in ipairs(list) do
			if type(item) == "table" and type(item.Id) == "string" and item.Kind == "Character" and not seen[item.Id] then
				seen[item.Id] = true
				local rank = getRarityRank(item.Rarity)
				if rank >= supremeRank then
					supremePlus += 1
				end
				if rank >= divinityRank then
					divinityPlus += 1
				end
			end
		end
	end

	countFrom(snap.Placed)
	countFrom(snap.Backpack)

	local divThresh = tonumber(tp.DivinityThreshold) or 10
	local supThresh = tonumber(tp.SupremeThreshold) or 10
	if divinityRank > 0 and divinityPlus > divThresh then
		return divinityRank
	end
	if supremeRank > 0 and supremePlus > supThresh then
		return supremeRank
	end
	return nil
end

local function classifyBackpackForSale(backpack, minLockRank, protectTopCount, purgeBelowRank)
	local toUnlock = {}
	local toLock = {}
	local toSell = {}

	if type(purgeBelowRank) == "number" and purgeBelowRank > 0 then
		for _, item in ipairs(backpack) do
			if type(item) == "table" and type(item.Id) == "string" and item.Kind == "Character" then
				local rank = getRarityRank(item.Rarity)
				if rank < purgeBelowRank then
					if item.Locked == true then
						table.insert(toUnlock, item.Id)
					end
					table.insert(toSell, item.Id)
				else
					if item.Locked ~= true then
						table.insert(toLock, item.Id)
					end
				end
			end
		end
		return toUnlock, toLock, toSell
	end

	local candidates = {}
	for _, item in ipairs(backpack) do
		if type(item) == "table" and type(item.Id) == "string" and item.Kind == "Character" then
			local rank = getRarityRank(item.Rarity)
			local weight = tonumber(item.Weight) or 0
			local hasMutation = type(item.Mutation) == "string" and item.Mutation ~= ""
			if rank >= minLockRank or hasMutation then
				if item.Locked ~= true then
					table.insert(toLock, item.Id)
				end
			else
				table.insert(candidates, {
					Id = item.Id,
					Score = rank * 100000 + weight,
					Locked = item.Locked == true,
				})
			end
		end
	end

	table.sort(candidates, function(a, b)
		return a.Score > b.Score
	end)

	for i, c in ipairs(candidates) do
		if i > protectTopCount and not c.Locked then
			table.insert(toSell, c.Id)
		end
	end

	return toUnlock, toLock, toSell
end

local function runInventoryManager(snap)
	if not (Config.AutoLockRare or Config.AutoSellTrash) then
		return false
	end
	local highCap = snap.BackpackCount >= Config.SellWhenCapCount
	if highCap then
		if not canRunCooldown("InventoryFast", 3) then
			return false
		end
	elseif not canRunCooldown("Inventory", Config.Cooldowns.Inventory) then
		return false
	end

	local packsCfg = GameBridge.Configs.PacksConfig
	local sellCfg = GameBridge.Configs.SellConfig
	local maxEquipped = (packsCfg and tonumber(packsCfg.MaxEquippedOnPlot)) or 8
	local maxBatch = (sellCfg and tonumber(sellCfg.MaxItems)) or 1000
	local minLockRank = getRarityRank(Config.LockMinRarity)
	local purgeBelowRank = getTieredPurgeMinRank(snap)
	local toUnlock, toLock, toSell = classifyBackpackForSale(snap.Backpack, minLockRank, maxEquipped, purgeBelowRank)

	local didWork = false

	if Config.AutoSellTrash and #toUnlock > 0 then
		Session.CurrentState = "ManageInventory"
		Session.Detail = string.format("Unlocking %d lower-tier units", #toUnlock)
		for i = 1, #toUnlock, maxBatch do
			if i > 1 then
				task.wait(0.25)
			end
			local batchEnd = math.min(i + maxBatch - 1, #toUnlock)
			local batch = table.move(toUnlock, i, batchEnd, 1, {})
			local ok = GameBridge.Invoke("Economy", "SetLocked", { Ids = batch, On = false })
			if ok then
				didWork = true
			end
		end
		task.wait(0.2)
	end

	if Config.AutoLockRare and #toLock > 0 then
		Session.CurrentState = "ManageInventory"
		Session.Detail = string.format("Locking %d rare units", #toLock)
		for i = 1, #toLock, maxBatch do
			if i > 1 then
				task.wait(0.25)
			end
			local batchEnd = math.min(i + maxBatch - 1, #toLock)
			local batch = table.move(toLock, i, batchEnd, 1, {})
			local ok = GameBridge.Invoke("Economy", "SetLocked", { Ids = batch, On = true })
			if ok then
				didWork = true
			end
		end
	end

	if Config.AutoSellTrash and #toSell > 0 then
		Session.CurrentState = "ManageInventory"
		Session.Detail = string.format("Selling %d units", #toSell)
		for i = 1, #toSell, maxBatch do
			if i > 1 then
				task.wait(0.25)
			end
			local batchEnd = math.min(i + maxBatch - 1, #toSell)
			local batch = table.move(toSell, i, batchEnd, 1, {})
			local ok, res = GameBridge.Invoke("Economy", "SellItems", batch)
			if ok and type(res) == "table" and res.Success then
				local soldCount = type(res.SoldIds) == "table" and #res.SoldIds or #batch
				Session.Counts.ItemsSold += soldCount
				didWork = true
			end
		end
	end

	return didWork
end

-- 8.3 Packs on Plot (Equip Tool -> PlaceOwned, OpenOwned, Auto Equip Best Units & Gear)
local function findPackTool(packId)
	local char = LocalPlayer.Character
	if char then
		for _, child in ipairs(char:GetChildren()) do
			if child:IsA("Tool") and child:GetAttribute("PackId") == packId then
				return child, true
			end
		end
	end
	local bp = LocalPlayer:FindFirstChild("Backpack")
	if bp then
		for _, child in ipairs(bp:GetChildren()) do
			if child:IsA("Tool") and child:GetAttribute("PackId") == packId then
				return child, false
			end
		end
	end
	return nil, false
end

local function computePlotPlacePosition(animeArea)
	if GameBridge.PlacementUtil and type(GameBridge.PlacementUtil.RandomPointInArea) == "function" then
		local ok, pt = pcall(GameBridge.PlacementUtil.RandomPointInArea, animeArea)
		if ok and typeof(pt) == "Vector3" then
			return pt
		end
	end
	local halfX = math.max(2, animeArea.Size.X * 0.38)
	local halfZ = math.max(2, animeArea.Size.Z * 0.38)
	local offset = Vector3.new(
		(math.random() * 2 - 1) * halfX,
		animeArea.Size.Y * 0.5,
		(math.random() * 2 - 1) * halfZ
	)
	return animeArea.CFrame:PointToWorldSpace(offset)
end

local function runPacksOnPlot(snap, isActiveFn, includeCharacters)
	local didWork = false
	local openedAny = false
	local nowServer = workspace:GetServerTimeNow()

	if Config.AutoPlaceAndOpen then
		-- 1) Open any placed packs that finished growing (activate Luck & Mutation potions right before opening!)
		local readyToOpen = {}
		for _, item in ipairs(snap.Placed) do
			if type(item) == "table" and type(item.Id) == "string" then
				local opened = item.OpenedAt ~= nil or (type(item.Placement) == "table" and item.Placement.OpenedAt ~= nil)
				local endsAt = tonumber(item.GrowthEndsAt) or (type(item.Placement) == "table" and tonumber(item.Placement.GrowthEndsAt))
				if not opened and endsAt and nowServer >= endsAt then
					table.insert(readyToOpen, item)
				end
			end
		end

		if #readyToOpen > 0 then
			syncPotions({ Luck = true, Mutation = true, Speed = true, Cash = (snap.PlacedCount > 0) })
			for _, item in ipairs(readyToOpen) do
				Session.CurrentState = "OpenPacks"
				Session.Detail = "Opening " .. tostring(item.PackName or item.Id)
				local ok, res = GameBridge.Invoke("Packs", "OpenOwned", item.Id)
				if ok and (res == true or (type(res) == "table" and res.Success ~= false)) then
					Session.Counts.PacksOpened += 1
					openedAny = true
					didWork = true
					if Config.Webhook.NotifyOnRarePull and getRarityRank(item.Rarity) >= getRarityRank(Config.LockMinRarity) then
						Webhook.Send("Rare Pack Opened!", string.format("Opened **%s** (%s)", tostring(item.PackName), tostring(item.Rarity)), 15844367)
					end
				end
				task.wait(0.2)
			end
			-- Keep main farm potions active after opening
			syncPotions({ Speed = true, Cash = (snap.PlacedCount > 0), Luck = true, Mutation = true })
		end

		-- 2) Equip and place unopened packs (and characters when in Tutorial or plot has empty slots) onto own plot's AnimeArea
		local allowChars = includeCharacters == true or snap.PlacedCount < 8
		local itemsToPlace = {}
		for _, item in ipairs(snap.Backpack) do
			if type(item) == "table" and type(item.Id) == "string" then
				if item.Kind ~= "Character" or allowChars then
					local tool = findPackTool(item.Id)
					if tool then
						table.insert(itemsToPlace, item)
					end
				end
			end
		end

		if #itemsToPlace > 0 then
			local plot = GameBridge.GetOwnPlot()
			local plotModel = plot and plot:FindFirstChild("PlotModel")
			local animeArea = plotModel and plotModel:FindFirstChild("AnimeArea")
			if animeArea and animeArea:IsA("BasePart") then
				-- Walk inside own plot first (server requires player inside plot to avoid NOT_IN_PLOT)
				local inPlot = false
				if GameBridge.PlacementUtil and type(GameBridge.PlacementUtil.IsPlayerInOwnedPlot) == "function" then
					local okIn, resIn = pcall(GameBridge.PlacementUtil.IsPlayerInOwnedPlot, LocalPlayer)
					inPlot = okIn and resIn == true
				end
				if not inPlot then
					if GameBridge.IsTrainingTreadmill() then
						GameBridge.Fire("Treadmill", "ExitRequest")
						task.wait(0.2)
					end
					Session.CurrentState = "PlacePacks"
					Session.Detail = "Walking to plot to place items"
					Movement.RunToSafe(animeArea.Position, {
						ArriveDist = 10,
						Timeout = 18,
						AbortOnEmergency = false,
						IsActive = isActiveFn,
					})
				end

				local _, hum = getCharacterParts()
				if hum then
					local placedThisTick = 0
					for _, item in ipairs(itemsToPlace) do
						if placedThisTick >= 5 or not isActiveFn() then
							break
						end
						local tool, alreadyEquipped = findPackTool(item.Id)
						if tool then
							Session.CurrentState = "PlacePacks"
							Session.Detail = "Placing " .. tostring(item.CharacterName or item.PackName or item.Id)
							if not alreadyEquipped then
								pcall(function()
									hum:EquipTool(tool)
								end)
								task.wait(0.18)
							end
							-- Retry up to 3 random positions in AnimeArea in case one spot overlaps
							for _ = 1, 3 do
								local placePos = computePlotPlacePosition(animeArea)
								local ok, res = GameBridge.Invoke("Packs", "PlaceOwned", {
									PackId = item.Id,
									Position = placePos,
								})
								if ok and type(res) == "table" and res.Success then
									Session.Counts.PacksPlaced += 1
									placedThisTick += 1
									didWork = true
									break
								elseif ok and type(res) == "table" and (res.Reason == "PLOT_FULL" or res.Reason == "MAX_PLACED" or res.Reason == "NOT_IN_PLOT") then
									break
								end
								task.wait(0.1)
							end
							task.wait(0.15)
						end
					end
					if placedThisTick > 0 then
						pcall(function()
							hum:UnequipTools()
						end)
					end
				end
			end
		end
	end

	-- 3) Auto Equip Best Units (Packs.EquipBest requires {}) & Best Gear (Items.EquipBest)
	if Config.AutoEquipUnits and (openedAny or canRunCooldown("EquipBest", Config.Cooldowns.EquipBest)) then
		GameBridge.Invoke("Packs", "EquipBest", {})
		GameBridge.Invoke("Items", "EquipBest")
	end

	return didWork
end

-- 8.35 Auto Buy Shops (Auras, Coaches, SkillTree) + Equip Best Aura & Coach
local function runShopAutoBuy(snap)
	if not Config.AutoBuyShops or not canRunCooldown("Shops", Config.Cooldowns.Shops) then
		return false
	end

	Session.CurrentState = "ShopAutoBuy"
	Session.Detail = "Checking Auras / Coaches / SkillTree"
	local didWork = false
	local cash = snap.Cash

	-- 1) Auras Shop (AurasConfig.Ordered -> CashPrice, SpeedMultiplier)
	local aurasCfg = GameBridge.Configs.AurasConfig
	if aurasCfg and type(aurasCfg.Ordered) == "table" then
		local auraData = GameBridge.GetData("Auras")
		local owned = (type(auraData) == "table" and type(auraData.Owned) == "table") and auraData.Owned or {}
		local equipped = type(auraData) == "table" and auraData.Equipped or nil
		local bestOwnedId, bestMult = nil, -1

		for _, aura in ipairs(aurasCfg.Ordered) do
			if type(aura) == "table" and type(aura.Id) == "string" then
				local price = tonumber(aura.CashPrice)
				local mult = tonumber(aura.SpeedMultiplier) or tonumber(aura.Order) or 0
				if not owned[aura.Id] and price and price > 0 and cash >= price then
					local ok, res = GameBridge.Invoke("Auras", "Purchase", aura.Id)
					if ok and (res == true or (type(res) == "table" and res.Success)) then
						owned[aura.Id] = true
						cash -= price
						Session.Counts.ShopBuys += 1
						didWork = true
						task.wait(0.15)
					end
				end
				if owned[aura.Id] and mult > bestMult then
					bestMult = mult
					bestOwnedId = aura.Id
				end
			end
		end

		if bestOwnedId and bestOwnedId ~= equipped then
			GameBridge.Invoke("Auras", "Equip", bestOwnedId)
		end
	end

	-- 2) Coaches Shop (CoachConfig.Coaches -> Price)
	local coachCfg = GameBridge.Configs.CoachConfig
	local coachList = coachCfg and (coachCfg.Coaches or coachCfg)
	if type(coachList) == "table" then
		local coachData = GameBridge.GetData("Coaches")
		local owned = (type(coachData) == "table" and type(coachData.Owned) == "table") and coachData.Owned or {}
		local equipped = type(coachData) == "table" and coachData.Equipped or nil
		local bestOwnedId, bestPrice = nil, -1

		for _, coach in ipairs(coachList) do
			if type(coach) == "table" and type(coach.Id) == "string" then
				local price = tonumber(coach.Price)
				local isOwned = owned[coach.Id] ~= nil and owned[coach.Id] ~= false and owned[coach.Id] ~= 0
				if not isOwned and price and price > 0 and cash >= price then
					local ok, res = GameBridge.Invoke("Coaches", "Purchase", coach.Id)
					if ok and (res == true or (type(res) == "table" and res.Success)) then
						owned[coach.Id] = 1
						cash -= price
						Session.Counts.ShopBuys += 1
						didWork = true
						task.wait(0.15)
					end
				end
				if (owned[coach.Id] ~= nil and owned[coach.Id] ~= false and owned[coach.Id] ~= 0) and (price or 0) > bestPrice then
					bestPrice = price or 0
					bestOwnedId = coach.Id
				end
			end
		end

		if bestOwnedId and bestOwnedId ~= equipped then
			GameBridge.Invoke("Coaches", "Equip", bestOwnedId)
		end
	end

	-- 3) SkillTree Nodes (bounded attempts so ShopAutoBuy never stalls the main loop)
	local skillCfg = GameBridge.Configs.SkillConfig
	if skillCfg and type(skillCfg.Nodes) == "table" then
		local skillData = GameBridge.GetData("SkillTree") or GameBridge.GetData("Skills")
		local ownedSkills = type(skillData) == "table" and (skillData.Owned or skillData.Nodes or skillData) or nil
		local attempts = 0
		for nodeId, node in pairs(skillCfg.Nodes) do
			if attempts >= 2 then
				break
			end
			if type(node) == "table" then
				local alreadyOwned = type(ownedSkills) == "table" and (ownedSkills[nodeId] == true or (type(ownedSkills[nodeId]) == "number" and ownedSkills[nodeId] > 0))
				local cost = tonumber(node.Cost)
				local canBuy = not alreadyOwned and cost ~= nil and cost > 0 and cash >= cost
				if canBuy and type(skillCfg.CanBuy) == "function" and type(skillData) == "table" then
					local okCb, resCb = pcall(skillCfg.CanBuy, skillData, nodeId, cash)
					if okCb and resCb == false then
						canBuy = false
					end
				end
				if canBuy then
					attempts += 1
					local ok, res = GameBridge.Invoke("SkillTree", "Purchase", nodeId)
					if ok and (res == true or (type(res) == "table" and res.Success)) then
						cash -= cost
						Session.Counts.ShopBuys += 1
						didWork = true
						task.wait(0.1)
					end
				end
			end
		end
	end

	return didWork
end

-- 8.4 Upgrades & Rebirth (BaseUpgrade, LuckMachine, Treadmill Upgrade, Rebirth)
local function runUpgradesAndRebirth(snap)
	local didWork = false

	-- Rebirth check
	if Config.AutoRebirth and canRunCooldown("Rebirth", Config.Cooldowns.Rebirth) then
		local ok, res = GameBridge.Invoke("Rebirth", "Request")
		if ok and type(res) == "table" and res.Success then
			Session.Counts.Rebirths += 1
			didWork = true
			if Config.Webhook.NotifyOnRebirth then
				Webhook.Send("Rebirth Completed!", string.format("Total Rebirths: **%d**", snap.Rebirths + 1), 10181046)
			end
		end
	end

	if not Config.AutoUpgrades or not canRunCooldown("Upgrades", Config.Cooldowns.Upgrades) then
		return didWork
	end

	Session.CurrentState = "Upgrades"
	Session.Detail = "Checking Base / Luck / Treadmill upgrades"

	-- Base Upgrade (only invoke if Cash >= NextBaseUpgradePrice)
	local plot = GameBridge.GetOwnPlot()
	local plotModel = plot and plot:FindFirstChild("PlotModel")
	local nextBasePrice = plotModel and tonumber(plotModel:GetAttribute("NextBaseUpgradePrice"))
	if nextBasePrice and snap.Cash >= nextBasePrice then
		local ok, res = GameBridge.Invoke("BaseUpgrade", "Purchase", {})
		if ok and (res == true or (type(res) == "table" and res.Success)) then
			Session.Counts.Upgrades += 1
			didWork = true
		end
	end

	-- Treadmill Upgrade
	if canRunCooldown("TreadmillUpgrade", Config.Cooldowns.TreadmillUpgrade) then
		local ok, res = GameBridge.Invoke("Treadmill", "Upgrade", {})
		if ok and (res == true or (type(res) == "table" and res.Success)) then
			Session.Counts.Upgrades += 1
			didWork = true
		end
	end

	-- Luck Machine Upgrade (Max)
	local luckCfg = GameBridge.Configs.LuckMachineConfig
	local canBuyLuck = true
	if luckCfg and type(luckCfg.GetPrice) == "function" then
		local curLuck = tonumber(LocalPlayer:GetAttribute("HatchLuckLevel")) or 0
		local okP, price = pcall(luckCfg.GetPrice, curLuck)
		if okP and type(price) == "number" and snap.Cash < price then
			canBuyLuck = false
		end
	end
	if canBuyLuck then
		local ok, res = GameBridge.Invoke("LuckMachine", "Upgrade", "Max")
		if ok and type(res) == "table" and res.Success then
			Session.Counts.Upgrades += 1
			didWork = true
		end
	end

	return didWork
end

-- 8.5 Treadmill Training (Walks directly onto own Treadmil.Primary TouchTransmitter)
local function runTreadmill(isActiveFn, customDetail)
	if not Config.AutoTreadmill then
		return false
	end
	Session.CurrentState = "TrainTreadmill"
	if GameBridge.IsTrainingTreadmill() then
		Session.Detail = customDetail or "Training on Treadmill (Auto Boost active)"
		return true
	end

	local plot = GameBridge.GetOwnPlot()
	local tm = plot and plot:FindFirstChild("Treadmil")
	if not tm then
		return false
	end
	local targetPart = tm:FindFirstChild("Primary") or tm.PrimaryPart or tm:FindFirstChildWhichIsA("BasePart")
	if not targetPart or not targetPart:IsA("BasePart") then
		return false
	end

	Session.Detail = customDetail or "Running to Treadmill"
	local arrived = Movement.RunToSafe(targetPart.Position, {
		ArriveDist = 2.0,
		Timeout = 20,
		AbortOnEmergency = false,
		IsActive = function()
			return isActiveFn() and not GameBridge.IsTrainingTreadmill()
		end,
	})

	if GameBridge.IsTrainingTreadmill() then
		Session.Detail = customDetail or "Training on Treadmill (Auto Boost active)"
		return true
	end

	if arrived then
		local _, hum, hrp = getCharacterParts()
		if hum and hrp then
			-- Step onto Primary center to trigger TouchTransmitter
			hum:MoveTo(targetPart.Position)
			if type(firetouchinterest) == "function" then
				pcall(function()
					firetouchinterest(hrp, targetPart, 0)
					task.wait(0.1)
					firetouchinterest(hrp, targetPart, 1)
				end)
			end
			task.wait(0.4)
		end
	end

	return GameBridge.IsTrainingTreadmill()
end

-- 8.6 Pack Farm (Best Recommended Stage ONLY + Top 3 Rarities ONLY + Character-Speed Run)
local function getSpawnedPackRarity(pack, stealPrompt)
	local r = stealPrompt and stealPrompt:GetAttribute("DetailRarity")
	if type(r) == "string" and r ~= "" then
		return r
	end
	local mr = pack:GetAttribute("Rarity")
	if type(mr) == "string" and mr ~= "" then
		return mr
	end
	return GameBridge.GetCharacterRarity(pack.Name)
end

local function pickBestSafePack(snap, bosses)
	local bestStage, stage1 = GameBridge.GetBestRecommendedStage(snap.Speed)
	if not bestStage then
		-- Speed is still below Stage1 RecommendedSpeed (900) -> need Treadmill first
		return nil, nil, "NEED_STAGE1_SPEED", stage1
	end

	local topInfo = GameBridge.GetStageTopRarities(bestStage.Name, Config.TopRaritiesPerStage)
	local allowedSet = topInfo.Set
	local hasRarityFilter = next(allowedSet) ~= nil

	local _, _, hrp = getCharacterParts()
	local myPos = hrp and hrp.Position or Vector3.zero

	local bestPack, bestScore = nil, -math.huge
	local spawned = bestStage.Folder:FindFirstChild("SpawnedPacks")
	if spawned then
		for _, pack in ipairs(spawned:GetChildren()) do
			local stealPrompt = pack:FindFirstChild("StealPrompt", true)
			if stealPrompt and stealPrompt:IsA("ProximityPrompt") and stealPrompt.Enabled then
				local packRarity = getSpawnedPackRarity(pack, stealPrompt)
				local rarityRank = packRarity and allowedSet[packRarity] or nil
				if not hasRarityFilter or rarityRank ~= nil then
					local part = pack:IsA("Model") and (pack.PrimaryPart or pack:FindFirstChildWhichIsA("BasePart")) or (pack:IsA("BasePart") and pack)
					local targetPos = getPromptWorldPos(stealPrompt, part)
					if targetPos then
						local bossDist = BossTracker.GetNearestBossDistance(targetPos, bosses)
						if bossDist >= Config.BossCampRadius then
							local myDist = Vector3.new(targetPos.X - myPos.X, 0, targetPos.Z - myPos.Z).Magnitude
							local rScore = (rarityRank or getRarityRank(packRarity)) * 10000
							local score = rScore + math.min(bossDist, 60) * 5 - myDist * 0.5
							if score > bestScore then
								bestScore = score
								bestPack = { Model = pack, Part = part, Prompt = stealPrompt, Rarity = packRarity or "?" }
							end
						end
					end
				end
			end
		end
	end

	return bestPack, bestStage, (bestPack and "OK" or "WAIT_TOP_RARITY"), topInfo
end

local function runPackFarm(snap, isActiveFn)
	if not Config.AutoFarmPacks then
		return false
	end

	-- If already carrying a pack, run straight back to SafeZone first
	if GameBridge.IsCarryingPack() then
		Session.CurrentState = "ReturnSafeZone"
		Session.Detail = "Carrying pack — returning to SafeZone"
		Movement.RetreatToSafeZone(isActiveFn)
		return true
	end

	local bosses = BossTracker.GetBossSnapshots(Config.BossPredictSeconds)
	local pack, stage, status, meta = pickBestSafePack(snap, bosses)

	if status == "NEED_STAGE1_SPEED" then
		local req = (meta and meta.RecommendedSpeed) or 900
		local msg = string.format("Speed < %s — training Treadmill first", formatNum(req))
		if Config.AutoTreadmill then
			return runTreadmill(isActiveFn, msg)
		end
		Session.CurrentState = "TrainTreadmill"
		Session.Detail = msg
		return false
	end

	if not pack or not stage then
		local topList = (meta and meta.Names and #meta.Names > 0) and table.concat(meta.Names, "/") or "Top3"
		local stName = stage and stage.Name or "BestStage"
		if Config.AutoTreadmill then
			return runTreadmill(isActiveFn, string.format("[%s] Waiting %s — Treadmill", stName, topList))
		else
			Session.CurrentState = "WaitSafePack"
			Session.Detail = string.format("[%s] Waiting for %s in SafeZone", stName, topList)
			if not GameBridge.IsInSafeZone() then
				Movement.RetreatToSafeZone(isActiveFn)
			end
			return false
		end
	end

	-- Exit treadmill cleanly only when a Top-3 pack is actually ready to grab!
	if GameBridge.IsTrainingTreadmill() then
		GameBridge.Fire("Treadmill", "ExitRequest")
		task.wait(0.25)
	end

	-- Retry loop: keep trying until actually picked up (retry immediately if hit by boss mid-grab; never return empty-handed)
	local maxAttempts = Config.MaxGrabRetries or 4
	for attempt = 1, maxAttempts do
		if not isActiveFn() then
			return false
		end
		if GameBridge.IsCarryingPack() then
			break
		end
		if not pack.Model.Parent or not pack.Prompt.Parent or not pack.Prompt.Enabled then
			return false
		end

		Session.CurrentState = "FarmPacks"
		Session.Detail = string.format("[%s] Running to %s (%s) #%d", stage.Name, pack.Model.Name, pack.Rarity, attempt)

		local reached, reason = Movement.RunToSafe(function()
			if not pack.Model.Parent or not pack.Prompt.Parent or not pack.Prompt.Enabled then
				return nil
			end
			return getPromptWorldPos(pack.Prompt, pack.Part)
		end, {
			ArriveDist = Config.PickupDistance,
			Timeout = 40,
			AbortOnEmergency = false,
			IsActive = isActiveFn,
		})

		if not reached then
			if reason == "HIT_BY_BOSS" or reason == "NO_CHARACTER" then
				Session.Detail = string.format("[%s] Hit by boss! Recovering & retrying %s", stage.Name, pack.Model.Name)
				waitUntilRecovered(isActiveFn, 6)
				continue
			elseif reason == "TARGET_LOST" then
				return false
			else
				continue
			end
		end

		if not pack.Model.Parent or not pack.Prompt.Parent or not pack.Prompt.Enabled then
			return false
		end

		Session.Detail = string.format("[%s] Holding Steal on %s (%.1fs)", stage.Name, pack.Model.Name, tonumber(pack.Prompt.HoldDuration) or 1.5)
		local grabbed, grabReason = holdStealPrompt(pack.Prompt, pack.Part, isActiveFn)
		if grabbed or GameBridge.IsCarryingPack() then
			Session.Counts.PacksGrabbed += 1
			break
		elseif grabReason == "HIT_BY_BOSS" or grabReason == "NO_CHARACTER" then
			Session.Detail = string.format("[%s] Boss hit mid-grab! Retrying %s", stage.Name, pack.Model.Name)
			waitUntilRecovered(isActiveFn, 6)
			continue
		end
		-- Hold didn't finish (e.g. slight drift) -> retry immediately without leaving
		task.wait(0.15)
	end

	-- ONLY run back to SafeZone after we actually picked up the pack!
	if GameBridge.IsCarryingPack() then
		Session.CurrentState = "ReturnSafeZone"
		Session.Detail = "Picked up " .. pack.Model.Name .. "! Returning to SafeZone"
		Movement.RetreatToSafeZone(isActiveFn)
		return true
	end

	return false
end

-- 8.7 Christmas Event (Auto Collect Gifts & Auto Open Gift Boxes)
local function runChristmasOpenGifts()
	if not Config.AutoOpenChristmasGifts then
		return false
	end
	local owned = GameBridge.GetData("ChristmasGifts")
	if type(owned) ~= "table" then
		return false
	end

	local queue = {}
	for k, v in pairs(owned) do
		if type(k) == "string" and type(v) == "number" and v > 0 then
			for _ = 1, math.min(v, 5) do
				table.insert(queue, k)
			end
		elseif type(v) == "string" then
			table.insert(queue, v)
		elseif type(v) == "table" and type(v.GiftId or v.Id) == "string" then
			table.insert(queue, v.GiftId or v.Id)
		end
		if #queue >= 5 then
			break
		end
	end

	if #queue == 0 then
		return false
	end

	-- Activate GiftLuck potion right before opening Christmas gifts
	syncPotions({ GiftLuck = true, Speed = true, Cash = true })
	local openedAny = false
	for _, giftId in ipairs(queue) do
		Session.CurrentState = "OpenChristmasGift"
		Session.Detail = "Opening gift " .. tostring(giftId)
		local ok, res = GameBridge.Invoke("Christmas", "OpenGift", giftId)
		if ok and type(res) == "table" and res.Success then
			Session.Counts.GiftsOpened += 1
			openedAny = true
		else
			break
		end
		task.wait(0.25)
	end
	syncPotions({ Speed = true, Cash = true })
	return openedAny
end

local function pickBestMapDragonBall(bosses)
	local gameFolder = workspace:FindFirstChild("Game")
	if not gameFolder then
		return nil
	end
	local _, _, hrp = getCharacterParts()
	local myPos = hrp and hrp.Position or Vector3.zero
	local nowServer = workspace:GetServerTimeNow()

	local bestBall, bestScore = nil, -math.huge
	for _, child in ipairs(gameFolder:GetChildren()) do
		if child:IsA("Model") then
			local ballNum = tonumber(child:GetAttribute("DragonBall"))
			if ballNum and ballNum >= 1 and ballNum <= 7 then
				local owned = math.floor(tonumber(LocalPlayer:GetAttribute("DragonBall" .. tostring(ballNum) .. "Count")) or 0)
				if owned < 1 then
					local spawnedAt = tonumber(child:GetAttribute("SpawnedAt")) or 0
					if spawnedAt <= 0 or (nowServer - spawnedAt) >= 1.8 then
						local part = child.PrimaryPart or child:FindFirstChild("Ball") or child:FindFirstChildWhichIsA("BasePart")
						if part and part:IsA("BasePart") and part.Anchored then
							local prompt = child:FindFirstChildWhichIsA("ProximityPrompt", true)
							if prompt and prompt.Enabled then
								local pos = getPromptWorldPos(prompt, part)
								if pos then
									local bossDist = BossTracker.GetNearestBossDistance(pos, bosses)
									if bossDist >= Config.BossCampRadius then
										local myDist = Vector3.new(pos.X - myPos.X, 0, pos.Z - myPos.Z).Magnitude
										local score = 10000 - myDist * 0.5 + math.min(bossDist, 60) * 3
										if score > bestScore then
											bestScore = score
											bestBall = {
												Model = child,
												Part = part,
												Prompt = prompt,
												Number = ballNum,
											}
										end
									end
								end
							end
						end
					end
				end
			end
		end
	end
	return bestBall
end

local function hasUnownedMapDragonBall()
	local cfg = Config.AutoDragonBalls
	if not (cfg and cfg.Enabled and cfg.CollectMapBalls ~= false) then
		return false
	end
	local gameFolder = workspace:FindFirstChild("Game")
	if not gameFolder then
		return false
	end
	for _, child in ipairs(gameFolder:GetChildren()) do
		if child:IsA("Model") then
			local ballNum = tonumber(child:GetAttribute("DragonBall"))
			if ballNum and ballNum >= 1 and ballNum <= 7 then
				local owned = math.floor(tonumber(LocalPlayer:GetAttribute("DragonBall" .. tostring(ballNum) .. "Count")) or 0)
				if owned < 1 then
					local part = child.PrimaryPart or child:FindFirstChild("Ball") or child:FindFirstChildWhichIsA("BasePart")
					if part and part:IsA("BasePart") and part.Anchored then
						return true
					end
				end
			end
		end
	end
	return false
end

local function runDragonBallFarm(isActiveFn)
	local cfg = Config.AutoDragonBalls
	if not (cfg and cfg.Enabled and cfg.CollectMapBalls ~= false) then
		return false
	end

	-- If already carrying a Dragon Boll, run straight back to SafeZone to claim it
	if GameBridge.IsCarryingDragonBall() then
		Session.CurrentState = "ReturnDragonBall"
		Session.Detail = "Delivering Dragon Boll to SafeZone"
		Movement.RetreatToSafeZone(isActiveFn)
		return true
	end

	local bosses = BossTracker.GetBossSnapshots(Config.BossPredictSeconds)
	local ball = pickBestMapDragonBall(bosses)
	if not ball then
		return false
	end

	if GameBridge.IsTrainingTreadmill() then
		GameBridge.Fire("Treadmill", "ExitRequest")
		task.wait(0.2)
	end

	local maxAttempts = Config.MaxGrabRetries or 4
	for attempt = 1, maxAttempts do
		if not isActiveFn() then
			return false
		end
		if GameBridge.IsCarryingDragonBall() then
			break
		end
		if not ball.Model.Parent or not ball.Part.Parent or not ball.Part.Anchored or not ball.Prompt.Parent or not ball.Prompt.Enabled then
			return false
		end

		Session.CurrentState = "DragonBalls"
		Session.Detail = string.format("Running to Dragon Boll #%d (#%d)", ball.Number, attempt)

		local reached, reason = Movement.RunToSafe(function()
			if not ball.Model.Parent or not ball.Part.Parent or not ball.Part.Anchored or not ball.Prompt.Parent or not ball.Prompt.Enabled then
				return nil
			end
			return getPromptWorldPos(ball.Prompt, ball.Part)
		end, {
			ArriveDist = Config.PickupDistance,
			Timeout = 45,
			AbortOnEmergency = false,
			IsActive = isActiveFn,
		})

		if not reached then
			if reason == "HIT_BY_BOSS" or reason == "NO_CHARACTER" then
				Session.Detail = string.format("Hit by boss! Retrying Dragon Boll #%d", ball.Number)
				waitUntilRecovered(isActiveFn, 6)
				continue
			elseif reason == "TARGET_LOST" then
				return false
			else
				continue
			end
		end

		if not ball.Model.Parent or not ball.Part.Parent or not ball.Part.Anchored or not ball.Prompt.Parent or not ball.Prompt.Enabled then
			return false
		end

		Session.Detail = string.format("Grabbing Dragon Boll #%d", ball.Number)
		local grabbed, grabReason = holdStealPrompt(ball.Prompt, ball.Part, isActiveFn, function()
			return GameBridge.IsCarryingDragonBall() or not ball.Prompt.Parent or not ball.Prompt.Enabled or not ball.Part.Anchored
		end)

		if grabbed or GameBridge.IsCarryingDragonBall() then
			break
		elseif grabReason == "HIT_BY_BOSS" or grabReason == "NO_CHARACTER" then
			Session.Detail = string.format("Boss hit mid-grab! Retrying Dragon Boll #%d", ball.Number)
			waitUntilRecovered(isActiveFn, 6)
			continue
		end
		task.wait(0.15)
	end

	if GameBridge.IsCarryingDragonBall() then
		Session.CurrentState = "ReturnDragonBall"
		Session.Detail = string.format("Got Dragon Boll #%d! Returning to SafeZone", ball.Number)
		Movement.RetreatToSafeZone(isActiveFn)
		task.wait(0.25)
		return true
	end
	return false
end

local function runAutoSummonShenron()
	local cfg = Config.AutoDragonBalls
	if not (cfg and cfg.Enabled and cfg.AutoSummon ~= false) then
		return false
	end
	if not canRunCooldown("DragonBallSummon", Config.Cooldowns.DragonBallSummon or 10) then
		return false
	end

	local sc = GameBridge.Configs.ShenronConfig
	if type(sc) == "table" and type(sc.IsActive) == "function" then
		local okAct, active = pcall(sc.IsActive)
		if okAct and not active then
			return false
		end
	end

	local summonAttr = (type(sc) == "table" and type(sc.SummonedAttribute) == "string") and sc.SummonedAttribute or "ShenronSummoned"
	local cdUntil = tonumber(LocalPlayer:GetAttribute(summonAttr)) or 0
	if cdUntil > workspace:GetServerTimeNow() then
		return false
	end

	local balls = (type(sc) == "table" and type(sc.Balls) == "table" and #sc.Balls > 0) and sc.Balls or {
		{ Item = "DragonBall1" },
		{ Item = "DragonBall2" },
		{ Item = "DragonBall3" },
		{ Item = "DragonBall4" },
		{ Item = "DragonBall5" },
		{ Item = "DragonBall6" },
		{ Item = "DragonBall7" },
	}
	for _, b in ipairs(balls) do
		local item = type(b) == "table" and b.Item or nil
		if type(item) ~= "string" then
			return false
		end
		local cnt = math.floor(tonumber(LocalPlayer:GetAttribute(item .. "Count")) or 0)
		if cnt < 1 then
			return false
		end
	end

	local ns = (type(sc) == "table" and type(sc.Remote) == "table" and sc.Remote.Namespace) or "Shenron"
	local fn = (type(sc) == "table" and type(sc.Remote) == "table" and sc.Remote.Summon) or "Summon"
	Session.CurrentState = "SummonShenron"
	Session.Detail = "Summoning Shenran with 7 Dragon Bolls..."
	local ok, res = GameBridge.Invoke(ns, fn)
	if ok and type(res) == "table" and res.Success then
		Session.Detail = "Summoned Shenran! (" .. tostring(res.Unit or "Shenron") .. ")"
		return true
	end
	return false
end

local function runAutoSummonKrampus()
	local cfg = Config.AutoKrampusSummon
	if not (cfg and cfg.Enabled) then
		return false
	end
	if not canRunCooldown("KrampusSummon", Config.Cooldowns.KrampusSummon or 10) then
		return false
	end

	local kc = GameBridge.Configs.KrampusConfig
	local summonCfg = type(kc) == "table" and type(kc.Summon) == "table" and kc.Summon or nil
	local summonAttr = (summonCfg and type(summonCfg.SummonedAttribute) == "string") and summonCfg.SummonedAttribute or "KrampusSummoned"
	local cdUntil = tonumber(LocalPlayer:GetAttribute(summonAttr)) or 0
	if cdUntil > workspace:GetServerTimeNow() then
		return false
	end

	local parts = (summonCfg and type(summonCfg.Parts) == "table" and #summonCfg.Parts > 0) and summonCfg.Parts or {
		{ Item = "KrampusHorns" },
		{ Item = "KrampusLeftClaw" },
		{ Item = "KrampusRightClaw" },
		{ Item = "KrampusHead" },
		{ Item = "KrampusBody" },
		{ Item = "KrampusHooves" },
	}
	for _, p in ipairs(parts) do
		local item = type(p) == "table" and p.Item or nil
		if type(item) ~= "string" then
			return false
		end
		local cnt = math.floor(tonumber(LocalPlayer:GetAttribute(item .. "Count")) or 0)
		if cnt < 1 then
			return false
		end
	end

	local ns = (type(kc) == "table" and type(kc.Remote) == "table" and kc.Remote.Namespace) or "Krampus"
	local fn = (type(kc) == "table" and type(kc.Remote) == "table" and kc.Remote.Summon) or "Summon"
	Session.CurrentState = "SummonKrampus"
	Session.Detail = "Summoning Krampus with 6 pieces..."
	local ok, res = GameBridge.Invoke(ns, fn)
	if ok and type(res) == "table" and res.Success then
		Session.Detail = "Summoned Krampus! (" .. tostring(res.Unit or "Krampus") .. ")"
		return true
	end
	return false
end

local function pickBestChristmasGift(bosses)
	local giftsFolder = workspace:FindFirstChild("ChristmasGifts")
	if not giftsFolder then
		return nil
	end
	local children = giftsFolder:GetChildren()
	if #children == 0 then
		return nil
	end

	local _, _, hrp = getCharacterParts()
	local myPos = hrp and hrp.Position or Vector3.zero
	local nowServer = workspace:GetServerTimeNow()

	local bestGift, bestScore = nil, -math.huge
	for _, g in ipairs(children) do
		local prompt = g:FindFirstChild("GiftPrompt", true)
		if prompt and prompt:IsA("ProximityPrompt") and prompt.Enabled then
			local landAt = tonumber(g:GetAttribute("LandAt")) or 0
			if landAt <= 0 or nowServer >= landAt then
				local part = g:IsA("Model") and (g.PrimaryPart or g:FindFirstChildWhichIsA("BasePart")) or (g:IsA("BasePart") and g)
				local pos = getPromptWorldPos(prompt, part)
				if pos then
					local bossDist = BossTracker.GetNearestBossDistance(pos, bosses)
					if bossDist >= Config.BossCampRadius then
						local myDist = Vector3.new(pos.X - myPos.X, 0, pos.Z - myPos.Z).Magnitude
						local level = tonumber(g:GetAttribute("Level")) or 1
						local score = level * 600 - myDist * 0.45 + math.min(bossDist, 50) * 3
						if score > bestScore then
							bestScore = score
							bestGift = {
								Model = g,
								Part = part,
								Prompt = prompt,
								Level = level,
								GiftId = tostring(g:GetAttribute("GiftId") or g.Name),
							}
						end
					end
				end
			end
		end
	end
	return bestGift
end

local function runChristmasGiftFarm(isActiveFn)
	if not Config.AutoChristmasGifts then
		return false
	end

	-- If already carrying a Christmas gift, run straight back to SafeZone to deliver it
	if GameBridge.IsCarryingGift() then
		Session.CurrentState = "ReturnChristmasGift"
		Session.Detail = "Delivering Christmas gift to SafeZone"
		Movement.RetreatToSafeZone(isActiveFn)
		return true
	end

	local bosses = BossTracker.GetBossSnapshots(Config.BossPredictSeconds)
	local gift = pickBestChristmasGift(bosses)
	if not gift then
		return false
	end

	-- Exit treadmill cleanly before running out for the gift
	if GameBridge.IsTrainingTreadmill() then
		GameBridge.Fire("Treadmill", "ExitRequest")
		task.wait(0.2)
	end

	-- Retry loop for Christmas Gift: never return empty-handed; retry immediately if hit by boss mid-grab
	local maxAttempts = Config.MaxGrabRetries or 4
	for attempt = 1, maxAttempts do
		if not isActiveFn() then
			return false
		end
		if GameBridge.IsCarryingGift() then
			break
		end
		if not gift.Model.Parent or not gift.Prompt.Parent or not gift.Prompt.Enabled then
			return false
		end

		Session.CurrentState = "ChristmasGifts"
		Session.Detail = string.format("Running to %s (Lv.%d) #%d", gift.GiftId, gift.Level, attempt)

		local reached, reason = Movement.RunToSafe(function()
			if not gift.Model.Parent or not gift.Prompt.Parent or not gift.Prompt.Enabled then
				return nil
			end
			return getPromptWorldPos(gift.Prompt, gift.Part)
		end, {
			ArriveDist = Config.PickupDistance,
			Timeout = 40,
			AbortOnEmergency = false,
			IsActive = isActiveFn,
		})

		if not reached then
			if reason == "HIT_BY_BOSS" or reason == "NO_CHARACTER" then
				Session.Detail = string.format("Hit by boss! Retrying %s", gift.GiftId)
				waitUntilRecovered(isActiveFn, 6)
				continue
			elseif reason == "TARGET_LOST" then
				return false
			else
				continue
			end
		end

		if not gift.Model.Parent or not gift.Prompt.Parent or not gift.Prompt.Enabled then
			return false
		end

		Session.Detail = string.format("Grabbing %s (Lv.%d)", gift.GiftId, gift.Level)
		local grabbed, grabReason = holdStealPrompt(gift.Prompt, gift.Part, isActiveFn, function()
			return GameBridge.IsCarryingGift() or not gift.Prompt.Parent or not gift.Prompt.Enabled
		end)

		if grabbed or GameBridge.IsCarryingGift() then
			Session.Counts.GiftsGrabbed += 1
			break
		elseif grabReason == "HIT_BY_BOSS" or grabReason == "NO_CHARACTER" then
			Session.Detail = string.format("Boss hit mid-grab! Retrying %s", gift.GiftId)
			waitUntilRecovered(isActiveFn, 6)
			continue
		end
		task.wait(0.15)
	end

	-- ONLY return to SafeZone after actually picking up the gift!
	if GameBridge.IsCarryingGift() then
		Session.CurrentState = "ReturnChristmasGift"
		Session.Detail = "Got " .. gift.GiftId .. "! Returning to SafeZone"
		Movement.RetreatToSafeZone(isActiveFn)
		task.wait(0.25)
		runChristmasOpenGifts()
		return true
	end

	return false
end

-- 8.74 Auto Roll Grade & Trait for Top 4 Raw-Power Dungeon Units (excludes Grade & Trait multipliers)
local DEFAULT_GRADE_ORDER = {
	"D", "C", "B", "A", "A+", "S", "S+", "Z", "Z+",
	"God", "Infinity", "Omega", "Dragon", "Emperor", "Demon", "Sigma",
}

local function getGradeRank(gradeName)
	if type(gradeName) ~= "string" or gradeName == "" then
		return 0
	end
	local gradeCfg = GameBridge.Configs.GradeConfig
	local order = (type(gradeCfg) == "table" and type(gradeCfg.Order) == "table") and gradeCfg.Order or DEFAULT_GRADE_ORDER
	for i, name in ipairs(order) do
		if name == gradeName then
			return i
		end
	end
	return 0
end

local function hasTargetGrade(gradeName, minGradeName)
	local minRank = getGradeRank(minGradeName)
	if minRank <= 0 then
		return true
	end
	return getGradeRank(gradeName) >= minRank
end

local function hasTargetTrait(traitName, targetMap)
	if type(traitName) ~= "string" or type(targetMap) ~= "table" then
		return false
	end
	return targetMap[traitName] == true
end

local DUNGEON_NEVER_PLAYABLE = {
	Tatsumaki = true,
	["Doctor Doom"] = true,
	Thanos = true,
	Griffith = true,
	Femto = true,
}

local DUNGEON_NO_TEAM_STAGES = {
	Dungeons = true,
	DungeonPack = true,
	InfinityCastle = true,
	ValleyOfTheEnd = true,
	GhoulsPlayground = true,
	InfiniteTrain = true,
	KrampusRaid = true,
	KrampusGate = true,
	DragonBalls = true,
}

local function isUnitDungeonPlayable(item)
	if type(item) ~= "table" then
		return false
	end
	local charName = item.CharacterName
	if type(charName) ~= "string" or charName == "" then
		return false
	end

	local towerUtil = GameBridge.TowerUtil
	if type(towerUtil) == "table" then
		if type(towerUtil.NeverPlayable) == "table" and towerUtil.NeverPlayable[charName] then
			return false
		end
		if type(towerUtil.IsPlayable) == "function" then
			local okPlay, playable = pcall(towerUtil.IsPlayable, charName)
			if okPlay then
				return playable == true
			end
		end
	end

	if DUNGEON_NEVER_PLAYABLE[charName] then
		return false
	end
	if item.Stage and DUNGEON_NO_TEAM_STAGES[tostring(item.Stage)] then
		return false
	end

	local charCfg = GameBridge.Configs.CharacterConfig
	if type(charCfg) == "table" then
		local def = (type(charCfg.Get) == "function" and charCfg.Get(charName))
			or (type(charCfg.Characters) == "table" and charCfg.Characters[charName])
			or charCfg[charName]
		if type(def) == "table" then
			local noTeam = (type(towerUtil) == "table" and type(towerUtil.NoTeamStages) == "table") and towerUtil.NoTeamStages or DUNGEON_NO_TEAM_STAGES
			if noTeam[tostring(def.Stage)] or noTeam[tostring(def.AssetStage)] then
				return false
			end
		end
	end

	return true
end

local function getUnitRawDungeonPower(item)
	if not isUnitDungeonPlayable(item) then
		return nil
	end
	local towerUtil = GameBridge.TowerUtil
	if type(towerUtil) == "table" and type(towerUtil.GetStats) == "function" then
		local rawItem = table.clone(item)
		rawItem.Trait = nil
		rawItem.Grade = nil
		local okStats, stats = pcall(towerUtil.GetStats, rawItem)
		if okStats and type(stats) == "table" then
			local dmg = tonumber(stats.Damage) or 0
			local hp = tonumber(stats.Health) or 0
			return dmg + hp
		end
	end
	local rank = getRarityRank(item.Rarity)
	local weight = tonumber(item.Weight) or 0
	local mutBonus = (type(item.Mutation) == "string" and item.Mutation ~= "") and 50000 or 0
	return rank * 100000 + weight + mutBonus
end

local function getTopRawPowerUnits(snap, count)
	local limit = math.max(1, tonumber(count) or 5)
	local candidates = {}
	local seen = {}

	local function addFrom(list)
		for _, item in ipairs(list) do
			if type(item) == "table" and type(item.Id) == "string" and item.Kind == "Character" and not seen[item.Id] then
				seen[item.Id] = true
				local rawPower = getUnitRawDungeonPower(item)
				if rawPower and rawPower > 0 then
					table.insert(candidates, {
						Id = item.Id,
						Name = tostring(item.CharacterName or item.PackName or "Unit"),
						Rarity = item.Rarity,
						RarityRank = getRarityRank(item.Rarity),
						Grade = item.Grade,
						Trait = item.Trait,
						RawPower = rawPower,
					})
				end
			end
		end
	end

	addFrom(snap.Placed)
	addFrom(snap.Backpack)

	-- Match dungeon team selection: highest Rarity first (so Divinity+ in Top 5 are always included), then highest raw power
	table.sort(candidates, function(a, b)
		if a.RarityRank ~= b.RarityRank then
			return a.RarityRank > b.RarityRank
		end
		if a.RawPower ~= b.RawPower then
			return a.RawPower > b.RawPower
		end
		return a.Id < b.Id
	end)

	local top = {}
	for i = 1, math.min(limit, #candidates) do
		table.insert(top, candidates[i])
	end
	return top
end

local function getTargetTraitsForUnit(unit, cfg)
	local divRank = getRarityRank((type(cfg) == "table" and cfg.DivinityMinRarity) or "Divinity")
	local uRank = (type(unit) == "table" and (unit.RarityRank or getRarityRank(unit.Rarity))) or 0
	if divRank > 0 and uRank >= divRank then
		if type(cfg) == "table" and type(cfg.DivinityTargetTraits) == "table" then
			return cfg.DivinityTargetTraits
		end
		return { Blessed = true }
	end
	return (type(cfg) == "table" and type(cfg.TargetTraits) == "table") and cfg.TargetTraits or {}
end

local function hasPendingAutoRoll(snap)
	local cfg = Config.AutoRoll
	if not (cfg and cfg.Enabled) or game.PlaceId ~= 133151378618377 then
		return false
	end
	if not (cfg.RollGrade or cfg.RollTrait) then
		return false
	end
	local topUnits = getTopRawPowerUnits(snap, cfg.TopCount or 5)
	if #topUnits == 0 then
		return false
	end
	local gradeCfg = GameBridge.Configs.GradeConfig
	local traitCfg = GameBridge.Configs.TraitConfig
	local gradeDataKey = (type(gradeCfg) == "table" and type(gradeCfg.DataName) == "string") and gradeCfg.DataName or "Gems"
	local gradeCost = (type(gradeCfg) == "table" and tonumber(gradeCfg.RollCost)) or 100
	local traitDataKey = (type(traitCfg) == "table" and type(traitCfg.DataName) == "string") and traitCfg.DataName or "TraitRerolls"
	local traitCost = (type(traitCfg) == "table" and tonumber(traitCfg.RollCost)) or 5
	local gems = math.floor(tonumber(GameBridge.GetData(gradeDataKey)) or 0)
	local rerolls = math.floor(tonumber(GameBridge.GetData(traitDataKey)) or 0)

	for _, u in ipairs(topUnits) do
		if cfg.RollGrade and gems >= gradeCost and not hasTargetGrade(u.Grade, cfg.MinGrade) then
			return true
		end
		if cfg.RollTrait and rerolls >= traitCost and not hasTargetTrait(u.Trait, getTargetTraitsForUnit(u, cfg)) then
			return true
		end
	end
	return false
end

local function runAutoRoll(snap, isActiveFn)
	local cfg = Config.AutoRoll
	if not (cfg and cfg.Enabled) then
		return false
	end
	if game.PlaceId ~= 133151378618377 then
		return false
	end
	if not (cfg.RollGrade or cfg.RollTrait) then
		return false
	end
	if not hasPendingAutoRoll(snap) then
		return false
	end
	if not canRunCooldown("AutoRoll", Config.Cooldowns.AutoRoll or 5) then
		return false
	end

	local topUnits = getTopRawPowerUnits(snap, cfg.TopCount or 5)
	if #topUnits == 0 then
		return false
	end

	local gradeCfg = GameBridge.Configs.GradeConfig
	local traitCfg = GameBridge.Configs.TraitConfig

	local gradeDataKey = (type(gradeCfg) == "table" and type(gradeCfg.DataName) == "string") and gradeCfg.DataName or "Gems"
	local gradeCost = (type(gradeCfg) == "table" and tonumber(gradeCfg.RollCost)) or 100
	local gradeDelay = math.max(0.18, (type(gradeCfg) == "table" and tonumber(gradeCfg.RateLimit)) or 0.15)

	local traitDataKey = (type(traitCfg) == "table" and type(traitCfg.DataName) == "string") and traitCfg.DataName or "TraitRerolls"
	local traitCost = (type(traitCfg) == "table" and tonumber(traitCfg.RollCost)) or 5
	local traitDelay = math.max(0.18, (type(traitCfg) == "table" and tonumber(traitCfg.RateLimit)) or 0.15)

	local gems = math.floor(tonumber(GameBridge.GetData(gradeDataKey)) or 0)
	local rerolls = math.floor(tonumber(GameBridge.GetData(traitDataKey)) or 0)
	local maxRolls = tonumber(cfg.MaxRollsPerPass) or 0 -- 0 = unlimited until target or out of currency

	local rollsDone = 0
	local didWork = false
	local function canContinueRolling()
		return isActiveFn() and (maxRolls <= 0 or rollsDone < maxRolls)
	end

	Session.AutoRolling = true

	-- Roll sequentially across the top 5 dungeon team units (1 -> 5) until target reached or out of items
	for idx, u in ipairs(topUnits) do
		if not canContinueRolling() then
			break
		end

		if cfg.RollGrade then
			local failStreak = 0
			while canContinueRolling() and gems >= gradeCost and not hasTargetGrade(u.Grade, cfg.MinGrade) do
				Session.CurrentState = "AutoRoll"
				Session.Detail = string.format("Grade [%d/%d] %s (%s | Gems:%s)", idx, #topUnits, u.Name, tostring(u.Grade or "None"), formatNum(gems))
				local ok, res = GameBridge.Invoke("Grades", "Roll", u.Id)
				rollsDone += 1
				if ok and type(res) == "table" and res.Success then
					failStreak = 0
					u.Grade = res.Grade
					gems = math.floor(tonumber(GameBridge.GetData(gradeDataKey)) or math.max(0, gems - gradeCost))
					didWork = true
					task.wait(gradeDelay)
				else
					failStreak += 1
					if failStreak >= 2 then
						break
					end
					task.wait(0.35)
					gems = math.floor(tonumber(GameBridge.GetData(gradeDataKey)) or gems)
				end
			end
		end

		if cfg.RollTrait then
			local unitTargetTraits = getTargetTraitsForUnit(u, cfg)
			local failStreak = 0
			while canContinueRolling() and rerolls >= traitCost and not hasTargetTrait(u.Trait, unitTargetTraits) do
				Session.CurrentState = "AutoRoll"
				Session.Detail = string.format("Trait [%d/%d] %s (%s | Rerolls:%d)", idx, #topUnits, u.Name, tostring(u.Trait or "None"), rerolls)
				local ok, res = GameBridge.Invoke("Traits", "Roll", u.Id)
				rollsDone += 1
				if ok and type(res) == "table" and res.Success then
					failStreak = 0
					u.Trait = res.Trait
					rerolls = math.floor(tonumber(GameBridge.GetData(traitDataKey)) or math.max(0, rerolls - traitCost))
					didWork = true
					task.wait(traitDelay)
				else
					failStreak += 1
					if failStreak >= 2 then
						break
					end
					task.wait(0.35)
					rerolls = math.floor(tonumber(GameBridge.GetData(traitDataKey)) or rerolls)
				end
			end
		end
	end

	Session.AutoRolling = false
	return didWork
end

-- 8.745 Auto Buy Gamepasses with Essence (Dungeon passes first, then remaining passes, cheapest -> most expensive)
local FALLBACK_PASS_CATALOG = {
	DungeonDamage2 = { ProductId = 3734133145, DisplayName = "x2 Damage", Attribute = "RobuxDungeonDamage2", Dungeon = true, FallbackEssence = 7 },
	DungeonFast = { ProductId = 3734133355, DisplayName = "Fast Dugeon", Attribute = "RobuxDungeonFast", Dungeon = true, FallbackEssence = 7 },
	DungeonGems2 = { ProductId = 3734133264, DisplayName = "x2 Gems", Attribute = "RobuxDungeonGems2", Dungeon = true, FallbackEssence = 8 },
	DungeonLuck2 = { ProductId = 3734133091, DisplayName = "x2 Dugeon Luck", Attribute = "RobuxDungeonLuck2", Dungeon = true, FallbackEssence = 9 },
	Roll2 = { ProductId = 3728187318, DisplayName = "+2 Roll", Attribute = "RobuxRoll2", Dungeon = false, FallbackEssence = 3 },
	VIP = { ProductId = 3728187546, DisplayName = "VIP", Attribute = "RobuxVIP", Dungeon = false, FallbackEssence = 4 },
	Luck2 = { ProductId = 3722465436, DisplayName = "x2 Luck", Attribute = "RobuxLuck2", Dungeon = false, FallbackEssence = 7 },
	Cash2 = { ProductId = 3722465496, DisplayName = "x2 Money", Attribute = "RobuxCash2", Dungeon = false, FallbackEssence = 7 },
	Growth2 = { ProductId = 3722465578, DisplayName = "x2 Growth", Attribute = "RobuxGrowth2", Dungeon = false, FallbackEssence = 7 },
	Mutation2 = { ProductId = 3728187211, DisplayName = "x2 Mutation", Attribute = "RobuxMutation2", Dungeon = false, FallbackEssence = 10 },
	Luck4 = { ProductId = 3722465326, DisplayName = "x4 Luck", Attribute = "RobuxLuck4", Dungeon = false, FallbackEssence = 12 },
	TraitsLuck2 = { ProductId = 3743905253, DisplayName = "x2 Traits Luck", Attribute = "RobuxTraitsLuck2", Dungeon = false, FallbackEssence = 13 },
	GradesLuck2 = { ProductId = 3738435332, DisplayName = "x2 Grades Luck + Faster Rolls", Attribute = "RobuxGradesLuck2", Dungeon = false, FallbackEssence = 20 },
}

local _essenceCostCache = {}

local function getPassEssenceCost(productId, key, robuxPerEssence)
	if type(productId) ~= "number" or productId <= 0 then
		return nil
	end
	if _essenceCostCache[productId] ~= nil then
		return _essenceCostCache[productId]
	end
	local rate = (type(robuxPerEssence) == "number" and robuxPerEssence > 0) and robuxPerEssence or 40
	local ok, info = pcall(MarketplaceService.GetProductInfo, MarketplaceService, productId, Enum.InfoType.Product)
	if ok and type(info) == "table" and type(info.PriceInRobux) == "number" and info.PriceInRobux > 0 then
		local cost = math.max(1, math.ceil(info.PriceInRobux / rate))
		_essenceCostCache[productId] = cost
		return cost
	end
	local fb = FALLBACK_PASS_CATALOG[key]
	if fb and type(fb.FallbackEssence) == "number" then
		return fb.FallbackEssence
	end
	return nil
end

local function isPassOwned(key, info, inv)
	if type(info) == "table" and type(info.Attribute) == "string" and info.Attribute ~= "" then
		if LocalPlayer:GetAttribute(info.Attribute) == true then
			return true
		end
	end
	if LocalPlayer:GetAttribute("Robux" .. tostring(key)) == true then
		return true
	end
	if type(inv) == "table" and type(inv.Passes) == "table" then
		for _, entry in ipairs(inv.Passes) do
			if type(entry) == "table" and entry.PassName == key then
				return true
			end
		end
	end
	return false
end

local function getEffectiveTeamSize()
	local towerCfg = GameBridge.Configs.TowerConfig
	local baseSize = (type(towerCfg) == "table" and tonumber(towerCfg.TeamSize)) or 4
	local maxSize = (type(towerCfg) == "table" and tonumber(towerCfg.MaxTeamSize)) or 5
	local dataKey = (type(towerCfg) == "table" and type(towerCfg.DataName) == "string") and towerCfg.DataName or "Tower"
	local sharedKey = (type(towerCfg) == "table" and type(towerCfg.SharedDataName) == "string") and towerCfg.SharedDataName or "Tower"
	local d1 = GameBridge.GetData(dataKey)
	local d2 = (sharedKey ~= dataKey) and GameBridge.GetData(sharedKey) or nil

	local towerUtil = GameBridge.TowerUtil
	if type(towerUtil) == "table" and type(towerUtil.GetTeamSize) == "function" then
		local ok, sz = pcall(towerUtil.GetTeamSize, d1, d2)
		if ok and type(sz) == "number" and sz >= baseSize then
			return sz
		end
	end
	if (type(d1) == "table" and d1.ExtraUnit == true) or (type(d2) == "table" and d2.ExtraUnit == true) then
		return maxSize
	end
	return baseSize
end

local function isExtraUnitUnlocked()
	local towerCfg = GameBridge.Configs.TowerConfig
	local maxSize = (type(towerCfg) == "table" and tonumber(towerCfg.MaxTeamSize)) or 5
	return getEffectiveTeamSize() >= maxSize
end

local function runAutoBuyEssencePasses(isActiveFn)
	local cfg = Config.AutoEssencePasses
	if not (cfg and cfg.Enabled) then
		return false
	end
	if not canRunCooldown("EssencePasses", Config.Cooldowns.EssencePasses or 15) then
		return false
	end

	local essence = math.floor(tonumber(LocalPlayer:GetAttribute("EssenceCount")) or 0)
	if essence <= 0 then
		return false
	end

	local dsc = GameBridge.Configs.DungeonShopConfig
	local rsc = GameBridge.Configs.RobuxShopConfig
	local towerCfg = GameBridge.Configs.TowerConfig

	local onPassCooldown = false
	if type(dsc) == "table" and type(dsc.GetEssenceBuys) == "function" then
		local okB, _, waitSec = pcall(dsc.GetEssenceBuys, GameBridge.GetData("Monetization"), workspace:GetServerTimeNow())
		if okB and type(waitSec) == "number" and waitSec > 0 then
			onPassCooldown = true
		end
	end

	local wantFifthUnit = (cfg.UnlockFifthUnit ~= false) and not isExtraUnitUnlocked()
	local extraProdId = (type(towerCfg) == "table" and tonumber(towerCfg.ExtraUnitProductId)) or 3735171300
	local extraCost = (type(towerCfg) == "table" and tonumber(towerCfg.ExtraUnitEssence)) or 15

	local function tryUnlockFifthUnit()
		if not (wantFifthUnit and isActiveFn() and essence >= extraCost and extraProdId > 0) then
			return false, false
		end
		Session.CurrentState = "BuyEssencePass"
		Session.Detail = string.format("Unlocking +1 Dungeon Unit Slot (%d Essence)", extraCost)
		local ok, res = GameBridge.Invoke("Monetization", "BuyWithEssence", {
			ProductId = extraProdId,
			Expected = extraCost,
		})
		if ok and type(res) == "table" and res.Success then
			Session.Counts.ShopBuys += 1
			task.wait(0.3)
			essence = math.floor(tonumber(LocalPlayer:GetAttribute("EssenceCount")) or math.max(0, essence - extraCost))
			wantFifthUnit = false
			return true, false
		end
		local reason = type(res) == "table" and tostring(res.Reason or "") or ""
		local hitLim = (reason == "DailyLimit" or reason == "Limited" or reason == "SoldOut")
		return false, hitLim
	end

	-- If on gamepass Essence cooldown, skip directly to unlocking the 5th unit slot if Essence is enough
	if onPassCooldown then
		if wantFifthUnit and essence >= extraCost then
			local bought = tryUnlockFifthUnit()
			return bought
		end
		return false
	end

	local robuxPerEssence = (type(dsc) == "table" and type(dsc.Essence) == "table" and tonumber(dsc.Essence.Robux)) or 40
	local passKeys = (type(dsc) == "table" and type(dsc.Passes) == "table" and #dsc.Passes > 0) and dsc.Passes or {
		"DungeonDamage2", "DungeonFast", "DungeonGems2", "DungeonLuck2",
		"Roll2", "VIP", "Luck2", "Cash2", "Growth2", "Mutation2", "Luck4", "TraitsLuck2", "GradesLuck2",
	}

	local inv = GameBridge.GetData("Inventory")
	local dungeonMissing = {}
	local otherMissing = {}

	for _, key in ipairs(passKeys) do
		local liveInfo = (type(rsc) == "table" and type(rsc.Passes) == "table") and rsc.Passes[key] or nil
		local fbInfo = FALLBACK_PASS_CATALOG[key]
		local info = liveInfo or fbInfo
		if type(info) == "table" then
			local prodId = tonumber(info.ProductId) or (fbInfo and fbInfo.ProductId) or 0
			local isDungeon = (liveInfo and liveInfo.Dungeon == true) or (fbInfo and fbInfo.Dungeon == true) or false
			if prodId > 0 and not isPassOwned(key, info, inv) then
				local cost = getPassEssenceCost(prodId, key, robuxPerEssence)
				if cost and cost > 0 then
					local entry = {
						Key = key,
						Name = tostring(info.DisplayName or key),
						ProductId = prodId,
						Cost = cost,
					}
					if isDungeon then
						table.insert(dungeonMissing, entry)
					else
						table.insert(otherMissing, entry)
					end
				end
			end
		end
	end

	local function sortCheapest(a, b)
		if a.Cost ~= b.Cost then
			return a.Cost < b.Cost
		end
		return a.Key < b.Key
	end

	table.sort(dungeonMissing, sortCheapest)
	table.sort(otherMissing, sortCheapest)

	-- Priority: (1) All 4 Dungeon passes -> (2) Unlock 5th Unit Slot (15 Essence) -> (3) Remaining passes
	if #dungeonMissing == 0 and wantFifthUnit then
		local boughtFifth, hitLimFifth = tryUnlockFifthUnit()
		if boughtFifth and not hitLimFifth and essence > 0 then
			Session.LastRun.EssencePasses = 0
		end
		return boughtFifth
	end

	local targetList = (#dungeonMissing > 0) and dungeonMissing or otherMissing
	if #targetList == 0 then
		return false
	end

	local didWork = false
	local hitLimit = false
	for _, pass in ipairs(targetList) do
		if not isActiveFn() then
			break
		end
		if essence < pass.Cost then
			-- Sorted cheapest-first, so cannot afford this or any later pass in the group
			break
		end

		Session.CurrentState = "BuyEssencePass"
		Session.Detail = string.format("Buying %s (%d Essence)", pass.Name, pass.Cost)
		local ok, res = GameBridge.Invoke("Monetization", "BuyWithEssence", {
			ProductId = pass.ProductId,
			Expected = pass.Cost,
		})
		if ok and type(res) == "table" and res.Success then
			didWork = true
			Session.Counts.ShopBuys += 1
			task.wait(0.3)
			essence = math.floor(tonumber(LocalPlayer:GetAttribute("EssenceCount")) or math.max(0, essence - pass.Cost))
		else
			local reason = type(res) == "table" and tostring(res.Reason or "") or ""
			if reason == "DailyLimit" or reason == "Limited" or reason == "SoldOut" then
				hitLimit = true
			end
			break
		end
	end

	-- If we finished buying in Group 1 and still have leftover Essence, allow immediate re-check for next stage
	if didWork and not hitLimit and essence > 0 then
		Session.LastRun.EssencePasses = 0
	end

	return didWork
end

-- 8.746 Auto Summon Star Shards (x10 Normal when StarShardCount >= 50, until depleted)
local function runAutoSummon(isActiveFn)
	local cfg = Config.AutoSummon
	if not (cfg and cfg.Enabled) then
		return false
	end
	if not canRunCooldown("AutoSummon", Config.Cooldowns.AutoSummon or 6) then
		return false
	end

	local summonCfg = GameBridge.Configs.SummonConfig
	local banner = tostring(cfg.Banner or "Starfall")
	local tier = tostring(cfg.Tier or "Normal")
	local count = math.max(1, tonumber(cfg.Count) or 10)
	local unitCost = 5
	if type(summonCfg) == "table" and type(summonCfg.Tiers) == "table" then
		for _, t in ipairs(summonCfg.Tiers) do
			if type(t) == "table" and t.Id == tier and tonumber(t.Cost) then
				unitCost = tonumber(t.Cost)
				break
			end
		end
	end
	local batchCost = unitCost * count
	local minShards = math.max(tonumber(cfg.MinShards) or 50, batchCost)
	local delaySec = math.max(0.65, (type(summonCfg) == "table" and tonumber(summonCfg.RateLimit)) or 0.6)
	local maxRolls = math.max(1, tonumber(cfg.MaxRollsPerPass) or 20)

	local shards = math.floor(tonumber(LocalPlayer:GetAttribute("StarShardCount")) or 0)
	if shards < minShards then
		return false
	end

	local rollsDone = 0
	local didWork = false
	while isActiveFn() and shards >= batchCost and rollsDone < maxRolls do
		Session.CurrentState = "AutoSummon"
		Session.Detail = string.format("Summon %s x%d (Shards: %d)", tier, count, shards)
		local ok, res = GameBridge.Invoke("Summon", "Roll", {
			Count = count,
			Tier = tier,
			Banner = banner,
		})
		rollsDone += 1
		if ok and type(res) == "table" and res.Success then
			didWork = true
			task.wait(delaySec)
			shards = math.floor(tonumber(LocalPlayer:GetAttribute("StarShardCount")) or math.max(0, shards - batchCost))
		else
			break
		end
	end

	-- If still enough Star Shards after hitting pass cap, allow continuing right away on next loop tick
	if didWork and shards >= batchCost then
		Session.LastRun.AutoSummon = 0
	end

	return didWork
end

-- 8.7465 Auto Craft Machine (spin 3 fragments until owning Luffy Sun God (Gear 6), then stop)
local CRAFT_FRAGMENT_PRIORITY = {
	{ Id = "SunGodFragment", Wild = false },
	{ Id = "StarFragment", Wild = true },
	{ Id = "BaryonFragment", Wild = false },
	{ Id = "DarkMetalFragment", Wild = false },
	{ Id = "BlackFlameFragment", Wild = false },
	{ Id = "DemonSpiritFragment", Wild = false },
}

local function ownsCharacterUnit(snap, targetName)
	if type(targetName) ~= "string" or targetName == "" then
		return false
	end
	local function checkList(list)
		if type(list) ~= "table" then
			return false
		end
		for _, item in ipairs(list) do
			if type(item) == "table" and item.Kind == "Character" and item.CharacterName == targetName then
				return true
			end
		end
		return false
	end
	return checkList(snap and snap.Placed) or checkList(snap and snap.Backpack)
end

local function buildCraftSlots(slotsNeeded, targetUnit)
	local counts = {}
	local total = 0
	for _, f in ipairs(CRAFT_FRAGMENT_PRIORITY) do
		local c = math.floor(tonumber(LocalPlayer:GetAttribute(f.Id .. "Count")) or 0)
		counts[f.Id] = c
		total += c
	end
	if total < slotsNeeded then
		return nil, total
	end

	local slots = {}
	for _, f in ipairs(CRAFT_FRAGMENT_PRIORITY) do
		while #slots < slotsNeeded and (counts[f.Id] or 0) > 0 do
			counts[f.Id] -= 1
			if f.Wild then
				table.insert(slots, { Id = f.Id, Target = targetUnit })
			else
				table.insert(slots, { Id = f.Id })
			end
		end
		if #slots >= slotsNeeded then
			break
		end
	end
	if #slots < slotsNeeded then
		return nil, total
	end
	return slots, total
end

local function runAutoCraft(snap, isActiveFn)
	local cfg = Config.AutoCraft
	if not (cfg and cfg.Enabled) then
		return false
	end
	if not canRunCooldown("AutoCraft", Config.Cooldowns.AutoCraft or 8) then
		return false
	end

	local targetUnit = tostring(cfg.TargetUnit or "Luffy Sun God (Gear 6)")
	if ownsCharacterUnit(snap, targetUnit) then
		return false
	end

	local craftCfg = GameBridge.Configs.CraftMachineConfig
	if type(craftCfg) == "table" and type(craftCfg.IsOpen) == "function" then
		local okOpen, isOpen = pcall(craftCfg.IsOpen)
		if okOpen and isOpen == false then
			return false
		end
	end

	local slotsNeeded = (type(craftCfg) == "table" and tonumber(craftCfg.Slots)) or 3
	local delaySec = math.max(0.85, (type(craftCfg) == "table" and tonumber(craftCfg.RateLimit)) or 0.8)
	local maxSpins = math.max(1, tonumber(cfg.MaxSpinsPerPass) or 15)

	local slots, totalFrags = buildCraftSlots(slotsNeeded, targetUnit)
	if not slots then
		return false
	end

	local spinsDone = 0
	local didWork = false
	local gotTarget = false

	while isActiveFn() and slots and spinsDone < maxSpins do
		Session.CurrentState = "AutoCraft"
		Session.Detail = string.format("Crafting for %s (Frags: %d)", targetUnit, totalFrags)
		local ok, res = GameBridge.Invoke("Craft", "Spin", { Slots = slots })
		spinsDone += 1
		if ok and type(res) == "table" and res.Success then
			didWork = true
			if res.Unit == targetUnit then
				gotTarget = true
				Session.Detail = "Crafted " .. targetUnit .. "!"
				break
			end
			task.wait(delaySec)
			slots, totalFrags = buildCraftSlots(slotsNeeded, targetUnit)
		else
			break
		end
	end

	if didWork and not gotTarget and slots then
		Session.LastRun.AutoCraft = 0
	end

	return didWork
end

-- 8.747 Auto Buy Divinity+ Units & Excess-Seal Gamepasses with Golden Seal
local _sealDoneKeys = {}
local _sealBlockedPassIds = {}

local function buyExcessSealPasses(seals, reserve, isActiveFn)
	if seals <= reserve then
		return false, seals
	end
	local dsc = GameBridge.Configs.DungeonShopConfig
	local rsc = GameBridge.Configs.RobuxShopConfig
	local towerCfg = GameBridge.Configs.TowerConfig
	local robuxPerEssence = (type(dsc) == "table" and type(dsc.Essence) == "table" and tonumber(dsc.Essence.Robux)) or 40
	local passKeys = (type(dsc) == "table" and type(dsc.Passes) == "table" and #dsc.Passes > 0) and dsc.Passes or {
		"DungeonDamage2", "DungeonFast", "DungeonGems2", "DungeonLuck2",
		"Roll2", "VIP", "Luck2", "Cash2", "Growth2", "Mutation2", "Luck4", "TraitsLuck2", "GradesLuck2",
	}

	local inv = GameBridge.GetData("Inventory")
	local dungeonMissing = {}
	local otherMissing = {}

	for _, key in ipairs(passKeys) do
		local liveInfo = (type(rsc) == "table" and type(rsc.Passes) == "table") and rsc.Passes[key] or nil
		local fbInfo = FALLBACK_PASS_CATALOG[key]
		local info = liveInfo or fbInfo
		if type(info) == "table" then
			local prodId = tonumber(info.ProductId) or (fbInfo and fbInfo.ProductId) or 0
			local isDungeon = (liveInfo and liveInfo.Dungeon == true) or (fbInfo and fbInfo.Dungeon == true) or false
			if prodId > 0 and not _sealBlockedPassIds[prodId] and not isPassOwned(key, info, inv) then
				local cost = getPassEssenceCost(prodId, key, robuxPerEssence) or 0
				local entry = {
					Key = key,
					Name = tostring(info.DisplayName or key),
					ProductId = prodId,
					EssenceCost = cost,
				}
				if isDungeon then
					table.insert(dungeonMissing, entry)
				else
					table.insert(otherMissing, entry)
				end
			end
		end
	end

	-- With Golden Seal (1 Seal = any pass), buy the highest-Essence-value pass first within each group
	local function sortMostExpensive(a, b)
		if a.EssenceCost ~= b.EssenceCost then
			return a.EssenceCost > b.EssenceCost
		end
		return a.Key < b.Key
	end
	table.sort(dungeonMissing, sortMostExpensive)
	table.sort(otherMissing, sortMostExpensive)

	local queue = {}
	for _, p in ipairs(dungeonMissing) do
		table.insert(queue, p)
	end
	local extraProdId = (type(towerCfg) == "table" and tonumber(towerCfg.ExtraUnitProductId)) or 3735171300
	if (not Config.AutoEssencePasses or Config.AutoEssencePasses.UnlockFifthUnit ~= false)
		and extraProdId > 0 and not _sealBlockedPassIds[extraProdId] and not isExtraUnitUnlocked() then
		table.insert(queue, {
			Key = "ExtraUnit",
			Name = "+1 Dungeon Unit Slot",
			ProductId = extraProdId,
			EssenceCost = (type(towerCfg) == "table" and tonumber(towerCfg.ExtraUnitEssence)) or 15,
		})
	end
	for _, p in ipairs(otherMissing) do
		table.insert(queue, p)
	end

	local didWork = false
	for _, item in ipairs(queue) do
		if not isActiveFn() or seals <= reserve then
			break
		end
		Session.CurrentState = "BuyGoldenSeal"
		Session.Detail = string.format("Seal (>%d): Buying %s", reserve, item.Name)
		local ok, res = GameBridge.Invoke("Monetization", "BuyWithSeal", item.ProductId)
		if ok and type(res) == "table" and res.Success then
			didWork = true
			Session.Counts.ShopBuys += 1
			task.wait(0.3)
			seals = math.floor(tonumber(LocalPlayer:GetAttribute("GoldenSealCount")) or math.max(0, seals - 1))
		else
			local reason = type(res) == "table" and tostring(res.Reason or "") or ""
			if reason == "Owned" or reason == "Limited" or reason == "RobuxOnly" or reason == "NotSold" then
				_sealBlockedPassIds[item.ProductId] = true
			else
				break
			end
		end
	end
	return didWork, seals
end

local function runAutoBuyGoldenSeal(isActiveFn)
	local cfg = Config.AutoGoldenSeal
	if not (cfg and cfg.Enabled) then
		return false
	end
	if not canRunCooldown("GoldenSeal", Config.Cooldowns.GoldenSeal or 3) then
		return false
	end

	local seals = math.floor(tonumber(LocalPlayer:GetAttribute("GoldenSealCount")) or 0)
	if seals <= 0 then
		return false
	end

	local dsc = GameBridge.Configs.DungeonShopConfig
	local sd = GameBridge.ServerData
	if type(dsc) ~= "table" or type(dsc.Offers) ~= "table" or type(sd) ~= "table" or type(sd.Get) ~= "function" then
		return false
	end

	local stockDataKey = (type(dsc.ExclusiveStock) == "table" and dsc.ExclusiveStock.DataKey) or "ExclusiveStock"
	local okS, stockMap = pcall(sd.Get, stockDataKey)
	if not okS or type(stockMap) ~= "table" then
		return false
	end
	local loadingMap = type(stockMap._Loading) == "table" and stockMap._Loading or nil

	local minRank = getRarityRank(cfg.MinRarity or "Divinity")
	local now = workspace:GetServerTimeNow()
	local targets = {}
	local seenKeys = {}

	local function considerUnit(unitName, stockKey, maxStock)
		if type(unitName) ~= "string" or type(stockKey) ~= "string" or seenKeys[stockKey] or _sealDoneKeys[stockKey] then
			return
		end
		seenKeys[stockKey] = true
		if loadingMap and loadingMap[stockKey] == true then
			return
		end
		local offer = dsc.Offers[unitName]
		local prodId = type(offer) == "table" and tonumber(offer.ProductId) or 0
		if prodId <= 0 then
			return
		end
		local rarity = (type(dsc.RotationRarity) == "function" and dsc.RotationRarity(unitName))
			or GameBridge.GetCharacterRarity(unitName)
		local rank = getRarityRank(rarity)
		local isVariantMatch = false
		local displayLabel = unitName
		if rank < minRank and cfg.IncludeVariants ~= false and type(offer.Variants) == "table" then
			local bestVarRank = 0
			local bestVarName = nil
			local bestVarRarity = nil
			for _, v in ipairs(offer.Variants) do
				if type(v) == "table" and type(v.Character) == "string" then
					local vRarity = GameBridge.GetCharacterRarity(v.Character)
					local vRank = getRarityRank(vRarity)
					if vRank >= minRank and vRank > bestVarRank then
						bestVarRank = vRank
						bestVarName = v.Character
						bestVarRarity = vRarity
					end
				end
			end
			if bestVarRank >= minRank then
				rank = bestVarRank
				rarity = bestVarRarity
				isVariantMatch = true
				displayLabel = string.format("%s (%s)", unitName, bestVarName)
			end
		end
		if rank < minRank then
			return
		end
		local cap = tonumber(maxStock) or (type(dsc.RotationStock) == "function" and tonumber(dsc.RotationStock(unitName))) or 0
		local sold = tonumber(stockMap[stockKey]) or 0
		local left = math.max(0, cap - sold)
		if left <= 0 then
			return
		end
		table.insert(targets, {
			Name = displayLabel,
			Rarity = tostring(rarity),
			Rank = rank,
			IsVariant = isVariantMatch,
			ProductId = prodId,
			StockKey = stockKey,
			MaxStock = cap,
			Left = left,
		})
	end

	-- 1) Check active Admin Restock first
	local arDataKey = (type(dsc.AdminRestock) == "table" and dsc.AdminRestock.DataKey) or "AdminRestock"
	local okAr, ar = pcall(sd.Get, arDataKey)
	if okAr and type(ar) == "table" and type(ar.Unit) == "string" then
		local endsAt = tonumber(ar.EndsAt)
		if not endsAt or now < endsAt then
			local arKey = (type(dsc.AdminRestockKey) == "function" and dsc.AdminRestockKey(ar)) or ar.Key
			if type(arKey) == "string" then
				considerUnit(ar.Unit, arKey, tonumber(ar.Stock))
			end
		end
	end

	-- 2) Check current Shop Rotation units
	if type(dsc.RotationCycle) == "function" and type(dsc.GetRotation) == "function" and type(dsc.RotationStockKey) == "function" then
		local okC, cycle = pcall(dsc.RotationCycle, now)
		if okC and type(cycle) == "number" then
			local okR, rotList = pcall(dsc.GetRotation, cycle)
			if okR and type(rotList) == "table" then
				for _, unitName in ipairs(rotList) do
					local okK, sKey = pcall(dsc.RotationStockKey, unitName, cycle)
					if okK and type(sKey) == "string" then
						considerUnit(unitName, sKey, nil)
					end
				end
			end
		end
	end

	local didWork = false

	if #targets > 0 then
		-- Prioritize guaranteed Divinity+ before Variant offers, then highest rarity first (Above All > Divinity)
		table.sort(targets, function(a, b)
			if a.IsVariant ~= b.IsVariant then
				return not a.IsVariant
			end
			if a.Rank ~= b.Rank then
				return a.Rank > b.Rank
			end
			return a.Name < b.Name
		end)

		for _, u in ipairs(targets) do
			if not isActiveFn() or seals <= 0 then
				break
			end
			Session.CurrentState = "BuyGoldenSeal"
			Session.Detail = string.format("Seal: Buying %s (%d/%d left)", u.Name, u.Left, u.MaxStock)
			local ok, res = GameBridge.Invoke("Monetization", "BuyWithSeal", u.ProductId)
			if ok and type(res) == "table" and res.Success then
				_sealDoneKeys[u.StockKey] = true
				Session.Counts.ShopBuys += 1
				didWork = true
				task.wait(0.3)
				seals = math.floor(tonumber(LocalPlayer:GetAttribute("GoldenSealCount")) or math.max(0, seals - 1))
			else
				local reason = type(res) == "table" and tostring(res.Reason or "") or ""
				if reason == "Limited" or reason == "SoldOut" or reason == "RobuxOnly" or reason == "NotSold" then
					_sealDoneKeys[u.StockKey] = true
				end
			end
		end
	end

	-- Spend any excess Golden Seals above reserve (default > 2) on missing Gamepasses / 5th Slot
	local reserve = math.max(0, tonumber(cfg.ReserveForUnits) or 2)
	if cfg.BuyPassesAboveReserve ~= false and seals > reserve and isActiveFn() then
		local boughtPass
		boughtPass, seals = buyExcessSealPasses(seals, reserve, isActiveFn)
		if boughtPass then
			didWork = true
		end
	end

	return didWork
end

-- 8.75 Auto Dungeon / Towers (Hybrid every 5 min or DungeonOnly, Auto Best Team, Auto Battle + Dungeon Potions)
local function getUnitCombatPower(item)
	if not isUnitDungeonPlayable(item) then
		return nil
	end
	local towerUtil = GameBridge.TowerUtil
	if type(towerUtil) == "table" and type(towerUtil.GetStats) == "function" then
		local okStats, stats = pcall(towerUtil.GetStats, item)
		if okStats and type(stats) == "table" then
			local dmg = tonumber(stats.Damage) or 0
			local hp = tonumber(stats.Health) or 0
			return dmg + hp
		end
	end
	return getUnitRawDungeonPower(item)
end

local function getTopDungeonUnits(snap, count)
	local limit = math.max(1, tonumber(count) or getEffectiveTeamSize())
	local candidates = {}
	local seen = {}

	local function addFrom(list)
		if type(list) ~= "table" then
			return
		end
		for _, item in ipairs(list) do
			if type(item) == "table" and type(item.Id) == "string" and item.Kind == "Character" and not seen[item.Id] then
				seen[item.Id] = true
				local power = getUnitCombatPower(item)
				if power and power > 0 then
					table.insert(candidates, {
						Id = item.Id,
						Name = tostring(item.CharacterName or item.PackName or "Unit"),
						Rarity = item.Rarity,
						RarityRank = getRarityRank(item.Rarity),
						Power = power,
						Weight = tonumber(item.Weight) or 0,
						Mutation = item.Mutation,
						Mutation2 = item.Mutation2,
					})
				end
			end
		end
	end

	addFrom(snap.Placed)
	addFrom(snap.Backpack)

	-- Strict priority: highest Rarity first, then highest actual combat power (Damage + Health)
	table.sort(candidates, function(a, b)
		if a.RarityRank ~= b.RarityRank then
			return a.RarityRank > b.RarityRank
		end
		if a.Power ~= b.Power then
			return a.Power > b.Power
		end
		if a.Weight ~= b.Weight then
			return a.Weight > b.Weight
		end
		return a.Id < b.Id
	end)

	local top = {}
	for i = 1, math.min(limit, #candidates) do
		table.insert(top, candidates[i])
	end
	return top
end

-- 8.751 Auto Syringes (Permafrost Blue + Demonic Red via MutateMachine) for Top 5 Dungeon Team units
local function runAutoSyringe(snap, isActiveFn)
	local cfg = Config.AutoSyringe
	if not (cfg and cfg.Enabled) or game.PlaceId ~= 133151378618377 then
		return false
	end
	if not canRunCooldown("AutoSyringe", Config.Cooldowns.AutoSyringe or 8) then
		return false
	end

	local blueCount = math.floor(tonumber(LocalPlayer:GetAttribute("PermafrostSyringeCount")) or 0)
	local redCount = math.floor(tonumber(LocalPlayer:GetAttribute("DemonicSyringeCount")) or 0)
	local machineCount = math.floor(tonumber(LocalPlayer:GetAttribute("MutateMachineCount")) or 0)
	if blueCount <= 0 and machineCount <= 0 then
		return false
	end

	local topUnits = getTopDungeonUnits(snap, cfg.TopCount or 5)
	if #topUnits == 0 then
		return false
	end

	local didWork = false

	-- 1) Blue Syringe (PermafrostSyringe): inject directly onto Top 5 units that do not yet have Permafrost
	if blueCount > 0 then
		for idx, u in ipairs(topUnits) do
			if not isActiveFn() or blueCount <= 0 then
				break
			end
			local hasBlue = (u.Mutation == "Permafrost" or u.Mutation2 == "Permafrost")
			if not hasBlue then
				Session.CurrentState = "AutoSyringe"
				Session.Detail = string.format("Blue Syringe [%d/%d] -> %s", idx, #topUnits, u.Name)
				local ok, res = GameBridge.Invoke("Items", "UseSyringe", {
					Id = "PermafrostSyringe",
					Target = u.Id,
				})
				if ok and type(res) == "table" and res.Success then
					u.Mutation = "Permafrost"
					didWork = true
					task.wait(0.35)
					blueCount = math.floor(tonumber(LocalPlayer:GetAttribute("PermafrostSyringeCount")) or math.max(0, blueCount - 1))
				else
					break
				end
			end
		end
	end

	-- 2) Red Syringe (DemonicSyringe) + MutateMachine:
	-- Only fuse onto Top 5 units that ALREADY have Permafrost and do NOT have a 2nd mutation yet.
	-- Fodder MUST be in Backpack, NOT in Top 5, and strictly below Divinity rarity.
	if machineCount > 0 then
		local topSet = {}
		for _, u in ipairs(topUnits) do
			topSet[u.Id] = true
		end
		local divRank = getRarityRank("Divinity")
		local charCfg = GameBridge.Configs.CharacterConfig
		local noSecondMut = (type(charCfg) == "table" and type(charCfg.NoSecondMutation) == "table") and charCfg.NoSecondMutation or {}
		local usedFodder = {}

		local function pickWeakestFodder(requireDemonic)
			local best = nil
			for _, item in ipairs(snap.Backpack) do
				if type(item) == "table" and type(item.Id) == "string" and item.Kind == "Character"
					and not topSet[item.Id] and not usedFodder[item.Id] then
					local rank = getRarityRank(item.Rarity)
					if rank < divRank then
						local matches = (not requireDemonic) or (item.Mutation == "Demonic")
						if matches then
							local weight = tonumber(item.Weight) or 0
							if not best
								or rank < best.Rank
								or (rank == best.Rank and weight < best.Weight)
								or (rank == best.Rank and weight == best.Weight and item.Id < best.Id) then
								best = {
									Id = item.Id,
									Name = tostring(item.CharacterName or "Unit"),
									Rank = rank,
									Weight = weight,
									Locked = item.Locked == true,
									Mutation = item.Mutation,
								}
							end
						end
					end
				end
			end
			return best
		end

		for idx, u in ipairs(topUnits) do
			if not isActiveFn() or machineCount <= 0 then
				break
			end
			local hasPermafrost = (u.Mutation == "Permafrost")
			local hasSecond = (type(u.Mutation2) == "string" and u.Mutation2 ~= "")
			local alreadyDemonic = (u.Mutation == "Demonic" or u.Mutation2 == "Demonic")
			if hasPermafrost and not hasSecond and not alreadyDemonic and not noSecondMut[u.Name] then
				-- Prefer an existing Demonic fodder in Backpack (< Divinity, not Top 5) before spending a Red Syringe
				local fodder = pickWeakestFodder(true)
				if not fodder and redCount > 0 then
					local rawFodder = pickWeakestFodder(false)
					if rawFodder then
						if rawFodder.Locked then
							GameBridge.Invoke("Economy", "SetLocked", { Ids = { rawFodder.Id }, On = false })
							task.wait(0.2)
						end
						Session.CurrentState = "AutoSyringe"
						Session.Detail = string.format("Red Syringe -> fodder %s (for %s)", rawFodder.Name, u.Name)
						local okRed, resRed = GameBridge.Invoke("Items", "UseSyringe", {
							Id = "DemonicSyringe",
							Target = rawFodder.Id,
						})
						if okRed and type(resRed) == "table" and resRed.Success then
							rawFodder.Mutation = "Demonic"
							fodder = rawFodder
							didWork = true
							task.wait(0.35)
							redCount = math.floor(tonumber(LocalPlayer:GetAttribute("DemonicSyringeCount")) or math.max(0, redCount - 1))
						end
					end
				end

				if fodder then
					if fodder.Locked then
						GameBridge.Invoke("Economy", "SetLocked", { Ids = { fodder.Id }, On = false })
						task.wait(0.2)
					end
					Session.CurrentState = "AutoSyringe"
					Session.Detail = string.format("MutateMachine [%d/%d] %s + Demonic", idx, #topUnits, u.Name)
					local okFuse, resFuse = GameBridge.Invoke("Items", "UseFusion", {
						Id = "MutateMachine",
						Target = u.Id,
						Source = fodder.Id,
					})
					if okFuse and type(resFuse) == "table" and resFuse.Success then
						u.Mutation2 = "Demonic"
						usedFodder[fodder.Id] = true
						didWork = true
						task.wait(0.45)
						machineCount = math.floor(tonumber(LocalPlayer:GetAttribute("MutateMachineCount")) or math.max(0, machineCount - 1))
					else
						break
					end
				end
			end
		end
	end

	return didWork
end

local function pickBestTowerTeam(snap)
	local topUnits = getTopDungeonUnits(snap, getEffectiveTeamSize())
	local ids = {}
	for _, u in ipairs(topUnits) do
		table.insert(ids, u.Id)
	end

	if #ids == 0 then
		local td = GameBridge.GetData("Tower")
		if type(td) == "table" and type(td.Team) == "table" then
			return table.clone(td.Team)
		end
	end
	return ids
end

-- Persistent dungeon rotation state across place teleports (writefile/readfile)
local function getDungeonStateFile()
	return "kaitan_dungeon_" .. tostring(LocalPlayer.UserId) .. ".json"
end

local function loadDungeonRotationState()
	if type(isfile) == "function" and type(readfile) == "function" then
		local path = getDungeonStateFile()
		local ok, exists = pcall(isfile, path)
		if ok and exists then
			local okR, raw = pcall(readfile, path)
			if okR and type(raw) == "string" then
				local okD, data = pcall(function() return HttpService:JSONDecode(raw) end)
				if okD and type(data) == "table" then
					if type(data.RotationIndex) == "number" then
						Session.Dungeon.RotationIndex = math.max(1, math.floor(data.RotationIndex))
					end
					if type(data.RotationRunsDone) == "number" then
						Session.Dungeon.RotationRunsDone = math.max(0, math.floor(data.RotationRunsDone))
					end
					if type(data.InBurst) == "boolean" then
						Session.Dungeon.InBurst = data.InBurst
					end
					if type(data.LastRunUnix) == "number" then
						local elapsed = math.max(0, os.time() - data.LastRunUnix)
						Session.Dungeon.LastRunAt = os.clock() - elapsed
					end
				end
			end
		end
	end
end

local function saveDungeonRotationState()
	if type(writefile) == "function" then
		pcall(function()
			local payload = HttpService:JSONEncode({
				RotationIndex = Session.Dungeon.RotationIndex,
				RotationRunsDone = Session.Dungeon.RotationRunsDone or 0,
				InBurst = Session.Dungeon.InBurst == true,
				LastRunUnix = os.time(),
			})
			writefile(getDungeonStateFile(), payload)
		end)
	end
end

local function getDungeonRotation()
	local cfg = Config.AutoDungeon
	if type(cfg.Rotation) == "table" and #cfg.Rotation > 0 then
		return cfg.Rotation
	end
	local list = {}
	local towerCfg = GameBridge.Configs.TowerConfig
	if towerCfg and type(towerCfg.Dungeons) == "table" then
		for name in pairs(towerCfg.Dungeons) do
			table.insert(list, name)
		end
		table.sort(list)
	end
	if #list == 0 then
		list = { "Krampus Raid", "Valley Of The End", "Ghoul's Playground", "Infinite Train" }
	end
	return list
end

local function canonicalDungeonBaseName(rawName)
	if type(rawName) ~= "string" or rawName == "" then
		return "Valley Of The End"
	end
	local trimmed = rawName:match("^%s*(.-)%s*$") or rawName
	local lower = trimmed:lower()
	if lower == "valley" or lower == "valey" or lower == "valley of the end" then
		return "Valley Of The End"
	end
	if lower == "ghoul" or lower == "ghouls playground" or lower == "ghoul's playground" then
		return "Ghoul's Playground"
	end
	if lower == "krampus" or lower == "kampus" or lower == "krampus raid" or lower:sub(1, 12) == "krampus raid" then
		return "Krampus Raid"
	end
	if lower == "raid" or lower == "infinite train" or lower:sub(1, 14) == "infinite train" then
		return "Infinite Train"
	end
	if type(GameBridge.Configs.RaidModes) == "table" and type(GameBridge.Configs.RaidModes.Bare) == "function" then
		local okBare, bare = pcall(GameBridge.Configs.RaidModes.Bare, trimmed)
		if okBare and type(bare) == "string" and bare ~= "" then
			return bare
		end
	end
	return trimmed
end

local function parseRotationEntry(entry)
	if type(entry) == "table" then
		local n = entry.Name or entry.Dungeon or entry[1]
		local r = tonumber(entry.Runs or entry.Count or entry[2])
		if r and r >= 1 then
			return tostring(n or ""), math.floor(r)
		end
		return tostring(n or ""), nil
	end
	return tostring(entry or ""), nil
end

local function getDungeonRunCount(rawEntry)
	local rawName, inlineRuns = parseRotationEntry(rawEntry)
	if inlineRuns and inlineRuns >= 1 then
		return inlineRuns
	end
	local cfg = Config.AutoDungeon
	local runCounts = type(cfg) == "table" and type(cfg.RunCounts) == "table" and cfg.RunCounts or nil
	if runCounts then
		local direct = tonumber(runCounts[rawName])
		if direct and direct >= 1 then
			return math.floor(direct)
		end
		local canon = canonicalDungeonBaseName(rawName)
		local canonVal = tonumber(runCounts[canon])
		if canonVal and canonVal >= 1 then
			return math.floor(canonVal)
		end
		local canonLower = canon:lower()
		for k, v in pairs(runCounts) do
			if type(k) == "string" and canonicalDungeonBaseName(k):lower() == canonLower then
				local num = tonumber(v)
				if num and num >= 1 then
					return math.floor(num)
				end
			end
		end
	end
	return 1
end

local function getHighestUnlockedRaidParty(baseRaidName)
	local raidCfg = GameBridge.Configs.RaidMenuConfig
	local raidModes = GameBridge.Configs.RaidModes
	local raidDef = nil
	if type(raidCfg) == "table" then
		if type(raidCfg.Get) == "function" then
			local okGet, res = pcall(raidCfg.Get, baseRaidName)
			if okGet and type(res) == "table" then
				raidDef = res
			end
		end
		if not raidDef and type(raidCfg.Raids) == "table" then
			local targetLower = tostring(baseRaidName):lower()
			for _, r in ipairs(raidCfg.Raids) do
				if type(r) == "table" and type(r.Name) == "string" and r.Name:lower() == targetLower then
					raidDef = r
					break
				end
			end
			if not raidDef then
				raidDef = raidCfg.Raids[1]
			end
		end
	end

	local raidName = (type(raidDef) == "table" and type(raidDef.Name) == "string") and raidDef.Name or baseRaidName
	local defaultSaveKey = (raidName:lower():find("krampus") and "KrampusKey") or "ValleyTower"
	local saveKey = (type(raidDef) == "table" and type(raidDef.SaveKey) == "string") and raidDef.SaveKey or defaultSaveKey
	local saveData = GameBridge.GetData(saveKey)

	if type(raidModes) == "table" and type(raidModes.List) == "table" and #raidModes.List > 0 then
		for i = #raidModes.List, 1, -1 do
			local mode = raidModes.List[i]
			if type(mode) == "table" and type(mode.Name) == "string" then
				local locked = nil
				if type(raidModes.Locked) == "function" then
					local okLock, lockRes = pcall(raidModes.Locked, saveData, mode.Name)
					if okLock then
						locked = lockRes
					end
				end
				if locked == nil then
					if type(raidModes.Party) == "function" then
						local okParty, partyName = pcall(raidModes.Party, raidName, mode.Name)
						if okParty and type(partyName) == "string" and partyName ~= "" then
							return partyName
						end
					end
					if i == 1 or mode.Name == "Normal" then
						return raidName
					end
					return raidName .. " (" .. mode.Name .. ")"
				end
			end
		end
	end

	-- Fallback when RaidModes module is unavailable
	if type(saveData) == "table" then
		local hardClears = math.max(tonumber(saveData.RaidClearsHard) or 0, saveData.RaidBestHard ~= nil and 1 or 0)
		if hardClears >= 10 then
			return raidName .. " (Nightmare)"
		end
		local normalClears = math.max(tonumber(saveData.RaidClears) or 0, saveData.RaidBest ~= nil and 1 or 0)
		if normalClears >= 3 then
			return raidName .. " (Hard)"
		end
	end
	return raidName
end

local function resolveDungeonPartyName(rawEntry)
	local rawName = parseRotationEntry(rawEntry)
	if type(rawName) ~= "string" or rawName == "" then
		return "Valley Of The End"
	end
	local lower = rawName:lower()
	if lower == "valley" or lower == "valey" or lower == "valley of the end" then
		return "Valley Of The End"
	end
	if lower == "ghoul" or lower == "ghouls playground" or lower == "ghoul's playground" then
		return "Ghoul's Playground"
	end

	local cfg = Config.AutoDungeon
	local raidCfg = GameBridge.Configs.RaidMenuConfig
	local isRaidAlias = (lower == "raid" or lower == "infinite train" or lower:sub(1, 14) == "infinite train"
		or lower == "krampus" or lower == "kampus" or lower == "krampus raid" or lower:sub(1, 12) == "krampus raid")
	if not isRaidAlias and type(raidCfg) == "table" and type(raidCfg.Get) == "function" then
		local okGet, res = pcall(raidCfg.Get, rawName)
		if okGet and type(res) == "table" then
			isRaidAlias = true
		end
	end

	if isRaidAlias then
		local baseName = canonicalDungeonBaseName(rawName)
		if cfg.RaidHighestDifficulty ~= false then
			return getHighestUnlockedRaidParty(baseName)
		end
		-- If a specific mode was requested, verify it is unlocked; otherwise fall back to highest unlocked
		if type(raidCfg) == "table" and type(raidCfg.Get) == "function" and type(raidCfg.Locked) == "function" then
			local okGet, raidDef = pcall(raidCfg.Get, rawName)
			if okGet and type(raidDef) == "table" then
				local saveData = GameBridge.GetData(raidDef.SaveKey or "ValleyTower")
				local okLock, locked = pcall(raidCfg.Locked, saveData, rawName)
				if okLock and locked ~= nil then
					return getHighestUnlockedRaidParty(raidDef.Name or baseName)
				end
				return rawName
			end
		end
		return baseName
	end

	return rawName
end

local function isInDungeonArena()
	local towerCfg = GameBridge.Configs.TowerConfig
	local attr = (towerCfg and towerCfg.Dungeon and towerCfg.Dungeon.ArenaAttribute) or "DungeonArena"
	return LocalPlayer:GetAttribute(attr) ~= nil
end

local function shouldRunDungeon(snap)
	local cfg = Config.AutoDungeon
	if not (cfg and cfg.Enabled) then
		return false
	end
	if Session.AutoRolling or (type(snap) == "table" and hasPendingAutoRoll(snap)) then
		return false
	end
	local minSpeed = tonumber(cfg.MinSpeed) or 0
	if minSpeed > 0 then
		local curSpeed = (type(snap) == "table" and tonumber(snap.Speed)) or tonumber(GameBridge.GetData("Speed")) or 0
		if curSpeed < minSpeed then
			return false
		end
	end
	if GameBridge.IsCarryingPack() or GameBridge.IsCarryingGift() or GameBridge.IsCarryingDragonBall() then
		return false
	end
	-- Do not interrupt active map Dragon Boll pickup
	if hasUnownedMapDragonBall() then
		return false
	end
	-- Do not interrupt active Christmas event in Hybrid mode
	if cfg.Mode ~= "DungeonOnly" and Config.AutoChristmasGifts then
		local xmas = workspace:FindFirstChild("ChristmasGifts")
		if xmas and #xmas:GetChildren() > 0 then
			return false
		end
	end

	local now = os.clock()
	-- Consecutive multi-run burst (Mode A): re-enter immediately after short 5s warmup without waiting IntervalMinutes
	if Session.Dungeon.InBurst then
		if (now - Session.StartedAt) < 5 then
			return false
		end
		return (now - Session.Dungeon.LastRunAt) >= 5
	end

	if cfg.Mode == "DungeonOnly" then
		if Session.Dungeon.LastRunAt == 0 then
			return true
		end
		local delaySec = math.max(5, (tonumber(cfg.IntervalMinutes) or 5) * 60)
		return (now - Session.Dungeon.LastRunAt) >= delaySec
	end
	local intervalSec = math.max(30, (tonumber(cfg.IntervalMinutes) or 5) * 60)
	if Session.Dungeon.LastRunAt == 0 then
		-- Start first dungeon rotation after a short 15s warmup
		return (now - Session.StartedAt) >= 15
	end
	return (now - Session.Dungeon.LastRunAt) >= intervalSec
end

local function runDungeon(snap, isActiveFn)
	if not shouldRunDungeon(snap) then
		return false
	end

	local cfg = Config.AutoDungeon
	local teamIds = cfg.AutoBestTeam and pickBestTowerTeam(snap) or (function()
		local td = GameBridge.GetData("Tower")
		return (type(td) == "table" and type(td.Team) == "table") and table.clone(td.Team) or {}
	end)()
	if #teamIds == 0 then
		return false
	end

	if GameBridge.IsTrainingTreadmill() then
		GameBridge.Fire("Treadmill", "ExitRequest")
		task.wait(0.25)
	end

	-- Set best 4/5-unit team FIRST (server requires a team before DungeonParty.Open!)
	Session.CurrentState = "Dungeon"
	Session.Detail = string.format("Setting dungeon team (%d units)", #teamIds)
	GameBridge.Invoke("DungeonParty", "SetTeam", teamIds)
	task.wait(0.6)

	local rotation = getDungeonRotation()
	local chosenDungeon = nil
	local chosenIdx = 1
	local chosenTargetRuns = 1

	-- Try opening the current dungeon in rotation; if locked/unavailable, advance to the next one
	for _ = 1, #rotation do
		local idx = ((Session.Dungeon.RotationIndex - 1) % #rotation) + 1
		local rawEntry = rotation[idx]
		local targetRuns = getDungeonRunCount(rawEntry)
		if (Session.Dungeon.RotationRunsDone or 0) >= targetRuns then
			Session.Dungeon.RotationRunsDone = 0
		end
		local name = resolveDungeonPartyName(rawEntry)

		Session.CurrentState = "Dungeon"
		Session.Detail = string.format("Opening %s (%d/%d)...", name, (Session.Dungeon.RotationRunsDone or 0) + 1, targetRuns)
		local okOpen, resOpen = GameBridge.Invoke("DungeonParty", "Open", name)
		if okOpen and type(resOpen) == "table" and resOpen.Success then
			chosenDungeon = name
			chosenIdx = idx
			chosenTargetRuns = targetRuns
			break
		end
		-- Unavailable/closed -> move to next rotation entry cleanly
		Session.Dungeon.RotationIndex = (idx % #rotation) + 1
		Session.Dungeon.RotationRunsDone = 0
		Session.Dungeon.InBurst = false
		task.wait(1.1)
	end

	if not chosenDungeon then
		Session.Dungeon.LastRunAt = os.clock()
		Session.Dungeon.InBurst = false
		saveDungeonRotationState()
		return false
	end

	-- Compute post-run rotation/burst state BEFORE teleporting into the Dungeon/Raid place
	local beforeStartIdx = chosenIdx
	local beforeStartRunsDone = Session.Dungeon.RotationRunsDone or 0
	local beforeStartInBurst = Session.Dungeon.InBurst == true
	local nextRunsDone = beforeStartRunsDone + 1
	if nextRunsDone < chosenTargetRuns then
		Session.Dungeon.RotationIndex = chosenIdx
		Session.Dungeon.RotationRunsDone = nextRunsDone
		Session.Dungeon.InBurst = true
	else
		Session.Dungeon.RotationIndex = (chosenIdx % #rotation) + 1
		Session.Dungeon.RotationRunsDone = 0
		Session.Dungeon.InBurst = false
	end

	Session.Dungeon.CurrentName = chosenDungeon
	Session.Dungeon.Active = false
	Session.Dungeon.Ended = false
	Session.Dungeon.Floor = 1

	-- Activate Dungeon potions before starting
	syncPotions({ DungeonGems = true, DungeonDrops = true, DungeonSpeed = true, Cash = (snap.PlacedCount > 0) })
	task.wait(0.4)

	Session.Detail = string.format("[%s] Starting (%d/%d)...", chosenDungeon, nextRunsDone, chosenTargetRuns)
	-- Persist next rotation index, burst counter & timestamp BEFORE teleporting into the Dungeon/Raid place
	saveDungeonRotationState()
	local okStart, resStart = GameBridge.Invoke("DungeonParty", "Start")
	if not okStart or (type(resStart) == "table" and resStart.Success == false) then
		GameBridge.Fire("DungeonParty", "Leave")
		Session.Dungeon.RotationIndex = beforeStartIdx
		Session.Dungeon.RotationRunsDone = beforeStartRunsDone
		Session.Dungeon.InBurst = beforeStartInBurst
		Session.Dungeon.LastRunAt = os.clock()
		saveDungeonRotationState()
		syncPotions({ Speed = true, Cash = (snap.PlacedCount > 0), Luck = true, Mutation = true })
		return false
	end

	Session.Counts.DungeonsRun += 1
	Session.Dungeon.Active = true
	task.wait(1.0)
	GameBridge.Fire("Towers", "SetAuto", true)

	local startedAt = os.clock()
	local maxSec = tonumber(cfg.MaxRunSeconds) or 240
	local exitAtFloor = tonumber(cfg.ExitAtFloor) or 0
	local enteredArena = false

	while isActiveFn() and (os.clock() - startedAt < maxSec) do
		local inArena = isInDungeonArena()
		if inArena then
			enteredArena = true
		end
		if Session.Dungeon.Ended or (enteredArena and not inArena) then
			break
		end
		if not enteredArena and (os.clock() - startedAt > 15) then
			-- Never entered arena after 15s -> bail cleanly
			break
		end
		if exitAtFloor > 0 and Session.Dungeon.Floor >= exitAtFloor then
			break
		end
		Session.CurrentState = "Dungeon"
		Session.Detail = string.format("[%s] Floor %d (Auto-Battle)", chosenDungeon, Session.Dungeon.Floor)
		task.wait(0.5)
	end

	-- Exit dungeon & leave party cleanly, then start 5-minute cooldown before next dungeon in rotation
	if isInDungeonArena() or Session.Dungeon.Active then
		GameBridge.Fire("Towers", "Exit")
	end
	GameBridge.Fire("DungeonParty", "Leave")
	Session.Dungeon.Active = false
	Session.Dungeon.LastRunAt = os.clock()
	saveDungeonRotationState()
	task.wait(0.5)

	-- Smart-pause Dungeon potions immediately after exiting!
	syncPotions({ Speed = true, Cash = (snap.PlacedCount > 0), Luck = true, Mutation = true })
	return true
end

-- 8.8 Auto Skip Intro Cinematic & Complete 15-Step Tutorial (Fresh Accounts)
local function grabAnySafePackInStage(stageName, isActiveFn)
	if GameBridge.IsCarryingPack() then
		Session.CurrentState = "Tutorial"
		Session.Detail = "Tutorial: Returning pack to base"
		Movement.RetreatToSafeZone(isActiveFn)
		return true
	end

	local packsRoot = workspace:FindFirstChild("Game") and workspace.Game:FindFirstChild("Packs")
	local stFolder = packsRoot and packsRoot:FindFirstChild(stageName)
	local spawned = stFolder and stFolder:FindFirstChild("SpawnedPacks")
	if not spawned then
		return false
	end

	local bosses = BossTracker.GetBossSnapshots(Config.BossPredictSeconds)
	local _, _, hrp = getCharacterParts()
	local myPos = hrp and hrp.Position or Vector3.zero

	local bestPack, bestDist = nil, math.huge
	for _, pack in ipairs(spawned:GetChildren()) do
		local prompt = pack:FindFirstChild("StealPrompt", true)
		if prompt and prompt:IsA("ProximityPrompt") and prompt.Enabled then
			local part = pack:IsA("Model") and (pack.PrimaryPart or pack:FindFirstChildWhichIsA("BasePart")) or (pack:IsA("BasePart") and pack)
			local pos = getPromptWorldPos(prompt, part)
			if pos then
				local bDist = BossTracker.GetNearestBossDistance(pos, bosses)
				if bDist >= math.min(Config.BossCampRadius, 12) then
					local d = Vector3.new(pos.X - myPos.X, 0, pos.Z - myPos.Z).Magnitude
					if d < bestDist then
						bestDist = d
						bestPack = { Model = pack, Part = part, Prompt = prompt }
					end
				end
			end
		end
	end

	if not bestPack then
		return false
	end

	if GameBridge.IsTrainingTreadmill() then
		GameBridge.Fire("Treadmill", "ExitRequest")
		task.wait(0.2)
	end

	Session.CurrentState = "Tutorial"
	Session.Detail = string.format("Tutorial: Stealing %s (%s)", bestPack.Model.Name, stageName)

	local reached = Movement.RunToSafe(function()
		if not bestPack.Model.Parent or not bestPack.Prompt.Parent or not bestPack.Prompt.Enabled then
			return nil
		end
		return getPromptWorldPos(bestPack.Prompt, bestPack.Part)
	end, {
		ArriveDist = Config.PickupDistance,
		Timeout = 40,
		AbortOnEmergency = false,
		IsActive = isActiveFn,
	})

	if not reached or not bestPack.Model.Parent or not bestPack.Prompt.Parent then
		return false
	end

	local grabbed = holdStealPrompt(bestPack.Prompt, bestPack.Part, isActiveFn)
	if grabbed or GameBridge.IsCarryingPack() then
		Session.Counts.PacksGrabbed += 1
		Session.Detail = "Tutorial: Returning pack to base"
		Movement.RetreatToSafeZone(isActiveFn)
		return true
	end
	return false
end

local function runTutorial(snap, isActiveFn)
	if not Config.AutoTutorial then
		return false
	end

	-- 1) Auto-skip Intro Cinematic immediately if not seen
	if GameBridge.GetData("IntroCinematicSeen") == false then
		GameBridge.Fire("Intro", "Finished")
		task.wait(0.2)
	end

	-- 2) If Tutorial is already complete, hand off to normal Kai Tan loop
	if GameBridge.GetData("TutorialComplete") == true then
		return false
	end

	local tutStep = tonumber(GameBridge.GetData("TutorialStep")) or 1
	local tutCfg = GameBridge.Configs.TutorialConfig
	local Step = (tutCfg and tutCfg.Step) or {
		StealPack = 1,
		ReturnToBase = 2,
		PlacePack = 3,
		OpenPack = 4,
		EarnCash = 5,
		UnlockTreadmill = 6,
		UpgradeBase = 7,
		GainSpeed = 8,
		StealStagePack = 9,
		ReturnStagePack = 10,
		PlaceStagePack = 11,
		BoostLuck = 12,
		EarnAuraCash = 13,
		BuyAura = 14,
		VisitFreeGift = 15,
	}

	Session.CurrentState = "Tutorial"
	Session.Detail = string.format("Step %d/%d", tutStep, (tutCfg and tutCfg.LastStep) or 15)

	-- Sync tutorial progress periodically
	if canRunCooldown("TutorialSync", 2) then
		GameBridge.Invoke("Tutorial", "Sync", { ViewedFreeGift = (tutStep >= Step.VisitFreeGift) })
	end

	if tutStep == Step.StealPack then
		grabAnySafePackInStage("Stage1", isActiveFn)
	elseif tutStep == Step.ReturnToBase or tutStep == Step.ReturnStagePack then
		Session.Detail = string.format("Step %d: Returning to base", tutStep)
		Movement.RetreatToSafeZone(isActiveFn)
	elseif tutStep == Step.PlacePack or tutStep == Step.PlaceStagePack then
		Session.Detail = string.format("Step %d: Placing pack/character in base", tutStep)
		runPacksOnPlot(snap, isActiveFn, true)
	elseif tutStep == Step.OpenPack then
		Session.Detail = "Step 4: Waiting for pack to grow & opening"
		runPacksOnPlot(snap, isActiveFn, true)
	elseif tutStep == Step.EarnCash then
		Session.Detail = string.format("Step 5: Waiting for starter cash (%s)", formatNum(snap.Cash))
		runPacksOnPlot(snap, isActiveFn, true)
	elseif tutStep == Step.UnlockTreadmill then
		Session.Detail = "Step 6: Unlocking Treadmill"
		GameBridge.Invoke("Treadmill", "Upgrade", {})
	elseif tutStep == Step.UpgradeBase then
		Session.Detail = "Step 7: Upgrading Base"
		GameBridge.Invoke("BaseUpgrade", "Purchase", {})
	elseif tutStep == Step.GainSpeed then
		Session.Detail = "Step 8: Training Speed on Treadmill"
		runTreadmill(isActiveFn, "Step 8: Training Speed on Treadmill")
	elseif tutStep == Step.StealStagePack then
		grabAnySafePackInStage((tutCfg and tutCfg.StealStage) or "Stage2", isActiveFn)
	elseif tutStep == Step.BoostLuck then
		Session.Detail = "Step 12: Upgrading Luck Machine"
		GameBridge.Invoke("LuckMachine", "Upgrade", "One")
	elseif tutStep == Step.EarnAuraCash then
		Session.Detail = string.format("Step 13: Earning Cash for first Aura (%s)", formatNum(snap.Cash))
		runPacksOnPlot(snap, isActiveFn)
	elseif tutStep == Step.BuyAura then
		Session.Detail = "Step 14: Buying & equipping first Aura"
		local firstAura = (tutCfg and type(tutCfg.GetFirstAura) == "function" and tutCfg.GetFirstAura()) or nil
		local auraId = (type(firstAura) == "table" and firstAura.Id) or "EnergyAura"
		GameBridge.Invoke("Auras", "Purchase", auraId)
		task.wait(0.2)
		GameBridge.Invoke("Auras", "Equip", auraId)
	elseif tutStep >= Step.VisitFreeGift then
		Session.Detail = "Step 15: Completing Tutorial (FreeGift)"
		GameBridge.Invoke("Tutorial", "Sync", { ViewedFreeGift = true })
		GameBridge.Invoke("FreeGift", "Claim")
	end

	return true
end

-- ============================================================================
-- [9] ANIME NEON KAI TAN DASHBOARD UI (Matches Reference Layout)
-- ============================================================================
local StatusHud = {
	_gui = nil,
	_refs = {},
	_minimized = false,
}

local RarityCardColor = {
	Common = Color3.fromRGB(160, 170, 190),
	Uncommon = Color3.fromRGB(80, 220, 120),
	Rare = Color3.fromRGB(65, 165, 255),
	Epic = Color3.fromRGB(175, 95, 255),
	Legendary = Color3.fromRGB(255, 175, 45),
	Mythic = Color3.fromRGB(55, 215, 255),
	Mythical = Color3.fromRGB(55, 215, 255),
	Cosmic = Color3.fromRGB(125, 110, 255),
	Divine = Color3.fromRGB(255, 110, 200),
	Omniversal = Color3.fromRGB(255, 85, 125),
	Eternal = Color3.fromRGB(255, 210, 80),
	Primordial = Color3.fromRGB(255, 70, 70),
	Godlike = Color3.fromRGB(255, 230, 115),
	Absolute = Color3.fromRGB(205, 85, 255),
	Immortal = Color3.fromRGB(80, 255, 220),
	Supreme = Color3.fromRGB(255, 145, 55),
	Divinity = Color3.fromRGB(255, 235, 150),
	["???"] = Color3.fromRGB(235, 90, 255),
}

local function addCorner(inst, px)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, px or 10)
	c.Parent = inst
	return c
end

local function addStroke(inst, color, thickness, transparency)
	local s = Instance.new("UIStroke")
	s.Color = color or Color3.fromRGB(115, 80, 235)
	s.Thickness = thickness or 1.5
	s.Transparency = transparency or 0.15
	pcall(function()
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	end)
	s.Parent = inst
	return s
end

local function addGradient(inst, c1, c2, rot)
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(c1, c2)
	g.Rotation = rot or 90
	g.Parent = inst
	return g
end

local function makeStyledCard(parent, size, pos, strokeColor)
	local f = Instance.new("Frame")
	f.Size = size
	f.Position = pos
	f.BackgroundColor3 = Color3.fromRGB(16, 15, 42)
	f.BackgroundTransparency = 0.08
	f.BorderSizePixel = 0
	f.Parent = parent
	addCorner(f, 10)
	addStroke(f, strokeColor or Color3.fromRGB(108, 76, 225), 1.5, 0.2)
	addGradient(f, Color3.fromRGB(24, 20, 62), Color3.fromRGB(12, 11, 32), 90)
	return f
end

local function makeText(parent, text, size, pos, fontSize, color, bold, alignX)
	local lbl = Instance.new("TextLabel")
	lbl.Size = size
	lbl.Position = pos
	lbl.BackgroundTransparency = 1
	lbl.Font = bold and Enum.Font.GothamBlack or Enum.Font.GothamBold
	lbl.TextSize = fontSize
	lbl.TextColor3 = color or Color3.fromRGB(240, 244, 255)
	lbl.TextXAlignment = alignX or Enum.TextXAlignment.Left
	pcall(function()
		lbl.TextTruncate = Enum.TextTruncate.AtEnd
	end)
	lbl.Text = text
	lbl.Parent = parent
	return lbl
end

local function makeActionBtn(parent, text, size, pos, c1, c2, callback, maid)
	local b = Instance.new("TextButton")
	b.Size = size
	b.Position = pos
	b.BackgroundColor3 = c1
	b.BorderSizePixel = 0
	b.Font = Enum.Font.GothamBold
	b.TextSize = 11
	b.TextColor3 = Color3.fromRGB(255, 255, 255)
	b.Text = text
	b.AutoButtonColor = true
	b.Parent = parent
	addCorner(b, 7)
	addStroke(b, Color3.fromRGB(215, 195, 255), 1, 0.6)
	addGradient(b, c1, c2 or c1, 90)
	if callback then
		maid:Give(b.Activated:Connect(callback))
	end
	return b
end

local function attachHudGui(gui)
	-- Clean up any leftover HUD instance in known containers first
	local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 10)
	local hui = nil
	if type(gethui) == "function" then
		local okHui, resHui = pcall(gethui)
		if okHui and typeof(resHui) == "Instance" then
			hui = resHui
		end
	end
	for _, container in ipairs({ CoreGui, hui, pg }) do
		if typeof(container) == "Instance" then
			pcall(function()
				local old = container:FindFirstChild("KaiTanStatusHUD")
				if old and old ~= gui then
					old:Destroy()
				end
			end)
		end
	end

	local function tryParent(container)
		local ok, attached = pcall(function()
			if typeof(container) ~= "Instance" then
				return false
			end
			-- Reject unparented fake folders or ScreenGui containers (a ScreenGui inside a ScreenGui will NOT render!)
			if container:IsA("ScreenGui") then
				return false
			end
			if container ~= game and not container:IsDescendantOf(game) then
				return false
			end
			gui.Parent = container
			return gui.Parent == container
		end)
		return ok and attached == true
	end

	-- 1) Prefer CoreGui (renders reliably above game UIs when accessible)
	if tryParent(CoreGui) then
		return CoreGui
	end
	-- 2) Try gethui() only if it is a valid renderable container inside game (not a ScreenGui / unparented Folder)
	if hui and tryParent(hui) then
		return hui
	end
	-- 3) Guaranteed fallback: PlayerGui (always renders on every executor including Real)
	if pg and tryParent(pg) then
		return pg
	end
	return nil
end

function StatusHud.Create(maid, onTogglePause, onToggleRender, onStop)
	local gui = Instance.new("ScreenGui")
	gui.Name = "KaiTanStatusHUD"
	gui.Enabled = true
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 99999

	-- Full-screen Solid Black Backdrop (covers entire screen when script runs)
	local blackBg = Instance.new("Frame")
	blackBg.Name = "BlackBackdrop"
	blackBg.Size = UDim2.fromScale(1, 1)
	blackBg.Position = UDim2.fromScale(0, 0)
	blackBg.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	blackBg.BackgroundTransparency = 0
	blackBg.BorderSizePixel = 0
	blackBg.ZIndex = 1
	blackBg.Parent = gui

	-- Main Dashboard Container (780 x 426 centered on top of black backdrop, scaled up cleanly via UIScale)
	local root = Instance.new("Frame")
	root.Name = "Dashboard"
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Size = UDim2.fromOffset(780, 426)
	root.Position = UDim2.fromScale(0.5, 0.5)
	root.BackgroundColor3 = Color3.fromRGB(11, 10, 28)
	root.BackgroundTransparency = 0
	root.BorderSizePixel = 0
	root.ZIndex = 10
	root.Parent = gui
	addCorner(root, 14)
	addStroke(root, Color3.fromRGB(145, 85, 255), 2, 0.1)
	addGradient(root, Color3.fromRGB(22, 16, 58), Color3.fromRGB(9, 10, 26), 135)

	local uiScale = Instance.new("UIScale")
	uiScale.Parent = root
	local function updateScale()
		local cam = workspace.CurrentCamera
		if cam then
			local vp = cam.ViewportSize
			uiScale.Scale = math.clamp(math.min(vp.X / 860, vp.Y / 500), 0.55, 1.48)
		else
			uiScale.Scale = 1.0
		end
	end
	updateScale()
	if workspace.CurrentCamera then
		maid:Give(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale))
	end

	-- Persistent Top-Right Screen Controls (same top-right corner whether UI is OPEN or MINIMIZED)
	local topRight = Instance.new("Frame")
	topRight.Name = "TopRightControls"
	topRight.AnchorPoint = Vector2.new(1, 0)
	topRight.Size = UDim2.fromOffset(106, 32)
	topRight.Position = UDim2.new(1, -14, 0, 14)
	topRight.BackgroundTransparency = 1
	topRight.ZIndex = 25
	topRight.Parent = gui

	local toggleVisBtn
	toggleVisBtn = makeActionBtn(topRight, "—", UDim2.fromOffset(64, 30), UDim2.fromOffset(0, 0), Color3.fromRGB(68, 46, 135), Color3.fromRGB(40, 28, 90), function()
		StatusHud._minimized = not StatusHud._minimized
		blackBg.Visible = not StatusHud._minimized
		root.Visible = not StatusHud._minimized
		toggleVisBtn.Text = StatusHud._minimized and "OPEN" or "—"
	end, maid)
	makeActionBtn(topRight, "X", UDim2.fromOffset(34, 30), UDim2.fromOffset(70, 0), Color3.fromRGB(195, 45, 75), Color3.fromRGB(130, 25, 50), onStop, maid)

	-- Draggable Header Zone
	local dragArea = Instance.new("Frame")
	dragArea.Size = UDim2.new(1, 0, 0, 74)
	dragArea.BackgroundTransparency = 1
	dragArea.Parent = root

	local dragging, dragStart, startPos = false, nil, nil
	maid:Give(dragArea.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			dragStart = input.Position
			startPos = root.Position
		end
	end))
	maid:Give(UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local delta = input.Position - dragStart
			root.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
		end
	end))
	maid:Give(UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end))

	-- ========================================================================
	-- TOP HEADER BAR
	-- ========================================================================
	-- Left Logo Title
	local titleTop = makeText(root, "STEAL AN", UDim2.fromOffset(180, 24), UDim2.fromOffset(16, 12), 18, Color3.fromRGB(255, 255, 255), true, Enum.TextXAlignment.Left)
	addGradient(titleTop, Color3.fromRGB(255, 255, 255), Color3.fromRGB(165, 225, 255), 90)
	local titleBot = makeText(root, "ANIME PACK", UDim2.fromOffset(185, 28), UDim2.fromOffset(16, 33), 22, Color3.fromRGB(195, 130, 255), true, Enum.TextXAlignment.Left)
	addGradient(titleBot, Color3.fromRGB(210, 115, 255), Color3.fromRGB(105, 195, 255), 0)

	-- Center Player Info Card
	local playerCard = makeStyledCard(root, UDim2.fromOffset(365, 62), UDim2.fromOffset(205, 10), Color3.fromRGB(125, 85, 255))
	local avatar = Instance.new("ImageLabel")
	avatar.Size = UDim2.fromOffset(48, 48)
	avatar.Position = UDim2.fromOffset(8, 7)
	avatar.BackgroundColor3 = Color3.fromRGB(30, 24, 70)
	avatar.BorderSizePixel = 0
	avatar.Parent = playerCard
	addCorner(avatar, 8)
	addStroke(avatar, Color3.fromRGB(175, 115, 255), 1.5, 0.1)
	task.spawn(function()
		local okImg, url = pcall(Players.GetUserThumbnailAsync, Players, LocalPlayer.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
		if okImg and type(url) == "string" and avatar.Parent then
			avatar.Image = url
		end
	end)

	local refs = StatusHud._refs
	table.clear(refs)

	refs.PlayerName = makeText(playerCard, LocalPlayer.Name .. "  ★", UDim2.fromOffset(155, 18), UDim2.fromOffset(64, 5), 14, Color3.fromRGB(255, 255, 255), true)
	refs.Cash = makeText(playerCard, "Cash : $0", UDim2.fromOffset(155, 16), UDim2.fromOffset(64, 24), 12, Color3.fromRGB(70, 245, 130), false)
	refs.CashPerSec = makeText(playerCard, "Cash/s : $0", UDim2.fromOffset(155, 16), UDim2.fromOffset(64, 41), 11, Color3.fromRGB(255, 215, 75), false)
	refs.Speed = makeText(playerCard, "⚡ Speed : 0", UDim2.fromOffset(140, 18), UDim2.fromOffset(222, 14), 12, Color3.fromRGB(115, 220, 255), false)
	refs.SpeedMult = makeText(playerCard, "⬆ Reb : 0 | Pot : 0", UDim2.fromOffset(140, 18), UDim2.fromOffset(222, 34), 11, Color3.fromRGB(205, 155, 255), false)

	-- Right Top Domain Card (full height of header now that window controls moved to screen top-right)
	local domainCard = makeStyledCard(root, UDim2.fromOffset(186, 62), UDim2.fromOffset(582, 10), Color3.fromRGB(130, 95, 255))
	refs.DomainLabel = makeText(domainCard, "📍 Domain : Stage1", UDim2.fromOffset(172, 20), UDim2.fromOffset(8, 12), 12, Color3.fromRGB(235, 235, 255), true)
	local domainBarBg = Instance.new("Frame")
	domainBarBg.Size = UDim2.fromOffset(170, 10)
	domainBarBg.Position = UDim2.fromOffset(8, 38)
	domainBarBg.BackgroundColor3 = Color3.fromRGB(28, 24, 65)
	domainBarBg.BorderSizePixel = 0
	domainBarBg.Parent = domainCard
	addCorner(domainBarBg, 5)
	refs.DomainFill = Instance.new("Frame")
	refs.DomainFill.Size = UDim2.fromScale(0.75, 1)
	refs.DomainFill.BackgroundColor3 = Color3.fromRGB(160, 85, 255)
	refs.DomainFill.BorderSizePixel = 0
	refs.DomainFill.Parent = domainBarBg
	addCorner(refs.DomainFill, 4)
	addGradient(refs.DomainFill, Color3.fromRGB(120, 80, 255), Color3.fromRGB(210, 105, 255), 0)

	-- ========================================================================
	-- ROW 1: Placed Packs Growing in Base (Left) + Bot Status / Grade (Right)
	-- ========================================================================
	local packCard = makeStyledCard(root, UDim2.fromOffset(515, 106), UDim2.fromOffset(14, 82), Color3.fromRGB(100, 125, 255))
	makeText(packCard, "📦 Placed Packs (Growing in Base)", UDim2.fromOffset(260, 18), UDim2.fromOffset(10, 5), 12, Color3.fromRGB(255, 255, 255), true)
	refs.PackSummary = makeText(packCard, "Growing: 0 | Ready: 0", UDim2.fromOffset(210, 16), UDim2.fromOffset(295, 6), 11, Color3.fromRGB(165, 200, 255), false, Enum.TextXAlignment.Right)

	refs.PackSlots = {}
	local slotColors = {
		{ Color3.fromRGB(150, 70, 255), Color3.fromRGB(110, 45, 210) },
		{ Color3.fromRGB(235, 110, 40), Color3.fromRGB(185, 65, 25) },
		{ Color3.fromRGB(45, 165, 255), Color3.fromRGB(30, 110, 210) },
	}
	for i = 1, 3 do
		local sc = makeStyledCard(packCard, UDim2.fromOffset(160, 74), UDim2.fromOffset(10 + (i - 1) * 167, 25), slotColors[i][1])
		local pStroke = sc:FindFirstChildOfClass("UIStroke")
		local pIcon = Instance.new("ImageLabel")
		pIcon.Size = UDim2.fromOffset(48, 48)
		pIcon.Position = UDim2.fromOffset(6, 13)
		pIcon.BackgroundColor3 = Color3.fromRGB(26, 22, 62)
		pIcon.BorderSizePixel = 0
		pIcon.ScaleType = Enum.ScaleType.Fit
		pIcon.Parent = sc
		addCorner(pIcon, 8)
		addStroke(pIcon, slotColors[i][1], 1.2, 0.25)

		local nameLbl = makeText(sc, "No Pack", UDim2.fromOffset(96, 16), UDim2.fromOffset(60, 6), 11, Color3.fromRGB(245, 245, 255), true)
		local timeLbl = makeText(sc, "--:--", UDim2.fromOffset(96, 16), UDim2.fromOffset(60, 24), 11, Color3.fromRGB(255, 220, 95), true)
		local slotPackId = { Id = nil }
		local btn = makeActionBtn(sc, "Growing", UDim2.fromOffset(94, 22), UDim2.fromOffset(60, 45), slotColors[i][1], slotColors[i][2], function()
			if slotPackId.Id then
				task.spawn(function()
					GameBridge.Invoke("Packs", "OpenOwned", slotPackId.Id)
				end)
			end
		end, maid)
		refs.PackSlots[i] = { Card = sc, Stroke = pStroke, Icon = pIcon, Name = nameLbl, Timer = timeLbl, Btn = btn, Target = slotPackId }
	end

	-- Right Row 1: Live Status / Activity Card
	local statusCard = makeStyledCard(root, UDim2.fromOffset(230, 106), UDim2.fromOffset(536, 82), Color3.fromRGB(165, 85, 255))
	makeText(statusCard, "★ Bot Status / Activity", UDim2.fromOffset(210, 18), UDim2.fromOffset(10, 5), 12, Color3.fromRGB(255, 225, 120), true)
	refs.StateBadge = makeText(statusCard, "State : Init", UDim2.fromOffset(210, 20), UDim2.fromOffset(10, 26), 13, Color3.fromRGB(220, 165, 255), true)
	refs.DetailText = makeText(statusCard, "Bootstrapping...", UDim2.fromOffset(210, 16), UDim2.fromOffset(10, 49), 10, Color3.fromRGB(190, 210, 240), false)
	refs.BossText = makeText(statusCard, "Boss : FAR | 00:00:00", UDim2.fromOffset(140, 16), UDim2.fromOffset(10, 77), 10, Color3.fromRGB(255, 195, 115), false)
	refs.PauseBtn = makeActionBtn(statusCard, "Pause", UDim2.fromOffset(66, 22), UDim2.fromOffset(154, 74), Color3.fromRGB(115, 65, 215), Color3.fromRGB(80, 40, 165), onTogglePause, maid)

	-- ========================================================================
	-- ROW 2: Units Collection with Real Unit Icons (Left) + Rebirth (Right)
	-- ========================================================================
	local unitsCard = makeStyledCard(root, UDim2.fromOffset(515, 128), UDim2.fromOffset(14, 196), Color3.fromRGB(100, 130, 255))
	makeText(unitsCard, "👥 Units Collection (Top Equipped)", UDim2.fromOffset(280, 18), UDim2.fromOffset(10, 5), 12, Color3.fromRGB(255, 255, 255), true)
	makeActionBtn(unitsCard, "Equip Best", UDim2.fromOffset(82, 20), UDim2.fromOffset(423, 4), Color3.fromRGB(85, 120, 255), Color3.fromRGB(60, 75, 205), function()
		task.spawn(function()
			GameBridge.Invoke("Packs", "EquipBest", {})
			GameBridge.Invoke("Items", "EquipBest")
		end)
	end, maid)

	refs.UnitSlots = {}
	for i = 1, 4 do
		local uc = makeStyledCard(unitsCard, UDim2.fromOffset(118, 94), UDim2.fromOffset(10 + (i - 1) * 125, 27), Color3.fromRGB(95, 95, 150))
		local uStroke = uc:FindFirstChildOfClass("UIStroke")
		local uName = makeText(uc, "Empty Slot", UDim2.fromOffset(108, 15), UDim2.fromOffset(5, 4), 10, Color3.fromRGB(240, 240, 255), true, Enum.TextXAlignment.Center)
		local uIcon = Instance.new("ImageLabel")
		uIcon.Size = UDim2.fromOffset(44, 44)
		uIcon.Position = UDim2.fromOffset(37, 20)
		uIcon.BackgroundColor3 = Color3.fromRGB(24, 20, 56)
		uIcon.BorderSizePixel = 0
		uIcon.ScaleType = Enum.ScaleType.Fit
		uIcon.Parent = uc
		addCorner(uIcon, 8)
		local uRarity = makeText(uc, "+", UDim2.fromOffset(108, 14), UDim2.fromOffset(5, 65), 10, Color3.fromRGB(150, 155, 195), true, Enum.TextXAlignment.Center)
		local uMeta = makeText(uc, "No Unit", UDim2.fromOffset(108, 13), UDim2.fromOffset(5, 79), 9, Color3.fromRGB(255, 215, 90), false, Enum.TextXAlignment.Center)
		refs.UnitSlots[i] = { Card = uc, Stroke = uStroke, Icon = uIcon, Name = uName, Rarity = uRarity, Meta = uMeta }
	end

	-- Right Row 2: Rebirth Card
	local rebirthCard = makeStyledCard(root, UDim2.fromOffset(230, 128), UDim2.fromOffset(536, 196), Color3.fromRGB(155, 85, 255))
	makeText(rebirthCard, "🔄 Rebirth", UDim2.fromOffset(180, 18), UDim2.fromOffset(10, 6), 13, Color3.fromRGB(255, 255, 255), true)
	refs.RebirthProg = makeText(rebirthCard, "Rebirths : 0", UDim2.fromOffset(210, 18), UDim2.fromOffset(10, 28), 12, Color3.fromRGB(235, 225, 255), true, Enum.TextXAlignment.Center)
	local rebBarBg = Instance.new("Frame")
	rebBarBg.Size = UDim2.fromOffset(206, 12)
	rebBarBg.Position = UDim2.fromOffset(12, 52)
	rebBarBg.BackgroundColor3 = Color3.fromRGB(28, 22, 62)
	rebBarBg.BorderSizePixel = 0
	rebBarBg.Parent = rebirthCard
	addCorner(rebBarBg, 6)
	refs.RebirthFill = Instance.new("Frame")
	refs.RebirthFill.Size = UDim2.fromScale(0.5, 1)
	refs.RebirthFill.BackgroundColor3 = Color3.fromRGB(175, 85, 255)
	refs.RebirthFill.BorderSizePixel = 0
	refs.RebirthFill.Parent = rebBarBg
	addCorner(refs.RebirthFill, 6)
	addGradient(refs.RebirthFill, Color3.fromRGB(115, 70, 255), Color3.fromRGB(235, 95, 255), 0)
	refs.RebirthSub = makeText(rebirthCard, "Auto Rebirth : ON", UDim2.fromOffset(210, 15), UDim2.fromOffset(10, 69), 10, Color3.fromRGB(185, 195, 230), false, Enum.TextXAlignment.Center)
	makeActionBtn(rebirthCard, "Rebirth Now", UDim2.fromOffset(206, 26), UDim2.fromOffset(12, 92), Color3.fromRGB(145, 70, 255), Color3.fromRGB(95, 45, 200), function()
		task.spawn(function()
			GameBridge.Invoke("Rebirth", "Request")
		end)
	end, maid)

	-- ========================================================================
	-- ROW 3: Aura + Coach + Dungeon / Potions
	-- ========================================================================
	local auraCard = makeStyledCard(root, UDim2.fromOffset(205, 84), UDim2.fromOffset(14, 332), Color3.fromRGB(150, 80, 255))
	makeText(auraCard, "✨ Aura", UDim2.fromOffset(120, 16), UDim2.fromOffset(10, 5), 12, Color3.fromRGB(255, 235, 140), true)
	refs.AuraName = makeText(auraCard, "✔ None", UDim2.fromOffset(185, 16), UDim2.fromOffset(10, 24), 11, Color3.fromRGB(110, 245, 155), false)
	refs.AuraBoost = makeText(auraCard, "Boost : x1.0", UDim2.fromOffset(100, 15), UDim2.fromOffset(10, 42), 10, Color3.fromRGB(255, 215, 95), false)
	makeActionBtn(auraCard, "Auto Buy", UDim2.fromOffset(82, 22), UDim2.fromOffset(113, 54), Color3.fromRGB(130, 65, 235), Color3.fromRGB(85, 40, 185), function()
		Session.LastRun.Shops = 0
	end, maid)

	local coachCard = makeStyledCard(root, UDim2.fromOffset(205, 84), UDim2.fromOffset(227, 332), Color3.fromRGB(85, 145, 255))
	makeText(coachCard, "🏋 Coach", UDim2.fromOffset(120, 16), UDim2.fromOffset(10, 5), 12, Color3.fromRGB(155, 220, 255), true)
	refs.CoachName = makeText(coachCard, "✔ None", UDim2.fromOffset(185, 16), UDim2.fromOffset(10, 24), 11, Color3.fromRGB(110, 245, 155), false)
	refs.CoachSub = makeText(coachCard, "Auto Buy : ON", UDim2.fromOffset(100, 15), UDim2.fromOffset(10, 42), 10, Color3.fromRGB(185, 210, 255), false)
	makeActionBtn(coachCard, "Auto Buy", UDim2.fromOffset(82, 22), UDim2.fromOffset(113, 54), Color3.fromRGB(70, 115, 245), Color3.fromRGB(45, 75, 195), function()
		Session.LastRun.Shops = 0
	end, maid)

	local dungCard = makeStyledCard(root, UDim2.fromOffset(326, 84), UDim2.fromOffset(440, 332), Color3.fromRGB(145, 85, 255))
	-- Left half: Dungeon
	makeText(dungCard, "⚔ Dungeon", UDim2.fromOffset(150, 16), UDim2.fromOffset(10, 5), 12, Color3.fromRGB(255, 200, 120), true)
	refs.DungeonNext = makeText(dungCard, "Next : Valley Of The End", UDim2.fromOffset(155, 15), UDim2.fromOffset(10, 23), 10, Color3.fromRGB(220, 205, 255), false)
	refs.DungeonTimer = makeText(dungCard, "Delay : 05:00", UDim2.fromOffset(150, 16), UDim2.fromOffset(10, 39), 11, Color3.fromRGB(255, 220, 95), true)
	makeActionBtn(dungCard, "Enter Now", UDim2.fromOffset(145, 21), UDim2.fromOffset(10, 57), Color3.fromRGB(125, 65, 240), Color3.fromRGB(80, 40, 180), function()
		Session.Dungeon.LastRunAt = 1
	end, maid)

	-- Vertical divider
	local div = Instance.new("Frame")
	div.Size = UDim2.fromOffset(1, 68)
	div.Position = UDim2.fromOffset(165, 8)
	div.BackgroundColor3 = Color3.fromRGB(95, 75, 185)
	div.BackgroundTransparency = 0.4
	div.BorderSizePixel = 0
	div.Parent = dungCard

	-- Right half: Potions & Gifts
	makeText(dungCard, "🧪 Potions & Gifts", UDim2.fromOffset(150, 16), UDim2.fromOffset(174, 5), 12, Color3.fromRGB(205, 155, 255), true)
	refs.PotSummary = makeText(dungCard, "Used : 0 | Boost : 0", UDim2.fromOffset(146, 15), UDim2.fromOffset(174, 23), 10, Color3.fromRGB(165, 240, 200), false)
	refs.GiftSummary = makeText(dungCard, "Gifts : 0/0 | Grab : 0", UDim2.fromOffset(146, 16), UDim2.fromOffset(174, 39), 10, Color3.fromRGB(255, 215, 120), false)
	makeActionBtn(dungCard, "Use Potions", UDim2.fromOffset(142, 21), UDim2.fromOffset(174, 57), Color3.fromRGB(145, 65, 235), Color3.fromRGB(95, 35, 185), function()
		Session.LastRun.PotionSync = 0
	end, maid)

	attachHudGui(gui)
	StatusHud._gui = gui
	maid:Give(gui)
end

function StatusHud.Refresh(snap)
	local R = StatusHud._refs
	if not R.Cash then
		return
	end

	local uptime = formatDuration(os.clock() - Session.StartedAt)
	local bDistText = Movement.LastBossDist < 1000 and string.format("%.0fm", Movement.LastBossDist) or "FAR"

	if snap then
		R.Cash.Text = "Cash : $" .. formatNum(snap.Cash)
		R.CashPerSec.Text = "Cash/s : $" .. tostring(snap.MoneyPerSec)
		R.Speed.Text = "⚡ Speed : " .. formatNum(snap.Speed)
		R.SpeedMult.Text = string.format("⬆ Reb : %d | Pot : %d", snap.Rebirths, Session.Counts.PotionsUsed)
		R.PackSummary.Text = string.format("Bag: %d | Placed: %d", snap.BackpackCount, snap.PlacedCount)

		-- Domain (Best Recommended Stage)
		local bestStage = GameBridge.GetBestRecommendedStage(snap.Speed)
		if game.PlaceId ~= 133151378618377 then
			R.DomainLabel.Text = "📍 Domain : Dungeon Arena"
			R.DomainFill.Size = UDim2.fromScale(1, 1)
		elseif bestStage then
			R.DomainLabel.Text = "📍 Domain : " .. bestStage.Name
			R.DomainFill.Size = UDim2.fromScale(math.clamp(bestStage.Index / 15, 0.08, 1), 1)
		else
			R.DomainLabel.Text = "📍 Domain : Lobby (Train)"
			R.DomainFill.Size = UDim2.fromScale(math.clamp(snap.Speed / 900, 0.05, 1), 1)
		end

		-- Placed Packs Growing in Base (with live remaining time until ready to open + Pack Icon)
		local nowServer = workspace:GetServerTimeNow()
		local growingList = {}
		local readyCount = 0
		for _, item in ipairs(snap.Placed) do
			if type(item) == "table" and type(item.Id) == "string" then
				local opened = item.OpenedAt ~= nil or (type(item.Placement) == "table" and item.Placement.OpenedAt ~= nil)
				if not opened then
					local endsAt = tonumber(item.GrowthEndsAt) or (type(item.Placement) == "table" and tonumber(item.Placement.GrowthEndsAt)) or nowServer
					local remaining = math.max(0, endsAt - nowServer)
					if remaining <= 0 then
						readyCount += 1
					end
					table.insert(growingList, {
						Id = item.Id,
						Name = tostring(item.PackName or item.CharacterName or "Pack"),
						Rarity = tostring(item.Rarity or "Common"),
						Remaining = remaining,
					})
				end
			end
		end
		table.sort(growingList, function(a, b)
			return a.Remaining < b.Remaining
		end)
		R.PackSummary.Text = string.format("Growing: %d | Ready: %d", #growingList, readyCount)

		for i = 1, 3 do
			local slot = R.PackSlots[i]
			local gp = growingList[i]
			if gp then
				local col = RarityCardColor[gp.Rarity] or Color3.fromRGB(165, 130, 255)
				slot.Target.Id = gp.Id
				slot.Name.Text = gp.Name
				slot.Icon.Image = GameBridge.GetCharacterIcon(gp.Name)
				if slot.Stroke then
					slot.Stroke.Color = col
				end
				if gp.Remaining <= 0 then
					slot.Timer.Text = "READY!"
					slot.Timer.TextColor3 = Color3.fromRGB(80, 245, 135)
					slot.Btn.Text = "Open Now"
				else
					local mins = math.floor(gp.Remaining / 60)
					local secs = math.floor(gp.Remaining % 60)
					if mins >= 60 then
						local hrs = math.floor(mins / 60)
						slot.Timer.Text = string.format("%dh %02dm %02ds", hrs, mins % 60, secs)
					else
						slot.Timer.Text = string.format("%dm %02ds", mins, secs)
					end
					slot.Timer.TextColor3 = Color3.fromRGB(255, 220, 95)
					slot.Btn.Text = "Growing..."
				end
			else
				slot.Target.Id = nil
				slot.Name.Text = "No Growing Pack"
				slot.Icon.Image = ""
				slot.Timer.Text = "--:--"
				slot.Timer.TextColor3 = Color3.fromRGB(145, 155, 185)
				slot.Btn.Text = "Empty"
			end
		end

		-- Units Collection (top 4 placed units sorted by RarityRank + Weight, with real Unit Icon)
		local topUnits = {}
		for _, item in ipairs(snap.Placed) do
			if type(item) == "table" and item.Kind == "Character" then
				local rank = getRarityRank(item.Rarity)
				local weight = tonumber(item.Weight) or 0
				table.insert(topUnits, {
					Name = tostring(item.CharacterName or item.PackName or "Unit"),
					Rarity = tostring(item.Rarity or "Common"),
					Weight = weight,
					Mutation = item.Mutation,
					Score = rank * 100000 + weight,
				})
			end
		end
		table.sort(topUnits, function(a, b) return a.Score > b.Score end)
		for i = 1, 4 do
			local slot = R.UnitSlots[i]
			local u = topUnits[i]
			if u then
				local col = RarityCardColor[u.Rarity] or Color3.fromRGB(165, 185, 255)
				slot.Name.Text = u.Name
				slot.Icon.Image = GameBridge.GetCharacterIcon(u.Name)
				slot.Rarity.Text = u.Rarity
				slot.Rarity.TextColor3 = col
				slot.Meta.Text = (u.Mutation and (tostring(u.Mutation) .. " · ") or "") .. tostring(math.floor(u.Weight)) .. "kg"
				if slot.Stroke then
					slot.Stroke.Color = col
				end
			else
				slot.Name.Text = "Empty Slot"
				slot.Icon.Image = ""
				slot.Rarity.Text = "+"
				slot.Rarity.TextColor3 = Color3.fromRGB(120, 125, 165)
				slot.Meta.Text = "Open Packs"
				if slot.Stroke then
					slot.Stroke.Color = Color3.fromRGB(85, 85, 130)
				end
			end
		end

		-- Rebirth card
		R.RebirthProg.Text = string.format("Rebirths : %d  |  Placed : %d", snap.Rebirths, snap.PlacedCount)
		R.RebirthFill.Size = UDim2.fromScale(math.clamp((snap.Rebirths % 10) / 10 + 0.15, 0.15, 1), 1)
		R.RebirthSub.Text = Config.AutoRebirth and "Auto Rebirth : ON" or "Auto Rebirth : OFF"
	end

	-- Aura & Coach live data
	local auraData = GameBridge.GetData("Auras")
	local eqAura = (type(auraData) == "table" and tostring(auraData.Equipped or "None")) or "None"
	R.AuraName.Text = "✔ " .. eqAura
	local auraMult = 1
	local aurasCfg = GameBridge.Configs.AurasConfig
	if aurasCfg and type(aurasCfg.Ordered) == "table" then
		for _, a in ipairs(aurasCfg.Ordered) do
			if type(a) == "table" and a.Id == eqAura then
				auraMult = tonumber(a.SpeedMultiplier) or 1
				break
			end
		end
	end
	R.AuraBoost.Text = string.format("Boost : x%.1f", auraMult)

	local coachData = GameBridge.GetData("Coaches")
	local eqCoach = (type(coachData) == "table" and tostring(coachData.Equipped or "None")) or "None"
	R.CoachName.Text = "✔ " .. eqCoach
	R.CoachSub.Text = string.format("Shop Buys : %d", Session.Counts.ShopBuys)

	-- Dungeon countdown & Potions/Gifts summary
	local rot = getDungeonRotation()
	local nextIdx = ((Session.Dungeon.RotationIndex - 1) % #rot) + 1
	local nextRaw = rot[nextIdx] or "Valley Of The End"
	local nextName = resolveDungeonPartyName(nextRaw)
	local targetRuns = getDungeonRunCount(nextRaw)
	if targetRuns > 1 then
		local runNum = math.min(targetRuns, (Session.Dungeon.RotationRunsDone or 0) + 1)
		R.DungeonNext.Text = string.format("Next : %s (%d/%d)", nextName, runNum, targetRuns)
	else
		R.DungeonNext.Text = "Next : " .. nextName
	end
	local minDungeonSpeed = tonumber(Config.AutoDungeon.MinSpeed) or 0
	if game.PlaceId ~= 133151378618377 then
		R.DungeonTimer.Text = "IN DUNGEON"
	elseif minDungeonSpeed > 0 and snap.Speed < minDungeonSpeed then
		R.DungeonTimer.Text = "Need : " .. formatNum(minDungeonSpeed) .. " Spd"
	elseif Session.Dungeon.InBurst then
		local left = math.max(0, 5 - math.min(os.clock() - Session.StartedAt, os.clock() - Session.Dungeon.LastRunAt))
		R.DungeonTimer.Text = "Burst : " .. formatDuration(left):sub(4)
	elseif Session.Dungeon.LastRunAt == 0 then
		local left = math.max(0, 15 - (os.clock() - Session.StartedAt))
		R.DungeonTimer.Text = "Starts : " .. formatDuration(left):sub(4)
	else
		local intervalSec = math.max(30, (tonumber(Config.AutoDungeon.IntervalMinutes) or 5) * 60)
		local left = math.max(0, intervalSec - (os.clock() - Session.Dungeon.LastRunAt))
		R.DungeonTimer.Text = "Delay : " .. formatDuration(left):sub(4)
	end
	R.PotSummary.Text = string.format("Pot:%d | Bst:%d", Session.Counts.PotionsUsed, Session.Counts.TreadmillBoosts)
	R.GiftSummary.Text = string.format("Gift:%d/%d | Grab:%d", Session.Counts.GiftsGrabbed, Session.Counts.GiftsOpened, Session.Counts.PacksGrabbed)

	-- Status card & buttons
	R.StateBadge.Text = "State : " .. tostring(Session.CurrentState)
	R.DetailText.Text = tostring(Session.Detail)
	R.BossText.Text = string.format("Boss: %s | %s", bDistText, uptime)
	if R.PauseBtn then
		R.PauseBtn.Text = Session.Paused and "Resume" or "Pause"
	end
end

-- ============================================================================
-- [10] STATE MACHINE & BOOTSTRAP
-- ============================================================================
local MainMaid = Maid.new()

local function stopAll()
	if not Session.Running then
		return
	end
	Session.Running = false
	Session.RunId += 1
	MainMaid:Clean()
end

env.__KaiTanCleanup = stopAll

local function start()
	if not Config.Enabled then
		return
	end

	-- If inside a separate Dungeon Place (not the main lobby 133151378618377), run In-Dungeon Auto-Fight, Auto-Ult, and Auto-Train!
	if game.PlaceId ~= 133151378618377 then
		GameBridge.Init()
		loadDungeonRotationState()
		saveDungeonRotationState()

		Session.Running = true
		Session.Paused = false
		Session.RunId += 1
		local myRunId = Session.RunId
		Session.CurrentState = "InDungeon"
		Session.Detail = "Initializing Dungeon Auto-Fight / Ult / Train"

		local okBg, errBg = pcall(startBackgroundServices, MainMaid)
		if not okBg then
			warn("[KaiTan] startBackgroundServices error:", errBg)
		end

		local okHud, errHud = pcall(StatusHud.Create,
			MainMaid,
			function()
				Session.Paused = not Session.Paused
				StatusHud.Refresh(GameBridge.GetSnapshot())
			end,
			function()
				Session.Render3DEnabled = not Session.Render3DEnabled
				pcall(function()
					RunService:Set3dRenderingEnabled(Session.Render3DEnabled)
				end)
				StatusHud.Refresh(GameBridge.GetSnapshot())
			end,
			stopAll
		)
		if not okHud then
			warn("[KaiTan] StatusHud.Create error:", errHud)
		end

		-- Throttled HUD refresh loop (1s)
		MainMaid:Give(task.spawn(function()
			while Session.Running and Session.RunId == myRunId do
				pcall(function()
					StatusHud.Refresh(GameBridge.GetSnapshot())
				end)
				task.wait(1)
			end
		end))

		-- In-Dungeon Combat + Ult + Train Loop
		MainMaid:Give(task.spawn(function()
			local cfg = Config.AutoDungeon
			local ultCount = 0
			local introFired = false
			local fightStarted = false
			local exitingDungeon = false
			local lastExitFire = 0
			local lastTrainTry = 0

			local function hasDungeonResultScreen()
				local pg = LocalPlayer:FindFirstChild("PlayerGui")
				if not pg then
					return false
				end
				for _, gui in ipairs(pg:GetChildren()) do
					if gui:IsA("ScreenGui") and gui.Enabled then
						local gName = gui.Name:lower()
						if gName:find("dungeon") or gName:find("tower") or gName:find("result") or gName:find("summary") then
							for _, d in ipairs(gui:GetDescendants()) do
								if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
									local txt = type(d.Text) == "string" and d.Text:upper() or ""
									if txt == "DEFEAT" or txt == "DEFEATED" or txt == "YOU LOST" or txt == "VICTORY"
										or txt == "RETRY" or txt == "PLAY AGAIN" or txt:find("DEFEAT") or txt:find("RETURN TO LOBBY") then
										return true
									end
								end
							end
						end
					end
				end
				return false
			end

			while Session.Running and Session.RunId == myRunId do
				if Session.Paused then
					Session.CurrentState = "Paused"
					Session.Detail = "Dungeon automation paused"
					task.wait(0.5)
					continue
				end

				pcall(function()
					local snap = GameBridge.GetSnapshot()
					saveDungeonRotationState()

					local wantReplay = (cfg.Mode == "DungeonOnly") and (#getDungeonRotation() <= 1)
					local exitAtFloor = tonumber(cfg.ExitAtFloor) or 0
					local shouldExitNow = (not wantReplay) and (
						exitingDungeon
						or Session.Dungeon.Ended
						or (exitAtFloor > 0 and Session.Dungeon.Floor >= exitAtFloor)
						or (fightStarted and hasDungeonResultScreen())
					)

					if shouldExitNow then
						exitingDungeon = true
						Session.CurrentState = "ExitingDungeon"
						Session.Detail = "Dungeon ended — returning to Lobby..."
						if os.clock() - lastExitFire >= 1.5 then
							lastExitFire = os.clock()
							GameBridge.Fire("Towers", "SetAutoReplay", false)
							GameBridge.Fire("Towers", "Exit")
						end
						return
					end

					-- 1) Keep Dungeon potions active
					if canRunCooldown("DungeonPotionSync", 6) then
						syncPotions({
							DungeonGems = true,
							DungeonDrops = true,
							DungeonSpeed = true,
							Speed = true,
							Cash = (snap.PlacedCount > 0),
						})
					end

					-- 2) Auto-Fight: skip intro, StartNow (only before fight starts), SetAuto(true), enforce SetAutoReplay
					local df = workspace:FindFirstChild("DungeonFighters")
					local enemiesFolder = df and df:FindFirstChild("Enemies")
					local enemyList = enemiesFolder and enemiesFolder:GetChildren() or {}
					if #enemyList > 0 then
						fightStarted = true
					end

					if cfg.AutoFight ~= false then
						if not introFired then
							introFired = true
							GameBridge.Fire("Towers", "IntroDone")
							GameBridge.Fire("Towers", "StartNow")
							GameBridge.Fire("Towers", "SetAuto", true)
							GameBridge.Fire("Towers", "SetAutoReplay", wantReplay)
						elseif canRunCooldown("DungeonStartPulse", 4) then
							if not fightStarted then
								GameBridge.Fire("Towers", "StartNow")
							end
							GameBridge.Fire("Towers", "SetAuto", true)
							if not wantReplay then
								GameBridge.Fire("Towers", "SetAutoReplay", false)
							end
						end

						-- Focus-target living enemies in Workspace.DungeonFighters.Enemies
						for _, enemy in ipairs(enemyList) do
							local eId = enemy:GetAttribute("Id") or enemy:GetAttribute("EnemyId") or enemy.Name
							if eId then
								GameBridge.Fire("Towers", "Target", eId)
								break
							end
						end
					elseif not wantReplay and canRunCooldown("DungeonReplayOff", 4) then
						GameBridge.Fire("Towers", "SetAutoReplay", false)
					end

					-- 3) Auto Use Ult: enable SetAutoUlt + directly fire Towers.Ult(unitId) for all fighters
					if cfg.AutoUlt ~= false then
						if LocalPlayer:GetAttribute("DungeonAutoUlt") ~= true and canRunCooldown("DungeonAutoUltToggle", 5) then
							GameBridge.Fire("Towers", "SetAutoUlt", true)
						end
						if canRunCooldown("DungeonUltPulse", 1.2) then
							local firedIds = {}
							local df = workspace:FindFirstChild("DungeonFighters")
							local unitsFolder = df and df:FindFirstChild("Units")
							if unitsFolder then
								for _, u in ipairs(unitsFolder:GetChildren()) do
									local uId = u:GetAttribute("Id") or u:GetAttribute("UnitId") or u:GetAttribute("PackId") or u.Name
									if type(uId) == "string" and not firedIds[uId] then
										firedIds[uId] = true
										GameBridge.Fire("Towers", "Ult", uId)
										ultCount += 1
									end
								end
							end
							local td = GameBridge.GetData("Tower")
							if type(td) == "table" and type(td.Team) == "table" then
								for _, uId in ipairs(td.Team) do
									if type(uId) == "string" and not firedIds[uId] then
										firedIds[uId] = true
										GameBridge.Fire("Towers", "Ult", uId)
										ultCount += 1
									end
								end
							end
						end
					end

					-- 4) Auto Train inside Dungeon (DungeonTreadmill attribute is string e.g. "Level13" when active)
					local isTraining = LocalPlayer:GetAttribute("DungeonTreadmill") ~= nil
					if cfg.AutoTrainInDungeon ~= false and not isTraining and (os.clock() - lastTrainTry >= 3) then
						local _, _, hrp = getCharacterParts()
						if hrp then
							lastTrainTry = os.clock()
							GameBridge.Fire("Towers", "Treadmill", {
								Position = hrp.Position,
								Look = hrp.CFrame.LookVector,
							})
						end
					end

					-- 5) Auto Buy Essence Gamepasses, Golden Seal Divinity+, & Auto Summon Star Shards inside Dungeon too
					local function isDungeonActive()
						return Session.Running and not Session.Paused and Session.RunId == myRunId
					end
					runAutoBuyEssencePasses(isDungeonActive)
					runAutoBuyGoldenSeal(isDungeonActive)
					runAutoSummon(isDungeonActive)
					runAutoCraft(snap, isDungeonActive)
					runAutoSummonShenron()
					runAutoSummonKrampus()

					local df = workspace:FindFirstChild("DungeonFighters")
					local enemyCount = (df and df:FindFirstChild("Enemies")) and #df.Enemies:GetChildren() or 0
					Session.CurrentState = "InDungeon"
					Session.Detail = string.format(
						"Fight:ON | Enemies:%d | Train:%s | Ult:%d",
						enemyCount,
						isTraining and "ON" or "Starting",
						ultCount
					)
				end)

				task.wait(0.5)
			end
		end))

		return
	end

	GameBridge.Init()
	BossTracker.Init(MainMaid)
	loadDungeonRotationState()

	Session.Running = true
	Session.Paused = false
	Session.RunId += 1
	local myRunId = Session.RunId

	local function isActive()
		return Session.Running and not Session.Paused and Session.RunId == myRunId
	end

	local okBg, errBg = pcall(startBackgroundServices, MainMaid)
	if not okBg then
		warn("[KaiTan] startBackgroundServices error:", errBg)
	end

	local okHud, errHud = pcall(StatusHud.Create,
		MainMaid,
		function()
			Session.Paused = not Session.Paused
			StatusHud.Refresh(GameBridge.GetSnapshot())
		end,
		function()
			Session.Render3DEnabled = not Session.Render3DEnabled
			pcall(function()
				RunService:Set3dRenderingEnabled(Session.Render3DEnabled)
			end)
			StatusHud.Refresh(GameBridge.GetSnapshot())
		end,
		stopAll
	)
	if not okHud then
		warn("[KaiTan] StatusHud.Create error:", errHud)
	end

	-- Throttled HUD refresh loop (1s)
	MainMaid:Give(task.spawn(function()
		while Session.Running and Session.RunId == myRunId do
			pcall(function()
				StatusHud.Refresh(GameBridge.GetSnapshot())
			end)
			task.wait(1)
		end
	end))

	-- Main Priority State Machine Loop with Circuit Breaker
	MainMaid:Give(task.spawn(function()
		local failures = 0
		while Session.Running and Session.RunId == myRunId do
			if Session.Paused then
				Session.CurrentState = "Paused"
				Session.Detail = "Waiting for user resume"
				task.wait(0.5)
				continue
			end

			local ok, err = xpcall(function()
				local snap = GameBridge.GetSnapshot()

				-- 0. Auto Skip Intro & Complete 15-Step Tutorial on fresh accounts
				if runTutorial(snap, isActive) then
					return
				end

				-- 1. Freebies (Offline, Daily, FreeGift)
				runFreebies()

				-- 2. Inventory Management (Auto-Lock Rare + Auto-Sell Trash)
				runInventoryManager(snap)

				-- 3. Packs on Plot (Equip Tool -> PlaceOwned, OpenOwned, Auto Equip Best Units & Gear)
				runPacksOnPlot(snap, isActive)

				-- 3.5 Auto Buy Shops (Auras, Coaches, SkillTree) + Equip Best Aura & Coach
				runShopAutoBuy(snap)

				-- 4. Upgrades & Rebirth
				runUpgradesAndRebirth(snap)

				-- 4.2 Auto Roll Grade & Trait for top 5 dungeon team units (runs until target or out of items)
				if runAutoRoll(snap, isActive) then
					snap = GameBridge.GetSnapshot()
				end

				-- 4.25 Auto Syringes (Permafrost Blue + Demonic Red via MutateMachine) for top 5 dungeon team units
				if runAutoSyringe(snap, isActive) then
					snap = GameBridge.GetSnapshot()
				end

				-- 4.3 Auto Buy Gamepasses with Essence (Dungeon passes first, then remaining passes)
				runAutoBuyEssencePasses(isActive)

				-- 4.35 Auto Buy Divinity+ units with Golden Seal when in stock (Rotation / Admin Restock)
				runAutoBuyGoldenSeal(isActive)

				-- 4.4 Auto Summon Star Shards (x10 Normal when >= 50, until depleted)
				runAutoSummon(isActive)

				-- 4.45 Auto Craft Machine until owning Luffy Sun God (Gear 6)
				runAutoCraft(snap, isActive)

				-- 4.46 Auto Summon Shenran (7 Dragon Bolls) & Krampus (6 Body Parts)
				runAutoSummonShenron()
				runAutoSummonKrampus()

				-- 4.5 Auto Open Owned Christmas Gifts
				runChristmasOpenGifts()

				-- 4.6 Smart Potion Sync (keep Speed, Cash, Luck, Mutation active during farm; smart-pause Dungeon/GiftLuck)
				if canRunCooldown("PotionSync", 5) then
					syncPotions({
						Speed = true,
						Cash = (snap.PlacedCount > 0),
						Luck = true,
						Mutation = true,
					})
				end

				-- 4.7 Prioritize Map Dragon Bolls (#1 & #2) before entering dungeon or farming
				if runDragonBallFarm(isActive) then
					return
				end

				-- 4.8 Auto Dungeon (Hybrid every 5 min, Burst consecutive runs, or DungeonOnly)
				if runDungeon(snap, isActive) then
					return
				end

				-- 5. Prioritize Christmas Event Gifts if active, else Best-Stage Top-3 Pack Farm / Treadmill
				local handledChristmas = runChristmasGiftFarm(isActive)
				if not handledChristmas then
					local stages = GameBridge.GetOrderedStages()
					local needMoreSpeed = false
					if Config.TrainWhenSpeedBelowStage and #stages > 0 then
						for _, st in ipairs(stages) do
							if st.RuntimeEnabled and st.RecommendedSpeed > 0 and snap.Speed < st.RecommendedSpeed then
								needMoreSpeed = true
								break
							end
						end
					end

					if needMoreSpeed and Config.AutoTreadmill then
						runTreadmill(isActive)
					elseif Config.AutoFarmPacks then
						runPackFarm(snap, isActive)
					elseif Config.AutoTreadmill then
						runTreadmill(isActive)
					else
						Session.CurrentState = "Idle"
						Session.Detail = "No active farm module enabled"
					end
				end
			end, debug.traceback)

			if ok then
				failures = 0
			else
				failures += 1
				if failures >= Config.MaxConsecutiveFailures then
					Session.CurrentState = "CircuitBreaker"
					Session.Detail = "Paused after repeated errors"
					Session.Paused = true
				end
			end

			task.wait(Config.LoopInterval)
		end
	end))


end

start()
