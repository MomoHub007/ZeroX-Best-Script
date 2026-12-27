	if not game:IsLoaded() then
		repeat
			game.Loaded:Wait()
		until game:IsLoaded()
	end
	local env: { [string]: any } = _G
	if type(getgenv) == "function" then
		local okEnv, gEnv = pcall(getgenv)
		if okEnv and type(gEnv) == "table" then
			env = gEnv
		end
	end
	if type(env.APL_Kaitun) == "table" and type(env.APL_Kaitun.Stop) == "function" then
		pcall(env.APL_Kaitun.Stop)
	end

	--------------------------------------------------------------------------------
	-- 1. Services & Game Modules (Cached Once — Executor-Safe Bootstrap)
	--------------------------------------------------------------------------------
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local MarketplaceService = game:GetService("MarketplaceService")
	local HttpService = game:GetService("HttpService")
	local UserInputService = game:GetService("UserInputService")
	local okCoreSvc, CoreGuiSvc = pcall(game.GetService, game, "CoreGui")
	local CoreGui: Instance? = okCoreSvc and CoreGuiSvc or nil

	local isIOSClient = false
	do
		local okPlat, plat = pcall(function()
			return UserInputService:GetPlatform()
		end)
		if okPlat and (plat == Enum.Platform.IOS or tostring(plat) == "Enum.Platform.IOS") then
			isIOSClient = true
		elseif not okPlat then
			local execName = ""
			if type(identifyexecutor) == "function" then
				local okE, name = pcall(identifyexecutor)
				if okE and type(name) == "string" then
					execName = string.lower(name)
				end
			elseif type(getexecutorname) == "function" then
				local okE, name = pcall(getexecutorname)
				if okE and type(name) == "string" then
					execName = string.lower(name)
				end
			end
			if string.find(execName, "ios", 1, true) or string.find(execName, "appleware", 1, true) then
				isIOSClient = true
			end
		end
	end
	print(("[APL_Kaitun] iOS=%s"):format(tostring(isIOSClient)))

	local BOOT_FILE = "APL_Kaitun_Boot.json"
	local NEVER_DISABLE = { MainLoop = true, READY = true, loadConfig = true }
	local bootState: { stage: string, disabled: { [string]: boolean } } = { stage = "", disabled = {} }
	local prevCrashStage: string? = nil
	if isIOSClient and type(isfile) == "function" and type(readfile) == "function" then
		local okE, ex = pcall(isfile, BOOT_FILE)
		if okE and ex then
			local okR, raw = pcall(readfile, BOOT_FILE)
			if okR and type(raw) == "string" and #raw > 0 then
				local okD, parsed = pcall(HttpService.JSONDecode, HttpService, raw)
				if okD and type(parsed) == "table" then
					if type(parsed.disabled) == "table" then
						for k, v in pairs(parsed.disabled) do
							if type(k) == "string" and v == true then
								bootState.disabled[k] = true
							end
						end
					end
					if type(parsed.stage) == "string" and parsed.stage ~= "" and parsed.stage ~= "READY" then
						prevCrashStage = parsed.stage
						if not NEVER_DISABLE[parsed.stage] and not string.find(parsed.stage, "^core:") then
							bootState.disabled[parsed.stage] = true
						end
					end
				end
			end
		end
	end
	local resetFlag = false
	pcall(function()
		resetFlag = (getgenv and getgenv().APL_ResetBoot == true) or false
	end)
	if resetFlag then
		bootState.disabled = {}
		prevCrashStage = nil
	end
	local function bootMark(stage: string)
		if not isIOSClient then
			return
		end
		bootState.stage = stage
		if type(writefile) == "function" then
			local okEnc, raw = pcall(HttpService.JSONEncode, HttpService, bootState)
			if okEnc and type(raw) == "string" then
				pcall(writefile, BOOT_FILE, raw)
			end
		end
	end
	local function bootStageDisabled(stage: string): boolean
		return isIOSClient and bootState.disabled[stage] == true
	end
	if prevCrashStage then
		warn(("[APL_Kaitun] iOS: previous run crashed during stage '%s'. It is skipped from now on (set getgenv().APL_ResetBoot = true to clear)."):format(prevCrashStage))
	end
	local iosLite = isIOSClient and (prevCrashStage == "MainLoop" or prevCrashStage == "RollThread")

	local LocalPlayer = Players.LocalPlayer
	if not LocalPlayer then
		local lpDeadline = os.clock() + 15
		while not LocalPlayer and os.clock() < lpDeadline do
			task.wait(0.1)
			LocalPlayer = Players.LocalPlayer
		end
	end
	if not LocalPlayer then
		warn("[APL_Kaitun] Players.LocalPlayer unavailable — aborting.")
		return
	end

	local SharedFolder = ReplicatedStorage:WaitForChild("Shared", 15)
	local ClientFolder = ReplicatedStorage:WaitForChild("Client", 15)
	if not SharedFolder or not ClientFolder then
		warn("[APL_Kaitun] Missing ReplicatedStorage.Shared or Client — aborting.")
		return
	end

	-- Executor-safe require: falls back to thread identity 2 if high-identity require() is blocked
	local getThreadIdFn: (() -> number)? = nil
	local setThreadIdFn: ((number) -> ())? = nil
	if type(setthreadidentity) == "function" then
		setThreadIdFn = setthreadidentity
		getThreadIdFn = type(getthreadidentity) == "function" and getthreadidentity or nil
	elseif type(setidentity) == "function" then
		setThreadIdFn = setidentity
		getThreadIdFn = type(getidentity) == "function" and getidentity or nil
	elseif type(setthreadcontext) == "function" then
		setThreadIdFn = setthreadcontext
		getThreadIdFn = type(getthreadcontext) == "function" and getthreadcontext or nil
	end

	local function requireModule(mod: Instance): (boolean, any)
		local ok, res = pcall(require, mod)
		if ok then
			return true, res
		end
		if not isIOSClient and setThreadIdFn and getThreadIdFn then
			local errLower = string.lower(tostring(res))
			if string.find(errLower, "robloxscript", 1, true)
				or string.find(errLower, "capability", 1, true)
				or string.find(errLower, "security", 1, true)
				or string.find(errLower, "identity", 1, true)
			then
				local okId, curId = pcall(getThreadIdFn)
				if okId and type(curId) == "number" then
					pcall(setThreadIdFn, 2)
					local ok2, res2 = pcall(require, mod)
					pcall(setThreadIdFn, curId)
					if ok2 then
						return true, res2
					end
					return false, res2
				end
			end
		end
		return false, res
	end

	local ClientScreens: Instance? = ClientFolder:FindFirstChild("Screens")

	local function findModuleChild(folder: Instance, name: string, waitSec: number?): Instance?
		local child = folder:FindFirstChild(name)
		if not child and folder == ClientFolder and ClientScreens then
			child = ClientScreens:FindFirstChild(name)
		end
		if not child and waitSec and waitSec > 0 then
			child = folder:WaitForChild(name, waitSec)
			if not child and folder == ClientFolder then
				ClientScreens = ClientScreens or ClientFolder:FindFirstChild("Screens")
				if ClientScreens then
					child = ClientScreens:FindFirstChild(name)
				end
			end
		end
		return child
	end

	local function requireChild(folder: Instance, name: string, waitSec: number?, required: boolean?): any
		local child = findModuleChild(folder, name, waitSec or 10)
		if not child then
			warn(("[APL_Kaitun] Missing module %s.%s"):format(folder.Name, name))
			return required and nil or {}
		end
		local stage = (required and "core:" or "opt:") .. folder.Name .. "." .. name
		if not required and bootStageDisabled(stage) then
			warn(("[APL_Kaitun] iOS: skipping %s (crashed previously)"):format(stage))
			return {}
		end
		bootMark(stage)
		local ok, mod = requireModule(child)
		if ok then
			return mod
		end
		warn(("[APL_Kaitun] require(%s.%s) failed: %s"):format(folder.Name, name, tostring(mod)))
		return required and nil or {}
	end

	local function safeRequireAny(folder: Instance, names: { string }, waitSec: number?): any
		for _, n in ipairs(names) do
			local child = findModuleChild(folder, n, 0)
			if child then
				local stage = "opt:" .. folder.Name .. "." .. child.Name
				if not bootStageDisabled(stage) then
					bootMark(stage)
					local ok, mod = requireModule(child)
					if ok then
						return mod
					end
				else
					warn(("[APL_Kaitun] iOS: skipping %s (crashed previously)"):format(stage))
				end
			end
		end
		if waitSec and waitSec > 0 and #names > 0 then
			local child = findModuleChild(folder, names[1], waitSec)
			if child then
				local stage = "opt:" .. folder.Name .. "." .. child.Name
				if not bootStageDisabled(stage) then
					bootMark(stage)
					local ok, mod = requireModule(child)
					if ok then
						return mod
					end
				else
					warn(("[APL_Kaitun] iOS: skipping %s (crashed previously)"):format(stage))
				end
			end
		end
		return nil
	end

	local Net = requireChild(SharedFolder, "Net", 10, true)
	local Defs = requireChild(SharedFolder, "Defs", 10, true)
	local Balance = requireChild(SharedFolder, "Balance", 10, true)
	local Story = requireChild(SharedFolder, "Story", 10, true)
	local Meta = requireChild(SharedFolder, "Meta", 10, true)
	local Equip = requireChild(SharedFolder, "Equip", 10, true)
	local Crests = requireChild(SharedFolder, "Crests", 10, true)
	local Raid = requireChild(SharedFolder, "Raid", 10, true)
	local Pets = requireChild(SharedFolder, "Pets", 10, true)
	local GameUI = requireChild(ClientFolder, "UI", 10, true)
	if not (Net and Defs and Balance and Story and Meta and Equip and Crests and Raid and Pets and GameUI) then
		warn("[APL_Kaitun] Core game module require() failed on this executor — check F9 console errors above.")
		return
	end

	local BannerUI = requireChild(ClientFolder, "BannerUI", 5, false)
	local TutorialUI = requireChild(ClientFolder, "TutorialUI", 5, false)
	local BossRush = safeRequireAny(SharedFolder, { "BossRush" }, 2)
	local Pixelmas = safeRequireAny(SharedFolder, { "Pixelmas" }, 2)
	local ServerClock = safeRequireAny(SharedFolder, { "ServerClock" }, 2)
	local Ramen = safeRequireAny(SharedFolder, { "Ramen" }, 2)
	local BossRushUI = safeRequireAny(ClientFolder, { "BossRushUI" }, 2)
	local GameClock = safeRequireAny(ClientFolder, { "BattleClock", "Clock" }, 3)
	local GameFX = safeRequireAny(ClientFolder, { "PixelEffects", "FX" }, 2)
	local GameMoves = safeRequireAny(ClientFolder, { "Moves" }, 2)
	local GameSpecials = safeRequireAny(ClientFolder, { "Specials" }, 2)
	local GameAttacks = safeRequireAny(ClientFolder, { "Attacks" }, 2)
	local GameMoves14 = safeRequireAny(ClientFolder, { "Moves14" }, 2)
	local GameItemFX = safeRequireAny(ClientFolder, { "GearAbilityEffects", "ItemFX" }, 2)
	local GameAssets = safeRequireAny(ClientFolder, { "Assets" }, 2)
	local GameUIKit = safeRequireAny(ClientFolder, { "UIKit" }, 2)

	--------------------------------------------------------------------------------
	-- 2. Config & Persistence
	--------------------------------------------------------------------------------
	local CONFIG_FILE = "APL_Kaitun_Config.json"

	local DefaultConfig = {
		Runtime = {
			tickInterval = 0.5,
			remoteCooldown = 0.25,
			claimInterval = 25,
			maxConsecutiveFailures = 8,
			recoveryCooldown = 10,
			battleStallTimeout = 90,
			antiAfk = true,
			autoRequeueOnTeleport = true,
			requeueLoaderUrl = "https://zerox-loader.zeroxscripthub.workers.dev/run",
			debug = false,
		},
		Settings = {
			autoSpecial = true,
			maxSpeed = true,
			storyAuto = true,
			lowFx = true,
			autoCloseRewards = true,
		},
		GamePass = {
			unlockAll = true,
			-- Hook MarketplaceService.UserOwnsGamePassAsync on PC/Android (automatically disabled on iOS to prevent Delta iOS native crashes)
			hookMarketplace = true,
		},
		Tutorial = {
			enabled = true,
		},
		Claim = {
			enabled = true,
		},
		Codes = {
			enabled = true,
			checkInterval = 15,
			-- Active codes & minimum account level requirements (supports either { code = "...", minLevel = N } or plain "CODE")
			list = {
				{ code = "40KCCU", minLevel = 1 },
				{ code = "60KCCU", minLevel = 15 },
				{ code = "50KCCU", minLevel = 30 },
				{ code = "100KCCU", minLevel = 40 },
				{ code = "150KCCU", minLevel = 50 },
				{ code = "200KCCU", minLevel = 50 },
				{ code = "310KCCU", minLevel = 55 },
			},
		},
		Food = {
			enabled = true,
			checkInterval = 10,
			-- Priority order: cook & eat Cosmic Parfait ("parfait") first; if unavailable, cook & eat Taiyaki ("taiyaki")
			priority = { "parfait", "taiyaki" },
		},
		MetaTeam = {
			enabled = true,
			-- "roles" = 4-role squad (Damage, Tank, Healer, Support)
			-- "best_power" = top 4 highest-scoring units regardless of role
			mode = "roles",
			-- Gear-farm squad pinned: Tempest Slime, Masked Flame Swordswoman, Braided Captain, Water Goddess
			-- Any unit not owned yet is automatically filled by the strongest owned Damage unit until rolled
			forceUnits = { "tempest", "flamemask", "braid", "watergod" },
			-- Endgame All-Raid Squad: automatically switches to this team once all 4 units are owned
			-- If player owns any Divine unit (e.g. soulking), it automatically replaces Crimson Lioness ("lioness")
			endgameTeamEnabled = true,
			endgameUnits = { "herox", "lioness", "scientist", "moonfang" },
			endgameDivineReplaceTarget = "lioness",
			teamSwapCooldown = 3.0,
			-- Squad composition: 2 Damage, 1 Healer, 1 Support (Beebom Best Overall Team layout)
			slots = { "damage", "damage", "healer", "support" },
			-- Priority lists aligned to ProGameGuides Anime Pixel Legends Tier List (S -> A -> B)
			-- Verified 1-to-1 against Shared.Defs.Chars (PlaceVersion 802)
			priority = {	
				damage = {
					-- S-Tier Divine & Secret (Verified Shared.Defs.Chars)
					"soulking",     -- Soul King (Divine — #1 overall)
					"maskking",     -- Masked Sovereign (Divine — Masks and Reapers)
					"scythemaster", -- Stitched Scythemaster (Secret — Masks and Reapers)
					"lioness",      -- Crimson Lioness (Secret)
					"herox",        -- Number One Hero (Secret)
					"moonfang",     -- Final Moon Fang (Secret)
					"despair",      -- Absolute Despair (Secret)
					-- S-Tier Mythic (ProGameGuides)
					"ashknight",  -- Ashen Knight Commander / Knight of the Severed Universe
					"firefoot",   -- Devil's Footprints / All-Creation Devil
					"flamemask",  -- Masked Flame Swordswoman / Conqueror of Flames
					"sorcerer",   -- Sorcerer King / Overlord of Death
					"tempest",    -- Tempest Slime / Demon Lord of the Tempest
					-- A-Tier (ProGameGuides)
					"antimagic", -- Hero Hunter / Cosmic Fear Monster
					"witch",      -- Crimson Witch / Archmage of Ruin
					"herohunter",  -- Anti-Magic Swordsman / Devil Union
					"swordsman",  -- Black Swordsman / Beast of Darkness
					"pride",      -- Lion of Pride / The One
					"spiky",      -- Spiky Martial Artist / Golden Warrior
					"gunner",     -- Red Gunslinger / Winged Gunslinger
					"elias",      -- Thorn Mage / Child of Thorns
					-- B-Tier (Early/Mid-Game)
					"shadow",     -- Shadow Hunter
					"bald",       -- Bald Hero
					"limitless",  -- Blindfold Sorcerer
					"avenger",    -- Lightning Avenger
					"fox",        -- Orange Ninja
					"rubber",     -- Rubber Pirate
					"valkyrie",   -- True Vampire
					"tide",       -- Tide Witch / Dragon Tide Witch
				},
				healer = {
					-- S-Tier Rarity 3 (Verified Shared.Defs + Shared.Passives)
					"golden",    -- Golden Gangstar / Requiem Gangstar (R3: Revive ally at 30% HP + 28% Heal)
					"goddess",   -- Silver Princess / Goddess of Light (R3: Cleanse +15% Heal + 30% Heal)
					"rejector",  -- Hairpin Healer / Rejection Princess (R3: 12% Team Shield + 30% Heal)
					"braid",     -- Braided Captain / Bankai Captain (R3: +25% Heal + Regen + 25% Heal)
					-- S-Tier Rarity 2 (ProGameGuides utility picks)
					"surgeon",   -- Surgeon Pirate / Room Surgeon (R2: Cleanse on Special + 22% Heal)
					"cleaver",   -- Cleaver Doctor / No-Death Doctor (R2: Emergency 30% Heal below 25% HP + 25% Heal)
					"skydragon", -- Sky Dragon Slayer / Dragon Force Slayer (R2: Team Haste +25% + 22% Heal)
					-- A/B-Tier
					"diamond",   -- Diamond Pompadour / Crazy Diamond (R2)
					"blossom",   -- Flower Mage / Flower Princess Mage
					"bamboo",    -- Bamboo Demon Girl / Blood Blossom Demon
					"reindeer",  -- Reindeer Doctor / Monster Point Doctor
					"sealer",    -- Seal Mage
					"cherry",    -- Cherry Blossom Medic
				},
				support = {
					-- S-Tier Secret Support
					"contractqueen", -- Contract Queen (Secret R4 Support)
					-- S-Tier Rarity 4 Mythic (Verified Shared.Defs + Shared.Passives)
					"hawk",      -- White Hawk / Wing of Darkness (R4: +10% ATK Aura, +30% Haste & +25% Might on Sp, 30% Armor Break + Stun)
					-- S-Tier Rarity 3 Legendary
					"scientist", -- Stone World Scientist / Chief of the Kingdom of Science (R3: +30% Might, +20% Haste, 25% Armor Break & Weaken, Stun)
					"watergod",  -- Water Goddess / Goddess of the Sacred Flood (R3: 40% Slow, 25% Weaken, +30% Guard, +15% Might, Cleanse)
					"chise",     -- Sleigh Beggy / Dragon's Curse (R3: 10% Team Shield, 25% Weaken, 15% Heal, +25% Haste)
				},
				tank = {
					-- S-Tier (ProGameGuides)
					"knight",      -- Phantom Knight / Thousand Blades Knight
					"overseer",    -- Pure-White Devil / Guardian Overseer
					-- A-Tier / Viable
					"paladin",     -- Crusader Knight / Unbreakable Crusader
					"sand",        -- Sand Ninja / Sand Spirit Guardian
					"shieldhero",  -- Shield Hero / Wrath Shield Hero
					"dragonsaint", -- Dragon Saint
					"warlord",     -- Ghost Warlord / Six Paths Warlord
				},
			},
		},
		Roll = {
			enabled = true,
			rollImmediateOnWanted = true,
			checkStandardFeatured = true,
			alsoRollWhenMissingRole = false,
			-- Strictly finish all 4 main forceUnits to +5 FIRST (save gems when not on banner) before rolling other S-Tier meta units
			finishForceUnitsFirst = true,
			-- Keep rolling any S-Tier unit on live/featured banner until owned[unitId] reaches +5
			targetPlus = 5,
			rollInterval = 0.12,
			reserveGems = 0,
			rollCount = 50,
			singleRollCost = 50,
			tenRollCost = 500,
			fiftyRollCost = 2500,
			-- STRICTLY S-Tier units of each role (Damage, Healer, Support, Tank) + all Secret/Divine
			wantedUnits = {
				-- S-Tier Damage (Divine / Secret / Mythic)
				soulking = true,
				maskking = true,
				scythemaster = true,
				lioness = true,
				herox = true,
				moonfang = true,
				despair = true,
				ashknight = true,
				firefoot = true,
				flamemask = true,
				sorcerer = true,
				tempest = true,
				-- S-Tier Healer
				golden = true,
				goddess = true,
				rejector = true,
				surgeon = true,
				cleaver = true,
				skydragon = true,
				-- S-Tier Support
				contractqueen = true,
				hawk = true,
				scientist = true,
				watergod = true,
				chise = true,
				-- S-Tier Tank
				knight = true,
				overseer = true,
			},
		},
		PowerUp = {
			enabled = true,
			autoDupes = true,
			autoScrolls = true,
			autoEvolve = true,
			-- Auto-use Secret / Divine fighter items sitting in inventory bag (0 = unlock 1 copy only, keep all dupes tradable; 1..5 = also fuse to +N)
			autoUseSecretDivine = true,
			secretMaxPlus = 0,
		},
		AwakenFarm = {
			enabled = true,
			-- Auto-craft Awakening Medals with Ore via Evolve("craftmedal") when Ore >= Defs.MedalCraftCost(charKey)
			autoCraftMedal = true,
			-- Keep false so Raid stays strictly on Gun Devil (raid_gun) and never switches to other Raid bosses
			autoFarmMedalBoss = false,
			medalRaidDiffId = 1,
		},
		Gear = {
			enabled = true,
			autoEquipBest = true,
			borrowFromBench = true,
			strictRoleMatch = true,
			autoUpgradeEquipped = true,
			autoLimitBreak = true,
			autoLockAtMax = true,
			autoSalvage = true,
			-- Auto-Reforge equipped gear on Active Team only: Mythic+ (r >= 5) -> Grade S first, then Legendary (r == 4) -> Grade A+
			autoReforgeEquipped = true,
			reforgeMythicTargetGrade = "S",
			reforgeLegendTargetGrade = "A",
			minReserveOre = 0,
			maxReforgesPerTick = 5,
			-- Sync in-game Auto-Sell so Legendary & Mythic keep ALL roll tiers (S, A, B, C, D) for Limit Break fodder
			syncGameAutoKeep = true,
			-- Legendary+ (r >= 4: Legendary, Mythic, Limited, Secret, Divine): keep ALL types up to 3x +10 per type, salvage only excess after 3x +10
			-- Common/Rare/Epic (r < 4): auto-salvage; Destructoid tierBonus still prioritizes which gear gets equipped on the team
			minKeepRarity = 4,
			alwaysKeepMinRarity = 4,
			minKeepTierBonus = 18000,
			targetPerType = 3,
			targetPlusLevel = 10,
			-- Keep Grade S/X drops even after 3x +10, upgrade/LB them to +10 first, then unlock & salvage weaker non-S +10 pieces until 3x +10 Grade S/X
			replaceWithSGrade = true,
			minReserveGems = 0,
			maxGearLevel = 5,
			failureCooldown = 30,
			-- Explicit role mapping for Destructoid S/A/B-Tier gear (verified from Shared.Equip.Defs stats & abilities)
			-- "damage" -> Damage units | "support" -> Healer & Support units | "tank" -> Tank units
			roleOverride = {
				-- Damage (DPS)
				eq_sb_cannon = "damage",
				glacier_leash = "damage",
				eq_rd_maw = "damage",
				eq_ew_scythe = "damage",
				eq_s2_bat = "damage",
				eq_tw_scythe = "damage",
				eq_ef_fang = "damage",
				eq_ed_flail = "damage",
				eq_el_lance = "damage",
				eq_n2_scythe = "damage",
				eq_en_fan = "damage",
				eq_c2_staff = "damage",
				eq_gb_hand = "damage",
				eq_wb_breaker = "damage",
				eq_sk_gauntlet = "damage",
				eq_v2_katana = "damage",
				eq_gl_staff = "damage",
				eq_v2_knuckle = "damage",
				eq_bl_lanza = "damage",
				eq_sk_sword = "damage",
				eq_tw_bow = "damage",
				-- Support / Healer
				eq_sb_throne = "support",
				eq_vd_eclipse = "support",
				eq_vd_staff = "support",
				eq_vd_crown = "support",
				eq_rd_heart = "support",
				eq_sl_crown = "support",
				eq_sb_robe = "support",
				eq_s2_hat = "support",
				eq_ff_core = "support",
				-- Tank
				eq_sb_mantle = "tank",
				eq_wb_carapace = "tank",
				eq_sk_bulwark = "tank",
			},
			-- Gear Tier List bonuses aligned to Destructoid (verified 1-to-1 against Shared.Equip.Defs)
			-- S+ (Divine) = 35000, S-Tier (T1) = 30000, A-Tier (T2) = 18000, B-Tier = 8000
			tierBonus = {
				-- S+ Tier (Divine Meta — Destructoid Tier 1 #1)
				eq_sb_cannon = 35000,   -- Golden Dragon Cannon (Divine)
				-- S-Tier (Destructoid Tier 1 / Meta)
				glacier_leash = 30000,  -- Glacier Leash (Secret — Pixelmas/Krampus)
				eq_sb_throne = 30000,   -- Cloud Lotus Throne (Secret — Support/Healer)
				eq_sb_mantle = 30000,   -- Heavenly Dragon Mantle (Secret — Tank)
				eq_rd_maw = 30000,      -- Arsenal Horror's Maw (Gun Devil's Maw)
				eq_ew_scythe = 30000,   -- Beast's End Scythe
				eq_s2_bat = 30000,      -- Blazing Bat
				eq_tw_scythe = 30000,   -- Fused Devil Scythe
				eq_ef_fang = 30000,     -- Hellfire Fang
				eq_ed_flail = 30000,    -- Judgment Flail
				eq_wb_carapace = 30000, -- Abyssal Carapace
				eq_vd_eclipse = 30000,  -- Crown of the Black Eclipse
				eq_vd_staff = 30000,    -- Eclipse Scepter
				eq_el_lance = 30000,    -- Lance of the First
				eq_n2_scythe = 30000,   -- Mad Clown Scythe
				eq_en_fan = 30000,      -- Thousand-Hand Fan
				eq_c2_staff = 30000,    -- Three-Section Staff
				eq_sk_bulwark = 30000,  -- Undying Rose Bulwark
				-- A-Tier (Destructoid Tier 2 / Sub-Meta)
				eq_vd_crown = 18000,    -- Crown of the Void
				eq_wb_breaker = 18000,  -- Devilbreaker
				eq_v2_knuckle = 18000,  -- Dragon Knuckle
				eq_bl_lanza = 18000,    -- Lanza del Relampago
				eq_sb_robe = 18000,     -- Dragon Emperor Robe
				eq_gb_hand = 18000,     -- Event Horizon
				eq_rd_heart = 18000,    -- Arsenal Horror Heart (Gun Devil Heart)
				eq_sl_crown = 18000,    -- High Shaman Crown
				eq_sk_gauntlet = 18000, -- Skeleton Knight Gauntlet
				eq_v2_katana = 18000,   -- Slime Lord's Katana
				eq_gl_staff = 18000,    -- Staff of Seven Jewels
				-- B-Tier
				eq_ff_core = 8000,      -- Cinder Insect Core (Adolla Insect Core)
				eq_sk_sword = 8000,     -- Fate-Eater Sword (Behelit Sword)
				eq_tw_bow = 8000,       -- Frostfire Bow
				eq_s2_hat = 8000,       -- Witch's Hat
			},
		},
		Crest = {
			enabled = true,
			-- Only roll Crests on S-Tier units (Config.Roll.wantedUnits / Secret / Divine) so tokens aren't wasted on starter units
			onlySTierUnits = true,
			-- Crests.Rarities: 1=Common, 2=Epic, 3=Legendary, 4=Mythic, 5=Secret
			minRarity = 3,
			maxRollsPerTick = 3,
		},
		Pet = {
			enabled = true,
			autoHatch = true,
			autoFuse = true,
			-- Transfer stars from a lower-grade (or same-grade non-Shiny) starred pet into a higher-grade / Shiny copy
			autoTransferStars = true,
			-- Never consume Shiny pets as fuse fodder
			protectShinyFromFuse = true,
			autoEquipBest = true,
			autoLockS5 = true,
			-- Sell duplicate copies once that pet species already has a Grade "S" 5-star copy
			autoSellDupesAfterS5 = true,
			failureCooldown = 20,
			-- ProGameGuides Pets Tier List (verified 1-to-1 against Shared.Pets.Defs)
			tierScore = {
				-- S-Tier
				pet_bj_ten = 520000,   -- Ten-Tails (Secret)
				pet_dragon = 500000,   -- Wish Dragon (Divine)
				-- A-Tier
				pet_queen = 360000,    -- Cursed Queen (Secret)
				pet_wheel = 350000,    -- Wheel Guardian (Mythic)
				pet_bj_horse = 340000, -- Five-Tail Horse (Mythic)
				-- B-Tier
				pet_bj_fox = 220000,   -- Nine-Tail Chakra Fox
				pet_bj_cat = 210000,   -- Two-Tail Cat
				pet_bj_ox = 200000,    -- Eight-Tail Ox
				pet_bj_ape = 190000,   -- Four-Tail Ape
				pet_monkey = 180000,   -- Monkey King
			},
		},
		Story = {
			enabled = true,
			-- 1=Normal, 2=Hard, 3=Nightmare, 4=Abyss
			maxDiff = 4,
			autoPush = true,
		},
		Raid = {
			enabled = true,
			-- Gun Devil Raid endgame default + Adaptive Difficulty (1=NORMAL 20k, 2=NIGHTMARE 69k, 3=ABYSS 135k)
			bossKey = "raid_gun",
			maxDiff = 3,
			adaptiveDifficulty = true,
			powerSafetyRatio = 0.95,
			lossesToStepDown = 1,
			winsToStepUp = 10,
			-- After stepping down, never step back up until team power increases by at least +10%
			stepUpPowerGrowth = 1.10,
			-- Strict Raid Team Rotation (MrGuider): NEVER enter any Raid unless all 4 heroes of its team are owned AND Awakened
			strictRaidTeams = true,
			rotateWinsPerBoss = 10,
			raidRotationOrder = { "raid_gun", "rb_golem", "rb_twin", "krampus" },
			raidTeams = {
				raid_gun = {
					{ "tempest", "braid", "flamemask", "moonfang" }, -- Best Team (MrGuider Abyss)
					{ "tempest", "braid", "flamemask", "watergod" }, -- Secondary 1 (Watergod Gun Devil)
					{ "brawler", "watergod", "curse", "braid" },     -- Secondary 2 (MrGuider Budget Team)
				},
				rb_golem = {
					{ "lioness", "scientist", "ashknight", "firefoot" }, -- Best Team (MrGuider Abyss)
					{ "brawler", "watergod", "curse", "braid" },         -- Secondary 1 (MrGuider Budget Team)
				},
				rb_twin = {
					{ "knight", "herox", "soulking", "goddess" },   -- Best Team (MrGuider Standard Meta)
					{ "moonfang", "herox", "lioness", "goddess" }, -- Secondary 1 (MrGuider Speed Swap)
					{ "knight", "herox", "golden", "scientist" },   -- Secondary 2 (MrGuider No-Divine Abyss)
					{ "brawler", "watergod", "curse", "braid" },    -- Secondary 3 (MrGuider Budget Team)
				},
				krampus = {
					{ "tempest", "braid", "flamemask", "moonfang" },     -- Gun Devil Abyss Squad
					{ "lioness", "scientist", "ashknight", "firefoot" }, -- Siege Golem Abyss Squad
					{ "knight", "herox", "soulking", "goddess" },        -- Twin Devils Meta Squad
					{ "tempest", "braid", "flamemask", "watergod" },     -- Secondary Watergod Squad
					{ "brawler", "watergod", "curse", "braid" },         -- Budget Awakened Squad
				},
			},
			-- Auto-progress gear from Tier A -> Tier S across soloable Raid bosses & Story before Gun Devil endgame
			gearProgression = true,
			raidAuto = true,
			retryCooldown = 10,
		},
		BossRush = {
			enabled = true,
			-- "bijuu" = Tailed Beast Rush (10 bosses back-to-back, 1h cooldown, Beast Egg + Gems/Ore/Crest bonus)
			rushId = "bijuu",
			-- 10 = Continue through all 10 bosses (set 1..9 to Quit & Bank early after that boss)
			maxBoss = 10,
			autoContinue = true,
			-- Minimum team power ratio relative to Boss 1 recommended power (41,500 * 0.90 = ~37,350)
			powerSafetyRatio = 0.90,
			-- Backoff after a Boss Rush defeat (seconds: 1200 = 20 minutes)
			lossCooldown = 1200,
			retryCooldown = 15,
		},
		Pixelmas = {
			enabled = true,
			autoClaimQuests = true,
			autoOpenGifts = true,
			autoBingoStamp = true,
			autoBuyShop = true,
			-- Priority order for Pixelmas Shop items (bought before spending Shards on Crystals when saveForShopBeforeCrystal = true)
			shopPriority = { "yule", "santa", "mythic", "capsule", "crest", "ore", "egg", "ticket" },
			saveForShopBeforeCrystal = true,
			autoOpenCrystal = true,
			autoHatchWinterEgg = true,
			-- Automatically enter Krampus Raid when a Pixelmas daily quest requires "Win Krampus raids"
			autoKrampusQuest = true,
			-- Set true to farm Krampus Raid continuously even when no Krampus daily quest is active
			farmKrampusAlways = false,
			actionCooldown = 2.0,
			failureCooldown = 15,
		},
		AutoTrade = {
			enabled = false,
			-- "auto" (default) = single config: if LocalPlayer.Name == targetUsername -> receiver, otherwise -> sender
			role = "auto",
			-- Exact Roblox Username of the receiver (main) account (case-insensitive)
			targetUsername = "",
			-- Optional whitelist of alt usernames for receiver (empty = accept any sender)
			allowedSenders = {},
			-- Cloudflare Worker base URL for cross-server rendezvous beacon
			beaconBaseUrl = "https://zerox-loader.zeroxscripthub.workers.dev",
			-- Receiver heartbeat interval in seconds (Worker KV TTL = 150s)
			beaconInterval = 45,
			-- Cooldown between sender cross-server lookup / teleport attempts (seconds)
			teleportCooldown = 25,
			-- Cooldown between same-server trade ask retries (seconds)
			askCooldown = 8,
			-- Maximum distinct items/stacks added per trade session
			maxItemsPerTrade = 12,
			-- Separate toggles for all 4 tradeable categories
			categories = {
				chars = true,  -- Tradeable fighter duplicates (Secret / Divine / Limited)
				gear = true,   -- Unlocked, unworn tradeable gear
				pets = true,   -- Unlocked, unequipped tradeable pets
				eggs = true,   -- Tradeable eggs / stacks (excluding bound/blocked)
			},
			-- Safety filters
			protectLocked = true,
			protectShinyPets = false,
			minGearRarity = 4, -- 4=Legendary, 5=Mythic, 6=Limited, 7=Secret, 8=Divine
		},
		HUD = {
			enabled = true,
			blackout = false,
			-- Hides sprites/backdrop to save memory; turned on automatically on iOS
			lite = false,
			updateInterval = 0.5,
		},
		Performance = {
			enabled = true,
			-- Boosts Client.Clock.k so all client timers/tweens/transitions finish ~10x faster
			clientSpeedScale = 10,
			-- Disables Moves/Special/ItemFX/FX particles/screen shake & CutLayer cut-ins
			disableAnimations = true,
			-- Turns on built-in AutoSkip for summon animations
			skipSummonAnim = true,
			-- Lock client FPS cap via setfpscap on PC/Android (0 or nil = disabled; automatically skipped on iOS to avoid Delta iOS crashes)
			lockFps = 20,
			allowIOSFpsCap = false,
		},
	}

	local function deepCopy(tbl: any): any
		if type(tbl) ~= "table" then
			return tbl
		end
		local copy = {}
		for k, v in pairs(tbl) do
			copy[k] = deepCopy(v)
		end
		return copy
	end

	local function isArrayTable(t: { [any]: any }): boolean
		local count = 0
		for k in pairs(t) do
			count += 1
			if type(k) ~= "number" then
				return false
			end
		end
		return count == #t
	end

	local function mergeTable(base: { [any]: any }, override: { [any]: any })
		for k, v in pairs(override) do
			if type(v) == "table" and type(base[k]) == "table" then
				if isArrayTable(base[k]) and isArrayTable(v) then
					base[k] = deepCopy(v)
				else
					mergeTable(base[k], v)
				end
			else
				base[k] = v
			end
		end
	end

	local Config = deepCopy(DefaultConfig)

	local function loadConfig()
		if type(isfile) == "function" and type(readfile) == "function" then
			local okExists, exists = pcall(isfile, CONFIG_FILE)
			if okExists and exists then
				local okRead, raw = pcall(readfile, CONFIG_FILE)
				if okRead and type(raw) == "string" and #raw > 0 then
					local okDec, parsed = pcall(HttpService.JSONDecode, HttpService, raw)
					if okDec and type(parsed) == "table" then
						mergeTable(Config, parsed)
					end
				end
			end
		end
		-- External loader overrides (Discord / customer snippet placed before loadstring)
		if type(env.Config) == "table" then
			mergeTable(Config, env.Config)
		end
		if type(env.APL_Config) == "table" then
			mergeTable(Config, env.APL_Config)
		end
	end

	local function saveConfig()
		if type(writefile) == "function" then
			local okEnc, raw = pcall(HttpService.JSONEncode, HttpService, Config)
			if okEnc and type(raw) == "string" then
				pcall(writefile, CONFIG_FILE, raw)
			end
		end
	end

	bootMark("loadConfig")
	loadConfig()
	if isIOSClient then
		Config.IOS = type(Config.IOS) == "table" and Config.IOS or {}
		if Config.IOS.hudLite ~= false then
			Config.HUD.lite = true
		end
		if iosLite then
			Config.Performance.enabled = false
			Config.HUD.lite = true
		end
	end

	--------------------------------------------------------------------------------
	-- 3. Logger & Maid
	--------------------------------------------------------------------------------
	local UILog = {
		maxEntries = 30,
		entries = {} :: { { ts: string, level: string, msg: string } },
		onPush = nil :: (({ ts: string, level: string, msg: string }) -> ())?,
	}

	function UILog.push(level: string, msg: string)
		local okDate, ts = pcall(os.date, "%H:%M:%S")
		local entry = {
			ts = (okDate and type(ts) == "string") and ts or "00:00:00",
			level = level,
			msg = tostring(msg),
		}
		if #UILog.entries >= UILog.maxEntries then
			table.clear(UILog.entries)
		end
		table.insert(UILog.entries, entry)
		if UILog.onPush then
			pcall(UILog.onPush, entry)
		end
	end

	local function logDebug(msg: string)
		if Config.Runtime.debug then
			print("[APL_Kaitun] " .. msg)
			UILog.push("INFO", msg)
		end
	end

	local function logWarn(msg: string)
		warn("[APL_Kaitun] " .. msg)
		UILog.push("WARN", msg)
	end

	type MaidTask = RBXScriptConnection | Instance | thread | (() -> ())
	local Maid = {}
	Maid.__index = Maid

	function Maid.new()
		return setmetatable({ _items = {} :: { MaidTask } }, Maid)
	end

	function Maid:Give(item: MaidTask): MaidTask
		table.insert(self._items, item)
		return item
	end

	function Maid:Clean()
		local items = self._items
		self._items = {}
		for _, item in ipairs(items) do
			local kind = typeof(item)
			if kind == "RBXScriptConnection" then
				(item :: RBXScriptConnection):Disconnect()
			elseif kind == "Instance" then
				(item :: Instance):Destroy()
			elseif kind == "thread" then
				if item ~= coroutine.running() then
					pcall(task.cancel, item :: thread)
				end
			elseif kind == "function" then
				pcall(item :: () -> ())
			end
		end
	end

	--------------------------------------------------------------------------------
	-- 4. GameBridge (Safe Remote Wrapper + Rate Limiting)
	--------------------------------------------------------------------------------
	local GameBridge = {}
	local lastRemoteCall: { [string]: number } = {}
	local remoteCacheFunc: { [string]: RemoteFunction } = {}
	local remoteCacheEvent: { [string]: RemoteEvent } = {}

	local function getFunc(name: string): RemoteFunction?
		if remoteCacheFunc[name] then
			return remoteCacheFunc[name]
		end
		local ok, rf = pcall(Net.Func, name)
		if ok and rf then
			remoteCacheFunc[name] = rf
			return rf
		end
		return nil
	end

	local function getEvent(name: string): RemoteEvent?
		if remoteCacheEvent[name] then
			return remoteCacheEvent[name]
		end
		local ok, re = pcall(Net.Event, name)
		if ok and re then
			remoteCacheEvent[name] = re
			return re
		end
		return nil
	end

	function GameBridge.Invoke(name: string, ...: any): (boolean, any)
		local now = os.clock()
		local last = lastRemoteCall[name] or 0
		local cd = Config.Runtime.remoteCooldown
		if now - last < cd then
			task.wait(cd - (now - last))
		end
		lastRemoteCall[name] = os.clock()

		local rf = getFunc(name)
		if not rf then
			logWarn("RemoteFunction not found: " .. name)
			return false, "missing_remote"
		end

		local args = table.pack(...)
		local ok, res = pcall(function()
			return rf:InvokeServer(table.unpack(args, 1, args.n))
		end)
		if not ok then
			logWarn(("Invoke %s failed: %s"):format(name, tostring(res)))
			return false, res
		end
		return true, res
	end

	function GameBridge.Fire(name: string, ...: any): boolean
		local re = getEvent(name)
		if not re then
			logWarn("RemoteEvent not found: " .. name)
			return false
		end
		local args = table.pack(...)
		local ok, err = pcall(function()
			re:FireServer(table.unpack(args, 1, args.n))
		end)
		if not ok then
			logWarn(("Fire %s failed: %s"):format(name, tostring(err)))
			return false
		end
		return true
	end

	--------------------------------------------------------------------------------
	-- 4.5. GamePass Unlocker (Client-Side Unlock All Immediately)
	--------------------------------------------------------------------------------
	local GamePassUnlocker = {}
	local FALLBACK_PASSES = {
		{ key = "vip", name = "VIP", id = 2075926651 },
		{ key = "speed", name = "3x SPEED", id = 2075380687 },
		{ key = "bag", name = "BIGGER BAG", id = 2075980738 },
		{ key = "petbag", name = "MORE PET STORAGE", id = 2075542770 },
		{ key = "autoskip", name = "SKIP SUMMON ANIMATION", id = 2074504677 },
		{ key = "drops", name = "2x DROPS", id = 2094393419 },
		{ key = "instantcrest", name = "INSTANT CREST ROLL", id = 2100116130 },
	}

	function GamePassUnlocker.Apply()
		if not Config.GamePass.unlockAll then
			return 0
		end

		env._UnlockedPasses = type(env._UnlockedPasses) == "table" and env._UnlockedPasses or {}
		local idToKey: { [number]: string } = type(env._PassIdToKey) == "table" and env._PassIdToKey or {}
		env._PassIdToKey = idToKey

		local sourcePasses = (type(Defs) == "table" and type(Defs.GamePasses) == "table" and #Defs.GamePasses > 0) and Defs.GamePasses or FALLBACK_PASSES
		local count = 0
		for _, p in ipairs(sourcePasses) do
			if type(p) == "table" and type(p.key) == "string" then
				env._UnlockedPasses[p.key] = true
				count += 1
				if type(p.id) == "number" and p.id ~= 0 then
					idToKey[p.id] = p.key
				end
			end
		end

		if type(Defs) == "table" and type(Defs.HasPass) == "function" then
			if not env._OrigHasPass then
				env._OrigHasPass = Defs.HasPass
			end
			local origHasPass = env._OrigHasPass
			Defs.HasPass = function(self: any, key: string): boolean
				if Config.GamePass.unlockAll and env._UnlockedPasses[key] then
					return true
				end
				return origHasPass(self, key)
			end
		end

		-- Automatically skipped on iOS: hooking yielding C-closure MarketplaceService.UserOwnsGamePassAsync crashes Delta iOS
		if Config.GamePass.hookMarketplace ~= false
			and not isIOSClient
			and type(hookfunction) == "function"
			and type(newcclosure) == "function"
			and not env._OrigUserOwnsGP
		then
			pcall(function()
				local origUserOwnsGP: any
				local hookFn = newcclosure(function(self: any, userId: any, passId: number)
					local key = idToKey[passId]
					if Config.GamePass.unlockAll and key and env._UnlockedPasses[key] then
						return true
					end
					if type(origUserOwnsGP) == "function" then
						return origUserOwnsGP(self, userId, passId)
					end
					return false
				end)
				origUserOwnsGP = hookfunction(MarketplaceService.UserOwnsGamePassAsync, hookFn)
				if type(origUserOwnsGP) == "function" then
					env._OrigUserOwnsGP = origUserOwnsGP
				end
			end)
		end

		logDebug(("Unlocked %d GamePasses (client-side)."):format(count))
		return count
	end

	--------------------------------------------------------------------------------
	-- 4.6. Speed Boost & Animation Stripper (Client-Side, Cleanly Reversible)
	--------------------------------------------------------------------------------
	local SpeedAndNoAnim = {}
	local FX_NOOP_KEYS = {
		"Beam",
		"Bits",
		"Flash",
		"Fly",
		"Px",
		"PxAnim",
		"Ring",
		"Shake",
		"Tint",
		"Dim",
		"Text",
		"HD",
		"Blend",
		"Frames",
		"Steps",
	}

	local function canUseFpsCap(): boolean
		return type(setfpscap) == "function" and (not isIOSClient or Config.Performance.allowIOSFpsCap == true)
	end

	local function setCutLayerVisible(visible: boolean)
		local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
		local rb = pg and pg:FindFirstChild("RollBrawl")
		local cut = rb and rb:FindFirstChild("CutLayer")
		if cut and cut:IsA("GuiObject") then
			cut.Visible = visible
		end
	end

	function SpeedAndNoAnim.Apply()
		if not Config.Performance.enabled then
			return
		end

		-- 1. Boost Client.Clock speed multiplier and keep it locked across server speed updates
		local scale = math.max(1, tonumber(Config.Performance.clientSpeedScale) or 10)
		env._APL_SpeedScale = scale
		if type(GameClock) == "table" and type(GameClock.set) == "function" then
			if not env._OrigClockSet then
				env._OrigClockSet = GameClock.set
			end
			local origClockSet = env._OrigClockSet
			GameClock.set = function(spd: any)
				origClockSet(spd)
				if env._APL_SpeedScale and env._APL_SpeedScale > 1 then
					GameClock.k = env._APL_SpeedScale
				end
			end
			GameClock.k = scale
		end

		-- 2. Disable battle/special/item animations & FX
		if Config.Performance.disableAnimations then
			env._APL_NoAnimActive = true
			setCutLayerVisible(false)

			-- Patch Moves, CutIn & ItemFX via safe table-field wrappers (avoids unstable hookfunction on weaker/mobile executors)
			env._OrigNoAnim = type(env._OrigNoAnim) == "table" and env._OrigNoAnim or {}
			local targets: { { key: string, tbl: any, fnName: string } } = {
				{ key = "Moves.Attack", tbl = GameMoves, fnName = "Attack" },
				{ key = "Moves.Special", tbl = GameMoves, fnName = "Special" },
				{ key = "Moves.Transform", tbl = GameMoves, fnName = "Transform" },
				{ key = "ItemFX.Event", tbl = GameItemFX, fnName = "Event" },
				{ key = "UI.CutIn", tbl = GameUI, fnName = "CutIn" },
				{ key = "Moves14.HoundsCutIn", tbl = GameMoves14, fnName = "HoundsCutIn" },
			}
			for _, t in ipairs(targets) do
				if type(t.tbl) == "table" and type(t.tbl[t.fnName]) == "function" then
					if not env._OrigNoAnim[t.key] then
						env._OrigNoAnim[t.key] = t.tbl[t.fnName]
					end
					local origFn = env._OrigNoAnim[t.key]
					t.tbl[t.fnName] = function(...)
						if env._APL_NoAnimActive then
							return
						end
						return origFn(...)
					end
				end
			end

			-- Strip skill & attack animation tables (Specials / Attacks) to instant no-ops for maximum FPS
			local function noopAnim() end
			if type(GameSpecials) == "table" then
				env._OrigSpecials = type(env._OrigSpecials) == "table" and env._OrigSpecials or {}
				for spId, fn in pairs(GameSpecials) do
					if type(fn) == "function" then
						if not env._OrigSpecials[spId] then
							env._OrigSpecials[spId] = fn
						end
						GameSpecials[spId] = noopAnim
					end
				end
			end
			if type(GameAttacks) == "table" then
				env._OrigAttacks = type(env._OrigAttacks) == "table" and env._OrigAttacks or {}
				for atkId, fn in pairs(GameAttacks) do
					if type(fn) == "function" then
						if not env._OrigAttacks[atkId] then
							env._OrigAttacks[atkId] = fn
						end
						GameAttacks[atkId] = noopAnim
					end
				end
			end

			-- Patch FX spawners to lightweight no-ops (save originals once for clean Restore)
			if type(GameFX) == "table" then
				env._OrigFX = type(env._OrigFX) == "table" and env._OrigFX or {}
				local function noopCleanup() end
				for _, fnKey in ipairs(FX_NOOP_KEYS) do
					if type(GameFX[fnKey]) == "function" then
						if not env._OrigFX[fnKey] then
							env._OrigFX[fnKey] = GameFX[fnKey]
						end
						if fnKey == "Dim" then
							GameFX[fnKey] = function()
								return noopCleanup
							end
						else
							GameFX[fnKey] = function()
								return nil
							end
						end
					end
				end
			end
		end

		-- 3. Lock FPS cap on PC/Android (skipped automatically on iOS where setfpscap causes Delta iOS native crashes)
		local targetFps = tonumber(Config.Performance.lockFps)
		if targetFps and targetFps > 0 and canUseFpsCap() then
			pcall(setfpscap, math.floor(targetFps))
			env._APL_FpsLocked = true
		end

		logDebug(("Applied SpeedAndNoAnim (Clock.k=%s, noAnim=%s, lockFps=%s)."):format(tostring(scale), tostring(Config.Performance.disableAnimations), tostring(canUseFpsCap() and (targetFps or "off") or "ios-skip")))
	end

	function SpeedAndNoAnim.Restore()
		env._APL_SpeedScale = nil
		env._APL_NoAnimActive = false
		setCutLayerVisible(true)
		if env._APL_FpsLocked and canUseFpsCap() then
			pcall(setfpscap, 60)
			env._APL_FpsLocked = false
		end

		if type(GameClock) == "table" and type(env._OrigClockSet) == "function" then
			GameClock.set = env._OrigClockSet
			pcall(GameClock.set, GameClock.speed or Defs.DesignSpeed)
		end

		if type(env._OrigNoAnim) == "table" then
			if type(GameMoves) == "table" then
				if type(env._OrigNoAnim["Moves.Attack"]) == "function" then
					GameMoves.Attack = env._OrigNoAnim["Moves.Attack"]
				end
				if type(env._OrigNoAnim["Moves.Special"]) == "function" then
					GameMoves.Special = env._OrigNoAnim["Moves.Special"]
				end
				if type(env._OrigNoAnim["Moves.Transform"]) == "function" then
					GameMoves.Transform = env._OrigNoAnim["Moves.Transform"]
				end
			end
			if type(GameItemFX) == "table" and type(env._OrigNoAnim["ItemFX.Event"]) == "function" then
				GameItemFX.Event = env._OrigNoAnim["ItemFX.Event"]
			end
			if type(GameUI) == "table" and type(env._OrigNoAnim["UI.CutIn"]) == "function" then
				GameUI.CutIn = env._OrigNoAnim["UI.CutIn"]
			end
			if type(GameMoves14) == "table" and type(env._OrigNoAnim["Moves14.HoundsCutIn"]) == "function" then
				GameMoves14.HoundsCutIn = env._OrigNoAnim["Moves14.HoundsCutIn"]
			end
		end

		if type(GameSpecials) == "table" and type(env._OrigSpecials) == "table" then
			for spId, origFn in pairs(env._OrigSpecials) do
				if type(origFn) == "function" then
					GameSpecials[spId] = origFn
				end
			end
		end
		if type(GameAttacks) == "table" and type(env._OrigAttacks) == "table" then
			for atkId, origFn in pairs(env._OrigAttacks) do
				if type(origFn) == "function" then
					GameAttacks[atkId] = origFn
				end
			end
		end

		if type(GameFX) == "table" and type(env._OrigFX) == "table" then
			for fnKey, origFn in pairs(env._OrigFX) do
				if type(origFn) == "function" then
					GameFX[fnKey] = origFn
				end
			end
		end
	end

	--------------------------------------------------------------------------------
	-- 4.6 Auto-Close All Reward / Result / Popup / Loot Screens
	--------------------------------------------------------------------------------
	local RewardCloser = {
		watched = {} :: { [Instance]: boolean },
		hiddenBanners = {} :: { [GuiObject]: boolean },
	}

	local REWARD_CLOSE_NAMES: { [string]: boolean } = {
		StoryResult = true,
		RaidResult = true,
		DungeonResult = true,
		ElemResult = true,
		RushResult = true,
		ArenaResult = true,
		GuildBossResult = true,
		DuelResult = true,
		PityWarn = true,
	}

	local REWARD_BANNER_NAMES: { [string]: boolean } = {
		Loot = true,
		Toasts = true,
		QuietToasts = true,
	}

	local function isRewardPopup(inst: Instance): boolean
		if not inst:IsA("GuiObject") then
			return false
		end
		if REWARD_CLOSE_NAMES[inst.Name] then
			return true
		end
		if inst:GetAttribute("Result") == true then
			return true
		end
		local lower = string.lower(inst.Name)
		if string.find(lower, "result", 1, true)
			or string.find(lower, "reward", 1, true)
			or string.find(lower, "hatch", 1, true)
			or string.find(lower, "pitywarn", 1, true)
		then
			return true
		end
		return false
	end

	local function dismissGuiObject(inst: Instance)
		if not Config.Settings.autoCloseRewards then
			return
		end
		if not inst:IsA("GuiObject") then
			return
		end
		if REWARD_BANNER_NAMES[inst.Name] then
			if inst.Visible then
				inst.Visible = false
				RewardCloser.hiddenBanners[inst] = true
			end
			return
		end
		if not isRewardPopup(inst) or not inst.Visible then
			return
		end
		if inst.Name == "PityWarn" then
			pcall(function()
				inst:Destroy()
			end)
			return
		end
		if GameUIKit and type(GameUIKit.close) == "function" then
			pcall(GameUIKit.close, inst)
		end
		if inst.Parent and inst.Visible then
			inst.Visible = false
		end
	end

	local function watchHudChild(maidRef: any, ch: Instance)
		if RewardCloser.watched[ch] or not ch:IsA("GuiObject") then
			return
		end
		if not (REWARD_BANNER_NAMES[ch.Name] or isRewardPopup(ch)) then
			return
		end
		RewardCloser.watched[ch] = true
		dismissGuiObject(ch)
		maidRef:Give(ch:GetPropertyChangedSignal("Visible"):Connect(function()
			if ch.Visible then
				task.defer(dismissGuiObject, ch)
			end
		end))
	end

	local function getRollBrawlHud(): Instance?
		local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
		local rb = pg and pg:FindFirstChild("RollBrawl")
		return rb and rb:FindFirstChild("HUD") or nil
	end

	function RewardCloser.Attach(maidRef: any)
		if not Config.Settings.autoCloseRewards then
			return
		end
		local hud = getRollBrawlHud()
		if not hud then
			return
		end
		for _, ch in ipairs(hud:GetChildren()) do
			watchHudChild(maidRef, ch)
		end
		maidRef:Give(hud.ChildAdded:Connect(function(ch: Instance)
			task.defer(function()
				watchHudChild(maidRef, ch)
				dismissGuiObject(ch)
			end)
		end))
	end

	function RewardCloser.Sweep(maidRef: any)
		if not Config.Settings.autoCloseRewards then
			return
		end
		local hud = getRollBrawlHud()
		if not hud then
			return
		end
		for _, ch in ipairs(hud:GetChildren()) do
			if REWARD_BANNER_NAMES[ch.Name] or isRewardPopup(ch) then
				watchHudChild(maidRef, ch)
				dismissGuiObject(ch)
			end
		end
	end

	function RewardCloser.Restore()
		for obj in pairs(RewardCloser.hiddenBanners) do
			if obj and obj.Parent then
				pcall(function()
					obj.Visible = true
				end)
			end
		end
		table.clear(RewardCloser.hiddenBanners)
		table.clear(RewardCloser.watched)
	end

	--------------------------------------------------------------------------------
	-- 5. GameState (Live Event-Driven Telemetry)
	--------------------------------------------------------------------------------
	local GameState = {
		inStory = false,
		inRaid = false,
		inBossRush = false,
		bossRushPrepping = false,
		bossRushPrepUntil = 0,
		bossRushTriggerPower = 0,
		bossRushStartedAt = 0,
		raidPrepUntil = 0,
		raidStartedAt = 0,
		currentRaidBoss = "",
		currentRaidDiff = 1,
		currentRushBoss = 0,
		currentStage = 0,
		currentDiff = 1,
		lastBattleAt = 0,
		lastClaimAt = 0,
		lastTeamSwapAt = 0,
		startedAt = os.clock(),
		cooldowns = {
			gear = {} :: { [string]: number },
			crest = {} :: { [string]: number },
			pet = {} :: { [string]: number },
			secretUse = {} :: { [string]: number },
			rollUntil = 0,
			raidUntil = 0,
			rushUntil = 0,
		},
		raidAdaptive = {
			maxSafeDiff = {} :: { [string]: number },
			lastPowerAtStepDown = {} :: { [string]: number },
			stepDownAt = {} :: { [string]: number },
			consecutiveLosses = 0,
			consecutiveWins = 0,
		},
		raidRotation = {
			currentBossKey = "",
			winsOnCurrentBoss = 0,
			advancePending = false,
		},
		fallback = {
			raidNormalFailedUntil = 0,
			raidNormalFailedPower = 0,
			storyFailedUntil = 0,
			storyFailedPower = 0,
			bossRushFailedUntil = 0,
			bossRushFailedPower = 0,
		},
		codes = {
			done = {} :: { [string]: boolean },
			lockedUntilLevel = {} :: { [string]: number },
			retryAfter = {} :: { [string]: number },
			lastCheckAt = 0,
			lastCheckedLevel = 0,
		},
		food = {
			lastCheckAt = 0,
			retryAfter = 0,
		},
		stats = {
			clears = 0,
			rolls = 0,
			gearUpgrades = 0,
			crestRolls = 0,
		},
		status = {
			state = "Init",
			action = "Starting...",
			teamSummary = "-",
			stageSummary = "-",
		},
	}

	function GameState.GetData(): { [string]: any }?
		if type(GameUI) == "table" and type(GameUI.Data) == "function" then
			local ok, d = pcall(GameUI.Data)
			if ok and type(d) == "table" then
				return d
			end
		end
		return nil
	end

	local function getTeamPowerSafe(data: { [string]: any }): number
		if type(Meta.TeamPower) == "function" then
			local okP, val = pcall(Meta.TeamPower, data)
			if okP and type(val) == "number" and val > 0 then
				return val
			end
		end
		-- Fallback estimate if Meta.TeamPower is unavailable in this thread context
		local total = 0
		local team = type(data.team) == "table" and data.team or {}
		local lvMap = type(data.lv) == "table" and data.lv or {}
		local evoMap = type(data.evo) == "table" and data.evo or {}
		for _, charKey in ipairs(team) do
			local def = Defs.Chars and Defs.Chars[charKey]
			if def then
				local rar = (def.divine and 6) or (def.secret and 5) or (tonumber(def.rarity) or 1)
				local lv = tonumber(lvMap[charKey]) or 1
				local evoMult = evoMap[charKey] == true and 1.45 or 1.0
				total += (rar * 2500 + lv * 220) * evoMult
			end
		end
		return total
	end

	function GameState.AttachListeners(maid: any)
		local battleEvent = getEvent("Battle")
		if battleEvent then
			maid:Give(battleEvent.OnClientEvent:Connect(function(kind: any, payload: any)
				GameState.lastBattleAt = os.clock()
				if kind == "state" and type(payload) == "table" then
					if type(payload.story) == "table" then
						GameState.inStory = true
						GameState.inRaid = false
						GameState.inBossRush = false
						GameState.currentStage = tonumber(payload.story.stage) or GameState.currentStage
						GameState.currentDiff = tonumber(payload.story.diff) or GameState.currentDiff
					elseif payload.raid ~= nil or payload.mode == "raid" then
						GameState.inRaid = true
						GameState.inStory = false
						GameState.inBossRush = false
						if type(payload.raid) == "table" then
							if tonumber(payload.raid.diff) then
								GameState.currentRaidDiff = tonumber(payload.raid.diff) :: number
							end
							if payload.raid.boss then
								local okB, rBoss = pcall(Raid.Boss, payload.raid.boss)
								if okB and type(rBoss) == "string" and rBoss ~= "" then
									GameState.currentRaidBoss = rBoss
								end
							end
						end
					elseif payload.rush ~= nil or payload.mode == "rush" then
						GameState.inBossRush = true
						GameState.inRaid = false
						GameState.inStory = false
						if type(payload.rush) == "table" and tonumber(payload.rush.idx) then
							GameState.currentRushBoss = tonumber(payload.rush.idx) :: number
						end
					else
						GameState.inStory = false
						if (os.clock() - GameState.raidStartedAt) >= 4 then
							GameState.inRaid = false
						end
						if (os.clock() - GameState.bossRushStartedAt) >= 4 then
							GameState.inBossRush = false
						end
					end
				elseif kind == "rushwin" and type(payload) == "table" then
					GameState.stats.clears += 1
					GameState.lastBattleAt = os.clock()
					local beatenIdx = tonumber(payload.idx) or GameState.currentRushBoss
					GameState.currentRushBoss = beatenIdx
					if Config.BossRush.enabled and Config.BossRush.autoContinue then
						local maxBoss = math.clamp(tonumber(Config.BossRush.maxBoss) or 10, 1, 10)
						local actVerb = (beatenIdx >= maxBoss and beatenIdx < 10) and "quit" or "continue"
						task.defer(function()
							GameBridge.Invoke("Rush", actVerb)
						end)
					end
				elseif kind == "rushend" then
					GameState.inBossRush = false
					GameState.currentRushBoss = 0
					local curData = GameState.GetData()
					local curPow = curData and getTeamPowerSafe(curData) or 0
					local wonAll = type(payload) == "table" and (payload.win == true or payload.won == true or payload.clear == true or payload.reason == "clear")
					if wonAll then
						GameState.fallback.bossRushFailedUntil = 0
						GameState.cooldowns.rushUntil = os.clock() + (tonumber(Config.BossRush.retryCooldown) or 15)
					else
						-- Defeat / incomplete run does not trigger the 1h clear cooldown; back off 20 minutes
						local lossCd = tonumber(Config.BossRush.lossCooldown) or 1200
						GameState.fallback.bossRushFailedUntil = os.clock() + lossCd
						GameState.fallback.bossRushFailedPower = curPow
						GameState.cooldowns.rushUntil = os.clock() + (tonumber(Config.BossRush.retryCooldown) or 15)
					end
					logDebug("Boss Rush ended -> returning to Raid/Story rotation")
				elseif kind == "cleared" then
					GameState.stats.clears += 1
				elseif kind == "storyend" and type(payload) == "table" then
					if payload.win == true then
						GameState.fallback.storyFailedUntil = 0
						GameState.stats.clears += 1
					else
						local curData = GameState.GetData()
						GameState.fallback.storyFailedUntil = os.clock() + 180
						GameState.fallback.storyFailedPower = curData and getTeamPowerSafe(curData) or 0
						GameState.inStory = false
						logDebug("Story lost -> falling back to Infinite Mode (inf)")
					end
				elseif kind == "raidend" and type(payload) == "table" then
					-- Verified from Client.RaidUI:2596: win check is `payload.result == "win"`, with `payload.boss` and `payload.diff`
					local okB, resolvedBoss = pcall(Raid.Boss, payload.boss)
					local bKey = (okB and type(resolvedBoss) == "string" and resolvedBoss ~= "")
						and resolvedBoss
						or (GameState.currentRaidBoss ~= "" and GameState.currentRaidBoss or tostring(Config.Raid.bossKey or "raid_gun"))
					local finishedDiff = tonumber(payload.diff) or GameState.currentRaidDiff or 1
					local won = (payload.result == "win") or (payload.win == true)

					if won then
						GameState.stats.clears += 1
						GameState.raidAdaptive.consecutiveWins += 1
						GameState.raidAdaptive.consecutiveLosses = 0
						local winsNeed = tonumber(Config.Raid.winsToStepUp) or 5
						local maxD = math.clamp(tonumber(Config.Raid.maxDiff) or 3, 1, 3)
						local curCap = GameState.raidAdaptive.maxSafeDiff[bKey]
						if curCap and curCap < maxD and GameState.raidAdaptive.consecutiveWins >= winsNeed then
							local prevPow = GameState.raidAdaptive.lastPowerAtStepDown[bKey] or 0
							local growth = tonumber(Config.Raid.stepUpPowerGrowth) or 1.10
							local curData = GameState.GetData()
							local curPow = curData and getTeamPowerSafe(curData) or 0
							-- Never step back up after a step-down until team power has increased by at least +10%
							if prevPow > 0 and curPow >= prevPow * growth then
								GameState.raidAdaptive.maxSafeDiff[bKey] = curCap + 1
								GameState.raidAdaptive.consecutiveWins = 0
								GameState.cooldowns.raidUntil = 0
								GameState.inRaid = false -- Leave & re-enter at higher difficulty
								logDebug(("Raid %s: %d wins & power +10%% -> stepping UP to diff %d"):format(bKey, winsNeed, curCap + 1))
							end
						end

						-- 5-Win Rotation across eligible Raid bosses (MrGuider strict teams)
						if Config.Raid.strictRaidTeams then
							if GameState.raidRotation.currentBossKey == "" then
								GameState.raidRotation.currentBossKey = bKey
							end
							if bKey == GameState.raidRotation.currentBossKey then
								GameState.raidRotation.winsOnCurrentBoss += 1
								local rotTarget = math.max(1, tonumber(Config.Raid.rotateWinsPerBoss) or 5)
								if GameState.raidRotation.winsOnCurrentBoss >= rotTarget then
									GameState.raidRotation.winsOnCurrentBoss = 0
									GameState.raidRotation.advancePending = true
									GameState.cooldowns.raidUntil = 0
									GameState.inRaid = false
									logDebug(("Raid %s reached %d wins -> rotating to next eligible Raid"):format(bKey, rotTarget))
								end
							end
						end
					else
						GameState.raidAdaptive.consecutiveLosses += 1
						GameState.raidAdaptive.consecutiveWins = 0
						local lossLimit = tonumber(Config.Raid.lossesToStepDown) or 1
						if GameState.raidAdaptive.consecutiveLosses >= lossLimit then
							GameState.raidAdaptive.consecutiveLosses = 0
							local curData = GameState.GetData()
							local curPow = curData and getTeamPowerSafe(curData) or 0
							if finishedDiff <= 1 then
								-- Lost even on Raid NORMAL -> fall back to latest Story stage (and Infinite if Story fails)
								GameState.fallback.raidNormalFailedUntil = os.clock() + 180
								GameState.fallback.raidNormalFailedPower = curPow
								GameState.inRaid = false
								logDebug("Raid NORMAL lost -> falling back to latest Story stage")
							else
								local nextSafe = math.max(1, finishedDiff - 1)
								GameState.raidAdaptive.maxSafeDiff[bKey] = nextSafe
								GameState.raidAdaptive.stepDownAt[bKey] = os.clock()
								GameState.raidAdaptive.lastPowerAtStepDown[bKey] = curPow
								GameState.cooldowns.raidUntil = 0
								GameState.inRaid = false -- Leave & re-enter at lower difficulty immediately
								logDebug(("Raid %s (diff %d): loss -> stepping DOWN to diff %d"):format(bKey, finishedDiff, nextSafe))
							end
						end
					end
				end
			end))
		end
	end

	--------------------------------------------------------------------------------
	-- 6. Pure Decision Helpers (Role / Meta / Banner / Gear / Crest / Story)
	--------------------------------------------------------------------------------
	local function getUnitRoleCategory(charDef: { [string]: any }): string
		local rawRole = Balance.ClassRole[charDef.class] or charDef.class or ""
		if rawRole == "dps" or rawRole == "balanced" then
			return "damage"
		elseif rawRole == "tank" then
			return "tank"
		elseif rawRole == "healer" then
			return "healer"
		elseif rawRole == "support" then
			return "support"
		end
		return "damage"
	end

	local function isUnitSecret(charKey: string, def: { [string]: any }?): boolean
		if type(Defs.IsSecret) == "function" then
			local ok, res = pcall(Defs.IsSecret, charKey)
			if ok and res == true then
				return true
			end
		end
		return type(def) == "table" and def.secret == true
	end

	local function isUnitDivine(charKey: string, def: { [string]: any }?): boolean
		if type(Defs.LiveDivines) == "table" and Defs.LiveDivines[charKey] == true then
			return true
		end
		return type(def) == "table" and def.divine == true
	end

	local function computeUnitScore(charKey: string, data: { [string]: any }, roleCategory: string): number
		local def = Defs.Chars and Defs.Chars[charKey]
		if not def or def.test == true then
			return -1
		end

		local rarityTier = (isUnitDivine(charKey, def) and 6) or (isUnitSecret(charKey, def) and 5) or (tonumber(def.rarity) or 1)
		local evoBonus = (type(data.evo) == "table" and data.evo[charKey] == true) and 50000 or 0
		local lv = (type(data.lv) == "table" and tonumber(data.lv[charKey])) or 1
		local dupes = (type(data.owned) == "table" and tonumber(data.owned[charKey])) or 0
		local baseStat = (tonumber(def.atk) or 0) * 10 + (tonumber(def.hp) or 0) * 0.15
		local tiebreaker = evoBonus + lv * 100 + dupes * 500 + baseStat * 5

		-- Tier 1: Strictly follow Beebom Meta Tier List order when the unit is listed
		local prioList = Config.MetaTeam.priority[roleCategory]
		if type(prioList) == "table" then
			for idx, id in ipairs(prioList) do
				if id == charKey then
					return 100000000 + (100 - idx) * 1000000 + tiebreaker
				end
			end
		end

		-- Fallback for unlisted / future units: rank by rarity tier + stats
		return rarityTier * 1000000 + tiebreaker
	end

	local function resolveEndgameTeam(data: { [string]: any }): { string }?
		if not Config.MetaTeam.endgameTeamEnabled or type(Config.MetaTeam.endgameUnits) ~= "table" or #Config.MetaTeam.endgameUnits == 0 then
			return nil
		end
		local owned = type(data.owned) == "table" and data.owned or {}
		local replaceTarget = tostring(Config.MetaTeam.endgameDivineReplaceTarget or "lioness")

		local bestDivineKey: string? = nil
		local bestDivineScore = -1
		for k, count in pairs(owned) do
			local def = Defs.Chars and Defs.Chars[k]
			if count ~= nil and def and def.test ~= true and isUnitDivine(k, def) then
				local sc = computeUnitScore(k, data, getUnitRoleCategory(def))
				if sc > bestDivineScore then
					bestDivineScore = sc
					bestDivineKey = k
				end
			end
		end

		local resolved: { string } = {}
		local used: { [string]: boolean } = {}
		for _, rawKey in ipairs(Config.MetaTeam.endgameUnits) do
			local charKey = rawKey
			if charKey == replaceTarget and bestDivineKey then
				charKey = bestDivineKey
			end
			if type(charKey) ~= "string" or owned[charKey] == nil or used[charKey] or not (Defs.Chars and Defs.Chars[charKey]) then
				return nil
			end
			used[charKey] = true
			table.insert(resolved, charKey)
		end
		return resolved
	end

	local function isRaidTeamOwned(data: { [string]: any }, unitList: { string }): boolean
		if type(unitList) ~= "table" or #unitList == 0 then
			return false
		end
		local owned = type(data.owned) == "table" and data.owned or {}
		for _, charKey in ipairs(unitList) do
			local def = Defs.Chars and Defs.Chars[charKey]
			if type(charKey) ~= "string" or owned[charKey] == nil or not def then
				return false
			end
		end
		return true
	end

	local function isRaidTeamReady(data: { [string]: any }, unitList: { string }): boolean
		if not isRaidTeamOwned(data, unitList) then
			return false
		end
		local evo = type(data.evo) == "table" and data.evo or {}
		for _, charKey in ipairs(unitList) do
			local def = Defs.Chars and Defs.Chars[charKey]
			-- Must be Awakened (evo == true) for every unit that has an evolved form
			if def and def.evolved ~= nil and evo[charKey] ~= true then
				return false
			end
		end
		return true
	end

	-- Collects all heroes belonging to any Raid team whose 4 heroes are fully owned (unawakened prioritized first for immediate building)
	local function getOwnedRaidTeamUnits(data: { [string]: any }): { string }
		local unawakened: { string } = {}
		local awakened: { string } = {}
		local seen: { [string]: boolean } = {}
		local evo = type(data.evo) == "table" and data.evo or {}
		local teamsMap = type(Config.Raid.raidTeams) == "table" and Config.Raid.raidTeams or nil
		if not teamsMap then
			return unawakened
		end
		local order = type(Config.Raid.raidRotationOrder) == "table" and Config.Raid.raidRotationOrder or { "raid_gun", "rb_golem", "rb_twin" }
		local function scanBoss(bKey: string)
			local variants = teamsMap[bKey]
			if type(variants) ~= "table" then
				return
			end
			for _, candidate in ipairs(variants) do
				if type(candidate) == "table" and isRaidTeamOwned(data, candidate) then
					for _, k in ipairs(candidate) do
						if not seen[k] then
							seen[k] = true
							local def = Defs.Chars and Defs.Chars[k]
							if def and def.evolved ~= nil and evo[k] ~= true then
								table.insert(unawakened, k)
							else
								table.insert(awakened, k)
							end
						end
					end
					break -- Build the highest-priority owned variant for this Raid boss
				end
			end
		end
		for _, bKey in ipairs(order) do
			if type(bKey) == "string" then
				scanBoss(bKey)
			end
		end
		for bKey in pairs(teamsMap) do
			if type(bKey) == "string" then
				scanBoss(bKey)
			end
		end
		for _, k in ipairs(awakened) do
			table.insert(unawakened, k)
		end
		return unawakened
	end

	local function isRaidBossAvailable(bossKey: string): boolean
		if bossKey == "krampus" then
			if not (Config.Pixelmas and Config.Pixelmas.enabled and type(Pixelmas) == "table") then
				return false
			end
			if not (type(Raid) == "table" and type(Raid.Bosses) == "table" and Raid.Bosses.krampus ~= nil) then
				return false
			end
			if type(Pixelmas.Enabled) == "table" and type(Pixelmas.Enabled.Get) == "function" then
				local okEn, en = pcall(function() return Pixelmas.Enabled:Get() end)
				if okEn and en == false then
					return false
				end
			end
			if type(Pixelmas.IsOpen) == "function" then
				local nowU = os.time()
				if type(ServerClock) == "table" and type(ServerClock.Now) == "function" then
					local okT, t = pcall(ServerClock.Now)
					if okT and type(t) == "number" and t > 0 then
						nowU = t
					end
				end
				local okO, open = pcall(Pixelmas.IsOpen, nowU)
				if okO and open == false then
					return false
				end
			end
		end
		return true
	end

	local function getReadyTeamForRaidBoss(data: { [string]: any }, bossKey: string): { string }?
		if not isRaidBossAvailable(bossKey) then
			return nil
		end
		local teamsMap = type(Config.Raid.raidTeams) == "table" and Config.Raid.raidTeams or nil
		local variants = teamsMap and teamsMap[bossKey] or nil
		if type(variants) ~= "table" then
			return nil
		end
		for _, candidate in ipairs(variants) do
			if type(candidate) == "table" and isRaidTeamReady(data, candidate) then
				return candidate
			end
		end
		return nil
	end

	local function getEligibleRaids(data: { [string]: any }): { { bossKey: string, team: { string } } }
		local eligible: { { bossKey: string, team: { string } } } = {}
		local seen: { [string]: boolean } = {}
		local order = type(Config.Raid.raidRotationOrder) == "table" and Config.Raid.raidRotationOrder or { "raid_gun", "rb_golem", "rb_twin" }
		for _, bKey in ipairs(order) do
			if type(bKey) == "string" and not seen[bKey] then
				seen[bKey] = true
				local readyTeam = getReadyTeamForRaidBoss(data, bKey)
				if readyTeam then
					table.insert(eligible, { bossKey = bKey, team = readyTeam })
				end
			end
		end
		if type(Config.Raid.raidTeams) == "table" then
			for bKey in pairs(Config.Raid.raidTeams) do
				if type(bKey) == "string" and not seen[bKey] then
					seen[bKey] = true
					local readyTeam = getReadyTeamForRaidBoss(data, bKey)
					if readyTeam then
						table.insert(eligible, { bossKey = bKey, team = readyTeam })
					end
				end
			end
		end
		return eligible
	end

	local function pickBossRushTeam(data: { [string]: any }): { string }?
		-- 1. Prefer Endgame Team ONLY when all 4 units are owned AND Awakened
		local eg = resolveEndgameTeam(data)
		if eg and isRaidTeamReady(data, eg) then
			return eg
		end
		-- 2. Otherwise prefer an already-ready Awakened Raid team (avoids downgrading from a 50k+ Awakened Raid squad to an unawakened squad)
		local eligible = getEligibleRaids(data)
		if #eligible > 0 then
			-- If currently wearing one of the eligible Raid teams, keep it (zero team swap!)
			local curTeam = type(data.team) == "table" and data.team or {}
			local curSet: { [string]: boolean } = {}
			for _, k in ipairs(curTeam) do
				curSet[k] = true
			end
			for _, entry in ipairs(eligible) do
				if #entry.team == #curTeam and #curTeam > 0 then
					local allMatch = true
					for _, k in ipairs(entry.team) do
						if not curSet[k] then
							allMatch = false
							break
						end
					end
					if allMatch then
						return entry.team
					end
				end
			end
			return eligible[1].team
		end
		-- 3. Fallback: standard MetaTeam (nil -> buildOptimalMetaTeam uses Endgame/forceUnits/roles)
		return nil
	end

	local function pickRotatedRaid(data: { [string]: any }): (string?, { string }?)
		local eligible = getEligibleRaids(data)
		if #eligible == 0 then
			GameState.raidRotation.currentBossKey = ""
			GameState.raidRotation.winsOnCurrentBoss = 0
			GameState.raidRotation.advancePending = false
			return nil, nil
		end

		local curKey = GameState.raidRotation.currentBossKey
		local curIdx: number? = nil
		for i, entry in ipairs(eligible) do
			if entry.bossKey == curKey then
				curIdx = i
				break
			end
		end

		if GameState.raidRotation.advancePending then
			GameState.raidRotation.advancePending = false
			if curIdx and #eligible > 1 then
				local nextIdx = (curIdx % #eligible) + 1
				local nxt = eligible[nextIdx]
				GameState.raidRotation.currentBossKey = nxt.bossKey
				GameState.raidRotation.winsOnCurrentBoss = 0
				return nxt.bossKey, nxt.team
			end
		end

		if curIdx then
			return eligible[curIdx].bossKey, eligible[curIdx].team
		end

		GameState.raidRotation.currentBossKey = eligible[1].bossKey
		GameState.raidRotation.winsOnCurrentBoss = 0
		return eligible[1].bossKey, eligible[1].team
	end

	local function buildOptimalMetaTeam(data: { [string]: any }, overridePinnedTeam: { string }?): ({ string }, { [string]: number }, boolean)
		local owned = data.owned
		if type(owned) ~= "table" then
			return {}, {}, false
		end

		local maxTeamSize = tonumber(Defs.TeamSize) or 4
		local ownedKeys: { string } = {}
		for k, count in pairs(owned) do
			local def = Defs.Chars and Defs.Chars[k]
			if count ~= nil and def and def.test ~= true then
				table.insert(ownedKeys, k)
			end
		end
		if #ownedKeys == 0 then
			return {}, {}, false
		end

		local chosen: { string } = {}
		local used: { [string]: boolean } = {}
		local roleCounts: { [string]: number } = {}
		local forceCredit: { [string]: number } = {}

		-- Pass 0: Use exact Raid boss team when running an eligible Raid; otherwise Endgame Team (if owned) or forceUnits
		local activePinned = if type(overridePinnedTeam) == "table" and #overridePinnedTeam > 0
			then overridePinnedTeam
			else (resolveEndgameTeam(data) or Config.MetaTeam.forceUnits)
		if type(activePinned) == "table" then
			for _, charKey in ipairs(activePinned) do
				if #chosen >= maxTeamSize then
					break
				end
				if type(charKey) == "string" and owned[charKey] ~= nil and not used[charKey] and Defs.Chars[charKey] then
					table.insert(chosen, charKey)
					used[charKey] = true
					local cat = getUnitRoleCategory(Defs.Chars[charKey])
					roleCounts[cat] = (roleCounts[cat] or 0) + 1
					forceCredit[cat] = (forceCredit[cat] or 0) + 1
				end
			end
		end

		-- Pass 1: In "roles" mode, pick best unused unit for each configured slot (supports duplicate roles e.g. 2x damage)
		if Config.MetaTeam.mode ~= "best_power" then
			for _, targetRole in ipairs(Config.MetaTeam.slots) do
				if #chosen >= maxTeamSize then
					break
				end
				if (forceCredit[targetRole] or 0) > 0 then
					forceCredit[targetRole] -= 1
				else
					local bestKey: string? = nil
					local bestScore = -1
					for _, charKey in ipairs(ownedKeys) do
						if not used[charKey] then
							local def = Defs.Chars[charKey]
							if def and getUnitRoleCategory(def) == targetRole then
								local sc = computeUnitScore(charKey, data, targetRole)
								if sc > bestScore then
									bestScore = sc
									bestKey = charKey
								end
							end
						end
					end
					if bestKey then
						table.insert(chosen, bestKey)
						used[bestKey] = true
						roleCounts[targetRole] = (roleCounts[targetRole] or 0) + 1
					end
				end
			end
		end

		-- Pass 2: Fill any remaining slots up to maxTeamSize with strongest owned units overall
		while #chosen < maxTeamSize do
			local bestKey: string? = nil
			local bestScore = -1
			for _, charKey in ipairs(ownedKeys) do
				if not used[charKey] then
					local def = Defs.Chars[charKey]
					local cat = def and getUnitRoleCategory(def) or "damage"
					local sc = computeUnitScore(charKey, data, cat)
					if sc > bestScore then
						bestScore = sc
						bestKey = charKey
					end
				end
			end
			if not bestKey then
				break
			end
			table.insert(chosen, bestKey)
			used[bestKey] = true
			local cat = getUnitRoleCategory(Defs.Chars[bestKey])
			roleCounts[cat] = (roleCounts[cat] or 0) + 1
		end

		-- Formation sort (verified from Client.Field u3: Slot 1 X=410 is Front-most -> Slot 4 X=90 is Back-most)
		-- Front -> Back order: tank (1) -> support (2) -> healer (3) -> fighter/melee DPS (4) -> ranged DPS (5, back-most)
		local FORMATION_RANK: { [string]: number } = {
			tank = 1,
			support = 2,
			healer = 3,
			fighter = 4,
			ranged = 5,
		}
		table.sort(chosen, function(a: string, b: string): boolean
			local defA = Defs.Chars and Defs.Chars[a]
			local defB = Defs.Chars and Defs.Chars[b]
			local rankA = (defA and FORMATION_RANK[defA.class]) or 3
			local rankB = (defB and FORMATION_RANK[defB.class]) or 3
			if rankA ~= rankB then
				return rankA < rankB
			end
			-- Same class: higher HP stands slightly further forward
			local hpA = (defA and tonumber(defA.hp)) or 0
			local hpB = (defB and tonumber(defB.hp)) or 0
			if hpA ~= hpB then
				return hpA > hpB
			end
			return a < b
		end)

		-- Compare with current team (exact slot order)
		local curTeam = type(data.team) == "table" and data.team or {}
		local needsSwap = (#chosen ~= #curTeam)
		if not needsSwap then
			for i = 1, #chosen do
				if chosen[i] ~= curTeam[i] then
					needsSwap = true
					break
				end
			end
		end

		return chosen, roleCounts, needsSwap
	end

	local function getUnitPlus(data: { [string]: any }, charKey: string): number
		if type(data.owned) ~= "table" or data.owned[charKey] == nil then
			return -1
		end
		return tonumber(data.owned[charKey]) or 0
	end

	local function findWantedLiveBanner(data: { [string]: any }, roleCounts: { [string]: number }): { [string]: any }?
		if not Config.Roll.enabled then
			return nil
		end
		local gems = tonumber(data.gems) or 0
		local availGems = gems - Config.Roll.reserveGems
		if availGems < Config.Roll.singleRollCost then
			return nil
		end

		local wantCount = tonumber(Config.Roll.rollCount) or 10
		local fiftyCost = tonumber(Config.Roll.fiftyRollCost) or 2500
		local rollCount = 1
		if wantCount >= 50 and availGems >= fiftyCost then
			rollCount = 50
		elseif wantCount >= 10 and availGems >= Config.Roll.tenRollCost then
			rollCount = 10
		end
		local targetPlus = tonumber(Config.Roll.targetPlus) or 5
		local nowSec = (ServerClock and type(ServerClock.Now) == "function" and ServerClock.Now())
			or (type(Defs.ServerNow) == "function" and Defs.ServerNow())
			or os.time()

		-- Build quick lookup for pinned forceUnits & check if all 4 main units have reached +targetPlus (+5)
		local forceSet: { [string]: boolean } = {}
		local anyForceUnfinished = false
		if type(Config.MetaTeam.forceUnits) == "table" then
			for _, id in ipairs(Config.MetaTeam.forceUnits) do
				if type(id) == "string" then
					forceSet[id] = true
					if getUnitPlus(data, id) < targetPlus then
						anyForceUnfinished = true
					end
				end
			end
		end

		-- Collect all currently rollable candidates from BOTH event banners and rotating standard featured banner
		if Config.Roll.rollImmediateOnWanted then
			local bestPlan: { [string]: any }? = nil
			local bestPriority = math.huge

			local function computeRollCountForCost(unitCost: number): number
				local c = math.max(1, unitCost)
				if availGems < c then
					return 0
				end
				if wantCount >= 50 and availGems >= c * 50 then
					return 50
				elseif wantCount >= 10 and availGems >= c * 10 then
					return 10
				end
				return 1
			end

			local function considerCandidate(unitId: string, bannerId: string?, labelPrefix: string, unitCost: number?)
				local isForce = forceSet[unitId] == true
				local def = Defs.Chars and Defs.Chars[unitId]
				local isSecretOrDivine = isUnitSecret(unitId, def) or isUnitDivine(unitId, def)
				-- Phase 1: While any of the 4 main forceUnits is < +5, ONLY roll those 4 main units (save gems for them!)
				if Config.Roll.finishForceUnitsFirst and anyForceUnfinished then
					if not isForce then
						return
					end
				else
					-- Phase 2: All 4 main units are +5 -> roll S-Tier meta units + ANY Secret/Divine unit
					if not Config.Roll.wantedUnits[unitId] and not isSecretOrDivine then
						return
					end
				end
				local curPlus = getUnitPlus(data, unitId)
				if curPlus >= targetPlus then
					return
				end
				local thisRollCount = computeRollCountForCost(unitCost or Config.Roll.singleRollCost)
				if thisRollCount <= 0 then
					return
				end
				local isNew = curPlus < 0
				local isRareBanner = bannerId ~= nil and isSecretOrDivine
				-- Priority 1: unowned forceUnit, 2: forceUnit < +5, 2.5: unowned Secret/Divine on live event banner, 3: unowned wantedUnit, 3.5: Secret/Divine < +5, 4: wantedUnit < +5
				local prio = if isForce and isNew
					then 1
					elseif isForce then 2
					elseif isRareBanner and isNew then 2.5
					elseif isNew then 3
					elseif isRareBanner then 3.5
					else 4
				if prio < bestPriority then
					bestPriority = prio
					local curLabel = isNew and "NEW" or ("+" .. tostring(curPlus))
					bestPlan = {
						bannerId = bannerId,
						count = thisRollCount,
						reason = ("%s %s (%s -> +%d)"):format(labelPrefix, tostring(unitId), curLabel, targetPlus),
						featuredKey = unitId,
					}
				end
			end

			-- Check rotating standard featured banner (BannerUI.FeaturedNow)
			if Config.Roll.checkStandardFeatured and type(BannerUI.FeaturedNow) == "function" then
				local okF, featNow = pcall(BannerUI.FeaturedNow)
				if okF and type(featNow) == "string" then
					considerCandidate(featNow, nil, "Roll featured", Config.Roll.singleRollCost)
				end
			end

			-- Check all live event banners (check each field explicitly to avoid Lua ipairs nil-hole truncation!)
			local function checkBannerPool(pool: any, bannerId: string, bCost: number?)
				if type(pool) == "string" and pool ~= "" then
					considerCandidate(pool, bannerId, "Roll", bCost)
				elseif type(pool) == "table" then
					for _, unitId in ipairs(pool) do
						if type(unitId) == "string" and unitId ~= "" then
							considerCandidate(unitId, bannerId, "Roll", bCost)
						end
					end
				end
			end

			local seenBannerIds: { [string]: boolean } = {}
			local function scanEventBanner(banner: any)
				if type(banner) ~= "table" or type(banner.id) ~= "string" or seenBannerIds[banner.id] then
					return
				end
				seenBannerIds[banner.id] = true
				local bCost = tonumber(banner.rollCost) or Config.Roll.singleRollCost
				checkBannerPool(banner.divine, banner.id, bCost)
				checkBannerPool(banner.secret, banner.id, bCost)
				checkBannerPool(banner.featured, banner.id, bCost)
				checkBannerPool(banner.legends, banner.id, bCost)
			end

			if type(BannerUI) == "table" and type(BannerUI.Live) == "function" then
				local okLiveUI, uiBanners = pcall(BannerUI.Live)
				if okLiveUI and type(uiBanners) == "table" then
					for _, banner in ipairs(uiBanners) do
						scanEventBanner(banner)
					end
				end
			end

			if type(Defs.Banners) == "table" then
				for _, banner in ipairs(Defs.Banners) do
					local okLive, isLive = pcall(Defs.BannerLive, banner, nowSec)
					if okLive and isLive then
						scanEventBanner(banner)
					end
				end
			end

			if bestPlan then
				return bestPlan
			end
		end

		-- 2. Fresh account: if missing any required slot count (e.g. 2x damage, 1x healer, 1x support), roll standard banner
		if Config.Roll.alsoRollWhenMissingRole then
			local requiredCounts: { [string]: number } = {}
			for _, role in ipairs(Config.MetaTeam.slots) do
				requiredCounts[role] = (requiredCounts[role] or 0) + 1
			end
			for role, need in pairs(requiredCounts) do
				if (roleCounts[role] or 0) < need then
					return {
						bannerId = nil, -- Standard summon
						count = rollCount,
						reason = "Missing core role: " .. role,
						featuredKey = nil,
					}
				end
			end
		end

		return nil
	end

	local function getFighterGearRole(charKey: string): string
		local def = Defs.Chars and Defs.Chars[charKey]
		if not def then
			return "damage"
		end
		local cat = getUnitRoleCategory(def)
		if cat == "tank" then
			return "tank"
		elseif cat == "healer" or cat == "support" then
			return "support"
		end
		return "damage"
	end

	local function getGearRole(gearItem: { [string]: any }): string
		if type(gearItem) ~= "table" then
			return "damage"
		end
		local tmpl = gearItem.t
		if type(tmpl) == "string" and type(Config.Gear.roleOverride) == "table" and Config.Gear.roleOverride[tmpl] then
			return Config.Gear.roleOverride[tmpl]
		end

		local def = (type(tmpl) == "string" and Equip.Defs) and Equip.Defs[tmpl] or nil
		local dmgScore, supScore, tankScore = 0, 0, 0

		local function addStatWeight(statKey: string, weight: number)
			if statKey == "atk" then
				dmgScore += 2 * weight
			elseif statKey == "crit" or statKey == "critDmg" then
				dmgScore += 3.5 * weight
			elseif statKey == "spd" then
				dmgScore += 2 * weight
			elseif statKey == "ls" then
				dmgScore += 1.5 * weight
			elseif statKey == "heal" then
				supScore += 5 * weight
			elseif statKey == "en" then
				supScore += 3.5 * weight
			elseif statKey == "sp" then
				supScore += 2 * weight
				dmgScore += 1 * weight
			elseif statKey == "dr" then
				tankScore += 4.5 * weight
			elseif statKey == "dodge" then
				tankScore += 2.5 * weight
			elseif statKey == "hp" then
				tankScore += 1.5 * weight
				supScore += 0.5 * weight
			end
		end

		if type(def) == "table" then
			if type(def.stats) == "table" then
				for idx, statKey in ipairs(def.stats) do
					-- Earlier stats in def.stats are primary stats, so weight them higher
					local w = (idx == 1) and 2.0 or ((idx == 2) and 1.4 or 1.0)
					addStatWeight(tostring(statKey), w)
				end
			end
			if type(def.pv) == "table" then
				if def.pv.thorns or def.pv.burnBack then
					tankScore += 4
				end
				if def.pv.undying then
					tankScore += 2
				end
				if def.pv.revive then
					supScore += 4
				end
				if def.pv.vsBoss or def.pv.splash then
					dmgScore += 3
				end
			end
			if type(def.ability) == "table" then
				if def.ability.team then
					supScore += 3
				end
				if def.ability.self then
					tankScore += 2.5
				end
			end
		elseif type(gearItem.s) == "table" then
			for statKey in pairs(gearItem.s) do
				addStatWeight(tostring(statKey), 1.0)
			end
		end

		if tankScore >= dmgScore and tankScore >= supScore and tankScore > 0 then
			return "tank"
		elseif supScore >= dmgScore and supScore > 0 then
			return "support"
		end
		return "damage"
	end

	local function scoreGear(gearItem: { [string]: any }): number
		if type(gearItem) ~= "table" then
			return -1
		end
		local r = tonumber(gearItem.r) or 1
		local l = tonumber(gearItem.l) or 0
		local q = 0
		if type(Equip.Quality) == "function" then
			local okQ, val = pcall(Equip.Quality, gearItem)
			if okQ and type(val) == "number" then
				q = val
			end
		end
		local tBonus = (type(Config.Gear.tierBonus) == "table" and tonumber(Config.Gear.tierBonus[gearItem.t])) or 0
		-- Rarity dominates, then Destructoid Gear Tier (S=30k, A=18k, B=8k), then Level & Quality
		return r * 100000 + tBonus + l * 500 + q * 100
	end

	local function findBestGearAction(data: { [string]: any }, team: { string }): { [string]: any }?
		if not Config.Gear.enabled or #team == 0 then
			return nil
		end
		local gearBag = data.gear
		local equipMap = type(data.equip) == "table" and data.equip or {}
		if type(gearBag) ~= "table" then
			return nil
		end

		local now = os.clock()
		local gearSlots = tonumber(Meta.GearSlots) or 2
		local onActiveTeam: { [string]: boolean } = {}
		for _, charKey in ipairs(team) do
			onActiveTeam[charKey] = true
		end

		-- Map currently worn gearId -> { owner, slot }
		local wornBy: { [string]: { owner: string, slot: number } } = {}
		for ownerKey, slots in pairs(equipMap) do
			if type(slots) == "table" then
				for sIdx, gid in pairs(slots) do
					if type(gid) == "string" and gid ~= "" then
						wornBy[gid] = { owner = ownerKey, slot = tonumber(sIdx) or 1 }
					end
				end
			end
		end

		-- 1. Equip better unassigned (or bench-worn) gear onto active team members (matching role strictly)
		if Config.Gear.autoEquipBest then
			for _, charKey in ipairs(team) do
				local wantedGearRole = getFighterGearRole(charKey)
				local charSlots = type(equipMap[charKey]) == "table" and equipMap[charKey] or {}
				for slotIdx = 1, gearSlots do
					local curGearId = charSlots[slotIdx]
					local curObj = (type(curGearId) == "string") and gearBag[curGearId] or nil
					-- If currently wearing wrong-role gear, treat its score as -1 so any matching-role gear replaces it
					local curMatchesRole = (curObj ~= nil) and (not Config.Gear.strictRoleMatch or getGearRole(curObj) == wantedGearRole)
					local curScore = curMatchesRole and scoreGear(curObj) or -1

					local bestId: string? = nil
					local bestScore = curScore
					local bestWorn: { owner: string, slot: number }? = nil

					for gid, gObj in pairs(gearBag) do
						local cdUntil = GameState.cooldowns.gear[gid] or 0
						if now >= cdUntil then
							local roleOk = (not Config.Gear.strictRoleMatch) or (getGearRole(gObj) == wantedGearRole)
							if roleOk then
								local wearer = wornBy[gid]
								local canUse = (wearer == nil) or (Config.Gear.borrowFromBench and not onActiveTeam[wearer.owner])
								if canUse then
									-- Avoid duplicate same-name gear on same fighter if Meta.SameNameSlot says it belongs to another slot
									local sameSlot = nil
									if type(Meta.SameNameSlot) == "function" then
										local okS, s = pcall(Meta.SameNameSlot, data, charKey, gid)
										if okS then
											sameSlot = s
										end
									end
									if sameSlot == nil or sameSlot == slotIdx then
										local sc = scoreGear(gObj)
										if sc > bestScore then
											bestScore = sc
											bestId = gid
											bestWorn = wearer
										end
									end
								end
							end
						end
					end

					if bestId then
						return {
							kind = "equip",
							charKey = charKey,
							slot = slotIdx,
							gearId = bestId,
							unequipOwner = bestWorn and bestWorn.owner or nil,
							unequipSlot = bestWorn and bestWorn.slot or nil,
						}
					end
				end
			end
		end

		-- Pre-compute kept S+A Legendary+ gear groups by template (g.t)
		local minKeepR = tonumber(Config.Gear.minKeepRarity) or 4
		local alwaysKeepR = tonumber(Config.Gear.alwaysKeepMinRarity) or 5
		local minKeepTier = tonumber(Config.Gear.minKeepTierBonus) or 18000
		local targetPerType = tonumber(Config.Gear.targetPerType) or 3
		local targetPlus = tonumber(Config.Gear.targetPlusLevel) or 10
		local tierMap = type(Config.Gear.tierBonus) == "table" and Config.Gear.tierBonus or {}

		local function isKeptGear(gObj: { [string]: any }): boolean
			local r = tonumber(gObj.r) or 1
			-- Mythic (5) / Limited (6) / Secret (7) / Divine (8): always keep regardless of tier list
			if r >= alwaysKeepR then
				return true
			end
			-- Legendary (4): keep only if in S+A tier list
			local tb = tonumber(tierMap[gObj.t]) or 0
			return r >= minKeepR and tb >= minKeepTier
		end

		local function gearQuality(gObj: { [string]: any }): number
			if type(Equip.Quality) == "function" then
				local okQ, val = pcall(Equip.Quality, gObj)
				if okQ and type(val) == "number" then
					return val
				end
			end
			return 0
		end

		local function isSGradeGear(gObj: { [string]: any }): boolean
			if type(Equip.Grade) == "function" then
				local okG, gr = pcall(Equip.Grade, gObj)
				if okG and type(gr) == "table" and (gr.id == "S" or gr.id == "X") then
					return true
				end
			end
			return gearQuality(gObj) >= 0.9
		end

		local replaceWithS = Config.Gear.replaceWithSGrade ~= false

		-- Group all kept Legendary+ gears by template ID
		type GearEntry = { id: string, obj: { [string]: any }, r: number, l: number, q: number, isS: boolean }
		local byTemplate: { [string]: { GearEntry } } = {}
		for gid, gObj in pairs(gearBag) do
			if type(gObj) == "table" and isKeptGear(gObj) and type(gObj.t) == "string" then
				local list = byTemplate[gObj.t]
				if not list then
					list = {}
					byTemplate[gObj.t] = list
				end
				table.insert(list, {
					id = gid,
					obj = gObj,
					r = tonumber(gObj.r) or 1,
					l = tonumber(gObj.l) or 0,
					q = gearQuality(gObj),
					isS = isSGradeGear(gObj),
				})
			end
		end

		-- Classify each template group:
		-- - Keep top `targetPerType` +10 pieces (Grade S/X prioritized over A/B/C/D)
		-- - Any +10 piece pushed out of top `targetPerType` by a new +10 Grade S/X goes into `replacedMaxIds` (unequip -> unlock -> salvage)
		-- - If we don't yet have `targetPerType` Grade S/X +10 pieces, protect unmaxed Grade S/X pieces in `upgradeTargets` so they reach +10 first
		local mainSet: { [string]: boolean } = {}
		local upgradeTargetsByTmpl: { [string]: { GearEntry } } = {}
		local canSalvageExcess: { [string]: boolean } = {}
		local replacedMaxIds: { [string]: boolean } = {}

		for tmpl, list in pairs(byTemplate) do
			local maxed: { GearEntry } = {}
			local unmaxed: { GearEntry } = {}
			for _, entry in ipairs(list) do
				if entry.l >= targetPlus then
					table.insert(maxed, entry)
				else
					table.insert(unmaxed, entry)
				end
			end

			table.sort(maxed, function(a, b)
				if replaceWithS and a.isS ~= b.isS then
					return a.isS
				end
				if a.r ~= b.r then
					return a.r > b.r
				end
				if a.q ~= b.q then
					return a.q > b.q
				end
				return a.id < b.id
			end)

			table.sort(unmaxed, function(a, b)
				if replaceWithS and a.isS ~= b.isS then
					return a.isS
				end
				if a.r ~= b.r then
					return a.r > b.r
				end
				if a.l ~= b.l then
					return a.l > b.l
				end
				if a.q ~= b.q then
					return a.q > b.q
				end
				return a.id < b.id
			end)

			local sMaxCount = 0
			for i, entry in ipairs(maxed) do
				if i <= targetPerType then
					mainSet[entry.id] = true
					if entry.isS then
						sMaxCount += 1
					end
				else
					-- Replaced +10 (weaker non-S +10 displaced by a newly maxed Grade S/X +10)
					replacedMaxIds[entry.id] = true
				end
			end

			local targets: { GearEntry } = {}
			local pickedTarget: { [string]: boolean } = {}

			-- 1) Fill up to `targetPerType` total +10 pieces first
			local needBase = math.max(0, targetPerType - #maxed)
			for i = 1, math.min(needBase, #unmaxed) do
				local entry = unmaxed[i]
				mainSet[entry.id] = true
				pickedTarget[entry.id] = true
				table.insert(targets, entry)
			end

			-- 2) If replaceWithS is on and we still have non-S +10 slots, protect incoming Grade S/X pieces until they reach +10
			if replaceWithS and sMaxCount < targetPerType then
				local needS = targetPerType - sMaxCount
				local haveSInTargets = 0
				for _, tEntry in ipairs(targets) do
					if tEntry.isS then
						haveSInTargets += 1
					end
				end
				for _, entry in ipairs(unmaxed) do
					if haveSInTargets >= needS then
						break
					end
					if entry.isS and not pickedTarget[entry.id] then
						mainSet[entry.id] = true
						pickedTarget[entry.id] = true
						table.insert(targets, entry)
						haveSInTargets += 1
					end
				end
			end

			upgradeTargetsByTmpl[tmpl] = targets
			-- Safe to salvage excess duplicates when we have >= targetPerType +10 AND no pending upgrade/S-replacement targets needing fodder
			canSalvageExcess[tmpl] = (#maxed >= targetPerType) and (#targets == 0)
		end

		-- 2. Auto-Lock any main kept piece that reached +10
		if Config.Gear.autoLockAtMax then
			for gid in pairs(mainSet) do
				local gObj = gearBag[gid]
				if gObj and (tonumber(gObj.l) or 0) >= targetPlus and gObj.lk ~= true and now >= (GameState.cooldowns.gear[gid] or 0) then
					return {
						kind = "lock",
						gearId = gid,
					}
				end
			end
		end

		-- 2.5. Replaced non-S +10 cleanup: unequip from bench if worn, then unlock so Step 5 salvages it for Gems/Ore
		if Config.Gear.autoSalvage then
			for gid in pairs(replacedMaxIds) do
				local gObj = gearBag[gid]
				if gObj and now >= (GameState.cooldowns.gear[gid] or 0) then
					local wearer = wornBy[gid]
					if wearer then
						if not onActiveTeam[wearer.owner] then
							return {
								kind = "unequip",
								gearId = gid,
								unequipOwner = wearer.owner,
								unequipSlot = wearer.slot,
							}
						end
					elseif gObj.lk == true then
						return {
							kind = "unlock",
							gearId = gid,
						}
					end
				end
			end
		end

		local gems = tonumber(data.gems) or 0
		local reserve = math.max(tonumber(Config.Gear.minReserveGems) or 0, tonumber(Config.Roll.reserveGems) or 0)
		local maxBaseLv = math.min(tonumber(Meta.GearMaxLevel) or 5, tonumber(Config.Gear.maxGearLevel) or 5)

		-- 3. Auto-Limit Break (+5 -> +10) for upgradeTargets (including incoming Grade S/X replacements) using weakest unlocked/unworn duplicates
		if Config.Gear.autoLimitBreak then
			for tmpl, targets in pairs(upgradeTargetsByTmpl) do
				local list = byTemplate[tmpl]
				if #targets > 0 and list and #list > 1 then
					for _, entry in ipairs(targets) do
						local gid = entry.id
						local gObj = entry.obj
						if entry.l >= maxBaseLv and entry.l < targetPlus and now >= (GameState.cooldowns.gear[gid] or 0) then
							local okStep, step = pcall(Meta.BreakStep, gObj)
							if okStep and step then
								local okNeed, need = pcall(Meta.BreakNeed, gObj)
								local okCost, cost = pcall(Meta.BreakCost, gObj)
								local needCount = (okNeed and tonumber(need)) or 1
								local breakCost = (okCost and tonumber(cost)) or 0
								if gems - reserve >= breakCost then
									local okDupes, rawDupes = pcall(Meta.BreakDupes, data, gid)
									if okDupes and type(rawDupes) == "table" and #rawDupes >= needCount then
										local fodderPool: { { id: string, l: number, q: number } } = {}
										for _, cid in ipairs(rawDupes) do
											local cObj = gearBag[cid]
											if cObj and not mainSet[cid] and not replacedMaxIds[cid] and cObj.lk ~= true and wornBy[cid] == nil and now >= (GameState.cooldowns.gear[cid] or 0) then
												table.insert(fodderPool, {
													id = cid,
													l = tonumber(cObj.l) or 0,
													q = gearQuality(cObj),
												})
											end
										end
										if #fodderPool >= needCount then
											-- Sacrifice weakest duplicate first (lowest Level -> lowest Quality)
											table.sort(fodderPool, function(a, b)
												if a.l ~= b.l then
													return a.l < b.l
												end
												return a.q < b.q
											end)
											local picked: { string } = {}
											for k = 1, needCount do
												table.insert(picked, fodderPool[k].id)
											end
											return {
												kind = "limit",
												gearId = gid,
												fodderIds = picked,
												level = entry.l,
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

		-- 4. Auto-Upgrade (0 -> +5 using Gems): active team equipped gear first, then upgradeTargets (incl. incoming Grade S/X replacements)
		if Config.Gear.autoUpgradeEquipped then
			local targetGearId: string? = nil
			local lowestLv = maxBaseLv

			-- 4A. Active team equipped gear
			for _, charKey in ipairs(team) do
				local charSlots = type(equipMap[charKey]) == "table" and equipMap[charKey] or {}
				for slotIdx = 1, gearSlots do
					local gid = charSlots[slotIdx]
					local gObj = type(gid) == "string" and gearBag[gid] or nil
					if gObj and now >= (GameState.cooldowns.gear[gid] or 0) then
						local lv = tonumber(gObj.l) or 0
						if lv < lowestLv then
							local cost = 0
							if type(Meta.UpgradeCost) == "function" then
								local okC, c = pcall(Meta.UpgradeCost, gObj)
								if okC and type(c) == "number" then
									cost = c
								end
							end
							if gems - reserve >= cost then
								lowestLv = lv
								targetGearId = gid
							end
						end
					end
				end
			end

			-- 4B. Pending upgradeTargets (base pieces or new Grade S/X replacements)
			if not targetGearId and Config.Gear.autoLimitBreak then
				for tmpl, targets in pairs(upgradeTargetsByTmpl) do
					local list = byTemplate[tmpl]
					if #targets > 0 and list then
						for _, entry in ipairs(targets) do
							local hasWaitingDupes = #list > targetPerType
							if (entry.isS or hasWaitingDupes) and entry.l < lowestLv and now >= (GameState.cooldowns.gear[entry.id] or 0) then
								local cost = 0
								if type(Meta.UpgradeCost) == "function" then
									local okC, c = pcall(Meta.UpgradeCost, entry.obj)
									if okC and type(c) == "number" then
										cost = c
									end
								end
								if gems - reserve >= cost then
									lowestLv = entry.l
									targetGearId = entry.id
								end
							end
						end
					end
				end
			end

			if targetGearId then
				return {
					kind = "upgrade",
					gearId = targetGearId,
					level = lowestLv,
				}
			end
		end

		-- 5. Auto-Salvage: r < 4, replaced non-S +10 (unlocked & unworn), or excess copies when no upgrade/S-replacement target is pending
		if Config.Gear.autoSalvage then
			local salvageBatch: { string } = {}
			for gid, gObj in pairs(gearBag) do
				if #salvageBatch >= 25 then
					break
				end
				if type(gObj) == "table" and gObj.lk ~= true and wornBy[gid] == nil and now >= (GameState.cooldowns.gear[gid] or 0) then
					local shouldSalvage = false
					if not isKeptGear(gObj) then
						shouldSalvage = true
					elseif replacedMaxIds[gid] then
						shouldSalvage = true
					elseif type(gObj.t) == "string" and canSalvageExcess[gObj.t] and not mainSet[gid] then
						shouldSalvage = true
					end
					if shouldSalvage then
						table.insert(salvageBatch, gid)
					end
				end
			end
			if #salvageBatch > 0 then
				return {
					kind = "salvagemany",
					gearIds = salvageBatch,
					gearId = salvageBatch[1],
				}
			end
		end

		-- 6. Auto-Reforge (Active Team equipped gear ONLY: Mythic+ r >= 5 -> Grade S first, then Legendary r == 4 -> Grade A+)
		if Config.Gear.autoReforgeEquipped ~= false then
			-- 6A. Resolve any stuck smithPending roll automatically (take if higher Quality, else keep)
			if type(data.smithPending) == "table" and type(data.smithPending.id) == "string" then
				local pend = data.smithPending
				local pendId = pend.id
				if now >= (GameState.cooldowns.gear[pendId] or 0) then
					local verb = "keep"
					local pObj = gearBag[pendId]
					if type(pObj) == "table" and type(pend.s) == "table" and type(Equip.Quality) == "function" then
						local newPiece = { t = pObj.t, r = pObj.r, l = pObj.l, s = pend.s }
						local okOld, oldQ = pcall(Equip.Quality, pObj)
						local okNew, newQ = pcall(Equip.Quality, newPiece)
						if okOld and okNew and type(oldQ) == "number" and type(newQ) == "number" and newQ > oldQ + 1e-9 then
							verb = "take"
						end
					end
					return {
						kind = "smith_resolve",
						verb = verb,
						gearId = pendId,
					}
				end
			end

			local GEAR_GRADE_RANK: { [string]: number } = { D = 1, C = 2, B = 3, A = 4, S = 5, X = 6 }
			local function gearReachedGrade(gObj: { [string]: any }, targetId: string): (boolean, string)
				local curId = "D"
				local curGradeObj: any = nil
				if type(Equip.Grade) == "function" then
					local okG, gr = pcall(Equip.Grade, gObj)
					if okG and type(gr) == "table" and type(gr.id) == "string" then
						curGradeObj = gr
						curId = gr.id
					end
				end
				if curGradeObj and type(Equip.GradeReached) == "function" and type(Equip.GradeById) == "function" then
					local okT, targetObj = pcall(Equip.GradeById, targetId)
					if okT and targetObj then
						local okR, reached = pcall(Equip.GradeReached, curGradeObj, targetObj)
						if okR and type(reached) == "boolean" then
							return reached, curId
						end
					end
				end
				return (GEAR_GRADE_RANK[curId] or 1) >= (GEAR_GRADE_RANK[targetId] or 5), curId
			end

			local function getReforgeOreCost(gObj: { [string]: any }): number
				if type(Meta.ReforgeCostOf) == "function" then
					local okC, c = pcall(Meta.ReforgeCostOf, gObj)
					if okC and type(c) == "table" and type(c.ore) == "number" then
						return c.ore
					end
				end
				local rar = tonumber(gObj.r) or 1
				if type(Meta.ReforgeOre) == "table" and type(Meta.ReforgeOre[rar]) == "number" then
					return Meta.ReforgeOre[rar]
				end
				return 0
			end

			local ore = tonumber(data.ore) or 0
			local reserveOre = math.max(0, tonumber(Config.Gear.minReserveOre) or 0)
			local mythicTarget = tostring(Config.Gear.reforgeMythicTargetGrade or "S")
			local legendTarget = tostring(Config.Gear.reforgeLegendTargetGrade or "A")

			local anyMythicPending = false
			local bestMythic: { [string]: any }? = nil
			local bestLegend: { [string]: any }? = nil

			for _, charKey in ipairs(team) do
				local charSlots = type(equipMap[charKey]) == "table" and equipMap[charKey] or {}
				for slotIdx = 1, gearSlots do
					local gid = charSlots[slotIdx]
					local gObj = type(gid) == "string" and gearBag[gid] or nil
					if gObj and now >= (GameState.cooldowns.gear[gid] or 0) then
						local rar = tonumber(gObj.r) or 0
						if rar >= 5 then
							local reached, curGrade = gearReachedGrade(gObj, mythicTarget)
							if not reached then
								anyMythicPending = true
								local costOre = getReforgeOreCost(gObj)
								if costOre > 0 and (ore - reserveOre) >= costOre then
									local q = gearQuality(gObj)
									if not bestMythic
										or rar > bestMythic.rarity
										or (rar == bestMythic.rarity and q < bestMythic.quality)
									then
										bestMythic = {
											kind = "autoreforge",
											gearId = gid,
											charKey = charKey,
											rarity = rar,
											curGrade = curGrade,
											targetTier = mythicTarget,
											costOre = costOre,
											quality = q,
										}
									end
								end
							end
						elseif rar == 4 then
							local reached, curGrade = gearReachedGrade(gObj, legendTarget)
							if not reached then
								local costOre = getReforgeOreCost(gObj)
								if costOre > 0 and (ore - reserveOre) >= costOre then
									local q = gearQuality(gObj)
									if not bestLegend or q < bestLegend.quality then
										bestLegend = {
											kind = "autoreforge",
											gearId = gid,
											charKey = charKey,
											rarity = rar,
											curGrade = curGrade,
											targetTier = legendTarget,
											costOre = costOre,
											quality = q,
										}
									end
								end
							end
						end
					end
				end
			end

			if bestMythic then
				return bestMythic
			end
			-- Only reforge Legendary once ALL Mythic+ pieces on the Active Team have reached Grade S
			if not anyMythicPending and bestLegend then
				return bestLegend
			end
		end

		return nil
	end

	local PET_GRADE_RANK: { [string]: number } = {
		D = 1,
		C = 2,
		B = 3,
		A = 4,
		S = 5,
	}

	local function getPetGradeId(pObj: { [string]: any }): string
		if type(Pets.Grade) == "function" and type(pObj) == "table" and type(pObj.k) == "string" then
			local okG, g = pcall(Pets.Grade, pObj.k, pObj.s)
			if okG and type(g) == "table" and type(g.id) == "string" then
				return g.id
			end
		end
		return "D"
	end

	local function getPetGradeRank(gradeId: string): number
		return PET_GRADE_RANK[gradeId] or 1
	end

	local function getPetQuality(pObj: { [string]: any }): number
		if type(Pets.Quality) == "function" and type(pObj) == "table" and type(pObj.k) == "string" then
			local okQ, q = pcall(Pets.Quality, pObj.k, pObj.s)
			if okQ and type(q) == "number" then
				return q
			end
		end
		return 0
	end

	local function scorePet(pObj: { [string]: any }): number
		if type(pObj) ~= "table" or type(pObj.k) ~= "string" then
			return -1
		end
		local tierMap = type(Config.Pet.tierScore) == "table" and Config.Pet.tierScore or {}
		local tScore = tonumber(tierMap[pObj.k]) or 0
		local def = Pets.Defs and Pets.Defs[pObj.k]
		local rar = (def and tonumber(def.r)) or 1
		local st = tonumber(pObj.st) or 0
		local shinyBonus = (pObj.sh ~= nil) and 15000 or 0
		local gradeBonus = (getPetGradeId(pObj) == "S") and 8000 or 0
		local qual = getPetQuality(pObj)
		return tScore + rar * 25000 + shinyBonus + gradeBonus + st * 2000 + qual * 500
	end

	local function findBestPetAction(data: { [string]: any }): { [string]: any }?
		if not Config.Pet.enabled then
			return nil
		end

		local now = os.clock()
		local petBag = type(data.petBag) == "table" and data.petBag or {}
		local equippedId = type(data.petId) == "string" and data.petId or ""
		local maxStars = tonumber(Pets.MaxStars) or 5

		-- Group all pets in bag by species key (pObj.k)
		type PetEntry = {
			id: string,
			obj: { [string]: any },
			grade: string,
			gradeRank: number,
			isS: boolean,
			shiny: boolean,
			st: number,
			q: number,
		}
		local bySpecies: { [string]: { PetEntry } } = {}
		for pid, pObj in pairs(petBag) do
			if type(pObj) == "table" and type(pObj.k) == "string" then
				local list = bySpecies[pObj.k]
				if not list then
					list = {}
					bySpecies[pObj.k] = list
				end
				local gradeId = getPetGradeId(pObj)
				table.insert(list, {
					id = pid,
					obj = pObj,
					grade = gradeId,
					gradeRank = getPetGradeRank(gradeId),
					isS = gradeId == "S",
					shiny = pObj.sh ~= nil,
					st = tonumber(pObj.st) or 0,
					q = getPetQuality(pObj),
				})
			end
		end

		-- Sort each species: Grade (S > A > B > C > D) -> Shiny -> Quality -> Stars (highest first)
		local bestS5IdBySpecies: { [string]: string } = {}
		for sp, list in pairs(bySpecies) do
			table.sort(list, function(a, b)
				if a.gradeRank ~= b.gradeRank then
					return a.gradeRank > b.gradeRank
				end
				if a.shiny ~= b.shiny then
					return a.shiny
				end
				if a.q ~= b.q then
					return a.q > b.q
				end
				if a.st ~= b.st then
					return a.st > b.st
				end
				return a.id < b.id
			end)
			for _, entry in ipairs(list) do
				if entry.isS and entry.st >= maxStars then
					bestS5IdBySpecies[sp] = entry.id
					break
				end
			end
		end

		-- 1. Auto-Lock any Grade S 5-star pet so it can never be sold or fused away
		if Config.Pet.autoLockS5 then
			for _, s5Id in pairs(bestS5IdBySpecies) do
				local pObj = petBag[s5Id]
				if pObj and pObj.lk ~= true and now >= (GameState.cooldowns.pet[s5Id] or 0) then
					return { kind = "lock", petId = s5Id }
				end
			end
		end

		-- 2. Auto-Sell duplicate copies of any species that ALREADY has a Grade S 5-star copy (frees room before hatching)
		if Config.Pet.autoSellDupesAfterS5 then
			local sellBatch: { string } = {}
			for sp, s5Id in pairs(bestS5IdBySpecies) do
				local list = bySpecies[sp]
				if list then
					for _, entry in ipairs(list) do
						if #sellBatch >= 25 then
							break
						end
						if entry.id ~= s5Id
							and entry.id ~= equippedId
							and entry.obj.lk ~= true
							and now >= (GameState.cooldowns.pet[entry.id] or 0)
						then
							table.insert(sellBatch, entry.id)
						end
					end
				end
			end
			if #sellBatch > 0 then
				return { kind = "sellmany", petIds = sellBatch, petId = sellBatch[1] }
			end
		end

		-- 3. Auto-Hatch all eggs in bag ("winter_egg" first, then "beast" eggs, then "egg" Pet Eggs) if storage has room
		if Config.Pet.autoHatch and type(Pets.Eggs) == "function" and type(Pets.Room) == "function" then
			local okRoom, room = pcall(Pets.Room, data)
			local freeSlots = (okRoom and tonumber(room)) or 0
			if freeSlots > 0 then
				local hatchCap = tonumber(Pets.HatchMany) or 10
				local eggOrder = (Config.Pixelmas and Config.Pixelmas.enabled and Config.Pixelmas.autoHatchWinterEgg ~= false)
					and { "winter_egg", "beast", "egg" }
					or { "beast", "egg" }
				for _, eggKind in ipairs(eggOrder) do
					if now >= (GameState.cooldowns.pet["hatch_" .. eggKind] or 0) then
						local cnt = 0
						if eggKind == "winter_egg" then
							cnt = tonumber(data.winterEggs) or 0
							if cnt <= 0 then
								local okE, eggCount = pcall(Pets.Eggs, data, eggKind)
								cnt = (okE and tonumber(eggCount)) or 0
							end
						else
							local okE, eggCount = pcall(Pets.Eggs, data, eggKind)
							cnt = (okE and tonumber(eggCount)) or 0
						end
						if cnt > 0 then
							local toOpen = math.clamp(math.min(cnt, freeSlots), 1, hatchCap)
							return {
								kind = "hatch",
								eggKind = eggKind,
								count = toOpen,
								haveCount = cnt,
								petId = "hatch_" .. eggKind,
							}
						end
					end
				end
			end
		end

		local protectShiny = Config.Pet.protectShinyFromFuse ~= false

		-- 4A. Star-Transfer Fuse: move stars from a lower-grade (or same-grade non-Shiny) starred copy into a better copy
		-- Runs before normal auto-fuse so starred pets are transferred first instead of wasting 0-star fodder.
		-- If the starred fodder is currently equipped, swap-equip the better target first and fuse on the next tick.
		if Config.Pet.autoFuse and Config.Pet.autoTransferStars ~= false then
			for sp, list in pairs(bySpecies) do
				if #list > 1 then
					for ti = 1, #list - 1 do
						local target = list[ti]
						if target.st < maxStars and now >= (GameState.cooldowns.pet[target.id] or 0) then
							local bestFodder: PetEntry? = nil
							for fi = ti + 1, #list do
								local fodder = list[fi]
								local isHigherGrade = target.gradeRank > fodder.gradeRank
								local isSameGradeShinyUpgrade = (target.gradeRank == fodder.gradeRank)
									and target.shiny
									and not fodder.shiny
								if (isHigherGrade or isSameGradeShinyUpgrade)
									and fodder.st > 0
									and fodder.obj.lk ~= true
									and (not protectShiny or not fodder.shiny)
									and now >= (GameState.cooldowns.pet[fodder.id] or 0)
								then
									if not bestFodder
										or fodder.st > bestFodder.st
										or (fodder.st == bestFodder.st and fodder.gradeRank < bestFodder.gradeRank)
										or (fodder.st == bestFodder.st and fodder.gradeRank == bestFodder.gradeRank and fodder.q < bestFodder.q)
									then
										bestFodder = fodder
									end
								end
							end
							if bestFodder then
								if bestFodder.id == equippedId then
									return {
										kind = "equip",
										petId = target.id,
										species = sp,
										swapForFuse = true,
										targetGrade = target.grade,
										fodderGrade = bestFodder.grade,
										fodderStars = bestFodder.st,
									}
								end
								return {
									kind = "fuse",
									targetId = target.id,
									fodderId = bestFodder.id,
									species = sp,
									stars = target.st,
									fodderStars = bestFodder.st,
									targetGrade = target.grade,
									fodderGrade = bestFodder.grade,
									isStarTransfer = true,
									petId = target.id,
								}
							end
						end
					end
				end
			end
		end

		-- 4B. Auto-Fuse duplicates to +5 Stars (always fuses weakest unlocked/unequipped non-Shiny copy into the best copy of that species)
		if Config.Pet.autoFuse then
			for sp, list in pairs(bySpecies) do
				if not bestS5IdBySpecies[sp] and #list > 1 then
					local target = list[1]
					if target.st < maxStars and now >= (GameState.cooldowns.pet[target.id] or 0) then
						-- Pick weakest eligible fodder from the back of the sorted list
						for i = #list, 2, -1 do
							local fodder = list[i]
							if fodder.id ~= equippedId
								and fodder.obj.lk ~= true
								and (not protectShiny or not fodder.shiny)
								and now >= (GameState.cooldowns.pet[fodder.id] or 0)
							then
								return {
									kind = "fuse",
									targetId = target.id,
									fodderId = fodder.id,
									species = sp,
									stars = target.st,
									petId = target.id,
								}
							end
						end
					end
				end
			end
		end

		-- 5. Auto-Equip best pet according to ProGameGuides Pets Tier List + stars/shiny/quality
		if Config.Pet.autoEquipBest then
			local bestId: string? = nil
			local bestScore = -1
			for pid, pObj in pairs(petBag) do
				if now >= (GameState.cooldowns.pet[pid] or 0) then
					local sc = scorePet(pObj)
					if sc > bestScore then
						bestScore = sc
						bestId = pid
					end
				end
			end
			if bestId and bestId ~= equippedId then
				return {
					kind = "equip",
					petId = bestId,
					species = petBag[bestId] and petBag[bestId].k or "pet",
				}
			end
		end

		return nil
	end

	local function findBestCrestTarget(data: { [string]: any }, team: { string }): string?
		if not Config.Crest.enabled or #team == 0 then
			return nil
		end
		local tokens = tonumber(data.crestTokens) or 0
		local cost = tonumber(Crests.RollCost) or 1
		if tokens < cost then
			return nil
		end

		local now = os.clock()
		local crestsMap = type(data.crests) == "table" and data.crests or {}
		local sTierSet = type(Config.Roll.wantedUnits) == "table" and Config.Roll.wantedUnits or {}
		for _, charKey in ipairs(team) do
			local def = Defs.Chars and Defs.Chars[charKey]
			local isSTier = (sTierSet[charKey] == true) or (def ~= nil and (def.divine == true or def.secret == true))
			if (not Config.Crest.onlySTierUnits or isSTier) and now >= (GameState.cooldowns.crest[charKey] or 0) then
				local curCrestId = crestsMap[charKey]
				local curRarity = 0
				if type(curCrestId) == "string" and Crests.Defs and Crests.Defs[curCrestId] then
					curRarity = tonumber(Crests.Defs[curCrestId].r) or 0
				end
				if curRarity < Config.Crest.minRarity then
					return charKey
				end
			end
		end

		return nil
	end

	local function findNextStoryStage(data: { [string]: any }): (number?, number?)
		if not Config.Story.enabled then
			return nil, nil
		end

		local maxDiff = math.min(Config.Story.maxDiff, #(Story.Diffs or { 1 }))

		-- 1. Prefer the game's official Story.Continue(data) -> (diffId, stageId) on the highest unlocked difficulty
		if type(Story.Continue) == "function" then
			local okC, cDiff, cStage = pcall(Story.Continue, data)
			if okC and type(cDiff) == "number" and type(cStage) == "number" and cDiff >= 1 and cDiff <= maxDiff and cStage > 0 then
				return cStage, cDiff
			end
		end

		-- 2. Fallback: iterate from HIGHEST unlocked difficulty DOWN to 1 (so Normal 9-5 never shadows Hard/Nightmare/Abyss)
		local bestStage: number? = nil
		local bestDiff: number? = nil

		for diffId = maxDiff, 1, -1 do
			local okDiff, diffOpen = pcall(Story.DiffUnlocked, data, diffId)
			if okDiff and diffOpen then
				local okProg, prog = pcall(Story.Prog, data, diffId)
				if okProg and type(prog) == "table" then
					local okNext, nextSt = pcall(Story.Next, prog)
					if okNext and type(nextSt) == "number" and nextSt > 0 then
						return nextSt, diffId
					end
					-- If all cleared on this diff, keep highest cleared stage as farm fallback
					local total = tonumber(Story.Count) or 65
					for st = total, 1, -1 do
						if (prog[st] or 0) > 0 then
							bestStage = st
							bestDiff = diffId
							break
						end
					end
				end
			end
		end

		return bestStage or 1, bestDiff or 1
	end

	--------------------------------------------------------------------------------
	-- 7. Minimal Kaitun Overlay HUD
	--------------------------------------------------------------------------------
	local HUD = {
		gui = nil :: ScreenGui?,
		rootFrame = nil :: Frame?,
		showBtn = nil :: TextButton?,
		labels = {} :: { [string]: TextLabel },
		lastText = {} :: { [string]: string },
		lastImg = {} :: { [string]: string },
		bars = {} :: { [string]: Frame },
		statusDot = nil :: Frame?,
		statusStroke = nil :: UIStroke?,
		heroCards = {} :: { [number]: { img: ImageLabel, name: TextLabel, lvl: TextLabel, badge: TextLabel, badgeFrame: Frame, stroke: UIStroke } },
		petCards = {} :: { [number]: { img: ImageLabel, name: TextLabel, meta: TextLabel, status: TextLabel } },
		avatarImg = nil :: ImageLabel?,
		wingLeftImg = nil :: ImageLabel?,
		wingRightImg = nil :: ImageLabel?,
		lastRenderAt = 0,
		pauseBtn = nil :: TextButton?,
		logBtn = nil :: TextButton?,
		logPanel = nil :: Frame?,
		logScroll = nil :: ScrollingFrame?,
		logLabels = {} :: { TextLabel },
		logOpen = false,
		lastActionLog = "",
		hidden = false,
	}

	local function setLabelText(key: string, value: string)
		if HUD.lastText[key] == value then
			return
		end
		HUD.lastText[key] = value
		local lbl = HUD.labels[key]
		if lbl then
			lbl.Text = value
		end
	end

	local function formatComma(n: number): string
		local rounded = math.floor(n + 0.5)
		local s = tostring(rounded)
		local formatted = s
		while true do
			local nextStr, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1,%2")
			formatted = nextStr
			if k == 0 then
				break
			end
		end
		return formatted
	end

	local function applyHeroSprite(img: ImageLabel?, cacheKey: string, charKey: string?, isEvo: boolean)
		if not img then
			return
		end
		if Config.HUD.lite then
			img.Image = ""
			img.Visible = false
			return
		end
		local tag = (charKey or "") .. ":" .. (isEvo and "1" or "0")
		if HUD.lastImg[cacheKey] == tag then
			return
		end
		HUD.lastImg[cacheKey] = tag

		if not charKey or charKey == "" or not GameAssets or type(Defs.Form) ~= "function" then
			img.Image = ""
			img.Visible = false
			return
		end

		local okForm, form = pcall(Defs.Form, charKey, isEvo == true)
		if not okForm or type(form) ~= "table" or type(form.img) ~= "string" then
			img.Image = ""
			img.Visible = false
			return
		end

		local okId, assetId = pcall(GameAssets.Id, form.img)
		if not okId or type(assetId) ~= "string" or assetId == "" then
			img.Image = ""
			img.Visible = false
			return
		end

		img.Image = assetId
		img.ScaleType = Enum.ScaleType.Fit
		img.ResampleMode = Enum.ResamplerMode.Pixelated
		local okSp, sp = pcall(GameAssets.Sprite, form.img)
		if okSp and type(sp) == "table" and tonumber(sp.iw) and tonumber(sp.ih) then
			img.ImageRectOffset = Vector2.new(0, 0)
			img.ImageRectSize = Vector2.new(tonumber(sp.iw) :: number, tonumber(sp.ih) :: number)
		else
			img.ImageRectOffset = Vector2.new(0, 0)
			img.ImageRectSize = Vector2.new(0, 0)
		end
		img.Visible = true
	end

	local function applyPetSprite(img: ImageLabel?, cacheKey: string, petObj: { [string]: any }?)
		if not img then
			return
		end
		if Config.HUD.lite then
			img.Image = ""
			img.Visible = false
			return
		end
		local pKey = (type(petObj) == "table" and type(petObj.k) == "string") and petObj.k or ""
		local pSh = (type(petObj) == "table" and tonumber(petObj.sh)) or 0
		local tag = pKey .. ":" .. tostring(pSh)
		if HUD.lastImg[cacheKey] == tag then
			return
		end
		HUD.lastImg[cacheKey] = tag

		if pKey == "" or not GameAssets or type(Pets.Art) ~= "function" then
			img.Image = ""
			img.Visible = false
			return
		end

		local okForm, pForm = pcall(function()
			return type(Pets.FormOfSh) == "function" and Pets.FormOfSh(pKey, pSh) or nil
		end)
		local okArt, artKey = pcall(Pets.Art, pKey, okForm and pForm or nil)
		if not okArt or type(artKey) ~= "string" or artKey == "" then
			img.Image = ""
			img.Visible = false
			return
		end
		local okId, assetId = pcall(GameAssets.Id, artKey)
		if (not okId or type(assetId) ~= "string" or assetId == "") and pSh ~= 0 then
			local okArtFb, artFb = pcall(Pets.Art, pKey, false)
			if okArtFb and type(artFb) == "string" and artFb ~= "" then
				artKey = artFb
				okId, assetId = pcall(GameAssets.Id, artKey)
			end
		end
		if not okId or type(assetId) ~= "string" or assetId == "" then
			img.Image = ""
			img.Visible = false
			return
		end

		img.Image = assetId
		img.ScaleType = Enum.ScaleType.Fit
		img.ResampleMode = Enum.ResamplerMode.Pixelated
		local okSp, sp = pcall(GameAssets.Sprite, artKey)
		if okSp and type(sp) == "table" and tonumber(sp.iw) and tonumber(sp.ih) then
			img.ImageRectOffset = Vector2.new(0, 0)
			img.ImageRectSize = Vector2.new(tonumber(sp.iw) :: number, tonumber(sp.ih) :: number)
		else
			img.ImageRectOffset = Vector2.new(0, 0)
			img.ImageRectSize = Vector2.new(0, 0)
		end
		img.Visible = true
	end

	local function makeGameIcon(iconName: string, parent: Instance, sizePx: number, pos: UDim2, zIndex: number, fallbackText: string, fallbackColor: Color3)
		if Config.HUD.lite then
			local lbl = Instance.new("TextLabel")
			lbl.Name = "IconLite_" .. iconName
			lbl.BackgroundTransparency = 1
			lbl.Size = UDim2.fromOffset(sizePx, sizePx)
			lbl.Position = pos
			lbl.AnchorPoint = Vector2.new(0, 0.5)
			lbl.Font = Enum.Font.GothamBlack
			lbl.TextSize = math.max(10, math.floor(sizePx * 0.5))
			lbl.TextColor3 = fallbackColor
			lbl.Text = fallbackText
			lbl.ZIndex = zIndex
			lbl.Parent = parent
			return lbl
		end
		-- Try standalone asset first (e.g. crest_token, begg_0)
		if GameAssets and type(GameAssets.Id) == "function" then
			local okId, assetId = pcall(GameAssets.Id, iconName)
			if okId and type(assetId) == "string" and assetId ~= "" then
				local img = Instance.new("ImageLabel")
				img.Name = "Icon_" .. iconName
				img.BackgroundTransparency = 1
				img.Size = UDim2.fromOffset(sizePx, sizePx)
				img.Position = pos
				img.AnchorPoint = Vector2.new(0, 0.5)
				img.Image = assetId
				img.ScaleType = Enum.ScaleType.Fit
				img.ResampleMode = Enum.ResamplerMode.Pixelated
				img.ZIndex = zIndex
				img.Parent = parent
				return img
			end
		end
		-- Try UIKit atlas icon (e.g. i_gem, h_ore, i_gear, i_bag)
		if GameUIKit and type(GameUIKit.icon) == "function" then
			local okIcon, inst = pcall(GameUIKit.icon, iconName, parent, sizePx, pos, zIndex, Color3.fromRGB(255, 255, 255), Vector2.new(0, 0.5))
			if okIcon and inst then
				return inst
			end
		end
		-- Fallback crisp text badge
		local lbl = Instance.new("TextLabel")
		lbl.Name = "IconFallback_" .. iconName
		lbl.BackgroundTransparency = 1
		lbl.Size = UDim2.fromOffset(sizePx, sizePx)
		lbl.Position = pos
		lbl.AnchorPoint = Vector2.new(0, 0.5)
		lbl.Font = Enum.Font.GothamBlack
		lbl.TextSize = math.max(12, math.floor(sizePx * 0.65))
		lbl.TextColor3 = fallbackColor
		lbl.Text = fallbackText
		lbl.ZIndex = zIndex
		lbl.Parent = parent
		return lbl
	end

	local function mountGui(gui: ScreenGui): boolean
		local candidates: { Instance } = {}
		if type(gethui) == "function" then
			local ok, hui = pcall(gethui)
			if ok and typeof(hui) == "Instance" then
				table.insert(candidates, hui)
			end
		end
		if CoreGui then
			table.insert(candidates, CoreGui)
		end
		local pg = LocalPlayer and (LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 10))
		if pg then
			table.insert(candidates, pg)
		end
		for _, parent in ipairs(candidates) do
			local ok = pcall(function()
				gui.Parent = parent
			end)
			if ok and gui.Parent == parent then
				return true
			end
		end
		warn("[APL_Kaitun] Could not mount HUD to gethui, CoreGui, or PlayerGui.")
		return false
	end

	local function stylePanel(frame: Frame, bg: Color3, border: Color3, radius: number, thickness: number): UIStroke
		frame.BackgroundColor3 = bg
		frame.BorderSizePixel = 0
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, radius)
		c.Parent = frame
		local s = Instance.new("UIStroke")
		s.Color = border
		s.Thickness = thickness
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		s.Parent = frame
		return s
	end

	function HUD.Build(maid: any, onTogglePause: () -> boolean, onStop: () -> ())
		if not Config.HUD.enabled then
			return
		end

		local gui = Instance.new("ScreenGui")
		gui.Name = "APL_Kaitun_HUD"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.DisplayOrder = 999

		-- Full-Screen Neon-Purple Dashboard Root
		local root = Instance.new("Frame")
		root.Name = "DashboardRoot"
		root.Size = UDim2.fromScale(1, 1)
		root.BackgroundColor3 = Color3.fromRGB(13, 7, 30)
		root.BorderSizePixel = 0
		root.ZIndex = 1
		root.Parent = gui
		HUD.rootFrame = root
		HUD.hidden = false

		local rootGrad = Instance.new("UIGradient")
		rootGrad.Rotation = 135
		rootGrad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(14, 7, 34)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(27, 13, 62)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(10, 6, 26)),
		})
		rootGrad.Parent = root

		-- Subtle pixel-art map backdrop from game assets
		if not Config.HUD.lite and GameAssets and type(GameAssets.Id) == "function" then
			local okBg, bgId = pcall(GameAssets.Id, "map_void")
			if okBg and type(bgId) == "string" and bgId ~= "" then
				local bgImg = Instance.new("ImageLabel")
				bgImg.Name = "BackdropArt"
				bgImg.Size = UDim2.fromScale(1, 1)
				bgImg.BackgroundTransparency = 1
				bgImg.Image = bgId
				bgImg.ImageTransparency = 0.72
				bgImg.ScaleType = Enum.ScaleType.Crop
				bgImg.ResampleMode = Enum.ResamplerMode.Pixelated
				bgImg.ZIndex = 2
				bgImg.Parent = root
			end
		end

		-- Decorative Left & Right Wing Hero Sprites (mirrors mockup side characters)
		local wingLeft = Instance.new("ImageLabel")
		wingLeft.Name = "WingLeftHero"
		wingLeft.Size = UDim2.new(0.20, 0, 0.44, 0)
		wingLeft.Position = UDim2.new(0.01, 0, 0.54, 0)
		wingLeft.BackgroundTransparency = 1
		wingLeft.ImageTransparency = 0.12
		wingLeft.ScaleType = Enum.ScaleType.Fit
		wingLeft.ResampleMode = Enum.ResamplerMode.Pixelated
		wingLeft.ZIndex = 3
		wingLeft.Parent = root
		HUD.wingLeftImg = wingLeft

		local wingRight = Instance.new("ImageLabel")
		wingRight.Name = "WingRightHero"
		wingRight.Size = UDim2.new(0.20, 0, 0.44, 0)
		wingRight.Position = UDim2.new(0.79, 0, 0.54, 0)
		wingRight.BackgroundTransparency = 1
		wingRight.ImageTransparency = 0.12
		wingRight.ScaleType = Enum.ScaleType.Fit
		wingRight.ResampleMode = Enum.ResamplerMode.Pixelated
		wingRight.ZIndex = 3
		wingRight.Parent = root
		HUD.wingRightImg = wingRight

		-- Top-Right Controls (LOG | PAUSE | - Hide UI | X)
		local ctrlBar = Instance.new("Frame")
		ctrlBar.Name = "TopRightControls"
		ctrlBar.Size = UDim2.fromOffset(274, 30)
		ctrlBar.Position = UDim2.new(1, -18, 0, 14)
		ctrlBar.AnchorPoint = Vector2.new(1, 0)
		ctrlBar.BackgroundTransparency = 1
		ctrlBar.ZIndex = 30
		ctrlBar.Parent = root

		local ctrlList = Instance.new("UIListLayout")
		ctrlList.FillDirection = Enum.FillDirection.Horizontal
		ctrlList.HorizontalAlignment = Enum.HorizontalAlignment.Right
		ctrlList.VerticalAlignment = Enum.VerticalAlignment.Center
		ctrlList.Padding = UDim.new(0, 6)
		ctrlList.Parent = ctrlBar

		local function makeTopBtn(text: string, w: number, bg: Color3, border: Color3): TextButton
			local b = Instance.new("TextButton")
			b.Size = UDim2.fromOffset(w, 28)
			b.BackgroundColor3 = bg
			b.Font = Enum.Font.GothamBold
			b.TextSize = 11
			b.TextColor3 = Color3.fromRGB(240, 244, 255)
			b.Text = text
			b.AutoButtonColor = true
			b.ZIndex = 31
			local c = Instance.new("UICorner")
			c.CornerRadius = UDim.new(0, 8)
			c.Parent = b
			local s = Instance.new("UIStroke")
			s.Color = border
			s.Thickness = 1.3
			s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			s.Parent = b
			b.Parent = ctrlBar
			return b
		end

		local logBtn = makeTopBtn("LOG", 52, Color3.fromRGB(26, 22, 68), Color3.fromRGB(96, 210, 255))
		local pauseBtn = makeTopBtn("PAUSE", 62, Color3.fromRGB(36, 56, 130), Color3.fromRGB(95, 145, 255))
		local hideBtn = makeTopBtn("- Hide UI", 86, Color3.fromRGB(24, 15, 54), Color3.fromRGB(130, 85, 255))
		local closeBtn = makeTopBtn("X", 28, Color3.fromRGB(135, 30, 48), Color3.fromRGB(240, 85, 110))
		HUD.pauseBtn = pauseBtn
		HUD.logBtn = logBtn

		-- Floating "+ Show UI" pill when dashboard is hidden
		local showBtn = Instance.new("TextButton")
		showBtn.Name = "ShowUIPill"
		showBtn.Size = UDim2.fromOffset(146, 32)
		showBtn.Position = UDim2.new(1, -18, 0, 14)
		showBtn.AnchorPoint = Vector2.new(1, 0)
		showBtn.BackgroundColor3 = Color3.fromRGB(22, 13, 50)
		showBtn.Font = Enum.Font.GothamBold
		showBtn.TextSize = 12
		showBtn.TextColor3 = Color3.fromRGB(240, 244, 255)
		showBtn.Text = "+ Show UI  •  Online"
		showBtn.AutoButtonColor = true
		showBtn.Visible = false
		showBtn.ZIndex = 40
		local showCorner = Instance.new("UICorner")
		showCorner.CornerRadius = UDim.new(0, 10)
		showCorner.Parent = showBtn
		local showStroke = Instance.new("UIStroke")
		showStroke.Color = Color3.fromRGB(145, 92, 255)
		showStroke.Thickness = 1.6
		showStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		showStroke.Parent = showBtn
		showBtn.Parent = gui
		HUD.showBtn = showBtn

		maid:Give(pauseBtn.MouseButton1Click:Connect(function()
			local isPaused = onTogglePause()
			pauseBtn.Text = isPaused and "PLAY" or "PAUSE"
			pauseBtn.BackgroundColor3 = isPaused and Color3.fromRGB(32, 130, 78) or Color3.fromRGB(36, 56, 130)
		end))

		maid:Give(hideBtn.MouseButton1Click:Connect(function()
			HUD.hidden = true
			root.Visible = false
			showBtn.Visible = true
		end))

		maid:Give(showBtn.MouseButton1Click:Connect(function()
			HUD.hidden = false
			root.Visible = true
			showBtn.Visible = false
		end))

		maid:Give(closeBtn.MouseButton1Click:Connect(function()
			onStop()
		end))

		-- Centered Dashboard Content Shell (760 x 568 base, auto-scaled to viewport)
		local shell = Instance.new("Frame")
		shell.Name = "DashboardShell"
		shell.Size = UDim2.fromOffset(760, 568)
		shell.Position = UDim2.fromScale(0.5, 0.5)
		shell.AnchorPoint = Vector2.new(0.5, 0.5)
		shell.BackgroundTransparency = 1
		shell.ZIndex = 10
		shell.Parent = root

		local uiScale = Instance.new("UIScale")
		uiScale.Scale = 1
		uiScale.Parent = shell

		local function updateScale()
			local vp = gui.AbsoluteSize
			if vp.X <= 0 or vp.Y <= 0 then
				return
			end
			local sx = (vp.X - 36) / 760
			local sy = (vp.Y - 36) / 568
			uiScale.Scale = math.clamp(math.min(sx, sy), 0.55, 1.22)
		end
		updateScale()
		maid:Give(gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateScale))

		local shellLayout = Instance.new("UIListLayout")
		shellLayout.FillDirection = Enum.FillDirection.Vertical
		shellLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		shellLayout.VerticalAlignment = Enum.VerticalAlignment.Center
		shellLayout.Padding = UDim.new(0, 8)
		shellLayout.SortOrder = Enum.SortOrder.LayoutOrder
		shellLayout.Parent = shell

		----------------------------------------------------------------------------
		-- ROW 0: Top Banner (Logo Left + Player Profile Card Right)
		----------------------------------------------------------------------------
		local topRow = Instance.new("Frame")
		topRow.Name = "TopRow"
		topRow.LayoutOrder = 1
		topRow.Size = UDim2.new(1, 0, 0, 82)
		topRow.BackgroundTransparency = 1
		topRow.ZIndex = 11
		topRow.Parent = shell

		-- Logo Block (Left)
		local logoBox = Instance.new("Frame")
		logoBox.Size = UDim2.new(0.42, -8, 1, 0)
		logoBox.Position = UDim2.fromOffset(0, 0)
		logoBox.BackgroundTransparency = 1
		logoBox.ZIndex = 12
		logoBox.Parent = topRow

		local logoTop = Instance.new("TextLabel")
		logoTop.Size = UDim2.new(1, 0, 0, 34)
		logoTop.Position = UDim2.fromOffset(4, 6)
		logoTop.BackgroundTransparency = 1
		logoTop.Font = Enum.Font.GothamBlack
		logoTop.TextSize = 30
		logoTop.TextColor3 = Color3.fromRGB(110, 238, 255)
		logoTop.TextStrokeColor3 = Color3.fromRGB(58, 20, 128)
		logoTop.TextStrokeTransparency = 0.1
		logoTop.TextXAlignment = Enum.TextXAlignment.Left
		logoTop.Text = "ANIME"
		logoTop.ZIndex = 13
		logoTop.Parent = logoBox

		local logoBot = Instance.new("TextLabel")
		logoBot.Size = UDim2.new(1, 0, 0, 34)
		logoBot.Position = UDim2.fromOffset(4, 36)
		logoBot.BackgroundTransparency = 1
		logoBot.Font = Enum.Font.GothamBlack
		logoBot.TextSize = 27
		logoBot.TextColor3 = Color3.fromRGB(246, 240, 255)
		logoBot.TextStrokeColor3 = Color3.fromRGB(115, 42, 225)
		logoBot.TextStrokeTransparency = 0.05
		logoBot.TextXAlignment = Enum.TextXAlignment.Left
		logoBot.Text = "PIXEL LEGENDS"
		logoBot.ZIndex = 13
		logoBot.Parent = logoBox

		-- Player Profile Card (Right)
		local profileCard = Instance.new("Frame")
		profileCard.Name = "ProfileCard"
		profileCard.Size = UDim2.new(0.58, 0, 1, 0)
		profileCard.Position = UDim2.new(0.42, 0, 0, 0)
		profileCard.ZIndex = 12
		stylePanel(profileCard, Color3.fromRGB(20, 11, 46), Color3.fromRGB(132, 74, 255), 10, 1.8)
		profileCard.Parent = topRow

		local avatarBox = Instance.new("Frame")
		avatarBox.Size = UDim2.fromOffset(64, 64)
		avatarBox.Position = UDim2.fromOffset(10, 9)
		avatarBox.ZIndex = 13
		stylePanel(avatarBox, Color3.fromRGB(32, 16, 72), Color3.fromRGB(162, 108, 255), 8, 1.5)
		avatarBox.Parent = profileCard

		local avatarImg = Instance.new("ImageLabel")
		avatarImg.Size = UDim2.new(1, -6, 1, -6)
		avatarImg.Position = UDim2.fromOffset(3, 3)
		avatarImg.BackgroundTransparency = 1
		avatarImg.ScaleType = Enum.ScaleType.Fit
		avatarImg.ResampleMode = Enum.ResamplerMode.Pixelated
		avatarImg.ZIndex = 14
		avatarImg.Parent = avatarBox
		HUD.avatarImg = avatarImg

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Size = UDim2.new(1, -92, 0, 20)
		nameLbl.Position = UDim2.fromOffset(84, 7)
		nameLbl.BackgroundTransparency = 1
		nameLbl.Font = Enum.Font.GothamBlack
		nameLbl.TextSize = 15
		nameLbl.TextColor3 = Color3.fromRGB(255, 255, 255)
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
		nameLbl.Text = (LocalPlayer and (LocalPlayer.DisplayName or LocalPlayer.Name)) or "Player"
		nameLbl.ZIndex = 14
		nameLbl.Parent = profileCard
		HUD.labels.playerName = nameLbl

		local lvlLbl = Instance.new("TextLabel")
		lvlLbl.Size = UDim2.new(1, -92, 0, 16)
		lvlLbl.Position = UDim2.fromOffset(84, 27)
		lvlLbl.BackgroundTransparency = 1
		lvlLbl.Font = Enum.Font.GothamBold
		lvlLbl.TextSize = 12
		lvlLbl.TextColor3 = Color3.fromRGB(255, 214, 74)
		lvlLbl.TextXAlignment = Enum.TextXAlignment.Left
		lvlLbl.Text = "Level : 1"
		lvlLbl.ZIndex = 14
		lvlLbl.Parent = profileCard
		HUD.labels.playerLevel = lvlLbl

		local stageLbl = Instance.new("TextLabel")
		stageLbl.Size = UDim2.new(1, -92, 0, 16)
		stageLbl.Position = UDim2.fromOffset(84, 43)
		stageLbl.BackgroundTransparency = 1
		stageLbl.Font = Enum.Font.GothamBold
		stageLbl.TextSize = 12
		stageLbl.TextColor3 = Color3.fromRGB(92, 232, 255)
		stageLbl.TextXAlignment = Enum.TextXAlignment.Left
		stageLbl.TextTruncate = Enum.TextTruncate.AtEnd
		stageLbl.Text = "Story Stage : -"
		stageLbl.ZIndex = 14
		stageLbl.Parent = profileCard
		HUD.labels.storyStage = stageLbl

		local expTrack = Instance.new("Frame")
		expTrack.Size = UDim2.new(1, -158, 0, 10)
		expTrack.Position = UDim2.fromOffset(84, 64)
		expTrack.ZIndex = 13
		stylePanel(expTrack, Color3.fromRGB(34, 18, 70), Color3.fromRGB(95, 58, 175), 5, 1)
		expTrack.Parent = profileCard

		local expFill = Instance.new("Frame")
		expFill.Size = UDim2.fromScale(0, 1)
		expFill.BackgroundColor3 = Color3.fromRGB(165, 92, 255)
		expFill.BorderSizePixel = 0
		expFill.ZIndex = 14
		local expCorner = Instance.new("UICorner")
		expCorner.CornerRadius = UDim.new(0, 5)
		expCorner.Parent = expFill
		local expGrad = Instance.new("UIGradient")
		expGrad.Color = ColorSequence.new(Color3.fromRGB(130, 70, 255), Color3.fromRGB(70, 220, 255))
		expGrad.Parent = expFill
		expFill.Parent = expTrack
		HUD.bars.exp = expFill

		local expLbl = Instance.new("TextLabel")
		expLbl.Size = UDim2.fromOffset(64, 14)
		expLbl.Position = UDim2.new(1, -68, 0, 62)
		expLbl.BackgroundTransparency = 1
		expLbl.Font = Enum.Font.GothamBold
		expLbl.TextSize = 11
		expLbl.TextColor3 = Color3.fromRGB(220, 212, 255)
		expLbl.TextXAlignment = Enum.TextXAlignment.Right
		expLbl.Text = "EXP 0%"
		expLbl.ZIndex = 14
		expLbl.Parent = profileCard
		HUD.labels.expPct = expLbl

		----------------------------------------------------------------------------
		-- ROW 1: Currency Strip (Gems | Ore | Crest Tokens)
		----------------------------------------------------------------------------
		local curRow = Instance.new("Frame")
		curRow.Name = "CurrencyRow"
		curRow.LayoutOrder = 2
		curRow.Size = UDim2.new(1, 0, 0, 54)
		curRow.BackgroundTransparency = 1
		curRow.ZIndex = 11
		curRow.Parent = shell

		local curLayout = Instance.new("UIListLayout")
		curLayout.FillDirection = Enum.FillDirection.Horizontal
		curLayout.Padding = UDim.new(0, 10)
		curLayout.Parent = curRow

		local curDefs = {
			{ key = "gems", title = "Gems", icon = "i_gem", fb = "◆", valColor = Color3.fromRGB(72, 238, 255), fbColor = Color3.fromRGB(72, 238, 255) },
			{ key = "ore", title = "Ore", icon = "h_ore", fb = "◈", valColor = Color3.fromRGB(115, 224, 255), fbColor = Color3.fromRGB(178, 120, 255) },
			{ key = "crestTokens", title = "Crest Tokens", icon = "crest_token", fb = "★", valColor = Color3.fromRGB(255, 214, 78), fbColor = Color3.fromRGB(255, 214, 78) },
		}
		for _, cd in ipairs(curDefs) do
			local cCard = Instance.new("Frame")
			cCard.Size = UDim2.new(1 / 3, -7, 1, 0)
			cCard.ZIndex = 12
			stylePanel(cCard, Color3.fromRGB(21, 11, 48), Color3.fromRGB(128, 72, 255), 10, 1.6)
			cCard.Parent = curRow

			makeGameIcon(cd.icon, cCard, 34, UDim2.new(0, 12, 0.5, 0), 14, cd.fb, cd.fbColor)

			local tLbl = Instance.new("TextLabel")
			tLbl.Size = UDim2.new(1, -92, 0, 15)
			tLbl.Position = UDim2.fromOffset(54, 7)
			tLbl.BackgroundTransparency = 1
			tLbl.Font = Enum.Font.GothamBold
			tLbl.TextSize = 11
			tLbl.TextColor3 = Color3.fromRGB(210, 206, 240)
			tLbl.TextXAlignment = Enum.TextXAlignment.Left
			tLbl.Text = cd.title
			tLbl.ZIndex = 14
			tLbl.Parent = cCard

			local vLbl = Instance.new("TextLabel")
			vLbl.Size = UDim2.new(1, -92, 0, 24)
			vLbl.Position = UDim2.fromOffset(54, 22)
			vLbl.BackgroundTransparency = 1
			vLbl.Font = Enum.Font.GothamBlack
			vLbl.TextSize = 19
			vLbl.TextColor3 = cd.valColor
			vLbl.TextXAlignment = Enum.TextXAlignment.Left
			vLbl.TextTruncate = Enum.TextTruncate.AtEnd
			vLbl.Text = "0"
			vLbl.ZIndex = 14
			vLbl.Parent = cCard
			HUD.labels[cd.key] = vLbl

			local plusBadge = Instance.new("TextLabel")
			plusBadge.Size = UDim2.fromOffset(24, 24)
			plusBadge.Position = UDim2.new(1, -34, 0.5, -12)
			plusBadge.Font = Enum.Font.GothamBlack
			plusBadge.TextSize = 15
			plusBadge.TextColor3 = Color3.fromRGB(255, 255, 255)
			plusBadge.Text = "+"
			plusBadge.ZIndex = 14
			stylePanel(plusBadge :: any, Color3.fromRGB(98, 42, 215), Color3.fromRGB(168, 120, 255), 6, 1)
			plusBadge.Parent = cCard
		end

		-- Helper for Section Header + Container Panel
		local function makeSection(order: number, height: number, title: string, iconName: string, fb: string, rightKey: string): (Frame, Frame)
			local sec = Instance.new("Frame")
			sec.Name = title .. "Section"
			sec.LayoutOrder = order
			sec.Size = UDim2.new(1, 0, 0, height)
			sec.ZIndex = 11
			stylePanel(sec, Color3.fromRGB(18, 9, 42), Color3.fromRGB(122, 66, 250), 10, 1.6)
			sec.Parent = shell

			local hdr = Instance.new("Frame")
			hdr.Size = UDim2.new(1, -16, 0, 24)
			hdr.Position = UDim2.fromOffset(8, 5)
			hdr.BackgroundTransparency = 1
			hdr.ZIndex = 12
			hdr.Parent = sec

			makeGameIcon(iconName, hdr, 18, UDim2.new(0, 2, 0.5, 0), 14, fb, Color3.fromRGB(220, 140, 255))

			local titleL = Instance.new("TextLabel")
			titleL.Size = UDim2.new(0.6, 0, 1, 0)
			titleL.Position = UDim2.fromOffset(24, 0)
			titleL.BackgroundTransparency = 1
			titleL.Font = Enum.Font.GothamBlack
			titleL.TextSize = 13
			titleL.TextColor3 = Color3.fromRGB(246, 244, 255)
			titleL.TextXAlignment = Enum.TextXAlignment.Left
			titleL.Text = title
			titleL.ZIndex = 14
			titleL.Parent = hdr

			local rPill = Instance.new("TextLabel")
			rPill.Size = UDim2.fromOffset(104, 20)
			rPill.Position = UDim2.new(1, -104, 0.5, -10)
			rPill.Font = Enum.Font.GothamBold
			rPill.TextSize = 10
			rPill.TextColor3 = Color3.fromRGB(226, 212, 255)
			rPill.Text = "Active"
			rPill.ZIndex = 14
			stylePanel(rPill :: any, Color3.fromRGB(56, 26, 128), Color3.fromRGB(145, 92, 255), 6, 1)
			rPill.Parent = hdr
			HUD.labels[rightKey] = rPill

			local body = Instance.new("Frame")
			body.Size = UDim2.new(1, -16, 1, -35)
			body.Position = UDim2.fromOffset(8, 30)
			body.BackgroundTransparency = 1
			body.ZIndex = 12
			body.Parent = sec

			return sec, body
		end

		----------------------------------------------------------------------------
		-- ROW 2: HEROES Section (4 Equipped Team Cards)
		----------------------------------------------------------------------------
		local _, heroBody = makeSection(3, 152, "HEROES", "i_star", "★", "heroesMeta")
		local heroLayout = Instance.new("UIListLayout")
		heroLayout.FillDirection = Enum.FillDirection.Horizontal
		heroLayout.Padding = UDim.new(0, 8)
		heroLayout.Parent = heroBody

		local heroAccents = {
			Color3.fromRGB(162, 76, 255),
			Color3.fromRGB(68, 185, 255),
			Color3.fromRGB(255, 136, 56),
			Color3.fromRGB(82, 138, 255),
		}

		table.clear(HUD.heroCards)
		for i = 1, 4 do
			local hCard = Instance.new("Frame")
			hCard.Size = UDim2.new(0.25, -6, 1, 0)
			hCard.ZIndex = 13
			local hStroke = stylePanel(hCard, Color3.fromRGB(15, 8, 36), heroAccents[i], 8, 1.5)
			hCard.Parent = heroBody

			local hGrad = Instance.new("UIGradient")
			hGrad.Rotation = 90
			hGrad.Color = ColorSequence.new(Color3.fromRGB(36, 18, 78), Color3.fromRGB(14, 8, 32))
			hGrad.Parent = hCard

			local hImg = Instance.new("ImageLabel")
			hImg.Size = UDim2.new(1, -16, 0, 62)
			hImg.Position = UDim2.fromOffset(8, 4)
			hImg.BackgroundTransparency = 1
			hImg.ScaleType = Enum.ScaleType.Fit
			hImg.ResampleMode = Enum.ResamplerMode.Pixelated
			hImg.ZIndex = 14
			hImg.Parent = hCard

			local hName = Instance.new("TextLabel")
			hName.Size = UDim2.new(1, -10, 0, 14)
			hName.Position = UDim2.fromOffset(5, 65)
			hName.BackgroundTransparency = 1
			hName.Font = Enum.Font.GothamBold
			hName.TextSize = 10
			hName.TextColor3 = Color3.fromRGB(238, 236, 255)
			hName.TextTruncate = Enum.TextTruncate.AtEnd
			hName.Text = "-"
			hName.ZIndex = 15
			hName.Parent = hCard

			local hLvl = Instance.new("TextLabel")
			hLvl.Size = UDim2.new(1, -10, 0, 14)
			hLvl.Position = UDim2.fromOffset(5, 79)
			hLvl.BackgroundTransparency = 1
			hLvl.Font = Enum.Font.GothamBlack
			hLvl.TextSize = 11
			hLvl.TextColor3 = Color3.fromRGB(255, 224, 118)
			hLvl.Text = "Lv.0"
			hLvl.ZIndex = 15
			hLvl.Parent = hCard

			local badgeFrame = Instance.new("Frame")
			badgeFrame.Size = UDim2.new(0.76, 0, 0, 18)
			badgeFrame.Position = UDim2.new(0.12, 0, 1, -22)
			badgeFrame.ZIndex = 15
			stylePanel(badgeFrame, Color3.fromRGB(24, 115, 74), Color3.fromRGB(72, 236, 152), 9, 1.1)
			badgeFrame.Parent = hCard

			local badgeLbl = Instance.new("TextLabel")
			badgeLbl.Size = UDim2.fromScale(1, 1)
			badgeLbl.BackgroundTransparency = 1
			badgeLbl.Font = Enum.Font.GothamBold
			badgeLbl.TextSize = 10
			badgeLbl.TextColor3 = Color3.fromRGB(215, 255, 232)
			badgeLbl.Text = "Equipped"
			badgeLbl.ZIndex = 16
			badgeLbl.Parent = badgeFrame

			HUD.heroCards[i] = {
				img = hImg,
				name = hName,
				lvl = hLvl,
				badge = badgeLbl,
				badgeFrame = badgeFrame,
				stroke = hStroke,
			}
		end

		----------------------------------------------------------------------------
		-- ROW 3: PETS Section (Top 4 Owned / Equipped Pets)
		----------------------------------------------------------------------------
		local _, petBody = makeSection(4, 108, "PETS", "i_pet", "🐾", "petsMeta")
		local petLayout = Instance.new("UIListLayout")
		petLayout.FillDirection = Enum.FillDirection.Horizontal
		petLayout.Padding = UDim.new(0, 8)
		petLayout.Parent = petBody

		table.clear(HUD.petCards)
		for i = 1, 4 do
			local pCard = Instance.new("Frame")
			pCard.Size = UDim2.new(0.25, -6, 1, 0)
			pCard.ZIndex = 13
			stylePanel(pCard, Color3.fromRGB(20, 11, 46), Color3.fromRGB(110, 66, 224), 8, 1.3)
			pCard.Parent = petBody

			local pImg = Instance.new("ImageLabel")
			pImg.Size = UDim2.fromOffset(52, 52)
			pImg.Position = UDim2.new(0, 6, 0.5, -26)
			pImg.BackgroundTransparency = 1
			pImg.ScaleType = Enum.ScaleType.Fit
			pImg.ResampleMode = Enum.ResamplerMode.Pixelated
			pImg.ZIndex = 14
			pImg.Parent = pCard

			local pName = Instance.new("TextLabel")
			pName.Size = UDim2.new(1, -66, 0, 26)
			pName.Position = UDim2.fromOffset(62, 8)
			pName.BackgroundTransparency = 1
			pName.Font = Enum.Font.GothamBold
			pName.TextSize = 11
			pName.TextColor3 = Color3.fromRGB(246, 246, 255)
			pName.TextXAlignment = Enum.TextXAlignment.Left
			pName.TextYAlignment = Enum.TextYAlignment.Top
			pName.TextWrapped = true
			pName.TextTruncate = Enum.TextTruncate.AtEnd
			pName.Text = "Empty"
			pName.ZIndex = 14
			pName.Parent = pCard

			local pMeta = Instance.new("TextLabel")
			pMeta.Size = UDim2.new(1, -66, 0, 14)
			pMeta.Position = UDim2.fromOffset(62, 36)
			pMeta.BackgroundTransparency = 1
			pMeta.Font = Enum.Font.GothamBold
			pMeta.TextSize = 10
			pMeta.TextColor3 = Color3.fromRGB(255, 214, 92)
			pMeta.TextXAlignment = Enum.TextXAlignment.Left
			pMeta.Text = "-"
			pMeta.ZIndex = 14
			pMeta.Parent = pCard

			local pStatus = Instance.new("TextLabel")
			pStatus.Size = UDim2.new(1, -66, 0, 14)
			pStatus.Position = UDim2.fromOffset(62, 51)
			pStatus.BackgroundTransparency = 1
			pStatus.Font = Enum.Font.GothamBold
			pStatus.TextSize = 10
			pStatus.TextColor3 = Color3.fromRGB(78, 240, 150)
			pStatus.TextXAlignment = Enum.TextXAlignment.Left
			pStatus.Text = "-"
			pStatus.ZIndex = 14
			pStatus.Parent = pCard

			HUD.petCards[i] = {
				img = pImg,
				name = pName,
				meta = pMeta,
				status = pStatus,
			}
		end

		----------------------------------------------------------------------------
		-- ROW 4: INVENTORY Section (Beast Eggs | Crest Tokens | Gear)
		----------------------------------------------------------------------------
		local _, invBody = makeSection(5, 88, "INVENTORY", "i_bag", "🎒", "invMeta")
		local invLayout = Instance.new("UIListLayout")
		invLayout.FillDirection = Enum.FillDirection.Horizontal
		invLayout.Padding = UDim.new(0, 8)
		invLayout.Parent = invBody

		local invDefs = {
			{ key = "invEggs", title = "Beast Eggs", icon = "begg_0", fb = "🥚", fbColor = Color3.fromRGB(255, 218, 145) },
			{ key = "invCrests", title = "Crest Tokens", icon = "crest_token", fb = "★", fbColor = Color3.fromRGB(255, 214, 78) },
			{ key = "invGear", title = "Gear", icon = "i_gear", fb = "⚙", fbColor = Color3.fromRGB(185, 200, 235) },
		}
		for _, iv in ipairs(invDefs) do
			local iCard = Instance.new("Frame")
			iCard.Size = UDim2.new(1 / 3, -6, 1, 0)
			iCard.ZIndex = 13
			stylePanel(iCard, Color3.fromRGB(20, 11, 46), Color3.fromRGB(110, 66, 224), 8, 1.3)
			iCard.Parent = invBody

			makeGameIcon(iv.icon, iCard, 34, UDim2.new(0, 12, 0.5, 0), 14, iv.fb, iv.fbColor)

			local iTitle = Instance.new("TextLabel")
			iTitle.Size = UDim2.new(1, -110, 1, 0)
			iTitle.Position = UDim2.fromOffset(54, 0)
			iTitle.BackgroundTransparency = 1
			iTitle.Font = Enum.Font.GothamBold
			iTitle.TextSize = 12
			iTitle.TextColor3 = Color3.fromRGB(238, 238, 255)
			iTitle.TextXAlignment = Enum.TextXAlignment.Left
			iTitle.Text = iv.title
			iTitle.ZIndex = 14
			iTitle.Parent = iCard

			local iVal = Instance.new("TextLabel")
			iVal.Size = UDim2.fromOffset(72, 24)
			iVal.Position = UDim2.new(1, -82, 0.5, -12)
			iVal.BackgroundTransparency = 1
			iVal.Font = Enum.Font.GothamBlack
			iVal.TextSize = 15
			iVal.TextColor3 = Color3.fromRGB(240, 245, 255)
			iVal.TextXAlignment = Enum.TextXAlignment.Right
			iVal.Text = "x0"
			iVal.ZIndex = 14
			iVal.Parent = iCard
			HUD.labels[iv.key] = iVal
		end

		----------------------------------------------------------------------------
		-- ROW 5: Bottom Bar (AWAKENING Progress Left + Online Status Pill Right)
		----------------------------------------------------------------------------
		local botRow = Instance.new("Frame")
		botRow.Name = "BottomRow"
		botRow.LayoutOrder = 6
		botRow.Size = UDim2.new(1, 0, 0, 44)
		botRow.BackgroundTransparency = 1
		botRow.ZIndex = 11
		botRow.Parent = shell

		-- Awakening Progress Card (Left 66%)
		local awakCard = Instance.new("Frame")
		awakCard.Size = UDim2.new(0.66, -8, 1, 0)
		awakCard.Position = UDim2.fromOffset(0, 0)
		awakCard.ZIndex = 12
		stylePanel(awakCard, Color3.fromRGB(20, 11, 46), Color3.fromRGB(132, 74, 255), 10, 1.6)
		awakCard.Parent = botRow

		makeGameIcon("i_fire", awakCard, 20, UDim2.new(0, 10, 0.5, 0), 14, "🔥", Color3.fromRGB(220, 110, 255))

		local awakTitle = Instance.new("TextLabel")
		awakTitle.Size = UDim2.fromOffset(92, 20)
		awakTitle.Position = UDim2.new(0, 34, 0.5, -10)
		awakTitle.BackgroundTransparency = 1
		awakTitle.Font = Enum.Font.GothamBlack
		awakTitle.TextSize = 12
		awakTitle.TextColor3 = Color3.fromRGB(246, 244, 255)
		awakTitle.TextXAlignment = Enum.TextXAlignment.Left
		awakTitle.Text = "AWAKENING"
		awakTitle.ZIndex = 14
		awakTitle.Parent = awakCard

		local awakTrack = Instance.new("Frame")
		awakTrack.Size = UDim2.new(1, -286, 0, 12)
		awakTrack.Position = UDim2.new(0, 130, 0.5, -6)
		awakTrack.ZIndex = 13
		stylePanel(awakTrack, Color3.fromRGB(36, 18, 76), Color3.fromRGB(110, 62, 205), 6, 1)
		awakTrack.Parent = awakCard

		local awakFill = Instance.new("Frame")
		awakFill.Size = UDim2.fromScale(0, 1)
		awakFill.BackgroundColor3 = Color3.fromRGB(185, 88, 255)
		awakFill.BorderSizePixel = 0
		awakFill.ZIndex = 14
		local awakCorner = Instance.new("UICorner")
		awakCorner.CornerRadius = UDim.new(0, 6)
		awakCorner.Parent = awakFill
		local awakGrad = Instance.new("UIGradient")
		awakGrad.Color = ColorSequence.new(Color3.fromRGB(135, 62, 255), Color3.fromRGB(224, 112, 255))
		awakGrad.Parent = awakFill
		awakFill.Parent = awakTrack
		HUD.bars.awakening = awakFill

		local awakLbl = Instance.new("TextLabel")
		awakLbl.Size = UDim2.fromOffset(146, 20)
		awakLbl.Position = UDim2.new(1, -152, 0.5, -10)
		awakLbl.BackgroundTransparency = 1
		awakLbl.Font = Enum.Font.GothamBold
		awakLbl.TextSize = 11
		awakLbl.TextColor3 = Color3.fromRGB(230, 224, 255)
		awakLbl.TextXAlignment = Enum.TextXAlignment.Right
		awakLbl.Text = "Awakening Progress : 0%"
		awakLbl.ZIndex = 14
		awakLbl.Parent = awakCard
		HUD.labels.awakeningPct = awakLbl

		-- Live Online Status Pill (Right 34%)
		local statusCard = Instance.new("Frame")
		statusCard.Size = UDim2.new(0.34, 0, 1, 0)
		statusCard.Position = UDim2.new(0.66, 0, 0, 0)
		statusCard.ZIndex = 12
		HUD.statusStroke = stylePanel(statusCard, Color3.fromRGB(18, 28, 44), Color3.fromRGB(72, 236, 148), 10, 1.6)
		statusCard.Parent = botRow

		local statusDot = Instance.new("Frame")
		statusDot.Size = UDim2.fromOffset(12, 12)
		statusDot.Position = UDim2.new(0, 14, 0.5, -6)
		statusDot.BackgroundColor3 = Color3.fromRGB(64, 255, 138)
		statusDot.BorderSizePixel = 0
		statusDot.ZIndex = 14
		local dotCorner = Instance.new("UICorner")
		dotCorner.CornerRadius = UDim.new(1, 0)
		dotCorner.Parent = statusDot
		statusDot.Parent = statusCard
		HUD.statusDot = statusDot

		local statusMain = Instance.new("TextLabel")
		statusMain.Size = UDim2.new(1, -40, 0, 18)
		statusMain.Position = UDim2.fromOffset(34, 5)
		statusMain.BackgroundTransparency = 1
		statusMain.Font = Enum.Font.GothamBlack
		statusMain.TextSize = 12
		statusMain.TextColor3 = Color3.fromRGB(110, 255, 168)
		statusMain.TextXAlignment = Enum.TextXAlignment.Left
		statusMain.TextTruncate = Enum.TextTruncate.AtEnd
		statusMain.Text = "Auto Farm • Online"
		statusMain.ZIndex = 14
		statusMain.Parent = statusCard
		HUD.labels.statusMain = statusMain

		local statusSub = Instance.new("TextLabel")
		statusSub.Size = UDim2.new(1, -40, 0, 14)
		statusSub.Position = UDim2.fromOffset(34, 23)
		statusSub.BackgroundTransparency = 1
		statusSub.Font = Enum.Font.GothamMedium
		statusSub.TextSize = 10
		statusSub.TextColor3 = Color3.fromRGB(182, 204, 224)
		statusSub.TextXAlignment = Enum.TextXAlignment.Left
		statusSub.TextTruncate = Enum.TextTruncate.AtEnd
		statusSub.Text = "Up 00:00:00 | Clr 0 | Roll 0"
		statusSub.ZIndex = 14
		statusSub.Parent = statusCard
		HUD.labels.statusSub = statusSub

		-- Toggleable Activity Log Drawer (bottom-left overlay on root)
		local logPanel = Instance.new("Frame")
		logPanel.Name = "ActivityLogPanel"
		logPanel.Size = UDim2.new(0.48, 0, 0.44, 0)
		logPanel.Position = UDim2.new(0, 16, 1, -16)
		logPanel.AnchorPoint = Vector2.new(0, 1)
		logPanel.BackgroundTransparency = 0.08
		logPanel.Visible = false
		logPanel.ZIndex = 45
		stylePanel(logPanel, Color3.fromRGB(14, 10, 34), Color3.fromRGB(96, 210, 255), 12, 1.5)
		local logConstraint = Instance.new("UISizeConstraint")
		logConstraint.MinSize = Vector2.new(280, 160)
		logConstraint.MaxSize = Vector2.new(540, 340)
		logConstraint.Parent = logPanel
		logPanel.Parent = root
		HUD.logPanel = logPanel
		HUD.logOpen = false

		local logHdr = Instance.new("Frame")
		logHdr.Size = UDim2.new(1, -16, 0, 26)
		logHdr.Position = UDim2.fromOffset(8, 6)
		logHdr.BackgroundTransparency = 1
		logHdr.ZIndex = 46
		logHdr.Parent = logPanel

		local logTitle = Instance.new("TextLabel")
		logTitle.Size = UDim2.new(1, -96, 1, 0)
		logTitle.BackgroundTransparency = 1
		logTitle.Font = Enum.Font.GothamBlack
		logTitle.TextSize = 12
		logTitle.TextColor3 = Color3.fromRGB(120, 224, 255)
		logTitle.TextXAlignment = Enum.TextXAlignment.Left
		logTitle.Text = "ACTIVITY LOG"
		logTitle.ZIndex = 47
		logTitle.Parent = logHdr

		local logClearBtn = Instance.new("TextButton")
		logClearBtn.Size = UDim2.fromOffset(52, 22)
		logClearBtn.Position = UDim2.new(1, -80, 0.5, -11)
		logClearBtn.BackgroundColor3 = Color3.fromRGB(34, 24, 72)
		logClearBtn.Font = Enum.Font.GothamBold
		logClearBtn.TextSize = 10
		logClearBtn.TextColor3 = Color3.fromRGB(220, 232, 255)
		logClearBtn.Text = "CLEAR"
		logClearBtn.ZIndex = 47
		local clrC = Instance.new("UICorner")
		clrC.CornerRadius = UDim.new(0, 6)
		clrC.Parent = logClearBtn
		logClearBtn.Parent = logHdr

		local logCloseBtn = Instance.new("TextButton")
		logCloseBtn.Size = UDim2.fromOffset(22, 22)
		logCloseBtn.Position = UDim2.new(1, -22, 0.5, -11)
		logCloseBtn.BackgroundColor3 = Color3.fromRGB(120, 28, 46)
		logCloseBtn.Font = Enum.Font.GothamBold
		logCloseBtn.TextSize = 10
		logCloseBtn.TextColor3 = Color3.fromRGB(255, 240, 245)
		logCloseBtn.Text = "X"
		logCloseBtn.ZIndex = 47
		local clsC = Instance.new("UICorner")
		clsC.CornerRadius = UDim.new(0, 6)
		clsC.Parent = logCloseBtn
		logCloseBtn.Parent = logHdr

		local logScroll = Instance.new("ScrollingFrame")
		logScroll.Name = "LogScroll"
		logScroll.Size = UDim2.new(1, -16, 1, -40)
		logScroll.Position = UDim2.fromOffset(8, 34)
		logScroll.BackgroundColor3 = Color3.fromRGB(10, 7, 24)
		logScroll.BackgroundTransparency = 0.25
		logScroll.BorderSizePixel = 0
		logScroll.ScrollBarThickness = 4
		logScroll.ScrollBarImageColor3 = Color3.fromRGB(96, 210, 255)
		logScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
		logScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
		logScroll.ZIndex = 46
		local scrC = Instance.new("UICorner")
		scrC.CornerRadius = UDim.new(0, 8)
		scrC.Parent = logScroll
		local scrPad = Instance.new("UIPadding")
		scrPad.PaddingTop = UDim.new(0, 4)
		scrPad.PaddingBottom = UDim.new(0, 4)
		scrPad.PaddingLeft = UDim.new(0, 6)
		scrPad.PaddingRight = UDim.new(0, 6)
		scrPad.Parent = logScroll
		local scrList = Instance.new("UIListLayout")
		scrList.FillDirection = Enum.FillDirection.Vertical
		scrList.SortOrder = Enum.SortOrder.LayoutOrder
		scrList.Padding = UDim.new(0, 2)
		scrList.Parent = logScroll
		logScroll.Parent = logPanel
		HUD.logScroll = logScroll

		local logSeq = 0
		local function updateLogTitle()
			logTitle.Text = ("ACTIVITY LOG (%d/%d)"):format(#HUD.logLabels, UILog.maxEntries)
		end

		local function clearLogUI()
			for _, lbl in ipairs(HUD.logLabels) do
				if lbl and lbl.Parent then
					lbl:Destroy()
				end
			end
			table.clear(HUD.logLabels)
			if HUD.logScroll then
				for _, ch in ipairs(HUD.logScroll:GetChildren()) do
					if ch:IsA("TextLabel") then
						ch:Destroy()
					end
				end
				HUD.logScroll.CanvasPosition = Vector2.new(0, 0)
			end
			updateLogTitle()
		end

		local function appendLogLabel(entry: { ts: string, level: string, msg: string })
			if not HUD.logScroll then
				return
			end
			if #HUD.logLabels >= UILog.maxEntries then
				clearLogUI()
			end
			logSeq += 1
			local col = Color3.fromRGB(215, 232, 255)
			if entry.level == "WARN" then
				col = Color3.fromRGB(255, 206, 92)
			elseif entry.level == "ERR" then
				col = Color3.fromRGB(255, 108, 122)
			elseif entry.level == "OK" then
				col = Color3.fromRGB(115, 255, 175)
			end
			local row = Instance.new("TextLabel")
			row.LayoutOrder = logSeq
			row.Size = UDim2.new(1, -6, 0, 0)
			row.AutomaticSize = Enum.AutomaticSize.Y
			row.BackgroundTransparency = 1
			row.Font = Enum.Font.Code
			row.TextSize = 11
			row.TextWrapped = true
			row.TextTruncate = Enum.TextTruncate.None
			row.TextXAlignment = Enum.TextXAlignment.Left
			row.TextYAlignment = Enum.TextYAlignment.Top
			row.TextColor3 = col
			row.Text = ("[%s] %s"):format(entry.ts, entry.msg)
			row.ZIndex = 47
			row.Parent = HUD.logScroll
			table.insert(HUD.logLabels, row)
			updateLogTitle()
			task.defer(function()
				if HUD.logScroll then
					HUD.logScroll.CanvasPosition = Vector2.new(0, math.max(0, HUD.logScroll.AbsoluteCanvasSize.Y - HUD.logScroll.AbsoluteWindowSize.Y))
				end
			end)
		end

		for _, existing in ipairs(UILog.entries) do
			appendLogLabel(existing)
		end
		updateLogTitle()
		UILog.onPush = appendLogLabel

		local function setLogOpen(open: boolean)
			HUD.logOpen = open
			logPanel.Visible = open
			logBtn.BackgroundColor3 = open and Color3.fromRGB(32, 92, 130) or Color3.fromRGB(26, 22, 68)
		end

		maid:Give(logBtn.MouseButton1Click:Connect(function()
			setLogOpen(not HUD.logOpen)
		end))
		maid:Give(logCloseBtn.MouseButton1Click:Connect(function()
			setLogOpen(false)
		end))
		maid:Give(logClearBtn.MouseButton1Click:Connect(function()
			table.clear(UILog.entries)
			clearLogUI()
		end))

		mountGui(gui)
		HUD.gui = gui
		maid:Give(gui)
	end

	local function formatUptime(sec: number): string
		local s = math.floor(sec)
		local h = math.floor(s / 3600)
		local m = math.floor((s % 3600) / 60)
		local r = s % 60
		return ("%02d:%02d:%02d"):format(h, m, r)
	end

	local function friendlyModeLabel(state: string, paused: boolean): string
		if paused then
			return "Paused • Idle"
		end
		if state == "BossRush" or state == "InBossRush" or state == "BossRushPrep" then
			return "Boss Rush • Online"
		elseif state == "RaidPush" or state == "InRaid" or state == "RaidFarm" or state == "RaidPrep" then
			return "Auto Raid • Online"
		elseif state == "StoryPush" or state == "InBattle" then
			return "Auto Story • Online"
		elseif state == "Infinite" then
			return "Auto Infinite • Online"
		elseif state == "Halted" then
			return "Halted • Offline"
		end
		return state .. " • Online"
	end

	function HUD.Refresh(data: { [string]: any }?, paused: boolean)
		if not HUD.gui then
			return
		end
		local now = os.clock()
		local curActionKey = tostring(GameState.status.state or "") .. "|" .. tostring(GameState.status.action or "")
		if curActionKey ~= HUD.lastActionLog and GameState.status.action and GameState.status.action ~= "" then
			HUD.lastActionLog = curActionKey
			local lvl = "INFO"
			if GameState.status.state == "Recovering" or GameState.status.state == "Halted" then
				lvl = "ERR"
			elseif GameState.status.state == "Pixelmas" or GameState.status.state == "AutoGear" or GameState.status.state == "AutoPet" then
				lvl = "OK"
			end
			UILog.push(lvl, ("[%s] %s"):format(tostring(GameState.status.state), tostring(GameState.status.action)))
		end
		if now - HUD.lastRenderAt < Config.HUD.updateInterval then
			return
		end
		HUD.lastRenderAt = now

		local modeText = friendlyModeLabel(GameState.status.state, paused)
		setLabelText("statusMain", modeText)
		setLabelText(
			"statusSub",
			("Up %s | Clr %d | Roll %d"):format(
				formatUptime(now - GameState.startedAt),
				GameState.stats.clears,
				GameState.stats.rolls
			)
		)
		if HUD.showBtn then
			local showText = "+ Show UI  •  " .. modeText
			if HUD.showBtn.Text ~= showText then
				HUD.showBtn.Text = showText
			end
		end
		if HUD.statusDot and HUD.statusStroke then
			local dotCol = paused and Color3.fromRGB(255, 196, 68) or Color3.fromRGB(64, 255, 138)
			HUD.statusDot.BackgroundColor3 = dotCol
			HUD.statusStroke.Color = dotCol
		end

		if not data or HUD.hidden then
			return
		end

		-- Profile: Level, Story Stage, EXP Bar
		local lv = math.max(1, tonumber(data.level) or 1)
		local xp = math.max(0, tonumber(data.xp) or 0)
		local xpNext = 100
		if type(Meta.XpToNext) == "function" then
			local okXp, v = pcall(Meta.XpToNext, lv)
			if okXp and type(v) == "number" and v > 0 then
				xpNext = v
			end
		else
			xpNext = math.max(1, math.floor(60 * (lv ^ 1.45) + 40))
		end
		local expFrac = math.clamp(xp / xpNext, 0, 1)
		local expPct = math.floor(expFrac * 100 + 0.5)

		setLabelText("playerLevel", "Level : " .. tostring(lv))
		setLabelText("storyStage", "Story Stage : " .. GameState.status.stageSummary)
		setLabelText("expPct", ("EXP %d%%"):format(expPct))
		if HUD.bars.exp then
			HUD.bars.exp.Size = UDim2.fromScale(expFrac, 1)
		end

		-- Currencies
		local gems = tonumber(data.gems) or 0
		local ore = tonumber(data.ore) or 0
		local tokens = tonumber(data.crestTokens) or 0
		setLabelText("gems", formatComma(gems))
		setLabelText("ore", formatComma(ore))
		setLabelText("crestTokens", formatComma(tokens))

		-- Heroes (4 Active Team Slots + Lead Avatar + Side Wings + Awakening Progress)
		local team = type(data.team) == "table" and data.team or {}
		local ownedMap = type(data.owned) == "table" and data.owned or {}
		local lvMap = type(data.lv) == "table" and data.lv or {}
		local evoMap = type(data.evo) == "table" and data.evo or {}

		local ownedCount = 0
		for _ in pairs(ownedMap) do
			ownedCount += 1
		end
		setLabelText("heroesMeta", ("%d Owned >"):format(ownedCount))

		local activeCount = 0
		local awakenedCount = 0
		for i = 1, 4 do
			local card = HUD.heroCards[i]
			local charKey = type(team[i]) == "string" and team[i] or nil
			local isEvo = charKey ~= nil and evoMap[charKey] == true
			if charKey and charKey ~= "" then
				activeCount += 1
				if isEvo then
					awakenedCount += 1
				end
				local def = Defs.Chars and Defs.Chars[charKey]
				local displayName = (type(def) == "table" and type(def.name) == "string") and def.name or charKey
				local uLv = tonumber(lvMap[charKey]) or 1
				local uPlus = tonumber(ownedMap[charKey]) or 0
				applyHeroSprite(card.img, "hero_" .. i, charKey, isEvo)
				if card.name.Text ~= displayName then
					card.name.Text = displayName
				end
				local lvlStr = ("Lv.%d  +%d"):format(uLv, uPlus)
				if card.lvl.Text ~= lvlStr then
					card.lvl.Text = lvlStr
				end
				if card.badge.Text ~= "Equipped" then
					card.badge.Text = "Equipped"
					card.badgeFrame.BackgroundColor3 = Color3.fromRGB(24, 115, 74)
				end
			else
				applyHeroSprite(card.img, "hero_" .. i, nil, false)
				if card.name.Text ~= "Empty" then
					card.name.Text = "Empty"
				end
				if card.lvl.Text ~= "-" then
					card.lvl.Text = "-"
				end
				if card.badge.Text ~= "Open" then
					card.badge.Text = "Open"
					card.badgeFrame.BackgroundColor3 = Color3.fromRGB(55, 42, 84)
				end
			end
		end

		local leadKey = type(team[1]) == "string" and team[1] or nil
		local secondKey = type(team[2]) == "string" and team[2] or leadKey
		applyHeroSprite(HUD.avatarImg, "avatar", leadKey, leadKey ~= nil and evoMap[leadKey] == true)
		applyHeroSprite(HUD.wingLeftImg, "wing_l", leadKey, leadKey ~= nil and evoMap[leadKey] == true)
		applyHeroSprite(HUD.wingRightImg, "wing_r", secondKey, secondKey ~= nil and evoMap[secondKey] == true)

		local awakFrac = activeCount > 0 and (awakenedCount / activeCount) or 0
		local awakPct = math.floor(awakFrac * 100 + 0.5)
		setLabelText("awakeningPct", ("Awakening Progress : %d%%"):format(awakPct))
		if HUD.bars.awakening then
			HUD.bars.awakening.Size = UDim2.fromScale(awakFrac, 1)
		end

		-- Pets (Top 4 Best Pets by scorePet; data.petBag is a dict keyed by petId)
		local petBag = type(data.petBag) == "table" and data.petBag or {}
		local eqPetId = type(data.petId) == "string" and data.petId or ""

		local petTotal = 0
		local sortedPets: { { id: string, p: { [string]: any }, eq: boolean, sc: number } } = {}
		for petKeyId, p in pairs(petBag) do
			if type(p) == "table" and type(p.k) == "string" then
				petTotal += 1
				local pid = (type(p.id) == "string" and p.id) or tostring(petKeyId)
				local isEq = (eqPetId ~= "" and pid == eqPetId)
				local sc = type(scorePet) == "function" and scorePet(p) or 0
				table.insert(sortedPets, { id = pid, p = p, eq = isEq, sc = sc })
			end
		end
		setLabelText("petsMeta", ("%d Owned >"):format(petTotal))

		table.sort(sortedPets, function(a, b)
			if a.sc ~= b.sc then
				return a.sc > b.sc
			end
			if a.eq ~= b.eq then
				return a.eq
			end
			return a.id < b.id
		end)

		for i = 1, 4 do
			local card = HUD.petCards[i]
			local entry = sortedPets[i]
			if entry then
				local p = entry.p
				local pDef = nil
				if type(Pets.Def) == "function" then
					local okDef, d = pcall(Pets.Def, p.k)
					if okDef and type(d) == "table" then
						pDef = d
					end
				elseif type(Pets.ByKey) == "table" then
					pDef = Pets.ByKey[p.k]
				end
				local pName = (type(pDef) == "table" and type(pDef.name) == "string") and pDef.name or p.k
				local okG, gObj = pcall(Pets.Grade, p.k, p.s)
				local gId = (okG and type(gObj) == "table" and type(gObj.id) == "string") and gObj.id or "?"
				local st = tonumber(p.st) or 0
				applyPetSprite(card.img, "pet_" .. i, p)
				if card.name.Text ~= pName then
					card.name.Text = pName
				end
				local metaStr = st > 0 and ("★%d [%s]"):format(st, gId) or ("[%s]"):format(gId)
				if card.meta.Text ~= metaStr then
					card.meta.Text = metaStr
				end
				local stText = entry.eq and "Equipped" or "Owned"
				if card.status.Text ~= stText then
					card.status.Text = stText
					card.status.TextColor3 = entry.eq and Color3.fromRGB(72, 245, 255) or Color3.fromRGB(78, 240, 150)
				end
			else
				applyPetSprite(card.img, "pet_" .. i, nil)
				if card.name.Text ~= "Empty" then
					card.name.Text = "Empty"
				end
				if card.meta.Text ~= "-" then
					card.meta.Text = "-"
				end
				if card.status.Text ~= "-" then
					card.status.Text = "-"
				end
			end
		end

		-- Inventory (Beast/Pet Eggs, Crest Tokens, Gear Count; data.gear is a dict)
		local beastEggs = 0
		if type(Pets.Eggs) == "function" then
			local okB, b = pcall(Pets.Eggs, data, "beast")
			local okE, e = pcall(Pets.Eggs, data, "egg")
			beastEggs = ((okB and tonumber(b)) or 0) + ((okE and tonumber(e)) or 0)
		end
		local gearList = type(data.gear) == "table" and data.gear or {}
		local gearCount = 0
		local plus10Count = 0
		for _, g in pairs(gearList) do
			if type(g) == "table" then
				gearCount += 1
				if ((tonumber(g.lv) or 0) + (tonumber(g.brk) or 0)) >= 10 then
					plus10Count += 1
				end
			end
		end
		setLabelText("invMeta", ("+10 Gear: %d"):format(plus10Count))
		setLabelText("invEggs", "x" .. formatComma(beastEggs))
		setLabelText("invCrests", "x" .. formatComma(tokens))
		setLabelText("invGear", "x" .. formatComma(gearCount))
	end

	--------------------------------------------------------------------------------
	-- 8. Runner (Priority State Machine Execution)
	--------------------------------------------------------------------------------
	local Runner = {}
	local maid = Maid.new()
	local active = false
	local paused = false
	local runId = 0
	local consecutiveFailures = 0

	local appliedSettingAt: { [string]: number } = {}

	local function ensureGameSettings(data: { [string]: any })
		local now = os.clock()
		local retryCooldown = 15

		if Config.Settings.autoSpecial and data.auto == false and (now - (appliedSettingAt.auto or 0) >= retryCooldown) then
			appliedSettingAt.auto = now
			GameBridge.Fire("Setting", "auto", true)
		end
		if Config.Settings.maxSpeed and type(Defs.MaxSpeed) == "function" then
			local okMax, maxSpd = pcall(Defs.MaxSpeed, data)
			if okMax and type(maxSpd) == "number" and (tonumber(data.speed) or 1) < maxSpd and (now - (appliedSettingAt.speed or 0) >= retryCooldown) then
				appliedSettingAt.speed = now
				GameBridge.Fire("Setting", "speed", maxSpd)
			end
		end
		if Config.Settings.storyAuto and data.storyAuto ~= true and (now - (appliedSettingAt.storyAuto or 0) >= retryCooldown) then
			appliedSettingAt.storyAuto = now
			GameBridge.Fire("Setting", "storyAuto", true)
		end
		if Config.Settings.lowFx and type(data.opts) == "table" and data.opts.fx ~= 2 and (now - (appliedSettingAt.fx or 0) >= retryCooldown) then
			appliedSettingAt.fx = now
			GameBridge.Fire("Setting", "opt", { "fx", 2 })
		end
		if Config.Raid.enabled and Config.Raid.raidAuto and data.raidAuto ~= true and (now - (appliedSettingAt.raidAuto or 0) >= retryCooldown) then
			appliedSettingAt.raidAuto = now
			GameBridge.Fire("Setting", "raidAuto", true)
		end
		if Config.BossRush.enabled and Config.BossRush.autoContinue and (tonumber(Config.BossRush.maxBoss) or 10) >= 10 and (now - (appliedSettingAt.rushAuto or 0) >= retryCooldown) then
			local opts = type(data.opts) == "table" and data.opts or nil
			if not opts or opts.rushAuto == false then
				appliedSettingAt.rushAuto = now
				data.opts = data.opts or {}
				data.opts.rushAuto = true
				GameBridge.Fire("Setting", "opt", { "rushAuto", true })
			end
		end
		if Config.Gear.enabled and Config.Gear.syncGameAutoKeep and (now - (appliedSettingAt.autokeep or 0) >= 30) then
			local ak = type(data.autoKeep) == "table" and data.autoKeep or nil
			local legStr = ak and tostring(ak.legendary or "") or "SABCD"
			local mytStr = ak and tostring(ak.mythic or "") or "SABCD"
			-- If in-game Auto-Keep is dropping any B/C/D Legendary or Mythic tier, update it to keep all S/A/B/C/D
			local needsUpdate = (ak ~= nil) and (
				(legStr ~= "" and legStr ~= "SABCD")
				or (legStr == "")
				or (mytStr ~= "" and mytStr ~= "SABCD")
			)
			if needsUpdate then
				appliedSettingAt.autokeep = now
				local desired = {
					common = "",
					epic = "",
					legendary = "SABCD",
					mythic = "SABCD",
				}
				local okAK, resAK = GameBridge.Invoke("Gear", "autokeep", desired)
				if okAK and type(resAK) == "table" and resAK.ok and type(Meta.AutoKeep) == "function" then
					local okNorm, norm = pcall(Meta.AutoKeep, desired)
					if okNorm then
						data.autoKeep = norm
					end
				end
			end
		end
		if Config.Performance.enabled and Config.Performance.skipSummonAnim and (now - (appliedSettingAt.autoskip or 0) >= retryCooldown) then
			local opts = type(data.opts) == "table" and data.opts or nil
			local needSkip = not opts or opts.skipSummon ~= true
			local needHide = not opts or opts.hideSummon ~= true
			if needSkip or needHide then
				appliedSettingAt.autoskip = now
				data.opts = data.opts or {}
				if needSkip then
					data.opts.skipSummon = true
					GameBridge.Fire("Setting", "opt", { "skipSummon", true })
				end
				if needHide then
					data.opts.hideSummon = true
					GameBridge.Fire("Setting", "opt", { "hideSummon", true })
				end
				if type(GameUI.RefreshAutoSkip) == "function" then
					pcall(GameUI.RefreshAutoSkip)
				end
			end
		end
		if Config.Performance.enabled and canUseFpsCap() then
			local targetFps = tonumber(Config.Performance.lockFps)
			if targetFps and targetFps > 0 and (now - (appliedSettingAt.lockFps or 0) >= 2) then
				appliedSettingAt.lockFps = now
				pcall(setfpscap, math.floor(targetFps))
				env._APL_FpsLocked = true
			end
		end
		if Config.Settings.autoCloseRewards then
			RewardCloser.Sweep(maid)
		end
	end

	local function pickAdaptiveRaidDiff(data: { [string]: any }, bossKey: string): number
		local maxD = math.clamp(tonumber(Config.Raid.maxDiff) or 3, 1, #(Raid.Diffs or { 1, 2, 3 }))
		if not Config.Raid.adaptiveDifficulty then
			return maxD
		end

		local power = getTeamPowerSafe(data)
		local ratio = tonumber(Config.Raid.powerSafetyRatio) or 0.95

		-- Pick highest difficulty up to maxD that team power qualifies for
		local chosenDiff = 1
		for d = maxD, 1, -1 do
			local diffInfo = Raid.Diffs and Raid.Diffs[d]
			local rec = (type(diffInfo) == "table" and tonumber(diffInfo.rec)) or 0
			if power >= rec * ratio then
				chosenDiff = d
				break
			end
		end

		-- Strictly obey step-down cap from losses; never step back up unless team power grew >= +10%
		local safeCap = GameState.raidAdaptive.maxSafeDiff[bossKey]
		if safeCap and chosenDiff > safeCap then
			local prevPow = GameState.raidAdaptive.lastPowerAtStepDown[bossKey] or 0
			local downAt = GameState.raidAdaptive.stepDownAt[bossKey] or 0
			local growth = tonumber(Config.Raid.stepUpPowerGrowth) or 1.10
			local nextInfo = Raid.Diffs and Raid.Diffs[safeCap + 1]
			local nextRec = (type(nextInfo) == "table" and tonumber(nextInfo.rec)) or math.huge
			if prevPow > 0 and (os.clock() - downAt >= 60) and power >= nextRec and power >= prevPow * growth then
				GameState.raidAdaptive.maxSafeDiff[bossKey] = safeCap + 1
				chosenDiff = safeCap + 1
			else
				chosenDiff = safeCap
			end
		end

		return math.clamp(chosenDiff, 1, maxD)
	end

	local function isBossRushReady(data: { [string]: any }): boolean
		if not Config.BossRush.enabled or not BossRush or BossRush.Locked == true then
			return false
		end
		local now = os.clock()
		if now < GameState.cooldowns.rushUntil then
			return false
		end
		local power = getTeamPowerSafe(data)
		-- Check Boss 1 recommended power gate so weak teams don't die on Boss 1 repeatedly
		local rushId = tostring(Config.BossRush.rushId or "bijuu")
		local rec1 = 41500
		if type(BossRush.Rush) == "function" and type(BossRush.RecPower) == "function" then
			local okObj, rushObj = pcall(BossRush.Rush, rushId)
			if okObj and type(rushObj) == "table" then
				local okRec, val = pcall(BossRush.RecPower, rushObj, 1)
				if okRec and type(val) == "number" and val > 0 then
					rec1 = val
				end
			end
		end
		local ratio = tonumber(Config.BossRush.powerSafetyRatio) or 0.90
		if power < rec1 * ratio then
			return false
		end
		-- After a defeat in Boss Rush, strictly wait the full lossCooldown (default 20 minutes) before retrying
		if now < GameState.fallback.bossRushFailedUntil then
			return false
		end
		local restLeft = math.huge
		if BossRushUI and type(BossRushUI.RestLeft) == "function" then
			local okR, v = pcall(BossRushUI.RestLeft)
			if okR and type(v) == "number" then
				restLeft = v
			end
		elseif type(BossRush.RestLeft) == "function" then
			local nowTs = (ServerClock and type(ServerClock.Now) == "function" and ServerClock.Now()) or os.time()
			local okR, v = pcall(BossRush.RestLeft, data.rushClearAt, nowTs)
			if okR and type(v) == "number" then
				restLeft = v
			end
		end
		return restLeft <= 0
	end

	local function isInBossRushNow(): boolean
		if GameState.inBossRush then
			return true
		end
		if (os.clock() - GameState.bossRushStartedAt) < 4 then
			return true
		end
		if BossRushUI and type(BossRushUI.InRush) == "function" then
			local ok, v = pcall(BossRushUI.InRush)
			if ok and v == true then
				GameState.inBossRush = true
				return true
			end
		end
		return false
	end

	local function canTryRaidNormal(data: { [string]: any }): boolean
		-- Never abort Raid eligibility mid-prep while gear is being moved onto the new Raid squad
		if os.clock() < GameState.raidPrepUntil then
			return true
		end
		local power = getTeamPowerSafe(data)
		local normalRec = (Raid.Diffs and Raid.Diffs[1] and tonumber(Raid.Diffs[1].rec)) or 20000
		-- If team power is well below Normal Raid recommendation, farm Story/Infinite first
		if power < normalRec * 0.85 then
			return false
		end
		if os.clock() < GameState.fallback.raidNormalFailedUntil then
			local prevPow = GameState.fallback.raidNormalFailedPower
			if prevPow > 0 and power > prevPow * 1.15 then
				GameState.fallback.raidNormalFailedUntil = 0
				return true
			end
			return false
		end
		return true
	end

	local function canTryStory(data: { [string]: any }): boolean
		if os.clock() < GameState.fallback.storyFailedUntil then
			local power = getTeamPowerSafe(data)
			local prevPow = GameState.fallback.storyFailedPower
			if prevPow > 0 and power > prevPow * 1.15 then
				GameState.fallback.storyFailedUntil = 0
				return true
			end
			return false
		end
		return true
	end

	-- Determines which Gear progression target (Tier A -> Tier S) to farm for the active team's roles
	local function findGearProgressionTarget(data: { [string]: any }, team: { string }): { [string]: any }?
		if not Config.Raid.gearProgression or #team == 0 then
			return nil
		end

		local gearBag = type(data.gear) == "table" and data.gear or {}
		local equipMap = type(data.equip) == "table" and data.equip or {}
		local tierMap = type(Config.Gear.tierBonus) == "table" and Config.Gear.tierBonus or {}
		local gearSlots = tonumber(Meta.GearSlots) or 2
		local power = getTeamPowerSafe(data)
		local normalRec = (Raid.Diffs and Raid.Diffs[1] and tonumber(Raid.Diffs[1].rec)) or 20000

		local needA: { [string]: boolean } = {}
		local needS: { [string]: boolean } = {}
		local dmgHasMaw = false

		for _, charKey in ipairs(team) do
			local role = getFighterGearRole(charKey)
			local slots = type(equipMap[charKey]) == "table" and equipMap[charKey] or {}
			local countA, countS = 0, 0
			for s = 1, gearSlots do
				local gid = slots[s]
				local gObj = type(gid) == "string" and gearBag[gid] or nil
				if gObj and getGearRole(gObj) == role then
					local tb = tonumber(tierMap[gObj.t]) or 0
					if tb >= 18000 then
						countA += 1
					end
					if tb >= 30000 then
						countS += 1
					end
					if role == "damage" and gObj.t == "eq_rd_maw" then
						dmgHasMaw = true
					end
				end
			end
			if countA < gearSlots then
				needA[role] = true
			end
			if countS < gearSlots then
				needS[role] = true
			end
		end

		local function isStoryStageOpen(stageId: number): boolean
			local okP, prog = pcall(Story.Prog, data, 1)
			if okP and type(prog) == "table" then
				local okU, open = pcall(Story.Unlocked, prog, stageId)
				if okU and open == true then
					return true
				end
			end
			return false
		end

		-- Raid is strictly locked to Gun Devil (raid_gun); Story stages are used normally when unlocked for Story gear
		local gunBoss = tostring(Config.Raid.bossKey or "raid_gun")

		-- Stage 1: Fill Tier A+ (2 slots per active team member) first
		if needA.damage then
			if isStoryStageOpen(60) then
				-- W2 Ch.12 Monster Village (Slime Lord's Katana — A-Tier Damage)
				return { mode = "story", stage = 60, diff = 1, label = "GEAR-A DMG (Story W2 Ch.12)" }
			elseif power < normalRec * 0.7 then
				return { mode = "story", stage = 10, diff = 1, label = "GEAR-A Story (power < 14k)" }
			end
			return { mode = "raid", bossKey = gunBoss, label = "GEAR-A DMG (raid_gun)" }
		end
		if needA.support then
			if power < normalRec * 0.7 then
				-- W1 Ch.2 Dungeon Gate (High Shaman Crown — A-Tier Support)
				return { mode = "story", stage = 10, diff = 1, label = "GEAR-A SUP (Story Ch.2)" }
			end
			-- Gun Devil drops Gun Devil Heart (A-Tier Support)
			return { mode = "raid", bossKey = gunBoss, label = "GEAR-A SUP (raid_gun)" }
		end

		-- Stage 2: Climb to Tier S (2 slots per active team member)
		if needS.damage then
			if dmgHasMaw then
				-- Second S-Tier Damage slot via Story W2 (avoids same-name conflict with Gun Devil's Maw)
				if isStoryStageOpen(65) then
					return { mode = "story", stage = 65, diff = 1, label = "GEAR-S DMG (Story W2 Ch.13)" }
				elseif isStoryStageOpen(55) then
					return { mode = "story", stage = 55, diff = 1, label = "GEAR-S DMG (Story W2 Ch.11)" }
				elseif isStoryStageOpen(50) then
					return { mode = "story", stage = 50, diff = 1, label = "GEAR-S DMG (Story W2 Ch.10)" }
				end
			end
			-- Gun Devil drops Gun Devil's Maw (S-Tier Damage)
			return { mode = "raid", bossKey = gunBoss, label = "GEAR-S DMG (raid_gun)" }
		end

		-- Stage 3: Endgame Gun Devil Raid ONLY (Adaptive NORMAL -> NIGHTMARE -> ABYSS)
		return { mode = "raid", bossKey = gunBoss, label = "ENDGAME (raid_gun)" }
	end

	local function findAwakenMaterialPlan(data: { [string]: any }, team: { string }): { [string]: any }?
		if not Config.AwakenFarm.enabled then
			return nil
		end
		local evoMap = type(data.evo) == "table" and data.evo or {}
		local medalsMap = type(data.medals) == "table" and data.medals or {}
		local ownedMap = type(data.owned) == "table" and data.owned or {}
		local ore = tonumber(data.ore) or 0

		-- Prioritize any owned Raid teams first (so they get Awakened & ready for Raid immediately), then active team, then forceUnits
		local candidates: { string } = {}
		local seen: { [string]: boolean } = {}
		for _, k in ipairs(getOwnedRaidTeamUnits(data)) do
			if not seen[k] then
				seen[k] = true
				table.insert(candidates, k)
			end
		end
		for _, k in ipairs(team) do
			if not seen[k] then
				seen[k] = true
				table.insert(candidates, k)
			end
		end
		if type(Config.MetaTeam.forceUnits) == "table" then
			for _, k in ipairs(Config.MetaTeam.forceUnits) do
				if type(k) == "string" and ownedMap[k] ~= nil and not seen[k] then
					seen[k] = true
					table.insert(candidates, k)
				end
			end
		end

		for _, charKey in ipairs(candidates) do
			local def = Defs.Chars and Defs.Chars[charKey]
			if def and def.evolved and evoMap[charKey] ~= true and ownedMap[charKey] ~= nil then
				local okReq, req = pcall(Defs.AwakenReq, charKey)
				if okReq and type(req) == "table" and (tonumber(req.medal) or 0) > 0 then
					local haveMedal = tonumber(medalsMap[charKey]) or 0
					if haveMedal < (tonumber(req.medal) or 1) then
						local okCost, oreCost = pcall(Defs.MedalCraftCost, charKey)
						if okCost and type(oreCost) == "number" and oreCost > 0 then
							if ore >= oreCost then
								return { kind = "craftmedal", charKey = charKey, oreCost = oreCost }
							else
								return { kind = "farm_ore", charKey = charKey, needOre = oreCost }
							end
						end
						local okBoss, bossKey = pcall(Defs.MedalBoss, charKey)
						if okBoss and type(bossKey) == "string" and bossKey ~= "" then
							return { kind = "farm_raid_boss", charKey = charKey, bossKey = bossKey }
						end
					end
				end
			end
		end

		return nil
	end

	local function tryRedeemNextCode(data: { [string]: any }): boolean
		if not Config.Codes or not Config.Codes.enabled or type(Config.Codes.list) ~= "table" then
			return false
		end
		local now = os.clock()
		local lv = tonumber(data.level) or 1
		local interval = tonumber(Config.Codes.checkInterval) or 15
		-- Run immediately when player levels up, otherwise throttle by checkInterval
		if lv <= GameState.codes.lastCheckedLevel and (now - GameState.codes.lastCheckAt) < interval then
			return false
		end
		GameState.codes.lastCheckAt = now
		GameState.codes.lastCheckedLevel = lv

		for _, entry in ipairs(Config.Codes.list) do
			local rawCode = if type(entry) == "table" then entry.code elseif type(entry) == "string" then entry else nil
			if type(rawCode) == "string" and rawCode ~= "" then
				local code = string.upper(rawCode)
				local minLv = if type(entry) == "table" then (tonumber(entry.minLevel) or 1) else 1
				local dynamicMin = GameState.codes.lockedUntilLevel[code] or 1
				local reqLv = math.max(minLv, dynamicMin)
				local retryAt = GameState.codes.retryAfter[code] or 0

				if not GameState.codes.done[code] and lv >= reqLv and now >= retryAt then
					GameState.status.state = "Codes"
					GameState.status.action = "Redeeming code: " .. code
					HUD.Refresh(data, paused)
					local ok, res = GameBridge.Invoke("Code", code)
					if ok and type(res) == "table" then
						if res.ok then
							GameState.codes.done[code] = true
							GameState.codes.lastCheckAt = 0 -- Allow redeeming next eligible code on the following tick
							logDebug("Redeemed code: " .. code)
						else
							local msg = string.lower(tostring(res.msg or ""))
							local parsedLv = tonumber(string.match(msg, "level%s*(%d+)") or string.match(msg, "lv%.?%s*(%d+)"))
							if parsedLv and parsedLv > lv then
								GameState.codes.lockedUntilLevel[code] = parsedLv
								logDebug(("Code %s requires Lv.%d (current Lv.%d) — will auto-redeem when reached"):format(code, parsedLv, lv))
							elseif string.find(msg, "already", 1, true)
								or string.find(msg, "used", 1, true)
								or string.find(msg, "claim", 1, true)
								or string.find(msg, "expir", 1, true)
								or string.find(msg, "invalid", 1, true)
								or string.find(msg, "unknown", 1, true)
								or string.find(msg, "not found", 1, true)
							then
								GameState.codes.done[code] = true
								GameState.codes.lastCheckAt = 0
							else
								GameState.codes.retryAfter[code] = now + 60
							end
						end
					else
						GameState.codes.retryAfter[code] = now + 60
					end
					return true
				end
			end
		end
		return false
	end

	local function tryAutoCookAndEat(data: { [string]: any }): boolean
		if not Config.Food or not Config.Food.enabled or not Ramen then
			return false
		end
		local now = os.clock()
		if now < GameState.food.retryAfter then
			return false
		end
		local interval = tonumber(Config.Food.checkInterval) or 10
		if (now - GameState.food.lastCheckAt) < interval then
			return false
		end
		GameState.food.lastCheckAt = now

		local priorityList = type(Config.Food.priority) == "table" and Config.Food.priority or { "parfait", "taiyaki" }
		if #priorityList == 0 then
			return false
		end

		-- Determine current active meal buff and remaining duration
		local activeId: string? = nil
		local activeLeft = 0
		if type(Ramen.Meal) == "function" then
			local okM, mealObj, leftSec = pcall(Ramen.Meal, data)
			if okM and type(mealObj) == "table" and type(mealObj.id) == "string" then
				activeId = mealObj.id
				activeLeft = tonumber(leftSec) or 0
			end
		end

		local activeRank = math.huge
		if activeId and activeLeft > 5 then
			for idx, mId in ipairs(priorityList) do
				if mId == activeId then
					activeRank = idx
					break
				end
			end
		end

		-- Walk priority order (1 = parfait, 2 = taiyaki):
		-- If a higher-priority dish (e.g. parfait) can be cooked or eaten, cook & eat it;
		-- never downgrade an active higher-priority buff (e.g. don't overwrite active parfait with taiyaki).
		for idx, mealId in ipairs(priorityList) do
			if type(mealId) == "string" and mealId ~= "" then
				local haveCount = (type(Ramen.Food) == "function" and tonumber(Ramen.Food(data, mealId))) or 0
				local canCookCount = (type(Ramen.MaxCook) == "function" and tonumber(Ramen.MaxCook(data, mealId))) or 0

				-- 1. If we are already eating this dish with > 5s left and it's top priority, still cook any available parfait in bag if desired?
				-- Only cook when we need to eat it (or have 0 in bag for top-priority parfait)
				local needEat = (idx < activeRank) or (activeId == nil) or (activeLeft <= 5)
				if needEat then
					if haveCount >= 1 then
						GameState.status.state = "AutoFood"
						GameState.status.action = "Eating: " .. mealId
						HUD.Refresh(data, paused)
						local okE, resE = GameBridge.Invoke("Ramen", "eat", mealId)
						if okE and type(resE) == "table" and resE.ok then
							return true
						end
						GameState.food.retryAfter = now + 30
						return false
					elseif canCookCount >= 1 then
						local cookAmt = (idx == 1) and canCookCount or math.min(canCookCount, 5)
						GameState.status.state = "AutoFood"
						GameState.status.action = ("Cooking %dx %s"):format(cookAmt, mealId)
						HUD.Refresh(data, paused)
						local okC, resC = GameBridge.Invoke("Ramen", "cook", mealId, cookAmt)
						if okC and type(resC) == "table" and resC.ok then
							-- Immediately eat on next tick without waiting checkInterval
							GameState.food.lastCheckAt = 0
							return true
						end
						GameState.food.retryAfter = now + 30
						return false
					end
				else
					-- Already have an active buff at this rank or better -> don't fall through to lower-priority dishes
					return false
				end
			end
		end

		return false
	end

	local function tryPowerUpTeam(data: { [string]: any }, team: { string }): boolean
		if not Config.PowerUp.enabled then
			return false
		end

		-- 0. Auto-use Secret / Divine fighter items in inventory bag (default secretMaxPlus=0 -> unlock 1 copy only, keep all dupes in bag)
		if Config.PowerUp.autoUseSecretDivine ~= false and type(Defs.CharKeys) == "table" and type(Pets.SecretStack) == "function" and type(Pets.Eggs) == "function" then
			local now = os.clock()
			local maxPlus = math.clamp(tonumber(Config.PowerUp.secretMaxPlus) or 0, 0, tonumber(Defs.MaxStars) or 5)
			for _, charKey in ipairs(Defs.CharKeys) do
				local def = Defs.Chars and Defs.Chars[charKey]
				if def and (isUnitSecret(charKey, def) or isUnitDivine(charKey, def)) and now >= (GameState.cooldowns.secretUse[charKey] or 0) then
					local okS, stack = pcall(Pets.SecretStack, charKey)
					if okS and type(stack) == "table" and type(stack.key) == "string" then
						local okC, bagCount = pcall(Pets.Eggs, data, stack.key)
						local count = (okC and tonumber(bagCount)) or 0
						local curPlus = getUnitPlus(data, charKey)
						if count >= 1 and curPlus < maxPlus then
							GameState.status.state = "PowerUp"
							GameState.status.action = ("Use Secret/Divine bag: %s (%s)"):format(
								charKey,
								curPlus < 0 and "UNLOCK" or ("+" .. tostring(curPlus))
							)
							local okUse, resUse = GameBridge.Invoke("Level", "secret", charKey)
							if okUse and type(resUse) == "table" and resUse.ok then
								return true
							end
							GameState.cooldowns.secretUse[charKey] = now + 15
						end
					end
				end
			end
		end

		-- Build unified target list: owned Raid team heroes first (to awaken & unlock Raids immediately), then active team
		local raidBuildUnits = getOwnedRaidTeamUnits(data)
		local buildTargets: { string } = {}
		local seenBuild: { [string]: boolean } = {}
		for _, k in ipairs(raidBuildUnits) do
			if not seenBuild[k] then
				seenBuild[k] = true
				table.insert(buildTargets, k)
			end
		end
		for _, k in ipairs(team) do
			if not seenBuild[k] then
				seenBuild[k] = true
				table.insert(buildTargets, k)
			end
		end
		if #buildTargets == 0 then
			return false
		end

		-- 1. Dupe level-up
		if Config.PowerUp.autoDupes and type(data.dupes) == "table" then
			for _, charKey in ipairs(buildTargets) do
				if (tonumber(data.dupes[charKey]) or 0) > 0 then
					GameState.status.state = "PowerUp"
					GameState.status.action = "Dupe level-up: " .. charKey
					local ok, res = GameBridge.Invoke("Level", "dupe", charKey)
					if ok and type(res) == "table" and res.ok then
						return true
					end
				end
			end
		end

		-- 1.5. Auto-craft Awakening Medal with Ore when available
		if Config.AwakenFarm.enabled and Config.AwakenFarm.autoCraftMedal then
			local awkPlan = findAwakenMaterialPlan(data, buildTargets)
			if awkPlan and awkPlan.kind == "craftmedal" then
				GameState.status.state = "AwakenMat"
				GameState.status.action = ("Craft Medal: %s (%d Ore)"):format(awkPlan.charKey, awkPlan.oreCost)
				local ok, res = GameBridge.Invoke("Evolve", awkPlan.charKey, "craftmedal")
				if ok and type(res) == "table" and res.ok then
					return true
				end
			end
		end

		-- 2. Evolve if eligible
		if Config.PowerUp.autoEvolve then
			local evoMap = type(data.evo) == "table" and data.evo or {}
			for _, charKey in ipairs(buildTargets) do
				if evoMap[charKey] ~= true and Defs.Chars and Defs.Chars[charKey] and Defs.Chars[charKey].evolved then
					local canEvo = false
					if type(Defs.AwakenNeeds) == "function" then
						local okN, needs = pcall(Defs.AwakenNeeds, data, charKey)
						if okN and type(needs) == "table" and #needs > 0 then
							canEvo = true
							for _, req in ipairs(needs) do
								if type(req) ~= "table" or req.ok ~= true then
									canEvo = false
									break
								end
							end
						end
					end
					if canEvo then
						GameState.status.state = "PowerUp"
						GameState.status.action = "Evolving: " .. charKey
						local ok, res = GameBridge.Invoke("Evolve", charKey)
						if ok and type(res) == "table" and res.ok then
							return true
						end
					end
				end
			end
		end

		-- 3. Scroll level-up: prioritize unawakened Raid team heroes first, then lowest-level unit in buildTargets
		if Config.PowerUp.autoScrolls and type(data.scrolls) == "table" then
			local evoMap = type(data.evo) == "table" and data.evo or {}
			local lvMap = type(data.lv) == "table" and data.lv or {}
			for _, scrollKind in ipairs({ "m", "l", "s" }) do
				local count = tonumber(data.scrolls[scrollKind]) or 0
				if count > 0 then
					local targetKey: string? = nil
					local lowestLv = math.huge
					-- 3A. First level up unawakened heroes from owned Raid teams so they hit Awakening level ASAP
					for _, charKey in ipairs(raidBuildUnits) do
						local def = Defs.Chars and Defs.Chars[charKey]
						if def and def.evolved ~= nil and evoMap[charKey] ~= true then
							local lv = tonumber(lvMap[charKey]) or 1
							local needLv = 999
							if type(Defs.AwakenReq) == "function" then
								local okR, req = pcall(Defs.AwakenReq, charKey)
								if okR and type(req) == "table" and tonumber(req.lv) then
									needLv = tonumber(req.lv) :: number
								end
							end
							if lv < needLv and lv < lowestLv then
								lowestLv = lv
								targetKey = charKey
							end
						end
					end
					-- 3B. Otherwise pick lowest-level unit across buildTargets (active team + owned Raid teams)
					if not targetKey then
						targetKey = buildTargets[1]
						lowestLv = math.huge
						for _, charKey in ipairs(buildTargets) do
							local lv = tonumber(lvMap[charKey]) or 1
							if lv < lowestLv then
								lowestLv = lv
								targetKey = charKey
							end
						end
					end
					if targetKey then
						GameState.status.state = "PowerUp"
						GameState.status.action = ("Scroll (%s) -> %s"):format(scrollKind, targetKey)
						local ok, res = GameBridge.Invoke("Level", "scroll", targetKey, scrollKind, math.min(count, 5))
						if ok and type(res) == "table" and res.ok then
							return true
						end
					end
				end
			end
		end

		return false
	end

	local PixelmasHelper = {
		lastRunAt = 0,
		failUntil = {} :: { [string]: number },
	}

	function PixelmasHelper.getNowUnix(): number
		if type(ServerClock) == "table" and type(ServerClock.Now) == "function" then
			local ok, t = pcall(ServerClock.Now)
			if ok and type(t) == "number" and t > 0 then
				return t
			end
		end
		return os.time()
	end

	function PixelmasHelper.isOpen(): boolean
		if not (Config.Pixelmas and Config.Pixelmas.enabled and type(Pixelmas) == "table") then
			return false
		end
		if type(Pixelmas.Enabled) == "table" and type(Pixelmas.Enabled.Get) == "function" then
			local okEn, en = pcall(function()
				return Pixelmas.Enabled:Get()
			end)
			if okEn and en == false then
				return false
			end
		end
		if type(Pixelmas.IsOpen) == "function" then
			local okO, open = pcall(Pixelmas.IsOpen, PixelmasHelper.getNowUnix())
			if okO and type(open) == "boolean" then
				return open
			end
		end
		return true
	end

	function PixelmasHelper.getDay(): number
		local secPerDay = (type(Pixelmas) == "table" and tonumber(Pixelmas.SecondsPerDay)) or 86400
		return math.floor(PixelmasHelper.getNowUnix() / secPerDay)
	end

	function PixelmasHelper.getRows(data: { [string]: any }, day: number): { { [string]: any } }?
		if type(Pixelmas) ~= "table" or type(Pixelmas.Rows) ~= "function" then
			return nil
		end
		local ok, rows = pcall(Pixelmas.Rows, data.quest, data.pixelmas, day)
		if ok and type(rows) == "table" then
			return rows
		end
		return nil
	end

	function PixelmasHelper.needsKrampusRaid(data: { [string]: any }): boolean
		if not PixelmasHelper.isOpen() then
			return false
		end
		if not (type(Raid) == "table" and type(Raid.Bosses) == "table" and Raid.Bosses.krampus ~= nil) then
			return false
		end
		if Config.Pixelmas.farmKrampusAlways == true then
			return true
		end
		if Config.Pixelmas.autoKrampusQuest == false then
			return false
		end
		local day = PixelmasHelper.getDay()
		local rows = PixelmasHelper.getRows(data, day)
		if rows then
			for _, row in ipairs(rows) do
				if type(row) == "table" and row.stat == "krampus" and not row.claimed then
					local prog = tonumber(row.progress) or 0
					local goal = tonumber(row.goal) or 1
					if prog < goal then
						return true
					end
				end
			end
		end
		return false
	end

	function PixelmasHelper.tryRun(data: { [string]: any }): boolean
		if not PixelmasHelper.isOpen() then
			return false
		end
		local now = os.clock()
		local cd = tonumber(Config.Pixelmas.actionCooldown) or 2.0
		if now - PixelmasHelper.lastRunAt < cd then
			return false
		end
		local failCd = tonumber(Config.Pixelmas.failureCooldown) or 15
		local day = PixelmasHelper.getDay()

		-- 1. Auto-Claim Pixelmas Daily Quests + All-Five Bonus (rows 1..6)
		if Config.Pixelmas.autoClaimQuests ~= false then
			local rows = PixelmasHelper.getRows(data, day)
			if rows then
				for idx, row in ipairs(rows) do
					if type(row) == "table" and not row.claimed then
						local prog = tonumber(row.progress) or 0
						local goal = tonumber(row.goal) or 1
						local fk = "claim_" .. tostring(idx)
						if prog >= goal and now >= (PixelmasHelper.failUntil[fk] or 0) then
							PixelmasHelper.lastRunAt = now
							GameState.status.state = "Pixelmas"
							GameState.status.action = ("Claim Pixelmas quest #%d (%s)"):format(idx, tostring(row.title or row.stat or ""))
							HUD.Refresh(data, paused)
							local ok, res = GameBridge.Invoke("PixelmasClaim", day, idx)
							if ok and (res == true or (type(res) == "table" and res.ok)) then
								return true
							end
							PixelmasHelper.failUntil[fk] = os.clock() + failCd
							return false
						end
					end
				end
			end
		end

		local pmData = type(data.pixelmas) == "table" and data.pixelmas or {}
		local shards = tonumber(pmData.shards) or 0

		-- 1B. Auto-Open Pixelmas Advent Presents (free unlocked "new" gifts only; skips Robux "missed" gifts)
		local presents = type(Pixelmas.Presents) == "table" and Pixelmas.Presents or nil
		if presents then
			local nowP = PixelmasHelper.getNowUnix()
			if type(presents.Clock) == "function" then
				local okClk, tClk = pcall(presents.Clock, nowP)
				if okClk and type(tClk) == "number" then
					nowP = tClk
				end
			end

			if Config.Pixelmas.autoOpenGifts ~= false
				and type(presents.Live) == "function"
				and type(presents.GiftState) == "function"
				and type(presents.Gifts) == "table"
			then
				local okGLive, gLive = pcall(presents.Live, presents.PresentsOn, nowP)
				if okGLive and gLive == true then
					for slotIdx = 1, #presents.Gifts do
						local fk = "gift_" .. tostring(slotIdx)
						if now >= (PixelmasHelper.failUntil[fk] or 0) then
							local okSt, gState = pcall(presents.GiftState, pmData, slotIdx, nowP)
							if okSt and gState == "new" then
								PixelmasHelper.lastRunAt = now
								GameState.status.state = "Pixelmas"
								GameState.status.action = ("Open Pixelmas Gift #%d"):format(slotIdx)
								HUD.Refresh(data, paused)
								local ok, res = GameBridge.Invoke("PixelmasGift", slotIdx)
								if ok and (res == true or (type(res) == "table" and res.ok)) then
									return true
								end
								PixelmasHelper.failUntil[fk] = os.clock() + failCd
								return false
							end
						end
					end
				end
			end

			-- 1C. Auto-Stamp Pixelmas Bingo (uses earned stamps in bank; prioritizes diagonal cells first for bonus rewards)
			if Config.Pixelmas.autoBingoStamp ~= false
				and type(presents.Live) == "function"
				and type(presents.BingoOf) == "function"
			then
				local okBLive, bLive = pcall(presents.Live, presents.BingoOn, nowP)
				if okBLive and bLive == true then
					local okB, bingo = pcall(presents.BingoOf, pmData)
					local maxCards = (type(presents.CardPrizes) == "table" and #presents.CardPrizes > 0) and #presents.CardPrizes or 2
					if okB and type(bingo) == "table" and (tonumber(bingo.cards) or 0) < maxCards and (tonumber(bingo.bank) or 0) > 0 then
						local cardMask = tonumber(bingo.card) or 0
						local pickOrder = { 1, 7, 13, 19, 25, 5, 9, 17, 21, 2, 3, 4, 6, 8, 10, 11, 12, 14, 15, 16, 18, 20, 22, 23, 24 }
						for _, cellIdx in ipairs(pickOrder) do
							local fk = "bingo_" .. tostring(cellIdx)
							if not bit32.btest(cardMask, 2 ^ (cellIdx - 1)) and now >= (PixelmasHelper.failUntil[fk] or 0) then
								PixelmasHelper.lastRunAt = now
								GameState.status.state = "Pixelmas"
								GameState.status.action = ("Stamp Pixelmas Bingo #%d (bank=%d)"):format(cellIdx, tonumber(bingo.bank) or 0)
								HUD.Refresh(data, paused)
								local ok, res = GameBridge.Invoke("PixelmasStamp", cellIdx)
								if ok and (res == true or (type(res) == "table" and res.ok)) then
									return true
								end
								PixelmasHelper.failUntil[fk] = os.clock() + failCd
								return false
							end
						end
					end
				end
			end
		end

		-- 2. Auto-Buy Pixelmas Shop items by shopPriority
		local anyShopRemaining = false
		if Config.Pixelmas.autoBuyShop ~= false and type(Pixelmas.Shop) == "table" then
			local byId: { [string]: any } = {}
			for _, item in ipairs(Pixelmas.Shop) do
				if type(item) == "table" and type(item.Id) == "string" then
					byId[item.Id] = item
				end
			end
			local order = type(Config.Pixelmas.shopPriority) == "table" and Config.Pixelmas.shopPriority or {}
			for _, itemId in ipairs(order) do
				local item = byId[itemId]
				if item then
					local price = 0
					if type(item.Price) == "table" and type(item.Price.Get) == "function" then
						local okP, p = pcall(function() return item.Price:Get() end)
						price = (okP and tonumber(p)) or 0
					elseif type(item.Price) == "table" then
						price = tonumber(item.Price.Value) or 0
					else
						price = tonumber(item.Price) or 0
					end

					local limit = 0
					if type(item.Limit) == "table" and type(item.Limit.Get) == "function" then
						local okL, l = pcall(function() return item.Limit:Get() end)
						limit = (okL and tonumber(l)) or 0
					elseif type(item.Limit) == "table" then
						limit = tonumber(item.Limit.Value) or 0
					else
						limit = tonumber(item.Limit) or 0
					end

					local bought = 0
					if type(Pixelmas.Purchased) == "function" then
						local okB, b = pcall(Pixelmas.Purchased, pmData, item.Id, item.Daily, day)
						bought = (okB and tonumber(b)) or 0
					end

					if limit > 0 and bought < limit then
						anyShopRemaining = true
						local fk = "buy_" .. item.Id
						if price > 0 and shards >= price and now >= (PixelmasHelper.failUntil[fk] or 0) then
							PixelmasHelper.lastRunAt = now
							GameState.status.state = "Pixelmas"
							GameState.status.action = ("Buy Pixelmas: %s (%d Shards)"):format(tostring(item.Name or item.Id), price)
							HUD.Refresh(data, paused)
							local ok, res = GameBridge.Invoke("PixelmasBuy", day, item.Id, bought, price)
							if ok and (res == true or (type(res) == "table" and res.ok)) then
								return true
							end
							PixelmasHelper.failUntil[fk] = os.clock() + failCd
							return false
						end
					end
				end
			end
		end

		-- 3. Auto-Open Pixelmas Crystal (once priority shop items are bought, or immediately if saveForShopBeforeCrystal = false)
		if Config.Pixelmas.autoOpenCrystal ~= false
			and (Config.Pixelmas.saveForShopBeforeCrystal == false or not anyShopRemaining)
			and type(Pixelmas.CrystalPrice) == "function"
			and now >= (PixelmasHelper.failUntil.crystal or 0)
		then
			local okCP, cPrice = pcall(Pixelmas.CrystalPrice)
			local cost = (okCP and tonumber(cPrice)) or 200
			if cost > 0 and shards >= cost then
				local opened = tonumber(pmData.opened) or 0
				PixelmasHelper.lastRunAt = now
				GameState.status.state = "Pixelmas"
				GameState.status.action = ("Open Pixelmas Crystal (%d Shards)"):format(cost)
				HUD.Refresh(data, paused)
				local ok, res = GameBridge.Invoke("PixelmasCrystal", 1, opened, nil, cost)
				if ok and (res == true or (type(res) == "table" and res.ok)) then
					return true
				end
				PixelmasHelper.failUntil.crystal = os.clock() + failCd
				return false
			end
		end

		return false
	end

	local AutoTrade = {
		inTrade = false,
		session = nil :: { [string]: any }?,
		incoming = {} :: { [number]: { name: string, expires: number } },
		lastBeaconAt = 0,
		lastFindAt = 0,
		lastAskAt = 0,
		lastAddAt = 0,
		lastReadyAt = 0,
		tradeOpenedAt = 0,
		beaconBusy = false,
		findBusy = false,
		tradeItemsMod = nil :: any,
		tradeItemsChecked = false,
		tpSvc = nil :: any,
	}

	function AutoTrade.normName(s: any): string
		return string.lower(tostring(s or "")):gsub("^%s+", ""):gsub("%s+$", "")
	end

	function AutoTrade.getTradeItems(): any
		if not AutoTrade.tradeItemsChecked then
			AutoTrade.tradeItemsChecked = true
			AutoTrade.tradeItemsMod = safeRequireAny(SharedFolder, { "TradeItems" }, 2)
		end
		return AutoTrade.tradeItemsMod
	end

	function AutoTrade.getTeleportService(): any
		if not AutoTrade.tpSvc then
			local ok, svc = pcall(game.GetService, game, "TeleportService")
			if ok and svc then
				AutoTrade.tpSvc = svc
			end
		end
		return AutoTrade.tpSvc
	end

	function AutoTrade.getScriptKey(): string
		if type(env.SCRIPT_KEY) == "string" and env.SCRIPT_KEY ~= "" then
			return env.SCRIPT_KEY
		end
		return ""
	end

	function AutoTrade.isAllowedSender(name: string): boolean
		local cfg = Config.AutoTrade
		local list = type(cfg) == "table" and cfg.allowedSenders or nil
		if type(list) ~= "table" or #list == 0 then
			return true
		end
		local target = AutoTrade.normName(name)
		for _, allowed in ipairs(list) do
			if AutoTrade.normName(allowed) == target then
				return true
			end
		end
		return false
	end

	function AutoTrade.Attach(m: any)
		local re = getEvent("TradeEv")
		if not re then
			return
		end
		m:Give(re.OnClientEvent:Connect(function(kind: string, payload: any)
			if kind == "request" and type(payload) == "table" then
				local fromId = tonumber(payload.fromId)
				if fromId then
					AutoTrade.incoming[fromId] = {
						name = tostring(payload.from or ""),
						expires = os.clock() + (tonumber(payload.time) or 30),
					}
				end
			elseif kind == "open" and type(payload) == "table" then
				AutoTrade.inTrade = true
				AutoTrade.session = payload
				AutoTrade.tradeOpenedAt = os.clock()
				AutoTrade.lastAddAt = 0
				AutoTrade.lastReadyAt = 0
				UILog.push("INFO", "[AutoTrade] Trade window opened")
			elseif kind == "update" and type(payload) == "table" then
				AutoTrade.inTrade = true
				AutoTrade.session = payload
			elseif kind == "done" then
				AutoTrade.inTrade = false
				AutoTrade.session = nil
				UILog.push("OK", "[AutoTrade] Trade completed!")
			elseif kind == "closed" or kind == "failed" or kind == "declined" then
				AutoTrade.inTrade = false
				AutoTrade.session = nil
				local msg = (type(payload) == "table" and (payload.msg or payload.by)) and tostring(payload.msg or payload.by) or kind
				UILog.push("WARN", "[AutoTrade] Trade ended (" .. kind .. "): " .. msg)
			end
		end))
	end

	function AutoTrade.collectSendable(data: { [string]: any }, session: { [string]: any }?): ({ { kind: string, key: string, count: number? } }, number)
		local cfg = Config.AutoTrade
		local cats = type(cfg.categories) == "table" and cfg.categories or {}
		local protectLocked = cfg.protectLocked ~= false
		local protectShiny = cfg.protectShinyPets == true
		local minGearR = tonumber(cfg.minGearRarity) or 4
		local ti = AutoTrade.getTradeItems()

		local you = (type(session) == "table" and type(session.you) == "table") and session.you or {}
		local inOffer: { [string]: boolean } = {}
		local eggsInOffer: { [string]: number } = {}
		local offeredCount = 0

		for _, v in ipairs(type(you.gear) == "table" and you.gear or {}) do
			if type(v) == "table" and type(v.id) == "string" then
				inOffer["gear:" .. v.id] = true
				offeredCount += 1
			end
		end
		for _, v in ipairs(type(you.pets) == "table" and you.pets or {}) do
			if type(v) == "table" and type(v.id) == "string" then
				inOffer["pet:" .. v.id] = true
				offeredCount += 1
			end
		end
		for _, v in ipairs(type(you.chars) == "table" and you.chars or {}) do
			if type(v) == "string" then
				inOffer["char:" .. v] = true
				offeredCount += 1
			end
		end
		for _, v in ipairs(type(you.eggs) == "table" and you.eggs or {}) do
			if type(v) == "table" and type(v.k) == "string" then
				eggsInOffer[v.k] = (eggsInOffer[v.k] or 0) + (tonumber(v.n) or 0)
				offeredCount += 1
			end
		end

		local items: { { kind: string, key: string, count: number? } } = {}

		-- 1. Chars (fighter duplicates: owned[charKey] >= 1 and Defs.CharTradeable)
		if cats.chars == true and type(data.owned) == "table" and type(Defs.Chars) == "table" and type(Defs.CharTradeable) == "function" then
			for charKey, cnt in pairs(data.owned) do
				if type(charKey) == "string"
					and (tonumber(cnt) or 0) >= 1
					and Defs.Chars[charKey] ~= nil
					and not inOffer["char:" .. charKey]
				then
					local okT, canT = pcall(Defs.CharTradeable, charKey)
					if okT and canT == true then
						table.insert(items, { kind = "char", key = charKey })
					end
				end
			end
		end

		-- 2. Gear (unworn, unlocked, not smithPending, Meta.GearTradeable, not TradeItems.IsGearBlocked)
		if cats.gear == true and type(data.gear) == "table" and type(Meta.GearTradeable) == "function" then
			local smithId = (type(data.smithPending) == "table" and type(data.smithPending.id) == "string") and data.smithPending.id or nil
			for gid, gObj in pairs(data.gear) do
				if type(gid) == "string"
					and type(gObj) == "table"
					and not inOffer["gear:" .. gid]
					and gid ~= smithId
					and (not protectLocked or gObj.lk ~= true)
					and (tonumber(gObj.r) or 0) >= minGearR
				then
					local worn = false
					if type(Meta.Wearer) == "function" then
						local okW, w = pcall(Meta.Wearer, data, gid)
						worn = okW and w ~= nil
					end
					if not worn then
						local okT, canT = pcall(Meta.GearTradeable, gObj)
						local blocked = false
						if ti and type(ti.IsGearBlocked) == "function" then
							local okB, b = pcall(ti.IsGearBlocked, gObj)
							blocked = okB and b == true
						end
						if okT and canT == true and not blocked then
							table.insert(items, { kind = "gear", key = gid })
						end
					end
				end
			end
		end

		-- 3. Pets (unequipped, unlocked, optional shiny protection, not TradeItems.IsPetBlocked)
		if cats.pets == true and type(data.petBag) == "table" and type(Pets.Def) == "function" then
			local eqPetId = type(data.petId) == "string" and data.petId or ""
			for pid, pObj in pairs(data.petBag) do
				if type(pid) == "string"
					and type(pObj) == "table"
					and pid ~= eqPetId
					and not inOffer["pet:" .. pid]
					and (not protectLocked or pObj.lk ~= true)
					and (not protectShiny or pObj.sh == nil)
				then
					local okD, pDef = pcall(Pets.Def, pObj.k)
					local blocked = false
					if ti and type(ti.IsPetBlocked) == "function" then
						local okB, b = pcall(ti.IsPetBlocked, pObj)
						blocked = okB and b == true
					end
					if okD and pDef ~= nil and not blocked then
						table.insert(items, { kind = "pet", key = pid })
					end
				end
			end
		end

		-- 4. Eggs / Stacks (Pets.Stacks: not bound, not blocked, winter_egg requires paidOk, random pass requires canTradeVouchers)
		if cats.eggs == true and type(Pets.Stacks) == "table" and type(Pets.Eggs) == "function" then
			local canVouchers = type(session) == "table" and session.canTradeVouchers == true
			for _, st in ipairs(Pets.Stacks) do
				if type(st) == "table" and type(st.key) == "string" and not st.bound then
					local blocked = false
					if ti and type(ti.IsStackBlocked) == "function" then
						local okB, b = pcall(ti.IsStackBlocked, st.key)
						blocked = okB and b == true
					end
					local isRandPass = false
					if type(Defs.IsRandomPass) == "function" then
						local okRP, rp = pcall(Defs.IsRandomPass, st.pass)
						isRandPass = okRP and rp == true
					end
					local allowed = (not blocked)
						and (st.key ~= "winter_egg" or data.paidOk == true)
						and (not isRandPass or canVouchers)
					if allowed then
						local okE, have = pcall(Pets.Eggs, data, st.key)
						local rem = (okE and tonumber(have) or 0) - (eggsInOffer[st.key] or 0)
						if rem > 0 then
							table.insert(items, { kind = "egg", key = st.key, count = rem })
						end
					end
				end
			end
		end

		return items, offeredCount
	end

	function AutoTrade.publishBeacon()
		if AutoTrade.beaconBusy then
			return
		end
		local key = AutoTrade.getScriptKey()
		local base = tostring(Config.AutoTrade.beaconBaseUrl or "")
		if key == "" or base == "" or game.JobId == "" then
			return
		end
		AutoTrade.beaconBusy = true
		AutoTrade.lastBeaconAt = os.clock()
		local url = ("%s/trade/beacon?key=%s&user=%s&uid=%d&place=%d&job=%s"):format(
			base:gsub("/+$", ""),
			HttpService:UrlEncode(key),
			HttpService:UrlEncode(LocalPlayer.Name),
			LocalPlayer.UserId,
			game.PlaceId,
			HttpService:UrlEncode(game.JobId)
		)
		task.spawn(function()
			local ok, body = pcall(function()
				return game:HttpGet(url)
			end)
			AutoTrade.beaconBusy = false
			if not ok or type(body) ~= "string" then
				logWarn("[AutoTrade] Beacon update failed: " .. tostring(body))
			end
		end)
	end

	function AutoTrade.findAndHop(targetName: string)
		if AutoTrade.findBusy then
			return
		end
		local key = AutoTrade.getScriptKey()
		local base = tostring(Config.AutoTrade.beaconBaseUrl or "")
		if key == "" or base == "" then
			return
		end
		AutoTrade.findBusy = true
		AutoTrade.lastFindAt = os.clock()
		local url = ("%s/trade/find?key=%s&user=%s"):format(
			base:gsub("/+$", ""),
			HttpService:UrlEncode(key),
			HttpService:UrlEncode(targetName)
		)
		task.spawn(function()
			local ok, body = pcall(function()
				return game:HttpGet(url)
			end)
			AutoTrade.findBusy = false
			if not ok or type(body) ~= "string" or body == "" then
				return
			end
			local okDec, res = pcall(HttpService.JSONDecode, HttpService, body)
			if not okDec or type(res) ~= "table" or res.ok ~= true then
				return
			end
			local jobId = type(res.job) == "string" and res.job or ""
			local placeId = tonumber(res.place) or game.PlaceId
			if jobId == "" or jobId == game.JobId then
				return
			end
			local tpSvc = AutoTrade.getTeleportService()
			if not tpSvc then
				return
			end
			UILog.push("OK", ("[AutoTrade] Found %s in server %s — hopping..."):format(tostring(res.user or targetName), string.sub(jobId, 1, 8)))
			local okTp, errTp = pcall(function()
				tpSvc:TeleportToPlaceInstance(placeId, jobId, LocalPlayer)
			end)
			if not okTp then
				logWarn("[AutoTrade] Teleport failed: " .. tostring(errTp))
			end
		end)
	end

	function AutoTrade.Step(data: { [string]: any }): boolean
		local cfg = Config.AutoTrade
		if type(cfg) ~= "table" or cfg.enabled ~= true then
			return false
		end
		if data.tradeOk == false then
			return false
		end
		if type(data.verify) == "table" and data.verify.Trade then
			return false
		end
		local ti = AutoTrade.getTradeItems()
		if ti and type(ti.Enabled) == "table" and type(ti.Enabled.Get) == "function" then
			local okEn, en = pcall(function()
				return ti.Enabled:Get()
			end)
			if okEn and en == false then
				return false
			end
		end

		local now = os.clock()
		local targetNorm = AutoTrade.normName(cfg.targetUsername)
		local selfNorm = AutoTrade.normName(LocalPlayer.Name)
		local rawRole = string.lower(tostring(cfg.role or "auto"))
		local isReceiver: boolean
		if rawRole == "receiver" then
			isReceiver = true
		elseif rawRole == "sender" then
			isReceiver = false
		else
			if targetNorm == "" then
				return false
			end
			isReceiver = (selfNorm ~= "" and selfNorm == targetNorm)
		end

		if isReceiver then
			local beaconInt = math.max(15, tonumber(cfg.beaconInterval) or 45)
			if now - AutoTrade.lastBeaconAt >= beaconInt then
				AutoTrade.publishBeacon()
			end

			if AutoTrade.inTrade and type(AutoTrade.session) == "table" then
				GameState.status.state = "AutoTrade"
				GameState.status.action = "Receiver: in trade session..."
				HUD.Refresh(data, paused)
				if AutoTrade.session.themReady == true and AutoTrade.session.youReady ~= true and (now - AutoTrade.lastReadyAt >= 1.5) then
					AutoTrade.lastReadyAt = now
					GameBridge.Invoke("Trade", "ready", true)
				end
				return true
			end

			for fromId, req in pairs(AutoTrade.incoming) do
				if now >= req.expires then
					AutoTrade.incoming[fromId] = nil
				elseif AutoTrade.isAllowedSender(req.name) then
					AutoTrade.incoming[fromId] = nil
					GameState.status.state = "AutoTrade"
					GameState.status.action = "Accepting trade from " .. req.name
					HUD.Refresh(data, paused)
					UILog.push("OK", "[AutoTrade] Accepting trade from " .. req.name)
					GameBridge.Invoke("Trade", "yes", fromId)
					return true
				end
			end

			return false
		end

		-- Sender role
		if targetNorm == "" or targetNorm == selfNorm then
			return false
		end

		local items, offeredCount = AutoTrade.collectSendable(data, AutoTrade.session)
		local maxItems = math.max(1, tonumber(cfg.maxItemsPerTrade) or 12)

		if AutoTrade.inTrade and type(AutoTrade.session) == "table" then
			GameState.status.state = "AutoTrade"
			if #items > 0 and offeredCount < maxItems and (now - AutoTrade.lastAddAt >= 0.4) then
				local item = items[1]
				AutoTrade.lastAddAt = now
				GameState.status.action = ("Sending %s: %s"):format(item.kind, item.key)
				HUD.Refresh(data, paused)
				if item.kind == "egg" then
					GameBridge.Invoke("Trade", "add", "egg", item.key, item.count or 1)
				else
					GameBridge.Invoke("Trade", "add", item.kind, item.key)
				end
				return true
			elseif offeredCount > 0 and AutoTrade.session.youReady ~= true and (now - AutoTrade.lastReadyAt >= 1.5) then
				AutoTrade.lastReadyAt = now
				GameState.status.action = ("Ready (%d items) -> %s"):format(offeredCount, tostring(cfg.targetUsername))
				HUD.Refresh(data, paused)
				GameBridge.Invoke("Trade", "ready", true)
				return true
			elseif offeredCount == 0 and #items == 0 and (now - AutoTrade.tradeOpenedAt >= 10) then
				GameBridge.Invoke("Trade", "cancel")
			else
				GameState.status.action = ("Waiting on %s (%d items)"):format(tostring(cfg.targetUsername), offeredCount)
				HUD.Refresh(data, paused)
			end
			return true
		end

		if #items == 0 then
			return false
		end

		local targetPlayer: Player? = nil
		for _, p in ipairs(Players:GetPlayers()) do
			if AutoTrade.normName(p.Name) == targetNorm then
				targetPlayer = p
				break
			end
		end

		if targetPlayer then
			local askCd = math.max(3, tonumber(cfg.askCooldown) or 8)
			if now - AutoTrade.lastAskAt >= askCd then
				AutoTrade.lastAskAt = now
				GameState.status.state = "AutoTrade"
				GameState.status.action = ("Asking %s (%d items ready)"):format(targetPlayer.Name, #items)
				HUD.Refresh(data, paused)
				UILog.push("INFO", ("[AutoTrade] Asking %s to trade (%d items ready)"):format(targetPlayer.Name, #items))
				GameBridge.Invoke("Trade", "ask", targetPlayer.UserId)
				return true
			end
			return false
		end

		local tpCd = math.max(10, tonumber(cfg.teleportCooldown) or 25)
		if now - AutoTrade.lastFindAt >= tpCd then
			AutoTrade.findAndHop(tostring(cfg.targetUsername))
		end
		return false
	end

	local warnedNilData = false
	local function step(myRun: number)
		local data = GameState.GetData()
		if not data then
			GameState.status.state = "Waiting"
			GameState.status.action = "Waiting for UI.Data()..."
			if not warnedNilData and (os.clock() - GameState.startedAt) >= 8 then
				warnedNilData = true
				warn("[APL_Kaitun] GameUI.Data() has been nil for 8s — this executor's require() may not share the game's live ModuleScript cache.")
			end
			HUD.Refresh(nil, paused)
			return
		end
		warnedNilData = false

		-- Priority 0 Check: Boss Rush (Tailed Beast Rush) preempts Raid/Story as soon as cooldown is 0
		-- Keep wantBossRush latched during BossRushPrep so temporary power dip during SetTeam -> Gear equip never causes team ping-pong
		local inBossRushNow = isInBossRushNow()
		local nowStep = os.clock()
		if GameState.bossRushPrepping and not inBossRushNow and nowStep >= GameState.bossRushPrepUntil then
			-- Prep timed out without entering Boss Rush -> apply backoff so we never re-trigger immediately
			GameState.bossRushPrepping = false
			GameState.bossRushPrepUntil = 0
			local lossCd = tonumber(Config.BossRush.lossCooldown) or 1200
			GameState.fallback.bossRushFailedUntil = nowStep + lossCd
			GameState.fallback.bossRushFailedPower = math.max(getTeamPowerSafe(data), GameState.bossRushTriggerPower, 41500)
		end
		local preppingBossRush = (not inBossRushNow) and GameState.bossRushPrepping and (nowStep < GameState.bossRushPrepUntil)
		local bossRushReadyNow = (not inBossRushNow) and (not preppingBossRush) and isBossRushReady(data)
		if bossRushReadyNow then
			GameState.bossRushPrepping = true
			GameState.bossRushPrepUntil = nowStep + 25
			GameState.bossRushTriggerPower = getTeamPowerSafe(data)
			preppingBossRush = true
		end
		local wantBossRush = Config.BossRush.enabled and (inBossRushNow or preppingBossRush or bossRushReadyNow)

		-- Strict Raid Team Rotation (MrGuider): only enter a Raid if all 4 heroes of its recommended team are owned & Awakened
		local strictMode = Config.Raid.strictRaidTeams == true
		local rotBoss: string? = nil
		local rotTeam: { string }? = nil
		if Config.Raid.enabled and strictMode then
			rotBoss, rotTeam = pickRotatedRaid(data)
		end

		local curTeamRaw = type(data.team) == "table" and data.team or {}
		local endgameReadyPre = resolveEndgameTeam(data) ~= nil
		local awkPre = findAwakenMaterialPlan(data, curTeamRaw)
		local medalBossPre = (awkPre and awkPre.kind == "farm_raid_boss") and tostring(awkPre.bossKey) or nil
		local medalBossTeamPre = medalBossPre and getReadyTeamForRaidBoss(data, medalBossPre) or nil
		local needMedalPre = Config.AwakenFarm.enabled
			and (Config.AwakenFarm.autoFarmMedalBoss or endgameReadyPre)
			and medalBossPre ~= nil
			and (not strictMode or medalBossTeamPre ~= nil)

		local raidViablePre = canTryRaidNormal(data)
		local gearPre = (not needMedalPre and Config.Raid.enabled and raidViablePre and (not strictMode or rotBoss ~= nil))
			and findGearProgressionTarget(data, curTeamRaw) or nil
		local wantRaidPre = (not wantBossRush) and (if strictMode
			then ((needMedalPre and raidViablePre) or (Config.Raid.enabled and raidViablePre and rotBoss ~= nil and (gearPre == nil or gearPre.mode == "raid")))
			else ((needMedalPre and raidViablePre) or (Config.Raid.enabled and raidViablePre and (gearPre == nil or gearPre.mode == "raid"))))

		local overridePinnedTeam: { string }? = nil
		if wantBossRush then
			overridePinnedTeam = pickBossRushTeam(data)
		elseif wantRaidPre then
			if needMedalPre and medalBossTeamPre then
				overridePinnedTeam = medalBossTeamPre
			elseif strictMode and rotTeam then
				overridePinnedTeam = rotTeam
			elseif not strictMode then
				local upcomingBoss = if needMedalPre
					then tostring(awkPre.bossKey)
					elseif gearPre and gearPre.bossKey then tostring(gearPre.bossKey)
					else tostring(Config.Raid.bossKey or Raid.BossKey or "raid_gun")
				if upcomingBoss == "raid_gun" then
					overridePinnedTeam = Config.MetaTeam.forceUnits
				end
			end
		end

		-- Update team summary for HUD
		local optTeam, roleCounts, needsSwap = buildOptimalMetaTeam(data, overridePinnedTeam)
		local activeTeam = (type(data.team) == "table" and #data.team > 0) and data.team or optTeam
		GameState.status.teamSummary = #optTeam > 0 and table.concat(optTeam, " | ") or "-"

		if paused then
			HUD.Refresh(data, paused)
			return
		end

		-- Priority 1: Tutorial (Fresh Account: tut=0 -> "pull" free 10x -> tut=1 -> "done" +500 gems -> tut=2)
		local tutStep = tonumber(data.tut) or 2
		if Config.Tutorial.enabled and tutStep < 2 then
			GameState.status.state = "Tutorial"
			if tutStep == 0 then
				GameState.status.action = "Tutorial: claiming free 10x pull..."
				HUD.Refresh(data, paused)
				local okPull, resPull = GameBridge.Invoke("Tutorial", "pull")
				if okPull and type(resPull) == "table" and (resPull.ok or resPull.used) then
					data.tut = 1
				end
			end
			if not active or runId ~= myRun then
				return
			end
			GameState.status.action = "Tutorial: finishing & claiming gems..."
			HUD.Refresh(data, paused)
			local okDone, resDone = GameBridge.Invoke("Tutorial", "done")
			if okDone and type(resDone) == "table" and resDone.ok then
				data.tut = 2
				pcall(TutorialUI.Skip)
				pcall(TutorialUI.Go)
			end
			return
		elseif Config.Tutorial.enabled and type(TutorialUI.Active) == "function" then
			local okAct, isTutAct = pcall(TutorialUI.Active)
			if okAct and isTutAct == true then
				pcall(TutorialUI.Skip)
				pcall(TutorialUI.Go)
			end
		end

		-- Priority 1.5: Cross-Server Auto-Trade (Sender / Receiver)
		if AutoTrade.Step(data) then
			return
		end

		-- Priority 2: Apply battle settings (non-blocking cooldown so server-rejected pass speed cannot stall loop)
		ensureGameSettings(data)

		-- Priority 3: Claim All Rewards (Daily, Quests, Achievements, Milestones)
		if Config.Claim.enabled and (os.clock() - GameState.lastClaimAt >= Config.Runtime.claimInterval) then
			GameState.lastClaimAt = os.clock()
			local shouldClaim = true
			if type(Meta.Claimable) == "function" then
				local okC, hasAny = pcall(Meta.Claimable, data)
				if okC and hasAny == false then
					shouldClaim = false
				end
			end
			if shouldClaim then
				GameState.status.state = "Claim"
				GameState.status.action = "Claiming all rewards..."
				HUD.Refresh(data, paused)
				GameBridge.Invoke("Claim", "all")
				GameBridge.Invoke("Claim", "daily")
				if not active or runId ~= myRun then
					return
				end
			end
		end

		-- Priority 3.5: Auto Redeem Codes when account level meets requirements
		if tryRedeemNextCode(data) then
			return
		end

		-- Priority 3.6: Auto Cook & Eat Food (Cosmic Parfait first -> fallback Taiyaki)
		if tryAutoCookAndEat(data) then
			return
		end

		-- Priority 3.7: Pixelmas Event (Claim Daily Quests + Bonus, Buy Priority Shop Items, Open Frost Crystals)
		if PixelmasHelper.tryRun(data) then
			return
		end

		-- Priority 4: Sync 4-Role / Raid / BossRush Team (always leave Raid/Story back to inf before swapping squad; never interrupt active Boss Rush)
		local swapCd = tonumber(Config.MetaTeam.teamSwapCooldown) or 3.0
		if Config.MetaTeam.enabled and not inBossRushNow and needsSwap and #optTeam > 0 and (os.clock() - GameState.lastTeamSwapAt >= swapCd) then
			if GameState.inRaid then
				GameBridge.Invoke("Raid", "leave")
				GameState.inRaid = false
			end
			if GameState.inStory then
				GameBridge.Invoke("Story", "leave")
				GameState.inStory = false
			end
			GameState.status.state = "MetaTeam"
			GameState.status.action = "Updating squad in inf: " .. table.concat(optTeam, ", ")
			HUD.Refresh(data, paused)
			if GameBridge.Fire("SetTeam", optTeam) then
				GameState.lastTeamSwapAt = os.clock()
				-- Mirror UI.lua local cache update so the next tick doesn't re-fire SetTeam and restart the wave
				data.team = table.clone(optTeam)
				if type(data.teams) == "table" then
					data.teams[data.teamSlot or 1] = table.clone(optTeam)
				end
			end
			return
		end

		-- Priority 4.4: Auto Boss Rush (Tailed Beast Rush) — preempts Raid/Story whenever cooldown is 0
		if wantBossRush then
			local rushId = tostring(Config.BossRush.rushId or "bijuu")
			if inBossRushNow then
				local rushStalled = GameState.lastBattleAt > 0 and (os.clock() - GameState.lastBattleAt > Config.Runtime.battleStallTimeout)
				if rushStalled then
					logWarn("Boss Rush stalled — requesting Resync")
					GameBridge.Fire("Resync")
					GameState.inBossRush = false
				end
				GameState.status.state = "InBossRush"
				GameState.status.stageSummary = ("BOSS RUSH (%d/10)"):format(math.max(1, GameState.currentRushBoss))
				GameState.status.action = "Fighting Tailed Beast Rush..."
			else
				-- Prep team & equip all gear cleanly in inf before starting Boss Rush
				if GameState.inRaid then
					GameBridge.Invoke("Raid", "leave")
					GameState.inRaid = false
				end
				if GameState.inStory then
					GameBridge.Invoke("Story", "leave")
					GameState.inStory = false
				end
				if Config.MetaTeam.enabled and needsSwap and #optTeam > 0 then
					GameState.status.state = "BossRushPrep"
					GameState.status.stageSummary = "BOSS RUSH (Prep)"
					GameState.status.action = "Waiting in inf to sync team before Boss Rush"
					HUD.Refresh(data, paused)
					return
				end
				local preRushEquip = findBestGearAction(data, activeTeam)
				if preRushEquip and preRushEquip.kind == "equip" then
					GameState.bossRushPrepUntil = os.clock() + 25
					GameState.status.state = "BossRushPrep"
					GameState.status.stageSummary = "BOSS RUSH (Prep)"
					GameState.status.action = ("Equip in inf: %s -> %s[%d]"):format(preRushEquip.gearId, preRushEquip.charKey, preRushEquip.slot)
					HUD.Refresh(data, paused)
					if preRushEquip.unequipOwner and preRushEquip.unequipSlot then
						GameBridge.Invoke("Gear", "unequip", preRushEquip.unequipOwner, preRushEquip.unequipSlot)
					end
					local okEq, resEq = GameBridge.Invoke("Gear", "equip", preRushEquip.charKey, preRushEquip.slot, preRushEquip.gearId)
					if not (okEq and type(resEq) == "table" and resEq.ok) and preRushEquip.gearId then
						GameState.cooldowns.gear[preRushEquip.gearId] = os.clock() + (tonumber(Config.Gear.failureCooldown) or 30)
					end
					return
				end

				-- Final power check after team & gear are fully equipped in inf (prevents weak team ping-pong)
				GameState.bossRushPrepping = false
				GameState.bossRushPrepUntil = 0
				local finalPow = getTeamPowerSafe(data)
				local rec1Final = 41500
				if BossRush and type(BossRush.Rush) == "function" and type(BossRush.RecPower) == "function" then
					local okObj, rObj = pcall(BossRush.Rush, rushId)
					if okObj and type(rObj) == "table" then
						local okRec, val = pcall(BossRush.RecPower, rObj, 1)
						if okRec and type(val) == "number" and val > 0 then
							rec1Final = val
						end
					end
				end
				local ratioFinal = tonumber(Config.BossRush.powerSafetyRatio) or 0.90
				if finalPow < rec1Final * ratioFinal then
					local lossCd = tonumber(Config.BossRush.lossCooldown) or 1200
					GameState.fallback.bossRushFailedUntil = os.clock() + lossCd
					-- Record max of both teams' power so switching back to the Raid team cannot falsely trigger the +10% early reset
					GameState.fallback.bossRushFailedPower = math.max(finalPow, GameState.bossRushTriggerPower, rec1Final * ratioFinal)
					logDebug(("BossRush team power (%d) < threshold (%d) after gear prep -> backing off %ds"):format(math.floor(finalPow), math.floor(rec1Final * ratioFinal), lossCd))
					return
				end

				GameState.status.state = "BossRush"
				GameState.status.stageSummary = "BOSS RUSH (1/10)"
				GameState.status.action = "Starting Tailed Beast Rush..."
				HUD.Refresh(data, paused)
				local okStart, resStart = GameBridge.Invoke("Rush", "start", rushId)
				if okStart and type(resStart) == "table" and resStart.ok then
					GameState.inBossRush = true
					GameState.bossRushStartedAt = os.clock()
					GameState.currentRushBoss = 1
					GameState.inRaid = false
					GameState.inStory = false
					GameState.lastBattleAt = os.clock()
					return
				else
					GameState.cooldowns.rushUntil = os.clock() + (tonumber(Config.BossRush.retryCooldown) or 15)
				end
			end
		end

		-- Priority 4.5: Tier 1 = Raid (strict team rotation if enabled) -> Tier 2 = Latest Story -> Tier 3 = Infinite Mode (inf)
		local endgameReady = resolveEndgameTeam(data) ~= nil
		local awkMatPlan = findAwakenMaterialPlan(data, activeTeam)
		local medalBoss = (awkMatPlan and awkMatPlan.kind == "farm_raid_boss") and tostring(awkMatPlan.bossKey) or nil
		local medalBossAllowed = (not strictMode) or (medalBoss ~= nil and getReadyTeamForRaidBoss(data, medalBoss) ~= nil)
		local needMedalRaid = Config.AwakenFarm.enabled
			and (Config.AwakenFarm.autoFarmMedalBoss or endgameReady)
			and medalBoss ~= nil
			and medalBossAllowed

		local wantKrampusRaid = (not wantBossRush) and PixelmasHelper.needsKrampusRaid(data)
		local raidViable = canTryRaidNormal(data)
		local storyViable = canTryStory(data)
		local hasEligibleRaid = (not strictMode) or (rotBoss ~= nil) or wantKrampusRaid
		local gearProg = (not wantBossRush and not wantKrampusRaid and not needMedalRaid and Config.Raid.enabled and raidViable and hasEligibleRaid)
			and findGearProgressionTarget(data, activeTeam) or nil
		local wantRaid = (not wantBossRush) and ((wantKrampusRaid and raidViable)
			or (needMedalRaid and raidViable)
			or (Config.Raid.enabled and raidViable and hasEligibleRaid and (gearProg == nil or gearProg.mode == "raid")))

		if wantBossRush then
			-- Active Boss Rush: skip Raid/Story/Infinite dispatch and continue to background PowerUp/Pet/Crest
		elseif wantRaid then
			local bossKey = if wantKrampusRaid
				then "krampus"
				elseif needMedalRaid then tostring(awkMatPlan.bossKey)
				elseif strictMode and rotBoss then rotBoss
				elseif gearProg and gearProg.bossKey then tostring(gearProg.bossKey)
				else tostring(Config.Raid.bossKey or Raid.BossKey or "raid_gun")
			local diffId = if needMedalRaid and not wantKrampusRaid
				then math.clamp(tonumber(Config.AwakenFarm.medalRaidDiffId) or 1, 1, #(Raid.Diffs or { 1, 2, 3 }))
				else pickAdaptiveRaidDiff(data, bossKey)
			local diffName = (Raid.Diffs and Raid.Diffs[diffId] and Raid.Diffs[diffId].name) or ("D" .. tostring(diffId))

			if wantKrampusRaid then
				GameState.status.stageSummary = ("PIXELMAS krampus (%s)"):format(diffName)
			elseif needMedalRaid then
				GameState.status.stageSummary = ("MEDAL %s (%s)"):format(awkMatPlan.charKey, bossKey)
			elseif strictMode then
				local rotTarget = math.max(1, tonumber(Config.Raid.rotateWinsPerBoss) or 5)
				GameState.status.stageSummary = ("RAID %s (%s) [%d/%d]"):format(bossKey, diffName, GameState.raidRotation.winsOnCurrentBoss, rotTarget)
			elseif gearProg and gearProg.label then
				GameState.status.stageSummary = ("%s [%s]"):format(gearProg.label, diffName)
			else
				GameState.status.stageSummary = ("RAID %s (%s)"):format(bossKey, diffName)
			end

			local raidStalled = GameState.inRaid and GameState.lastBattleAt > 0 and (os.clock() - GameState.lastBattleAt > Config.Runtime.battleStallTimeout)
			if raidStalled then
				logWarn("Raid battle stalled — requesting Resync")
				GameBridge.Fire("Resync")
				GameState.inRaid = false
			end

			local wrongBoss = GameState.inRaid and GameState.currentRaidBoss ~= "" and GameState.currentRaidBoss ~= bossKey
			local wrongDiff = GameState.inRaid and GameState.currentRaidDiff ~= diffId
			if (not GameState.inRaid or wrongBoss or wrongDiff) and os.clock() >= GameState.cooldowns.raidUntil then
				-- Before entering Raid or switching Raid boss: ensure we are in Infinite (inf), team is synced, and ALL gear is equipped
				if not GameState.inRaid or wrongBoss then
					if Config.MetaTeam.enabled and needsSwap and #optTeam > 0 then
						GameState.raidPrepUntil = os.clock() + 25
						if GameState.inRaid then
							GameBridge.Invoke("Raid", "leave")
							GameState.inRaid = false
						end
						if GameState.inStory then
							GameBridge.Invoke("Story", "leave")
							GameState.inStory = false
						end
						GameState.status.state = "RaidPrep"
						GameState.status.action = "Waiting in inf to sync team before " .. bossKey
						HUD.Refresh(data, paused)
						return
					end

					local preEquip = findBestGearAction(data, activeTeam)
					if preEquip and preEquip.kind == "equip" then
						GameState.raidPrepUntil = os.clock() + 25
						if GameState.inRaid then
							GameBridge.Invoke("Raid", "leave")
							GameState.inRaid = false
						end
						if GameState.inStory then
							GameBridge.Invoke("Story", "leave")
							GameState.inStory = false
						end
						GameState.status.state = "RaidPrep"
						GameState.status.action = ("Equip in inf: %s -> %s[%d]"):format(preEquip.gearId, preEquip.charKey, preEquip.slot)
						HUD.Refresh(data, paused)
						if preEquip.unequipOwner and preEquip.unequipSlot then
							GameBridge.Invoke("Gear", "unequip", preEquip.unequipOwner, preEquip.unequipSlot)
						end
						local okEq, resEq = GameBridge.Invoke("Gear", "equip", preEquip.charKey, preEquip.slot, preEquip.gearId)
						if not (okEq and type(resEq) == "table" and resEq.ok) and preEquip.gearId then
							GameState.cooldowns.gear[preEquip.gearId] = os.clock() + (tonumber(Config.Gear.failureCooldown) or 30)
						end
						return
					end
					GameState.raidPrepUntil = 0
				end

				GameState.status.state = needMedalRaid and "AwakenMat" or "RaidFarm"
				GameState.status.action = needMedalRaid
					and ("Medal Boss %s for %s"):format(bossKey, awkMatPlan.charKey)
					or ("Enter %s (%s)"):format(bossKey, diffName)
				HUD.Refresh(data, paused)
				-- Always leave any existing raid party/session before switching boss or difficulty
				GameBridge.Invoke("Raid", "leave")
				local okCreate, resCreate = GameBridge.Invoke("Raid", "create", diffId, bossKey)
				if okCreate and type(resCreate) == "table" and resCreate.ok then
					local okStart, resStart = GameBridge.Invoke("Raid", "start")
					if okStart and type(resStart) == "table" and resStart.ok then
						GameState.inRaid = true
						GameState.raidStartedAt = os.clock()
						GameState.currentRaidBoss = bossKey
						GameState.currentRaidDiff = diffId
						GameState.inStory = false
						GameState.lastBattleAt = os.clock()
						return
					end
				end
				GameState.cooldowns.raidUntil = os.clock() + (tonumber(Config.Raid.retryCooldown) or 10)
			end
		elseif gearProg and gearProg.mode == "story" and storyViable and not GameState.inStory then
			if GameState.inRaid then
				GameBridge.Invoke("Raid", "leave")
				GameState.inRaid = false
			end
			GameState.status.state = "GearStory"
			GameState.status.stageSummary = gearProg.label
			GameState.status.action = ("Story Ch.%d for Gear"):format(math.ceil((gearProg.stage or 10) / 5))
			HUD.Refresh(data, paused)
			local ok, res = GameBridge.Invoke("Story", "start", gearProg.stage or 10, gearProg.diff or 1)
			if ok and type(res) == "table" and res.ok then
				GameState.inStory = true
				GameState.inRaid = false
				GameState.lastBattleAt = os.clock()
				return
			end
		elseif not raidViable and GameState.inRaid then
			-- Leave failed Normal Raid so Tier 2 (Story) or Tier 3 (Infinite) can take over cleanly
			GameBridge.Invoke("Raid", "leave")
			GameState.inRaid = false
		end

		-- (Auto-Roll runs asynchronously in its own rapid background thread so Raid/PowerUp/Gear/Crest never block)

		-- Priority 6: PowerUp Team (Dupes / Evolve / Scrolls)
		if tryPowerUpTeam(data, activeTeam) then
			HUD.Refresh(data, paused)
			return
		end

		-- Priority 7: Auto-Gear (Equip Best + Lock +10 + Limit Break +10 + Upgrade +5 + Salvage excess/unlisted)
		local gearAct = findBestGearAction(data, activeTeam)
		if gearAct then
			GameState.status.state = "AutoGear"
			local gearSucceeded = false
			if gearAct.kind == "equip" then
				GameState.status.action = ("Equip %s -> %s[%d]"):format(gearAct.gearId, gearAct.charKey, gearAct.slot)
				HUD.Refresh(data, paused)
				if gearAct.unequipOwner and gearAct.unequipSlot then
					GameBridge.Invoke("Gear", "unequip", gearAct.unequipOwner, gearAct.unequipSlot)
				end
				local ok, res = GameBridge.Invoke("Gear", "equip", gearAct.charKey, gearAct.slot, gearAct.gearId)
				if ok and type(res) == "table" and res.ok then
					gearSucceeded = true
				end
			elseif gearAct.kind == "lock" then
				GameState.status.action = ("Lock +10 gear %s"):format(gearAct.gearId)
				HUD.Refresh(data, paused)
				local ok, res = GameBridge.Invoke("Gear", "lock", gearAct.gearId, true)
				if ok and type(res) == "table" and res.ok then
					gearSucceeded = true
				end
			elseif gearAct.kind == "unlock" then
				GameState.status.action = ("Unlock replaced +10 gear %s"):format(gearAct.gearId)
				HUD.Refresh(data, paused)
				local ok, res = GameBridge.Invoke("Gear", "lock", gearAct.gearId, false)
				if ok and type(res) == "table" and res.ok then
					gearSucceeded = true
				end
			elseif gearAct.kind == "unequip" then
				GameState.status.action = ("Unequip replaced gear %s"):format(gearAct.gearId)
				HUD.Refresh(data, paused)
				local ok, res = GameBridge.Invoke("Gear", "unequip", gearAct.unequipOwner, gearAct.unequipSlot)
				if ok and type(res) == "table" and res.ok then
					gearSucceeded = true
				end
			elseif gearAct.kind == "limit" then
				GameState.status.action = ("Limit Break %s (+%d -> +%d)"):format(gearAct.gearId, gearAct.level, gearAct.level + 1)
				HUD.Refresh(data, paused)
				local ok, res = GameBridge.Invoke("Gear", "limit", gearAct.gearId, gearAct.fodderIds)
				if ok and type(res) == "table" and res.ok then
					GameState.stats.gearUpgrades += 1
					gearSucceeded = true
				end
			elseif gearAct.kind == "upgrade" then
				GameState.status.action = ("Upgrade %s (Lv.%d)"):format(gearAct.gearId, gearAct.level)
				HUD.Refresh(data, paused)
				local ok, res = GameBridge.Invoke("Gear", "upgrade", gearAct.gearId)
				if ok and type(res) == "table" and res.ok then
					GameState.stats.gearUpgrades += 1
					gearSucceeded = true
				end
			elseif gearAct.kind == "salvagemany" then
				GameState.status.action = ("Salvage %d gear"):format(#gearAct.gearIds)
				HUD.Refresh(data, paused)
				local ok, res = GameBridge.Invoke("Gear", "salvagemany", gearAct.gearIds)
				if ok and type(res) == "table" and res.ok then
					gearSucceeded = true
				else
					local cd = os.clock() + (tonumber(Config.Gear.failureCooldown) or 30)
					for _, sid in ipairs(gearAct.gearIds) do
						GameState.cooldowns.gear[sid] = cd
					end
				end
			elseif gearAct.kind == "smith_resolve" then
				GameState.status.action = ("Reforge pending -> %s (%s)"):format(tostring(gearAct.verb), tostring(gearAct.gearId))
				HUD.Refresh(data, paused)
				local ok, res = GameBridge.Invoke("Gear", gearAct.verb)
				if ok and type(res) == "table" and res.ok then
					data.smithPending = nil
					gearSucceeded = true
				end
			elseif gearAct.kind == "autoreforge" then
				local maxRolls = math.max(1, tonumber(Config.Gear.maxReforgesPerTick) or 5)
				for rollIdx = 1, maxRolls do
					if not active or paused then
						break
					end
					GameState.status.action = ("Reforge %s (%s -> %s) [%d/%d]"):format(
						tostring(gearAct.gearId),
						tostring(gearAct.curGrade or "?"),
						tostring(gearAct.targetTier or "S"),
						rollIdx,
						maxRolls
					)
					HUD.Refresh(data, paused)
					local ok, res = GameBridge.Invoke("Gear", "autoreforge", { gearAct.gearId, gearAct.targetTier })
					if not (ok and type(res) == "table" and res.ok) then
						break
					end
					gearSucceeded = true
					local extra = type(res.extra) == "table" and res.extra or nil
					if extra then
						if type(extra.grade) == "string" then
							gearAct.curGrade = extra.grade
						end
						if extra.hit == true or extra.out == "ore" then
							break
						end
					end
					if rollIdx < maxRolls then
						task.wait(0.26)
					end
				end
			end
			if gearSucceeded then
				return
			end
			if gearAct.gearId then
				GameState.cooldowns.gear[gearAct.gearId] = os.clock() + (tonumber(Config.Gear.failureCooldown) or 30)
			end
		end

		-- Priority 7.5: Auto-Pet (Lock S 5*, Sell Dupes after S 5*, Hatch All Eggs, Auto-Fuse, Equip Best Tier List Pet)
		local petAct = findBestPetAction(data)
		if petAct then
			GameState.status.state = "AutoPet"
			local petOk = false
			if petAct.kind == "lock" then
				GameState.status.action = ("Lock S 5* pet %s"):format(petAct.petId)
				HUD.Refresh(data, paused)
				local ok, res = GameBridge.Invoke("Pet", "lock", petAct.petId, true)
				if ok and type(res) == "table" and res.ok then
					petOk = true
				end
			elseif petAct.kind == "sellmany" then
				GameState.status.action = ("Sell %d dupe pets (S 5* owned)"):format(#petAct.petIds)
				HUD.Refresh(data, paused)
				local ok, res = GameBridge.Invoke("Pet", "sellmany", petAct.petIds)
				if ok and type(res) == "table" and res.ok then
					petOk = true
				else
					local cd = os.clock() + (tonumber(Config.Pet.failureCooldown) or 20)
					for _, sid in ipairs(petAct.petIds) do
						GameState.cooldowns.pet[sid] = cd
					end
				end
			elseif petAct.kind == "hatch" then
				GameState.status.action = ("Hatch %dx %s egg"):format(petAct.count, petAct.eggKind)
				HUD.Refresh(data, paused)
				if petAct.eggKind == "winter_egg" then
					local ok, res = GameBridge.Invoke("PixelmasCrystal", "winter_egg", petAct.haveCount or petAct.count, petAct.count)
					if ok and (res == true or (type(res) == "table" and res.ok)) then
						petOk = true
					end
				else
					local verb = petAct.eggKind == "beast" and "beast" or "hatch"
					local ok, res = GameBridge.Invoke("Pet", verb, petAct.count)
					if ok and type(res) == "table" and res.ok then
						petOk = true
					end
				end
			elseif petAct.kind == "fuse" then
				if petAct.isStarTransfer then
					GameState.status.action = ("Transfer stars %s (%s*%d -> %s*%d)"):format(
						tostring(petAct.species),
						tostring(petAct.fodderGrade or "?"),
						tonumber(petAct.fodderStars) or 0,
						tostring(petAct.targetGrade or "?"),
						tonumber(petAct.stars) or 0
					)
				else
					GameState.status.action = ("Fuse %s (*%d -> *%d)"):format(petAct.species, petAct.stars, petAct.stars + 1)
				end
				HUD.Refresh(data, paused)
				local ok, res = GameBridge.Invoke("Pet", "fuse", petAct.targetId, petAct.fodderId)
				if ok and type(res) == "table" and res.ok then
					petOk = true
				end
			elseif petAct.kind == "equip" then
				if petAct.swapForFuse then
					GameState.status.action = ("Swap equip %s (%s) to transfer *%d from %s"):format(
						tostring(petAct.species),
						tostring(petAct.targetGrade or "?"),
						tonumber(petAct.fodderStars) or 0,
						tostring(petAct.fodderGrade or "?")
					)
				else
					GameState.status.action = ("Equip best pet: %s"):format(petAct.species)
				end
				HUD.Refresh(data, paused)
				local ok, res = GameBridge.Invoke("Pet", "equip", petAct.petId)
				if ok and type(res) == "table" and res.ok then
					data.petId = petAct.petId
					petOk = true
				end
			end
			if petOk then
				return
			end
			if petAct.petId then
				GameState.cooldowns.pet[petAct.petId] = os.clock() + (tonumber(Config.Pet.failureCooldown) or 20)
			end
		end

		-- Priority 8: Auto-Crest (Resolve pending Equip New / Keep Old first, then roll until >= minRarity on active team)
		if Config.Crest.enabled and type(data.crestPending) == "table" and type(data.crestPending.c) == "string" then
			local pend = data.crestPending
			local pKey = tostring(pend.k or "")
			local newDef = Crests.Defs and Crests.Defs[pend.c]
			local newR = (type(newDef) == "table" and tonumber(newDef.r)) or 0
			local curId = (type(data.crests) == "table" and pKey ~= "") and data.crests[pKey] or nil
			local curDef = (type(curId) == "string" and Crests.Defs) and Crests.Defs[curId] or nil
			local curR = (type(curDef) == "table" and tonumber(curDef.r)) or 0
			local verb = (newR >= curR) and "replace" or "keep"

			GameState.status.state = "AutoCrest"
			GameState.status.action = (verb == "replace" and "Equip new crest: " or "Keep old crest vs ") .. tostring(pend.c)
			HUD.Refresh(data, paused)
			local okP, resP = GameBridge.Invoke("Crest", verb)
			if okP and type(resP) == "table" and resP.ok then
				data.crestPending = nil
				if verb == "replace" and pKey ~= "" then
					data.crests = data.crests or {}
					data.crests[pKey] = pend.c
				end
				-- Dismiss CrestsUI comparison overlay if it is still open on screen
				local rbHud = getRollBrawlHud()
				if rbHud then
					for _, ch in ipairs(rbHud:GetChildren()) do
						if ch:IsA("GuiObject") and ch:FindFirstChild("EquipNew", true) then
							pcall(function()
								ch:Destroy()
							end)
						end
					end
				end
				return
			end
		end

		local crestTarget = findBestCrestTarget(data, activeTeam)
		if crestTarget then
			GameState.status.state = "AutoCrest"
			GameState.status.action = ("Rolling crest on %s (min R%d)"):format(crestTarget, Config.Crest.minRarity)
			HUD.Refresh(data, paused)

			local crestOk = false
			for _ = 1, Config.Crest.maxRollsPerTick do
				if not active or runId ~= myRun or paused then
					break
				end
				local ok, res = GameBridge.Invoke("Crest", "auto", { crestTarget, Config.Crest.minRarity })
				if not ok or type(res) ~= "table" or not res.ok then
					break
				end
				crestOk = true
				GameState.stats.crestRolls += 1
				local inner = res.res
				-- If roll produced a pending choice (e.g. Legendary/Mythic/Secret crest), resolve immediately
				if type(data.crestPending) == "table" or (type(inner) == "table" and (inner.pending or inner.ask)) then
					local pObj = type(data.crestPending) == "table" and data.crestPending or (type(inner) == "table" and inner.pending or nil)
					local newId = (type(pObj) == "table" and type(pObj.c) == "string") and pObj.c or (type(inner) == "table" and type(inner.id) == "string" and inner.id or nil)
					local newDef = (newId and Crests.Defs) and Crests.Defs[newId] or nil
					local newR = (type(newDef) == "table" and tonumber(newDef.r)) or 0
					local curId = type(data.crests) == "table" and data.crests[crestTarget] or nil
					local curDef = (type(curId) == "string" and Crests.Defs) and Crests.Defs[curId] or nil
					local curR = (type(curDef) == "table" and tonumber(curDef.r)) or 0
					local verb = (newR >= curR) and "replace" or "keep"
					local okC, resC = GameBridge.Invoke("Crest", verb)
					if okC and type(resC) == "table" and resC.ok then
						data.crestPending = nil
					end
					break
				end
				if type(inner) == "table" and (inner.hit or inner.out) then
					break
				end
			end
			if crestOk then
				return
			end
			GameState.cooldowns.crest[crestTarget] = os.clock() + 15
		end

		-- Priority 9: InRaid -> Latest Story (if Raid Normal not viable) -> Infinite Mode (if Story also not viable)
		if inBossRushNow or GameState.inBossRush then
			GameState.status.state = "InBossRush"
			GameState.status.stageSummary = ("BOSS RUSH (%d/10)"):format(math.max(1, GameState.currentRushBoss))
			GameState.status.action = "Fighting Tailed Beast Rush..."
			HUD.Refresh(data, paused)
			return
		end

		if Config.Raid.enabled and raidViable and GameState.inRaid then
			GameState.status.state = "InRaid"
			GameState.status.action = "Farming " .. GameState.status.stageSummary
			HUD.Refresh(data, paused)
			return
		end

		-- Tier 3 Fallback: Infinite Mode (inf) when latest Story stage was lost / not viable
		if not storyViable then
			if GameState.inStory then
				GameBridge.Invoke("Story", "leave")
				GameState.inStory = false
			end
			if GameState.inRaid then
				GameBridge.Invoke("Raid", "leave")
				GameState.inRaid = false
			end
			GameState.status.state = "Infinite"
			GameState.status.stageSummary = "INFINITE MODE (Inf)"
			GameState.status.action = "Farming Infinite waves (powering up)"
			HUD.Refresh(data, paused)
			return
		end

		-- Tier 2 Fallback: Latest Story Stage (when Raid Normal not viable, or Raid disabled)
		local nextStage, nextDiff = findNextStoryStage(data)
		if nextStage and nextDiff then
			local diffName = (Story.Diffs and Story.Diffs[nextDiff] and Story.Diffs[nextDiff].name) or ("D" .. tostring(nextDiff))
			local stObj = type(Story.Stage) == "function" and Story.Stage(nextStage) or nil
			local stCode = (type(stObj) == "table" and stObj.code) or tostring(nextStage)
			GameState.status.stageSummary = ("%s %s"):format(diffName, stCode)

			local stalled = GameState.inStory and GameState.lastBattleAt > 0 and (os.clock() - GameState.lastBattleAt > Config.Runtime.battleStallTimeout)
			if stalled then
				logWarn("Battle stalled — requesting Resync")
				GameBridge.Fire("Resync")
				GameState.inStory = false
			end

			if not GameState.inStory then
				GameState.status.state = "StoryPush"
				GameState.status.action = ("Entering %s %s"):format(diffName, stCode)
				HUD.Refresh(data, paused)
				local ok, res = GameBridge.Invoke("Story", "start", nextStage, nextDiff)
				if ok and type(res) == "table" and res.ok then
					GameState.inStory = true
					GameState.currentStage = nextStage
					GameState.currentDiff = nextDiff
					GameState.lastBattleAt = os.clock()
				end
				return
			else
				GameState.status.state = "InBattle"
				GameState.status.action = ("Running %s %s"):format(diffName, stCode)
				HUD.Refresh(data, paused)
				return
			end
		end

		GameState.status.state = "Idle"
		GameState.status.action = "Waiting for next cycle..."
		HUD.Refresh(data, paused)
	end

	function Runner.Stop()
		active = false
		runId += 1
		AutoTrade.inTrade = false
		AutoTrade.session = nil
		table.clear(AutoTrade.incoming)
		SpeedAndNoAnim.Restore()
		RewardCloser.Restore()
		maid:Clean()
		HUD.gui = nil
		HUD.rootFrame = nil
		HUD.showBtn = nil
		HUD.statusDot = nil
		HUD.statusStroke = nil
		HUD.avatarImg = nil
		HUD.wingLeftImg = nil
		HUD.wingRightImg = nil
		HUD.pauseBtn = nil
		HUD.logBtn = nil
		HUD.logPanel = nil
		HUD.logScroll = nil
		HUD.logOpen = false
		HUD.lastActionLog = ""
		UILog.onPush = nil
		table.clear(HUD.logLabels)
		HUD.hidden = false
		table.clear(HUD.labels)
		table.clear(HUD.lastText)
		table.clear(HUD.lastImg)
		table.clear(HUD.bars)
		table.clear(HUD.heroCards)
		table.clear(HUD.petCards)
		logDebug("Stopped cleanly.")
	end

	function Runner.TogglePause(): boolean
		paused = not paused
		return paused
	end

	function Runner.Start()
		if active then
			return
		end
		active = true
		paused = false
		runId += 1
		consecutiveFailures = 0
		GameState.startedAt = os.clock()
		local myRun = runId

		local function safeInit(label: string, fn: () -> ())
			local ok, err = pcall(fn)
			if not ok then
				warn(("[APL_Kaitun] %s failed: %s"):format(label, tostring(err)))
			end
		end

		local function runStage(label: string, fn: () -> ())
			if bootStageDisabled(label) then
				warn(("[APL_Kaitun] iOS: skipping stage %s (crashed previously)"):format(label))
				return
			end
			bootMark(label)
			safeInit(label, fn)
		end

		runStage("GamePassUnlocker.Apply", GamePassUnlocker.Apply)
		runStage("SpeedAndNoAnim.Apply", SpeedAndNoAnim.Apply)
		runStage("RewardCloser.Attach", function()
			RewardCloser.Attach(maid)
		end)
		runStage("GameState.AttachListeners", function()
			GameState.AttachListeners(maid)
		end)
		runStage("AutoTrade.Attach", function()
			AutoTrade.Attach(maid)
		end)
		runStage("HUD.Build", function()
			HUD.Build(maid, Runner.TogglePause, Runner.Stop)
		end)

		-- Anti-AFK (prevents Roblox 20-minute idle disconnect)
		if Config.Runtime.antiAfk ~= false then
			runStage("AntiAfk.Attach", function()
				local okVU, VirtualUser = pcall(game.GetService, game, "VirtualUser")
				if okVU and VirtualUser then
					maid:Give(LocalPlayer.Idled:Connect(function()
						pcall(function()
							VirtualUser:CaptureController()
							VirtualUser:ClickButton2(Vector2.new(0, 0))
						end)
					end))
				end
			end)
		end

		-- Auto-Requeue on Teleport (keeps Kaitun running if the game's AFK Rejoin teleports the player)
		if Config.Runtime.autoRequeueOnTeleport ~= false then
			runStage("TeleportRequeue.Attach", function()
				local queueFn: ((string) -> ())? = nil
				if type(queue_on_teleport) == "function" then
					queueFn = queue_on_teleport
				elseif type(queueonteleport) == "function" then
					queueFn = queueonteleport
				elseif type(syn) == "table" and type(syn.queue_on_teleport) == "function" then
					queueFn = syn.queue_on_teleport
				elseif type(fluxus) == "table" and type(fluxus.queue_on_teleport) == "function" then
					queueFn = fluxus.queue_on_teleport
				end
				if not queueFn then
					return
				end
				local queuedThisRun = false
				maid:Give(LocalPlayer.OnTeleport:Connect(function(tpState)
					if queuedThisRun then
						return
					end
					if tpState ~= Enum.TeleportState.Started and tpState ~= Enum.TeleportState.InProgress then
						return
					end
					local keyVal = (type(env.SCRIPT_KEY) == "string" and env.SCRIPT_KEY ~= "") and env.SCRIPT_KEY or nil
					local loaderBase = tostring(Config.Runtime.requeueLoaderUrl or "https://zerox-loader.zeroxscripthub.workers.dev/run")
					if not keyVal or loaderBase == "" then
						return
					end
					queuedThisRun = true
					local parts: { string } = {
						("getgenv().SCRIPT_KEY = %q"):format(keyVal),
					}
					if type(env.APL_Config) == "table" then
						local okEnc, cfgJson = pcall(HttpService.JSONEncode, HttpService, env.APL_Config)
						if okEnc and type(cfgJson) == "string" and #cfgJson > 0 and #cfgJson < 16384 then
							table.insert(parts, ("local _okCfg,_cfg = pcall(function() return game:GetService('HttpService'):JSONDecode(%q) end); if _okCfg and type(_cfg) == 'table' then getgenv().APL_Config = _cfg end"):format(cfgJson))
						end
					end
					table.insert(parts, ("task.spawn(function() if not game:IsLoaded() then game.Loaded:Wait() end task.wait(2) local ok,src = pcall(function() return game:HttpGet(%q .. '?key=' .. tostring(getgenv().SCRIPT_KEY or '') .. '&gid=' .. tostring(game.GameId)) end); if ok and type(src) == 'string' then local fn = loadstring(src); if fn then fn() end end end)"):format(loaderBase))
					pcall(queueFn, table.concat(parts, "\n"))
				end))
			end)
		end

		-- Re-apply FPS lock immediately on window focus changes (PC/Android; skipped on iOS)
		if canUseFpsCap() then
			local function reapplyFpsCap()
				if not active or not Config.Performance.enabled or not canUseFpsCap() then
					return
				end
				local targetFps = tonumber(Config.Performance.lockFps)
				if targetFps and targetFps > 0 then
					pcall(setfpscap, math.floor(targetFps))
					env._APL_FpsLocked = true
				end
			end
			pcall(function()
				maid:Give(UserInputService.WindowFocused:Connect(reapplyFpsCap))
				maid:Give(UserInputService.WindowFocusReleased:Connect(reapplyFpsCap))
			end)
		end

		-- Dedicated Background Rapid Auto-Roll Thread (S-Tier only, non-blocking)
		bootMark("RollThread")
		local rollThread = task.spawn(function()
			local rfRoll = getFunc("Roll")
			while active and runId == myRun do
				if not paused and Config.Roll.enabled and os.clock() >= GameState.cooldowns.rollUntil then
					local data = GameState.GetData()
					if data and (not Config.Tutorial.enabled or (tonumber(data.tut) or 0) >= 2) then
						local rollPlan = findWantedLiveBanner(data, {})
						if rollPlan then
							rfRoll = rfRoll or getFunc("Roll")
							if rfRoll then
								local featuredArg = rollPlan.bannerId == nil and (type(BannerUI.FeaturedNow) == "function" and BannerUI.FeaturedNow() or nil) or nil
								local tierArg = type(BannerUI.TierId) == "function" and BannerUI.TierId() or nil
								local ok, res = pcall(function()
									return rfRoll:InvokeServer(rollPlan.count, rollPlan.bannerId, nil, featuredArg, tierArg)
								end)
								if ok and type(res) == "table" and res.ok then
									GameState.stats.rolls += rollPlan.count
									local bLabel = tostring(rollPlan.bannerId or featuredArg or "standard")
									UILog.push("OK", ("[AutoRoll] Rolled x%d (%s) | Total: %d"):format(rollPlan.count, bLabel, GameState.stats.rolls))
								else
									local msg = (type(res) == "table" and type(res.msg) == "string") and string.lower(res.msg) or ""
									if string.find(msg, "too fast", 1, true) then
										local waitGap = (type(Defs.SummonWait) == "function" and tonumber(Defs.SummonWait(rollPlan.count))) or 0.35
										task.wait(math.max(0.15, waitGap))
									else
										GameState.cooldowns.rollUntil = os.clock() + 3
									end
								end
								task.wait(tonumber(Config.Roll.rollInterval) or 0.12)
								continue
							end
						end
					end
				end
				task.wait(0.5)
			end
		end)
		maid:Give(rollThread)

		local errHandler = (type(debug) == "table" and type(debug.traceback) == "function")
			and debug.traceback
			or function(e: any)
				return tostring(e)
			end

		bootMark("MainLoop")
		local okSteps = 0
		local readyMarked = false
		local thread = task.spawn(function()
			while active and runId == myRun do
				local ok, err = xpcall(function()
					step(myRun)
				end, errHandler)
				if ok then
					consecutiveFailures = 0
					okSteps += 1
					if not readyMarked and okSteps >= 10 and (os.clock() - GameState.startedAt) >= 30 then
						readyMarked = true
						bootMark("READY")
					end
				else
					consecutiveFailures += 1
					local rawErr = tostring(err):match("^[^\r\n]+") or "unknown error"
					local shortErr = rawErr:match(":(%d+:.+)$")
					if shortErr then
						shortErr = "L" .. shortErr
					else
						shortErr = rawErr
					end
					warn("[APL_Kaitun] Step error full:\n" .. tostring(err))
					UILog.push("WARN", ("Step error (%d/%d): %s"):format(consecutiveFailures, Config.Runtime.maxConsecutiveFailures, shortErr))
					if consecutiveFailures >= Config.Runtime.maxConsecutiveFailures then
						local waitSec = math.max(3, tonumber(Config.Runtime.recoveryCooldown) or 10)
						local errLine = shortErr
						if #errLine > 60 then
							errLine = string.sub(errLine, 1, 57) .. "..."
						end
						GameState.status.state = "Recovering"
						GameState.status.action = ("Retry in %ds: %s"):format(math.floor(waitSec), errLine)
						HUD.Refresh(GameState.GetData(), false)
						consecutiveFailures = 0
						local resumeAt = os.clock() + waitSec
						while active and runId == myRun and os.clock() < resumeAt do
							task.wait(0.5)
						end
						continue
					end
				end
				task.wait(Config.Runtime.tickInterval)
			end
		end)
		maid:Give(thread)
	end

	--------------------------------------------------------------------------------
	-- 9. Export & Auto-Start
	--------------------------------------------------------------------------------
	local API = {
		Start = Runner.Start,
		Stop = Runner.Stop,
		TogglePause = Runner.TogglePause,
		UnlockAllPasses = GamePassUnlocker.Apply,
		Config = Config,
		SaveConfig = saveConfig,
		State = GameState,
	}
	env.APL_Kaitun = API

	Runner.Start()
	return API
