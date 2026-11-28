-- Title: Shattered Worlds
-- Author: MemoryError
-- Description: Starts new Shattered Worlds games, restores the match setup, and picks the best mutator
-- Version: 1.0
-- Category: minigame

local API = require("api")
print("Shattered Worlds: script loaded")

local INTERFACE_ID = 1867
local COMPONENT_WORLD_SELECT = 5
local COMPONENT_PRESET = 31
-- Verified live: component 59 toggles varbit 35708 (Feed me) and component
-- 57 toggles varbit 35707 (Equip me). The labels sit to the left of each box.
local COMPONENT_FEED_ME = 59
local COMPONENT_EQUIP_ME = 57

local VARBIT_FEED_ME = 35708
local VARBIT_EQUIP_ME = 35707
local VARBIT_PRESET = 22179

local MUTATOR_INTERFACE_ID = 1868
local MUTATOR_SLOT_COMPONENTS = { 10, 14, 18 }
local MUTATOR_ACTION_COMPONENTS = { 5, 1, 0 }
local MUTATOR_SELECT_COOLDOWN_SECONDS = 2

-- Selection order recommended by the Shattered Worlds wiki.
local MUTATOR_POSITIVE_ORDER = {
	"Feeling Pumped",
	"Electric",
	"Zone of Restoration",
	"Charged",
	"Vampyric",
	"Power Grows",
	"Laser Lodestones",
	"Blood Money",
	"Explosive",
}

local MUTATOR_FALLBACK_ORDER = {
	"Hungry",
	"Leeching",
	"Static",
	"Honourable",
	"Zone of Suffering",
	"Zombie Apocalypse",
	"Combustion",
	"Die Together",
	"Volcanic",
	"Rockfall",
}

-- Never pick these, even if they are the only choices left.
local MUTATOR_NEVER = {
	"Catastrophe",
	"Unstable Rifts",
	"Hydra",
	"Freezing",
	"Protect",
}

local MUTATOR_KNOWN = {}
for _, name in ipairs(MUTATOR_POSITIVE_ORDER) do
	MUTATOR_KNOWN[#MUTATOR_KNOWN + 1] = name
end
for _, name in ipairs(MUTATOR_FALLBACK_ORDER) do
	MUTATOR_KNOWN[#MUTATOR_KNOWN + 1] = name
end
for _, name in ipairs(MUTATOR_NEVER) do
	MUTATOR_KNOWN[#MUTATOR_KNOWN + 1] = name
end

local PRESET_MIN = 0
local PRESET_MAX = 18
local WORLD_BAND_MIN = 0
local WORLD_BAND_MAX = 39

local CLICK_COOLDOWN_SECONDS = 2
local LOOP_SLEEP = 500

--------------------------------------------------------------------------------
-- Settings and persistence
--------------------------------------------------------------------------------

local settings = {
	FeedMe = false,
	EquipMe = false,
	Preset = 0,
	World = 0,
	Repeat = false,
}

local function clampInteger(value, minimum, maximum, fallback)
	local number = math.floor(tonumber(value) or fallback or minimum or 0)
	if number < minimum then
		number = minimum
	end
	if number > maximum then
		number = maximum
	end
	return number
end

local function findLuaScriptsRoot(directory)
	local current = directory
	for _ = 1, 4 do
		if not current then
			break
		end
		if current:match("[^/\\]+$") == "Lua_Scripts" then
			return current
		end
		current = current:match("^(.*)[/\\][^/\\]+$")
	end
	return nil
end

local function resolveConfigPath()
	local source = ""
	if type(debug) == "table" and type(debug.getinfo) == "function" then
		source = debug.getinfo(1, "S").source or ""
	end
	source = source:gsub("^@", "")
	local scriptDirectory = source:match("^(.*)[/\\][^/\\]+$")
	local rootDirectory = findLuaScriptsRoot(scriptDirectory)
	if rootDirectory then
		return rootDirectory .. "\\configs\\ShatteredWorlds.lua.config.json"
	end
	local profile = os.getenv("USERPROFILE") or "."
	return profile .. "\\MemoryError\\Lua_Scripts\\configs\\ShatteredWorlds.lua.config.json"
end

local CONFIG_PATH = resolveConfigPath()

local function applyConfigTable(data)
	if type(data) ~= "table" then
		return
	end
	if data.FeedMe ~= nil then
		settings.FeedMe = (data.FeedMe == true or data.FeedMe == 1)
	end
	if data.EquipMe ~= nil then
		settings.EquipMe = (data.EquipMe == true or data.EquipMe == 1)
	end
	if data.Preset ~= nil then
		settings.Preset = clampInteger(data.Preset, PRESET_MIN, PRESET_MAX, 0)
	end
	if data.World ~= nil then
		settings.World = clampInteger(data.World, WORLD_BAND_MIN, WORLD_BAND_MAX, 0)
	end
	if data.Repeat ~= nil then
		settings.Repeat = (data.Repeat == true or data.Repeat == 1)
	end
end

local function loadSettings()
	-- CONFIG is injected by the Script Manager when config.lua is present.
	if type(CONFIG) == "table" then
		applyConfigTable(CONFIG)
	end

	-- The JSON file is the source of truth the main window saves into.
	local file = io.open(CONFIG_PATH, "r")
	if not file then
		return
	end
	local raw = file:read("*a")
	file:close()
	if not raw or raw == "" then
		return
	end
	local ok, data = pcall(API.JsonDecode, raw)
	if ok and type(data) == "table" then
		applyConfigTable(data)
	else
		print("Shattered Worlds: failed to parse " .. CONFIG_PATH)
	end
end

local function saveSettings()
	if type(CONFIG) == "table" then
		CONFIG.FeedMe = settings.FeedMe
		CONFIG.EquipMe = settings.EquipMe
		CONFIG.Preset = settings.Preset
		CONFIG.World = settings.World
		CONFIG.Repeat = settings.Repeat
	end

	local ok, json = pcall(API.JsonEncode, {
		FeedMe = settings.FeedMe,
		EquipMe = settings.EquipMe,
		Preset = settings.Preset,
		World = settings.World,
		Repeat = settings.Repeat,
	})
	if not ok or type(json) ~= "string" then
		print("Shattered Worlds: failed to encode settings")
		return false
	end

	local file = io.open(CONFIG_PATH, "w")
	if not file then
		print("Shattered Worlds: failed to open config for writing: " .. CONFIG_PATH)
		return false
	end
	file:write(json)
	file:close()
	return true
end

--------------------------------------------------------------------------------
-- Labels
--------------------------------------------------------------------------------

local presetLabels = {}
for preset = PRESET_MIN, PRESET_MAX do
	if preset == 0 then
		presetLabels[#presetLabels + 1] = "0 (Current)"
	else
		presetLabels[#presetLabels + 1] = tostring(preset)
	end
end

local worldLabels = {}
for band = WORLD_BAND_MIN, WORLD_BAND_MAX do
	local firstWorld = band * 5 + 1
	worldLabels[#worldLabels + 1] = firstWorld .. "-" .. (firstWorld + 4)
end

-- Each world band row in interface 1867 consists of five child components.
-- The clickable child is the third one (row start + 2):
--   1-5 -> 2, 6-10 -> 7, 11-15 -> 12, 16-20 -> 17, ... 196-200 -> 197
local function worldBandOption(band)
	return 2 + band * 5
end

--------------------------------------------------------------------------------
-- Interface helpers
--------------------------------------------------------------------------------

local runtime = {
	interfaceOpen = false,
	mutatorOpen = false,
	mutatorChoices = nil,
	mutatorPolls = 0,
	lastMutator = nil,
	feedVarbit = nil,
	equipVarbit = nil,
	presetVarbit = nil,
	status = "Waiting for interface",
}

local lastClick = {
	FeedMe = 0,
	EquipMe = 0,
	Preset = 0,
	World = 0,
}

local worldNeedsApply = true
local worldAttempts = 0
local worldIssue = nil

local mutatorWasOpen = false
local mutatorSignature = nil
local mutatorAttempts = 0
local lastMutatorClick = 0
local mutatorSelectedThisWindow = false
local mutatorScanDebug = false
local mutatorPollCount = 0

local startFlow = {
	active = false,
	phase = "idle",
	phaseStart = 0,
	portalClicked = false,
	startAttempts = 0,
	sawMutator = false,
	skipSettings = false,
	preStartCoord = nil,
	preStartRegion = nil,
	preStartInstanced = nil,
}

local combat = {
	inMinigame = false,
	world = 0,
	goalText = nil,
	goalRepair = false,
	objectiveComplete = false,
	sweepForced = false,
	status = "Waiting for Shattered Worlds area",
	targetKey = nil,
	targetHasUnique = false,
	targetName = nil,
	targetHp = 0,
	targetDistance = 0,
	targetCount = 0,
	closeNpcCount = 0,
	rawNpcCount = 0,
	scanDebug = false,
	kills = 0,
	areaCleared = false,
	emptyScans = 0,
	lastScan = 0,
	lastAttack = 0,
	lastWalk = 0,
	lastEat = 0,
	forceEatUntil = 0,
	repairKitPending = false,
	repairKitPendingAt = 0,
	lastRepairLoot = 0,
	lastRepairScan = 0,
	equipmentSnapshot = nil,
	equipmentCaptured = false,
	lastEquipmentCheck = 0,
	midpointActive = false,
	midpointStage = "idle",
	midpointStartedAt = 0,
	midpointEnteredAt = 0,
	midpointPortalClickedAt = 0,
	midpointSkipAt = 0,
	midpointActionAt = 0,
	midpointButtonPhase = "skip",
	midpointInterfaceClosedAt = 0,
	midpointSawInterface = false,
	lastMidpointCheck = 0,
	checkpointChestDone = false,
	checkpointChestStage = "idle",
	checkpointChestAttempts = 0,
	checkpointChestClickedAt = 0,
	checkpointChestDialogAt = 0,
	checkpointChestDoneAt = 0,
	lastReequip = 0,
	lastQuickPray = 0,
	lastPortalCheck = 0,
	lastHpChangeAt = 0,
	lastForwardClick = 0,
	forwardClicked = false,
	forwardClickedAt = 0,
	forwardPortalId = 0,
	lastRepairAt = 0,
	lastRepairPortalId = 0,
	directTargetId = 0,
	directTargetSince = 0,
	stuckTargetId = 0,
	stuckFlushAt = 0,
	walkDebugPortalId = nil,
	portalDebug = "",
	quickPrayOn = false,
	foodAbility = false,
	foodCount = 0,
	lastFoodCheck = 0,
}

local attempts = { FeedMe = 0, EquipMe = 0, Preset = 0 }
local MAX_ATTEMPTS = 3

local function resetAttempts()
	attempts.FeedMe = 0
	attempts.EquipMe = 0
	attempts.Preset = 0
end

local function interfaceOpen()
	local ok, open = pcall(API.GetInterfaceOpenBySize, INTERFACE_ID)
	return ok and open == true
end

local function readVarbit(id)
	local ok, value = pcall(API.ReadVarbit, id, false)
	if ok then
		local number = tonumber(value)
		if number and number >= 0 then
			return number
		end
	end
	ok, value = pcall(API.ReadVarbit, id, true)
	if ok then
		local number = tonumber(value)
		if number and number >= 0 then
			return number
		end
	end
	return nil
end

local function readVpBit(id)
	local ok, value = pcall(API.VP_FindPSettBit, id)
	if ok then
		local number = tonumber(value)
		if number then
			return number
		end
	end
	return nil
end

local function clickFeedMe()
	return API.DoAction_Interface(0x2e, 0xffffffff, 1, INTERFACE_ID, COMPONENT_FEED_ME, -1, API.OFF_ACT_GeneralInterface_route)
end

local function clickEquipMe()
	return API.DoAction_Interface(0x2e, 0xffffffff, 1, INTERFACE_ID, COMPONENT_EQUIP_ME, -1, API.OFF_ACT_GeneralInterface_route)
end

local function clickPreset(preset)
	return API.DoAction_Interface(0xffffffff, 0xffffffff, 1, INTERFACE_ID, COMPONENT_PRESET, preset, API.OFF_ACT_GeneralInterface_route)
end

local function clickWorldBand(band)
	return API.DoAction_Interface(0xffffffff, 0xffffffff, 1, INTERFACE_ID, COMPONENT_WORLD_SELECT, worldBandOption(band), API.OFF_ACT_GeneralInterface_route)
end

local function clickStart()
	return API.DoAction_Interface(0x24, 0xffffffff, 1, INTERFACE_ID, 44, -1, API.OFF_ACT_GeneralInterface_route)
end

local NEW_GAME_PORTAL_ID = 107344
local PORTAL_ACTION = 0x39

local function clickNewPortal()
	return API.DoAction_Object1(PORTAL_ACTION, API.OFF_ACT_GeneralObject_route0, { NEW_GAME_PORTAL_ID }, 50)
end

local function waitForAnimationEnd(timeoutSeconds)
	local deadline = os.time() + (timeoutSeconds or 20)
	API.RandomSleep2(300, 1, 1)
	while (API.CheckAnim(40) or API.ReadPlayerMovin2())
		and os.time() < deadline
		and API.Read_LoopyLoop() do
		API.RandomSleep2(100, 1, 1)
	end
	API.RandomSleep2(600, 300, 400)
end

--------------------------------------------------------------------------------
-- Mutator selection (interface 1868)
--------------------------------------------------------------------------------

local function cleanInterfaceText(value)
	if type(value) ~= "string" then
		return nil
	end
	local text = value:gsub("<[^>]->", "")
	text = text:gsub("%s+", " ")
	text = text:gsub("^%s+", ""):gsub("%s+$", "")
	if text == "" or text:find("\0", 1, true) then
		return nil
	end
	return text
end

local function containsKnownMutator(text)
	local lower = string.lower(text)
	for _, name in ipairs(MUTATOR_KNOWN) do
		if string.find(lower, string.lower(name), 1, true) then
			return true
		end
	end
	return false
end

local function readMutatorChoices()
	mutatorPollCount = mutatorPollCount + 1
	runtime.mutatorPolls = mutatorPollCount
	if mutatorPollCount % 10 == 0 then
		print("Shattered Worlds: mutator scan attempt " .. mutatorPollCount)
	end

	if InterfaceComp5 == nil or type(InterfaceComp5.new) ~= "function" then
		if not mutatorScanDebug then
			mutatorScanDebug = true
			print("Shattered Worlds: InterfaceComp5.new is unavailable")
		end
		return nil
	end

	local choices = {}
	local found = false
	local lastError = nil

	for slot = 1, 3 do
		local okComp, comp = pcall(InterfaceComp5.new, MUTATOR_INTERFACE_ID, MUTATOR_SLOT_COMPONENTS[slot], -1, 0)
		if not okComp or comp == nil then
			lastError = tostring(comp)
		else
			local ok, info = pcall(API.ScanForInterfaceTest2Get2, true, comp)
			if not ok or info == nil then
				lastError = ok and "nil result" or tostring(info)
			else
				local okLen, count = pcall(function()
					return #info
				end)
				local row = nil
				if okLen and type(count) == "number" and count > 0 then
					row = info[1]
				end
				if not row then
					local okRow, first = pcall(function()
						return info[1]
					end)
					if okRow then
						row = first
					end
				end

				if row then
					local candidates = { row.textids, row.textitem, row.text }
					if type(row.memloc) == "number" and row.memloc ~= 0 then
						local okRead, raw = pcall(API.ReadChars, row.memloc, 64)
						if okRead then
							candidates[#candidates + 1] = raw
						end
					end

					local knownText = nil
					local fallbackText = nil
					for _, candidate in ipairs(candidates) do
						local text = cleanInterfaceText(candidate)
						if text then
							if containsKnownMutator(text) then
								knownText = text
								break
							end
							if not fallbackText then
								fallbackText = text
							end
						end
					end

					local text = knownText or fallbackText
					if text then
						choices[slot] = text
						found = true
					end
				else
					lastError = "empty result"
				end
			end
		end
	end

	if not found then
		if not mutatorScanDebug then
			mutatorScanDebug = true
			print("Shattered Worlds: mutator scan found no titles (" .. tostring(lastError) .. ")")
		end
		return nil
	end

	return choices
end

local function isNeverMutator(name)
	local lower = string.lower(name)
	for _, neverName in ipairs(MUTATOR_NEVER) do
		if string.find(lower, string.lower(neverName), 1, true) then
			return true
		end
	end
	return false
end

local function mutatorNameMatches(name, wanted)
	return string.find(string.lower(name), string.lower(wanted), 1, true) ~= nil
end

local function pickMutator(choices)
	for _, wanted in ipairs(MUTATOR_POSITIVE_ORDER) do
		for slot = 1, 3 do
			local name = choices[slot]
			if name and not isNeverMutator(name) and mutatorNameMatches(name, wanted) then
				return slot, wanted
			end
		end
	end
	for _, wanted in ipairs(MUTATOR_FALLBACK_ORDER) do
		for slot = 1, 3 do
			local name = choices[slot]
			if name and not isNeverMutator(name) and mutatorNameMatches(name, wanted) then
				return slot, wanted
			end
		end
	end
	return nil
end

local function mutatorWindowOpen()
	local ok, open = pcall(API.Interface_IsOpen, MUTATOR_INTERFACE_ID, 0, -1)
	if ok and open == true then
		return true
	end
	ok, open = pcall(API.GetInterfaceOpenBySize, MUTATOR_INTERFACE_ID)
	return ok and open == true
end

local function clickMutatorSlot(slot)
	local component = MUTATOR_ACTION_COMPONENTS[slot]
	if not component then
		return false
	end
	return API.DoAction_Interface(0x2e, 0xffffffff, 1, MUTATOR_INTERFACE_ID, component, -1, API.OFF_ACT_GeneralInterface_route)
end

--------------------------------------------------------------------------------
-- Applying our settings
--------------------------------------------------------------------------------

local function applySettings(isOpen, feedEquipOnly, includeWorld)
	runtime.interfaceOpen = isOpen
	if not isOpen then
		runtime.feedVarbit = nil
		runtime.equipVarbit = nil
		runtime.presetVarbit = nil
		runtime.status = "Interface closed"
		return false
	end

	local now = os.time()
	local applied = {}
	local issues = {}

	-- Feed me: varbit 35708 = 1 while the interface checkbox is ticked.
	local feedValue = readVarbit(VARBIT_FEED_ME)
	runtime.feedVarbit = feedValue
	local feedDesired = settings.FeedMe and 1 or 0
	if feedValue == nil then
		issues[#issues + 1] = "Feed varbit unavailable"
	elseif feedValue == feedDesired then
		attempts.FeedMe = 0
	elseif now - lastClick.FeedMe >= CLICK_COOLDOWN_SECONDS then
		if attempts.FeedMe < MAX_ATTEMPTS then
			clickFeedMe()
			attempts.FeedMe = attempts.FeedMe + 1
			lastClick.FeedMe = now
			applied[#applied + 1] = "Feed me " .. (settings.FeedMe and "on" or "off")
			API.RandomSleep2(450, 300, 550)
		else
			issues[#issues + 1] = "Feed me did not apply"
		end
	end

	-- Equip me: varbit 35707 = 1 while the interface checkbox is ticked.
	local equipValue = readVarbit(VARBIT_EQUIP_ME)
	runtime.equipVarbit = equipValue
	local equipDesired = settings.EquipMe and 1 or 0
	if equipValue == nil then
		issues[#issues + 1] = "Equip varbit unavailable"
	elseif equipValue == equipDesired then
		attempts.EquipMe = 0
	elseif now - lastClick.EquipMe >= CLICK_COOLDOWN_SECONDS then
		if attempts.EquipMe < MAX_ATTEMPTS then
			clickEquipMe()
			attempts.EquipMe = attempts.EquipMe + 1
			lastClick.EquipMe = now
			applied[#applied + 1] = "Equip me " .. (settings.EquipMe and "on" or "off")
			API.RandomSleep2(450, 300, 550)
		else
			issues[#issues + 1] = "Equip me did not apply"
		end
	end

	-- Equipment preset: varbit 22179 = currently selected preset (0-18).
	-- Checkpoints already carry the loadout, so only Feed me / Equip me are
	-- checked there.
	local presetValue = nil
	if not feedEquipOnly then
		presetValue = readVarbit(VARBIT_PRESET)
		runtime.presetVarbit = presetValue
		if presetValue == nil then
			issues[#issues + 1] = "preset varbit unavailable"
		elseif presetValue == settings.Preset then
			attempts.Preset = 0
		elseif now - lastClick.Preset >= CLICK_COOLDOWN_SECONDS then
			if attempts.Preset < MAX_ATTEMPTS then
				clickPreset(settings.Preset)
				attempts.Preset = attempts.Preset + 1
				lastClick.Preset = now
				applied[#applied + 1] = "preset " .. settings.Preset
				API.RandomSleep2(450, 300, 550)
			else
				issues[#issues + 1] = "preset " .. settings.Preset .. " did not apply"
			end
		end

	end

	-- There is no known varbit for the world band, so only click it when the
	-- interface just opened, the setting changed, or Apply was pressed. At a
	-- checkpoint this also runs when Repeat is enabled.
	if not feedEquipOnly or includeWorld then
		if worldNeedsApply and now - lastClick.World >= CLICK_COOLDOWN_SECONDS then
			local worldLabel = worldLabels[settings.World + 1]
			local worldClicked = clickWorldBand(settings.World)
			lastClick.World = now
			if worldClicked then
				worldNeedsApply = false
				worldAttempts = 0
				worldIssue = nil
				applied[#applied + 1] = "worlds " .. worldLabel
			else
				worldAttempts = worldAttempts + 1
				if worldAttempts >= 2 then
					worldNeedsApply = false
					worldAttempts = 0
					worldIssue = "worlds " .. worldLabel .. " not available"
				end
			end
			API.RandomSleep2(450, 300, 550)
		end
	end

	local ready = true
	if feedValue == nil or feedValue ~= feedDesired then
		ready = false
	end
	if equipValue == nil or equipValue ~= equipDesired then
		ready = false
	end
	if not feedEquipOnly then
		if presetValue == nil or presetValue ~= settings.Preset then
			ready = false
		end
	end
	if not feedEquipOnly or includeWorld then
		if worldIssue or worldNeedsApply then
			ready = false
		end
	end

	if #applied > 0 then
		runtime.status = "Applied: " .. table.concat(applied, ", ")
	elseif #issues > 0 then
		runtime.status = table.concat(issues, ", ")
	elseif feedEquipOnly and not includeWorld then
		runtime.status = "Feed me / Equip me match"
	elseif worldIssue then
		runtime.status = worldIssue
	elseif worldNeedsApply then
		runtime.status = "Retrying world select..."
	else
		runtime.status = "Settings match"
	end
	return ready
end

--------------------------------------------------------------------------------
-- Start-new-game flow
--------------------------------------------------------------------------------

local function setStartPhase(phase, status)
	startFlow.phase = phase
	startFlow.phaseStart = os.time()
	if status then
		runtime.status = status
	end
end

local function finishStartFlow(status)
	startFlow.active = false
	startFlow.phase = "idle"
	startFlow.portalClicked = false
	startFlow.skipSettings = false
	runtime.status = status or "In new area"
	print("Shattered Worlds: " .. (status or "In new area"))
end

local function abortStartFlow(reason)
	startFlow.active = false
	startFlow.phase = "idle"
	startFlow.portalClicked = false
	startFlow.skipSettings = false
	runtime.status = reason
	print("Shattered Worlds: start aborted: " .. reason)
end

local AREA_MOVE_DISTANCE = 10

local function coordValue(coord, key)
	if coord == nil then
		return nil
	end
	local ok, value = pcall(function()
		return coord[key]
	end)
	if ok then
		return tonumber(value)
	end
	return nil
end

local function snapshotCoord(coord)
	if coord == nil then
		return nil
	end
	local x = coordValue(coord, "x")
	local y = coordValue(coord, "y")
	local z = coordValue(coord, "z")
	if x == nil or y == nil then
		return nil
	end
	return { x = x, y = y, z = z or 0 }
end

local function playerMovedSinceStart()
	local before = startFlow.preStartCoord
	if type(before) ~= "table" then
		return false
	end

	local okCoord, current = pcall(API.PlayerCoord)
	local after = okCoord and snapshotCoord(current) or nil
	if not after then
		return false
	end

	local dx = after.x - before.x
	local dy = after.y - before.y
	local dz = after.z - before.z
	if math.sqrt(dx * dx + dy * dy + dz * dz) >= AREA_MOVE_DISTANCE then
		return true
	end

	local okRegion, currentRegion = pcall(API.PlayerRegion)
	local afterRegion = okRegion and snapshotCoord(currentRegion) or nil
	local beforeRegion = startFlow.preStartRegion
	if type(afterRegion) == "table" and type(beforeRegion) == "table" then
		if afterRegion.x ~= beforeRegion.x
			or afterRegion.y ~= beforeRegion.y
			or afterRegion.z ~= beforeRegion.z then
			return true
		end
	end

	local okInstanced, currentInstanced = pcall(API.InInstancedArea)
	if okInstanced and startFlow.preStartInstanced ~= nil then
		if currentInstanced ~= startFlow.preStartInstanced then
			return true
		end
	end

	return false
end

local function processStartFlow(open)
	local now = os.time()
	local phase = startFlow.phase

	if phase == "portal" then
		if open then
			setStartPhase("prepare", "Match setup open - applying settings")
		elseif not startFlow.portalClicked then
			-- Direct interface/object actions are authoritative; send once.
			clickNewPortal()
			startFlow.portalClicked = true
			runtime.status = "Entering portal..."
			API.RandomSleep2(700, 300, 400)
			waitForAnimationEnd(30)
			setStartPhase("waitInterface", "Waiting for match setup...")
		end
	elseif phase == "waitInterface" then
		if open then
			setStartPhase("prepare", "Match setup open - applying settings")
		elseif now - startFlow.phaseStart > 30 then
			abortStartFlow("Match setup did not open")
		end
	elseif phase == "prepare" then
		if not open then
			abortStartFlow("Match setup closed before start")
		elseif startFlow.skipSettings or combat.midpointActive then
			-- At a checkpoint, still make sure Feed me and Equip me match the
			-- GUI. The preset is left alone; the world band is re-applied only
			-- when Repeat is enabled, otherwise the game keeps its max range.
			local ready = applySettings(true, true, settings.Repeat)
			if ready and now - startFlow.phaseStart >= 1 then
				setStartPhase("clickStart", "Checkpoint settings ready - starting match")
			elseif now - startFlow.phaseStart > 20 then
				setStartPhase("clickStart", "Checkpoint settings not confirmed - starting anyway")
				print("Shattered Worlds: checkpoint Feed me / Equip me not confirmed - starting anyway")
			end
		else
			local ready = applySettings(true)
			if worldIssue then
				abortStartFlow(worldIssue)
			elseif ready and now - startFlow.phaseStart >= 1 then
				setStartPhase("clickStart", "Settings ready - starting match")
			elseif now - startFlow.phaseStart > 20 then
				abortStartFlow("Settings did not apply in time")
			end
		end
	elseif phase == "clickStart" then
		if not open then
			abortStartFlow("Match setup closed before Start")
		elseif now - startFlow.phaseStart >= 1 then
			local okCoord, coord = pcall(API.PlayerCoord)
			startFlow.preStartCoord = okCoord and snapshotCoord(coord) or nil
			local okRegion, region = pcall(API.PlayerRegion)
			startFlow.preStartRegion = okRegion and snapshotCoord(region) or nil
			local okInstanced, instanced = pcall(API.InInstancedArea)
			if okInstanced then
				startFlow.preStartInstanced = (instanced == true)
			else
				startFlow.preStartInstanced = nil
			end
			local clicked = clickStart()
			startFlow.startAttempts = startFlow.startAttempts + 1
			if clicked then
				setStartPhase("starting", "Starting match...")
			elseif startFlow.startAttempts >= 3 then
				abortStartFlow("Start button did not respond")
			else
				runtime.status = "Start click rejected - retrying..."
				startFlow.phaseStart = now
			end
		end
	elseif phase == "starting" then
		if not open then
			setStartPhase("waitMutator", "Match started - waiting for mutator...")
		elseif now - startFlow.phaseStart > 8 then
			startFlow.startAttempts = startFlow.startAttempts + 1
			if startFlow.startAttempts >= 4 then
				abortStartFlow("Match did not start")
			else
				setStartPhase("prepare", "Start did not register - retrying...")
			end
		end
	elseif phase == "waitMutator" then
		if not open and not startFlow.sawMutator and now - startFlow.phaseStart > 4 then
			setStartPhase("verifyArea", "Verifying new area...")
		elseif open and now - startFlow.phaseStart > 10 then
			abortStartFlow("Match did not start")
		end
	elseif phase == "verifyArea" then
		if playerMovedSinceStart() then
			finishStartFlow("In new area")
		elseif now - startFlow.phaseStart > 8 then
			abortStartFlow("Start failed - player did not move")
		end
	end
end

--------------------------------------------------------------------------------
-- Mutator handler
--------------------------------------------------------------------------------

local function handleMutatorWindow()
	local now = os.time()
	local choices = readMutatorChoices()
	if not choices then
		runtime.status = "Mutator window loading..."
		return false
	end

	local signature = string.format(
		"%s | %s | %s",
		choices[1] or "?",
		choices[2] or "?",
		choices[3] or "?"
	)
	runtime.mutatorChoices = signature
	if signature ~= mutatorSignature then
		mutatorSignature = signature
		mutatorAttempts = 0
		print("Shattered Worlds: mutator choices: " .. signature)
	end

	local slot, wanted = pickMutator(choices)
	if not slot then
		runtime.status = "No allowed mutator"
		return false
	end
	if mutatorAttempts >= 3 then
		runtime.status = "Mutator click did not register"
		return false
	end
	if now - lastMutatorClick < MUTATOR_SELECT_COOLDOWN_SECONDS then
		return false
	end

	local name = choices[slot] or wanted
	local clicked = clickMutatorSlot(slot)
	mutatorAttempts = mutatorAttempts + 1
	lastMutatorClick = now
	if clicked then
		mutatorSelectedThisWindow = true
		runtime.lastMutator = name
		runtime.status = "Selected mutator: " .. name
		print("Shattered Worlds: selected mutator " .. name .. " (slot " .. slot .. ")")
	else
		runtime.status = "Mutator click rejected: " .. name
	end
	API.RandomSleep2(600, 300, 400)
	return clicked == true
end

--------------------------------------------------------------------------------
-- Combat / area clearing
--------------------------------------------------------------------------------

local COMBAT_SCAN_RADII = { 10, 20, 30 }
local COMBAT_SCAN_INTERVAL_MS = 600
local COMBAT_PORTAL_INTERVAL_MS = 2000
local COMBAT_ATTACK_COOLDOWN_MS = 1200
local COMBAT_EAT_AT = 60
local COMBAT_EAT_COOLDOWN_MS = 1600
local COMBAT_QUICK_PRAY_COOLDOWN_MS = 2000
local COMBAT_CLEAR_CONFIRM_SCANS = 3
local COMBAT_TARGET_VC = 2059
local COMBAT_ATTACK_WHILE_MOVING_RANGE = 11
local COMBAT_DIRECT_STUCK_MS = 15000
local COMBAT_STUCK_FLUSH_MS = 5000
-- Close-combat guard: only NPCs with straight-line Distance under this value
-- are considered for highest-combat-level selection.
local COMBAT_CLOSE_COMBAT_DISTANCE = 10

-- Shattered Worlds "Feed me" chicken tiers. Inventory:HasFood() is used as a
-- fallback for player-brought food that is not in this table.
local FOOD_IDS = {
	[40133] = true, -- Cooked chicken
	[40134] = true, -- Glazed chicken
	[40135] = true, -- Garlic chicken
	[40136] = true, -- Lemon and herb chicken
	[40137] = true, -- Sticky barbecue chicken
	[40138] = true, -- Karamja spiced chicken
	[40139] = true, -- Puro puro chicken
}

-- Checkpoint / halfway return flow. The red checkpoint portal starts the next
-- set of worlds; 1865 is the skip/continue prompt shown during the transition.
local MIDPOINT_PORTAL_ID = 107370
local MIDPOINT_PORTAL_MAX_DISTANCE = 50
-- The checkpoint chest and red portal always spawn in the same small room.
local MIDPOINT_PORTAL_SCAN_DISTANCE = 15
local MIDPOINT_INTERFACE_ID = 1865
local MIDPOINT_SKIP_COMPONENT = 119
local MIDPOINT_ACTION_COMPONENT = 103
local MIDPOINT_PORTAL_COOLDOWN_MS = 2500
local MIDPOINT_BUTTON_COOLDOWN_MS = 1200
local MIDPOINT_RETURN_TIMEOUT_MS = 120000

-- Checkpoint reward chest and its confirmation dialog.
local CHECKPOINT_CHEST_ID = 107366
local CHECKPOINT_CHEST_SCAN_DISTANCE = 15
local CHECKPOINT_CHEST_CLICK_COOLDOWN_MS = 2500
local CHECKPOINT_CHEST_MAX_ATTEMPTS = 3
local CHECKPOINT_DIALOG_INTERFACE = 1186
local CHECKPOINT_DIALOG_OPTION = 8
local CHECKPOINT_DIALOG_TEXT = "Yes, open it now and do not ask me again"

local function readVarClient(id)
	local ok, vb = pcall(API.VC_FindPSett, id)
	if not ok or vb == nil then
		return nil
	end
	if type(vb) == "number" then
		if vb == -1 then
			return 0
		end
		return (vb >= 0) and vb or nil
	end
	local state = vb.state
	if state == nil then
		return nil
	end
	if state == -1 then
		return 0
	end
	return (state >= 0) and state or nil
end

local function toArray(list)
	local result = {}
	if list == nil then
		return result
	end
	local ok = pcall(function()
		for _, value in ipairs(list) do
			result[#result + 1] = value
		end
	end)
	if ok and #result > 0 then
		return result
	end
	pcall(function()
		for _, value in pairs(list) do
			if type(value) == "table" then
				result[#result + 1] = value
			end
		end
	end)
	return result
end

local function scanCombatNpcs()
	-- startpathreach >= 0 fills AllObject.Starpath_Distance and drops
	-- unreachable NPCs, so targeting uses actual walkable distance.
	local ok, list = pcall(API.ReadAllObjectsArray, { 1 }, {}, {}, 0)
	if not ok then
		return {}
	end
	return toArray(list)
end

local function npcDistance(npc)
	local pathDistance = tonumber(npc.Starpath_Distance)
	if pathDistance and pathDistance >= 0 then
		return pathDistance
	end
	local distance = tonumber(npc.Distance)
	if distance then
		return distance
	end
	local okPlayer, player = pcall(API.PlayerCoord)
	local playerCoord = okPlayer and snapshotCoord(player) or nil
	local tileCoord = snapshotCoord(npc.Tile_XYZ)
	if not playerCoord or not tileCoord then
		return 9999
	end
	local dx = math.abs(tileCoord.x - playerCoord.x)
	local dy = math.abs(tileCoord.y - playerCoord.y)
	return math.max(dx, dy)
end

-- Return a tile a few steps from the target. DoAction_Tile's own reachability
-- check picks the closest walkable spot, so there is no need to pre-test the
-- tile with StarPathReachable here.
local function walkNearTile(coord, desiredDistance)
	local targetCoord = snapshotCoord(coord)
	if not targetCoord then
		return nil
	end
	local okPlayer, player = pcall(API.PlayerCoord)
	local playerCoord = okPlayer and snapshotCoord(player) or nil
	if not playerCoord then
		return FFPOINT.new(targetCoord.x, targetCoord.y, targetCoord.z)
	end

	local dx = playerCoord.x - targetCoord.x
	local dy = playerCoord.y - targetCoord.y
	local length = math.max(math.abs(dx), math.abs(dy))
	if length < 0.1 then
		dx, dy, length = 0, 1, 1
	end
	local distance = desiredDistance or 3
	return FFPOINT.new(
		math.floor(targetCoord.x + (dx / length) * distance + 0.5),
		math.floor(targetCoord.y + (dy / length) * distance + 0.5),
		targetCoord.z
	)
end

--------------------------------------------------------------------------------
-- Map sweep using combined-blocker tiles (type 99)
--------------------------------------------------------------------------------

-- Type 99 records are only emitted around the player, so the walk set is kept
-- for the whole world and grows as the bot moves. Corners that have not been
-- visited yet become sweep targets, which keeps distant NPCs loaded before
-- they can despawn (and therefore keeps their repair-kit drops available).
local SWEEP_VISIT_RADIUS = 5
local SWEEP_SCAN_INTERVAL_MS = 1000
local SWEEP_TARGET_TIMEOUT_MS = 30000
local SWEEP_STALL_MS = 5000
local SWEEP_TIMEOUT_MS = 180000

local SWEEP_NEIGHBORS = {
	{ dx = 1, dy = 0, leaveBit = 2, enterBit = 8 },  -- east
	{ dx = -1, dy = 0, leaveBit = 8, enterBit = 2 }, -- west
	{ dx = 0, dy = 1, leaveBit = 4, enterBit = 1 },  -- south
	{ dx = 0, dy = -1, leaveBit = 1, enterBit = 4 }, -- north
}

local sweep = {
	tiles = {},
	visited = {},
	bad = {},
	retryAfter = {},
	target = nil,
	targetKey = nil,
	targetWide = false,
	targetBestDist = nil,
	targetProgressAt = 0,
	lastScan = 0,
	lastProgressAt = 0,
	startedAt = 0,
	done = false,
	bfs = nil,
	bfsAt = 0,
	bfsPx = nil,
	bfsPy = nil,
	mapCount = 0,
	remaining = 0,
	logged = false,
	wideMode = false,
}

local function sweepTileKey(x, y)
	return string.format("%d,%d", math.floor(x), math.floor(y))
end

local function sweepDirBit(value, bit)
	return math.floor((tonumber(value) or 0) / bit) % 2 == 1
end

local function sweepDirAnd(a, b)
	local out = 0
	if sweepDirBit(a, 1) and sweepDirBit(b, 1) then out = out + 1 end
	if sweepDirBit(a, 2) and sweepDirBit(b, 2) then out = out + 2 end
	if sweepDirBit(a, 4) and sweepDirBit(b, 4) then out = out + 4 end
	if sweepDirBit(a, 8) and sweepDirBit(b, 8) then out = out + 8 end
	return out
end

local function resetSweep()
	sweep.tiles = {}
	sweep.visited = {}
	sweep.bad = {}
	sweep.retryAfter = {}
	sweep.target = nil
	sweep.targetKey = nil
	sweep.targetWide = false
	sweep.targetBestDist = nil
	sweep.targetProgressAt = 0
	sweep.lastScan = 0
	sweep.lastProgressAt = API.SystemTime()
	sweep.startedAt = API.SystemTime()
	sweep.done = false
	sweep.bfs = nil
	sweep.bfsAt = 0
	sweep.bfsPx = nil
	sweep.bfsPy = nil
	sweep.mapCount = 0
	sweep.remaining = 0
	sweep.logged = false
	sweep.wideMode = false
	combat.sweepRemaining = 0
end

local function scanWalkMap()
	local ok, list = pcall(API.ReadAllObjectsArray, { 99 }, {}, {}, -1)
	if not ok then
		return false
	end
	local added = 0
	for _, tile in ipairs(toArray(list)) do
		if string.lower(tostring(tile.Name or "")) == "walk" then
			local coord = snapshotCoord(tile.Tile_XYZ)
			local x = coord and tonumber(coord.x) or nil
			local y = coord and tonumber(coord.y) or nil
			local valid = x and y
				and x == x and y == y
				and x ~= math.huge and x ~= -math.huge
				and y ~= math.huge and y ~= -math.huge
			if valid then
				local key = sweepTileKey(x, y)
				local mask = math.floor(tonumber(tile.Unique_Id) or 15) % 16
				if mask == 0 then
					mask = 15
				end
				local previous = sweep.tiles[key]
				if not previous then
					sweep.tiles[key] = {
						x = math.floor(x),
						y = math.floor(y),
						mask = mask,
					}
					added = added + 1
				else
					-- Conflicting records: only keep directions both allow.
					previous.mask = sweepDirAnd(previous.mask, mask)
				end
			end
		end
	end
	sweep.mapCount = 0
	for _ in pairs(sweep.tiles) do
		sweep.mapCount = sweep.mapCount + 1
	end
	return added > 0
end

local function buildSweepBfs(now)
	local okPlayer, player = pcall(API.PlayerCoord)
	local playerCoord = okPlayer and snapshotCoord(player) or nil
	if not playerCoord then
		return nil
	end
	local px = math.floor(playerCoord.x)
	local py = math.floor(playerCoord.y)
	local pz = playerCoord.z or 0

	if sweep.bfs
		and now - sweep.bfsAt < 1000
		and sweep.bfsPx == px
		and sweep.bfsPy == py then
		return sweep.bfs
	end

	-- Seed from the player's own tile even when it is not a Walk record
	-- (standing on a portal/pad is normal). This avoids seeding from a tile in
	-- a different room just because it happens to be nearby.
	local startKey = sweepTileKey(px, py)
	local dist = { [startKey] = 0 }
	local prev = {}
	local order = { startKey }
	local head = 1
	while head <= #order do
		local key = order[head]
		head = head + 1
		local tile = sweep.tiles[key]
		if not tile and key == startKey then
			tile = { x = px, y = py, mask = 15 }
		end
		if tile then
			local base = dist[key]
			for _, neighbour in ipairs(SWEEP_NEIGHBORS) do
				local nextKey = sweepTileKey(tile.x + neighbour.dx, tile.y + neighbour.dy)
				local nextTile = sweep.tiles[nextKey]
				if nextTile
					and not dist[nextKey]
					and sweepDirBit(tile.mask, neighbour.leaveBit)
					and sweepDirBit(nextTile.mask, neighbour.enterBit) then
					dist[nextKey] = base + 1
					prev[nextKey] = key
					order[#order + 1] = nextKey
				end
			end
		end
	end

	local bfs = {
		px = px,
		py = py,
		pz = pz,
		startKey = startKey,
		dist = dist,
		prev = prev,
		order = order,
		at = now,
	}
	sweep.bfs = bfs
	sweep.bfsAt = now
	sweep.bfsPx = px
	sweep.bfsPy = py
	return bfs
end

local function markSweepVisited(bfs, now)
	local changed = false
	for key, distance in pairs(bfs.dist) do
		if distance <= SWEEP_VISIT_RADIUS and not sweep.visited[key] then
			sweep.visited[key] = true
			changed = true
		end
	end
	if changed then
		sweep.lastProgressAt = now
	end
	return changed
end

local function countSweepRemaining(bfs, now)
	local count = 0
	for key in pairs(bfs.dist) do
		if not sweep.visited[key]
			and not sweep.bad[key]
			and (sweep.retryAfter[key] or 0) <= now then
			count = count + 1
		end
	end
	if count == 0 then
		-- Reachable local component is covered; the last-resort outer-map
		-- search is still pending.
		for key in pairs(sweep.tiles) do
			if not bfs.dist[key]
				and not sweep.visited[key]
				and not sweep.bad[key]
				and (sweep.retryAfter[key] or 0) <= now then
				count = count + 1
			end
		end
	end
	return count
end

local function sweepTileScore(tile, bfs, walkDistance)
	-- Prefer corners/edges first: a tile with missing/open-blocked walk
	-- neighbours is on the map boundary, where NPCs are most easily missed.
	local openNeighbours = 0
	for _, neighbour in ipairs(SWEEP_NEIGHBORS) do
		local nextTile = sweep.tiles[sweepTileKey(
			tile.x + neighbour.dx,
			tile.y + neighbour.dy
		)]
		if nextTile
			and sweepDirBit(tile.mask, neighbour.leaveBit)
			and sweepDirBit(nextTile.mask, neighbour.enterBit) then
			openNeighbours = openNeighbours + 1
		end
	end
	local straight = math.max(
		math.abs(tile.x - bfs.px),
		math.abs(tile.y - bfs.py)
	)
	local score = (4 - openNeighbours) * 100000 + straight
	if walkDistance then
		score = score + walkDistance * 1000
	else
		score = score + straight * 1000
	end
	return score
end

local function chooseSweepTarget(bfs, now)
	local best, bestKey, bestScore = nil, nil, nil
	for key, distance in pairs(bfs.dist) do
		if not sweep.visited[key]
			and not sweep.bad[key]
			and (sweep.retryAfter[key] or 0) <= now then
			local tile = sweep.tiles[key]
			if tile then
				local score = sweepTileScore(tile, bfs, distance)
				if not bestScore or score > bestScore then
					best, bestKey, bestScore = tile, key, score
				end
			end
		end
	end
	if best then
		return best, bestKey, false
	end

	-- Last resort: Walk tiles outside the locally connected component. The
	-- client's DoAction_Tile reachability decides whether they are actually
	-- walkable; a rejected tile is marked bad and never clicked again.
	for key, tile in pairs(sweep.tiles) do
		if not bfs.dist[key]
			and not sweep.visited[key]
			and not sweep.bad[key]
			and (sweep.retryAfter[key] or 0) <= now then
			local score = sweepTileScore(tile, bfs, nil)
			if not bestScore or score > bestScore then
				best, bestKey, bestScore = tile, key, score
			end
		end
	end
	return best, bestKey, best ~= nil
end

-- Returns true while the bot should keep sweeping. False means the known
-- reachable map is covered (or there is no usable type-99 data) and the normal
-- portal/area-clear logic may proceed.
local function sweepTick(now)
	if sweep.startedAt == 0 then
		sweep.startedAt = now
	end
	if sweep.lastProgressAt == 0 then
		sweep.lastProgressAt = now
	end
	if now - sweep.lastScan >= SWEEP_SCAN_INTERVAL_MS then
		sweep.lastScan = now
		if scanWalkMap() then
			sweep.lastProgressAt = now
			sweep.bfs = nil
			sweep.done = false
		end
	end
	if not sweep.logged and sweep.mapCount > 0 then
		sweep.logged = true
		print(string.format(
			"Shattered Worlds: sweep map loaded (%d walk tiles)",
			sweep.mapCount
		))
	end
	if sweep.done then
		return false
	end
	-- Do not let empty scans from an earlier position count toward the portal
	-- clear check while the map is still being swept.
	combat.emptyScans = 0
	combat.areaCleared = false
	if now - (sweep.startedAt or now) > SWEEP_TIMEOUT_MS then
		sweep.done = true
		combat.sweepRemaining = 0
		combat.status = "Map sweep timed out - heading to portal"
		print("Shattered Worlds: map sweep timed out")
		return false
	end

	local bfs = buildSweepBfs(now)
	if not bfs then
		return false
	end
	markSweepVisited(bfs, now)
	sweep.remaining = countSweepRemaining(bfs, now)
	combat.sweepRemaining = sweep.remaining

	if sweep.target then
		local key = sweep.targetKey
		if not key or not sweep.tiles[key] or sweep.visited[key] or sweep.bad[key] then
			sweep.target = nil
			sweep.targetKey = nil
		else
			local targetDistance = bfs.dist[key]
			local straight = math.max(
				math.abs(sweep.target.x - bfs.px),
				math.abs(sweep.target.y - bfs.py)
			)
			if not sweep.targetWide and not targetDistance then
				-- No longer reachable from where we are standing.
				sweep.target = nil
				sweep.targetKey = nil
			elseif (sweep.targetWide and straight <= 2)
				or (not sweep.targetWide and targetDistance and targetDistance <= 2) then
				sweep.visited[key] = true
				sweep.target = nil
				sweep.targetKey = nil
				sweep.lastProgressAt = now
			elseif not sweep.targetWide then
				local progressDistance = targetDistance
				if not sweep.targetBestDist or progressDistance < sweep.targetBestDist then
					sweep.targetBestDist = progressDistance
					sweep.targetProgressAt = now
				elseif now - (sweep.targetProgressAt or now) > SWEEP_TARGET_TIMEOUT_MS then
					-- No progress: a fight or a detour may have interrupted
					-- this walk. Put the tile on a short retry cooldown instead
					-- of permanently skipping a corner.
					sweep.retryAfter[key] = now + 3000
					sweep.lastProgressAt = now
					sweep.target = nil
					sweep.targetKey = nil
				end
			else
				-- Outer-map target: movement is the only progress signal.
				local moving = false
				pcall(function()
					moving = API.ReadPlayerMovin2() == true
				end)
				if moving then
					sweep.targetProgressAt = now
				elseif now - (sweep.targetProgressAt or now) > 15000 then
					sweep.retryAfter[key] = now + 30000
					sweep.lastProgressAt = now
					sweep.target = nil
					sweep.targetKey = nil
				end
			end
		end
	end

	if not sweep.target then
		local target, key, wide = chooseSweepTarget(bfs, now)
		if not target then
			local pendingRetry = false
			for tileKey in pairs(sweep.tiles) do
				if not sweep.visited[tileKey]
					and not sweep.bad[tileKey]
					and (sweep.retryAfter[tileKey] or 0) > now then
					pendingRetry = true
					break
				end
			end
			if pendingRetry then
				combat.status = "Map sweep - waiting for retry"
				return true
			end
			if now - (sweep.lastProgressAt or now) > SWEEP_STALL_MS then
				sweep.done = true
				combat.sweepRemaining = 0
				combat.status = "Map sweep complete - goal still incomplete"
				print("Shattered Worlds: map sweep complete")
				return false
			end
			combat.status = "Map sweep complete - waiting for map update"
			return true
		end
		if wide and not sweep.wideMode then
			sweep.wideMode = true
			-- Give the outer-map search its own timeout budget.
			sweep.startedAt = now
			print("Shattered Worlds: local map covered - searching outer corners")
		end
		sweep.target = target
		sweep.targetKey = key
		sweep.targetWide = wide or false
		sweep.targetBestDist = wide
			and math.max(
				math.abs(target.x - bfs.px),
				math.abs(target.y - bfs.py)
			)
			or bfs.dist[key]
		sweep.targetProgressAt = now
		combat.status = wide
			and string.format("Searching outer map (%d,%d)", target.x, target.y)
			or string.format("Sweeping corner (%d,%d)", target.x, target.y)
	end

	local moving = false
	pcall(function()
		moving = API.ReadPlayerMovin2() == true
	end)
	if not moving and now - combat.lastWalk > 1500 then
		local goal = FFPOINT.new(sweep.target.x, sweep.target.y, bfs.pz)
		-- Local targets use the API reachability check. Outer-map targets
		-- disable it so the client itself can try a route outside the scanned
		-- area; the movement watchdog above rejects dead targets.
		local reach = sweep.targetWide and -1 or 2
		local ok, result = pcall(API.DoAction_Tile, goal, reach)
		if ok and result == true then
			combat.lastWalk = now
			combat.status = string.format(
				"Checking corner (%d,%d)",
				sweep.target.x,
				sweep.target.y
			)
		else
			sweep.bad[sweep.targetKey] = true
			sweep.target = nil
			sweep.targetKey = nil
		end
	end
	return true
end

local function isAttackableNpc(npc)
	local life = tonumber(npc.Life) or 0
	if life <= 1 then
		return false
	end
	-- In Shattered Worlds every named NPC in the area is a hostile target.
	if tostring(npc.Name or "") == "" then
		return false
	end
	if tonumber(npc.Bool1) == 1 then
		return false
	end
	return true
end

-- Unique_Id > 0 is the stable target identity. Fall back to Id only when the
-- client does not provide a unique id.
local function npcTargetKey(npc)
	local uniqueId = tonumber(npc.Unique_Id) or 0
	if uniqueId > 0 then
		return uniqueId
	end
	return tonumber(npc.Id)
end

local function findNearestAttackable(npcs, maxRadius)
	local best, bestDistance = nil, nil
	for _, npc in ipairs(npcs) do
		if isAttackableNpc(npc) then
			local distance = npcDistance(npc)
			if (not maxRadius or distance <= maxRadius)
				and (not bestDistance or distance < bestDistance) then
				best, bestDistance = npc, distance
			end
		end
	end
	return best, bestDistance
end

-- Pick the highest-combat-level attackable NPC whose straight-line Distance is
-- under maxDistance. Ties go to the nearest NPC.
local function findHighestCombatLevel(npcs, maxDistance)
	local best, bestLevel, bestDistance = nil, nil, nil
	for _, npc in ipairs(npcs) do
		if isAttackableNpc(npc) then
			local distance = tonumber(npc.Distance)
			if distance and (not maxDistance or distance < maxDistance) then
				local level = tonumber(npc.Cmb_lv) or 0
				if not bestLevel
					or level > bestLevel
					or (level == bestLevel and distance < (bestDistance or 9999)) then
					best, bestLevel, bestDistance = npc, level, distance
				end
			end
		end
	end
	return best, bestDistance, bestLevel
end

local function countAttackable(npcs, maxRadius)
	local count = 0
	for _, npc in ipairs(npcs) do
		if isAttackableNpc(npc) then
			local distance = npcDistance(npc)
			if not maxRadius or distance <= maxRadius then
				count = count + 1
			end
		end
	end
	return count
end

local function detectMinigame()
	local ok, objects = pcall(API.ReadAllObjectsArray, { 0 }, {}, {}, -1)
	local objectList = ok and toArray(objects) or {}
	local portalCount = 0
	local exitFound = false
	if ok and objects ~= nil then
		for _, object in ipairs(objectList) do
			local name = string.lower(tostring(object.Name or ""))
			if string.find(name, "portal", 1, true) then
				portalCount = portalCount + 1
				local action = string.lower(tostring(object.Action or ""))
				if string.find(action, "exit", 1, true) then
					exitFound = true
				end
			end
		end
	end

	local instanced = false
	local okInstanced, instancedValue = pcall(API.InInstancedArea)
	if okInstanced then
		instanced = instancedValue == true
	end

	local hudOpen = false
	pcall(function()
		hudOpen = API.GetInterfaceOpenBySize(1866) == true
		if not hudOpen then
			hudOpen = API.Interface_IsOpen(1866, 64, -1) == true
		end
	end)

	combat.portalDebug = string.format(
		"portals=%d exit=%s inst=%s hud=%s",
		portalCount,
		tostring(exitFound),
		tostring(instanced),
		tostring(hudOpen)
	)

	-- The 1866 HUD is the Shattered Worlds HUD, so it is required. The portals
	-- and/or instanced flag confirm we are actually in a world, not the lobby.
	return hudOpen and ((portalCount >= 2 and exitFound) or instanced)
end

local function findForwardPortal()
	local ok, objects = pcall(API.ReadAllObjectsArray, { 0 }, {}, {}, -1)
	local list = ok and toArray(objects) or {}
	for _, object in ipairs(list) do
		local name = string.lower(tostring(object.Name or ""))
		local action = string.lower(tostring(object.Action or ""))
		if string.find(name, "portal", 1, true)
			and not string.find(action, "exit", 1, true) then
			-- The forward portal's option changes between Continue/Enter and
			-- Repair depending on its state, so accept Repair here too.
			if string.find(action, "continue", 1, true)
				or string.find(action, "enter", 1, true)
				or string.find(action, "repair", 1, true) then
				return object
			end
		end
	end
	return nil
end

local function findAnyPortal()
	local ok, objects = pcall(API.ReadAllObjectsArray, { 0 }, {}, {}, -1)
	local list = ok and toArray(objects) or {}
	local best, bestDistance = nil, nil
	for _, object in ipairs(list) do
		local name = string.lower(tostring(object.Name or ""))
		local action = string.lower(tostring(object.Action or ""))
		-- Never use the Exit portal as a walking target. The forward portal
		-- (Continue/Enter) or the broken forward portal (Repair) is the one
		-- worth loading the rest of the area around.
		if string.find(name, "portal", 1, true)
			and not string.find(action, "exit", 1, true) then
			local distance = npcDistance(object)
			if not bestDistance or distance < bestDistance then
				best, bestDistance = object, distance
			end
		end
	end
	return best, bestDistance
end

--------------------------------------------------------------------------------
-- Checkpoint return (every 5 worlds)
--------------------------------------------------------------------------------

local function findCheckpointPortal()
	local ok, list = pcall(
		API.GetAllObjArray1,
		{ MIDPOINT_PORTAL_ID },
		MIDPOINT_PORTAL_SCAN_DISTANCE,
		{ 0, 8, 12 }
	)
	if not ok or list == nil then
		-- Fallback for the wall/decor pair: scan objects and decor by id.
		ok, list = pcall(
			API.ReadAllObjectsArray,
			{ 0, 12 },
			{ MIDPOINT_PORTAL_ID },
			{},
			-1
		)
	end
	if not ok then
		return nil, nil
	end
	local best, bestDistance = nil, nil
	for _, object in ipairs(toArray(list)) do
		local action = string.lower(tostring(object.Action or ""))
		local actionMatches = action == ""
			or string.find(action, "return", 1, true)
			or string.find(action, "shattered", 1, true)
		if tonumber(object.Id) == MIDPOINT_PORTAL_ID and actionMatches then
			local distance = npcDistance(object)
			if distance <= MIDPOINT_PORTAL_SCAN_DISTANCE
				and (not bestDistance or distance < bestDistance) then
				best, bestDistance = object, distance
			end
		end
	end
	return best, bestDistance
end

local function checkpointInterfaceOpen()
	local open = false
	pcall(function()
		open = API.GetInterfaceOpenBySize(MIDPOINT_INTERFACE_ID) == true
	end)
	if open then
		return true
	end
	pcall(function()
		open = API.Interface_IsOpen(MIDPOINT_INTERFACE_ID, MIDPOINT_SKIP_COMPONENT, -1) == true
			or API.Interface_IsOpen(MIDPOINT_INTERFACE_ID, MIDPOINT_ACTION_COMPONENT, -1) == true
	end)
	return open
end

local function clickCheckpointButton(component)
	local ok, result = pcall(
		API.DoAction_Interface,
		0x24,
		0xffffffff,
		1,
		MIDPOINT_INTERFACE_ID,
		component,
		-1,
		API.OFF_ACT_GeneralInterface_route
	)
	return ok and result == true
end

local function findCheckpointChest()
	local ok, list = pcall(
		API.GetAllObjArray1,
		{ CHECKPOINT_CHEST_ID },
		CHECKPOINT_CHEST_SCAN_DISTANCE,
		{ 0 }
	)
	if not ok or list == nil then
		ok, list = pcall(
			API.ReadAllObjectsArray,
			{ 0 },
			{ CHECKPOINT_CHEST_ID },
			{},
			-1
		)
	end
	if not ok then
		return nil, nil
	end
	local best, bestDistance = nil, nil
	for _, object in ipairs(toArray(list)) do
		if tonumber(object.Id) == CHECKPOINT_CHEST_ID then
			local distance = npcDistance(object)
			if distance <= CHECKPOINT_CHEST_SCAN_DISTANCE
				and (not bestDistance or distance < bestDistance) then
				best, bestDistance = object, distance
			end
		end
	end
	return best, bestDistance
end

local function checkpointDialogOpen()
	local open = false
	pcall(function()
		open = API.Check_Dialog_Open() == true
	end)
	if open then
		return true
	end
	pcall(function()
		open = API.GetInterfaceOpenBySize(CHECKPOINT_DIALOG_INTERFACE) == true
	end)
	if open then
		return true
	end
	pcall(function()
		open = API.Interface_IsOpen(
			CHECKPOINT_DIALOG_INTERFACE,
			CHECKPOINT_DIALOG_OPTION,
			-1
		) == true
	end)
	return open
end

-- Claims the checkpoint reward chest before the red portal is used. The chest
-- opens a 1186 option dialog; option 8 is "Yes, open it now and do not ask me
-- again". Returns true while it still owns the transition.
local function handleCheckpointChest(now, chest)
	if combat.checkpointChestDone then
		return now - (combat.checkpointChestDoneAt or 0) < 1000
	end

	if not chest then
		-- Let the checkpoint room finish loading before assuming there is no
		-- chest to claim.
		if now - (combat.midpointStartedAt or 0) < 5000 then
			combat.status = "Waiting for the checkpoint chest"
			return true
		end
		combat.checkpointChestDone = true
		combat.checkpointChestDoneAt = now
		combat.status = "Checkpoint chest claimed"
		print("Shattered Worlds: no checkpoint chest left to claim")
		return true
	end

	if combat.checkpointChestStage == "idle" then
		combat.checkpointChestStage = "click"
	end

	local dialogOpen = checkpointDialogOpen()

	if dialogOpen then
		combat.checkpointChestStage = "dialog"
		if now - (combat.checkpointChestDialogAt or 0) < 1200 then
			combat.status = "Confirming the checkpoint chest"
			return true
		end
		combat.checkpointChestDialogAt = now

		local optionNumber = 0
		pcall(function()
			optionNumber = tonumber(API.Dialog_Option(CHECKPOINT_DIALOG_TEXT)) or 0
		end)

		local okOpen, optionOpen = pcall(
			API.Interface_IsOpen,
			CHECKPOINT_DIALOG_INTERFACE,
			CHECKPOINT_DIALOG_OPTION,
			-1
		)
		local clicked = false
		if okOpen and optionOpen == true then
			local ok, result = pcall(
				API.DoAction_Interface,
				0xffffffff,
				0xffffffff,
				0,
				CHECKPOINT_DIALOG_INTERFACE,
				CHECKPOINT_DIALOG_OPTION,
				-1,
				API.OFF_ACT_GeneralInterface_Choose_option
			)
			clicked = ok and result == true
		end
		if not clicked then
			-- Partial match against the expected option text as a fallback.
			local ok, result = pcall(API.DoDialog_Option, CHECKPOINT_DIALOG_TEXT)
			clicked = ok and result == true
		end

		if clicked then
			combat.checkpointChestStage = "closing"
			combat.status = optionNumber == 2
				and "Opening the checkpoint chest (option 2)"
				or "Opening the checkpoint chest"
			print(string.format(
				"Shattered Worlds: checkpoint chest confirmation clicked (option=%s)",
				tostring(optionNumber)
			))
			return true
		end

		-- A plain continue dialog is advanced with space, but never do that
		-- while the 1186 option menu is open: it would dismiss the choices.
		local groupOpen = false
		pcall(function()
			groupOpen = API.GetInterfaceOpenBySize(CHECKPOINT_DIALOG_INTERFACE) == true
		end)
		if not groupOpen then
			local ok, result = pcall(API.DoContinue_Dialog)
			if ok and result == true then
				combat.status = "Continuing the checkpoint chest dialog"
				return true
			end
		end

		combat.status = "Waiting for the checkpoint chest confirmation"
		return true
	end

	if combat.checkpointChestStage == "closing" then
		combat.checkpointChestDone = true
		combat.checkpointChestDoneAt = now
		combat.status = "Checkpoint chest claimed"
		print("Shattered Worlds: checkpoint chest claimed")
		return true
	end

	-- A successful click normally opens the 1186 menu. Give it time to appear
	-- before assuming the chest was already empty.
	if combat.checkpointChestStage == "clicked" then
		if now - combat.checkpointChestClickedAt > 8000 then
			combat.checkpointChestDone = true
			combat.checkpointChestDoneAt = now
			combat.status = "Checkpoint chest opened"
			print("Shattered Worlds: checkpoint chest opened without a dialog")
			return true
		end
		combat.status = "Waiting for the checkpoint chest dialog"
		return true
	end

	if now - combat.checkpointChestClickedAt >= CHECKPOINT_CHEST_CLICK_COOLDOWN_MS then
		combat.checkpointChestClickedAt = now
		local ok, result = pcall(
			API.DoAction_Object1,
			0x31,
			API.OFF_ACT_GeneralObject_route0,
			{ CHECKPOINT_CHEST_ID },
			50
		)
		if ok and result == true then
			combat.checkpointChestStage = "clicked"
			combat.status = "Opening the checkpoint chest"
			print("Shattered Worlds: clicked checkpoint chest " .. tostring(CHECKPOINT_CHEST_ID))
			return true
		end

		combat.checkpointChestAttempts = combat.checkpointChestAttempts + 1
		combat.status = "Checkpoint chest click failed - retrying"
		if combat.checkpointChestAttempts >= CHECKPOINT_CHEST_MAX_ATTEMPTS then
			combat.checkpointChestDone = true
			combat.checkpointChestDoneAt = now
			combat.status = "Checkpoint chest did not respond"
			print("Shattered Worlds: checkpoint chest did not respond - continuing")
		end
	end
	return true
end

local function resetAreaAfterCheckpoint()
	combat.areaCleared = false
	combat.emptyScans = 0
	combat.forwardClicked = false
	combat.forwardClickedAt = 0
	combat.forwardPortalId = 0
	combat.lastForwardClick = 0
	combat.lastRepairAt = 0
	combat.lastRepairPortalId = 0
	combat.objectiveComplete = false
	combat.sweepForced = false
	combat.directTargetId = 0
	combat.directTargetSince = 0
	combat.stuckTargetId = 0
	combat.stuckFlushAt = 0
	combat.targetKey = nil
	combat.targetHasUnique = false
	combat.targetName = nil
	combat.targetHp = 0
	combat.targetDistance = 0
	combat.targetCount = 0
	combat.closeNpcCount = 0
	combat.rawNpcCount = 0
	combat.lastScan = 0
	combat.lastPortalCheck = 0
	combat.scanDebug = false
	resetSweep()
end

-- Drives the checkpoint portal and the 1865 skip/continue prompt. Returns true
-- while the checkpoint transition owns the player, so combat logic stays out.
local function handleCheckpointTick(now)
	local portal = findCheckpointPortal()
	local chest = findCheckpointChest()
	local ifaceOpen = checkpointInterfaceOpen()
	local setupOpen = interfaceOpen()

	if not combat.midpointActive then
		if not portal then
			return false
		end
		combat.midpointActive = true
		combat.midpointStage = "portal"
		combat.midpointStartedAt = now
		combat.midpointEnteredAt = 0
		combat.midpointPortalClickedAt = 0
		combat.midpointSkipAt = 0
		combat.midpointActionAt = 0
		combat.midpointButtonPhase = "skip"
		combat.midpointInterfaceClosedAt = 0
		combat.midpointSawInterface = ifaceOpen
		combat.checkpointChestDone = false
		combat.checkpointChestStage = "click"
		combat.checkpointChestAttempts = 0
		combat.checkpointChestClickedAt = 0
		combat.checkpointChestDialogAt = 0
		combat.checkpointChestDoneAt = 0
		combat.status = "Checkpoint reached - returning to Shattered Worlds"
		print("Shattered Worlds: checkpoint portal found - continuing the run")
	end

	if now - combat.midpointStartedAt > MIDPOINT_RETURN_TIMEOUT_MS then
		combat.midpointActive = false
		combat.midpointStage = "idle"
		combat.status = "Checkpoint return timed out"
		print("Shattered Worlds: checkpoint return timed out")
		return false
	end

	if ifaceOpen then
		combat.midpointSawInterface = true
		combat.midpointInterfaceClosedAt = 0
		combat.midpointStage = "interfaces"
	elseif combat.midpointStage == "interfaces"
		and combat.midpointInterfaceClosedAt == 0 then
		combat.midpointInterfaceClosedAt = now
	end

	-- The 1865 prompt was handled and the portal is no longer nearby (or a
	-- normal world portal has loaded): the player is back in the minigame.
	if combat.midpointStage == "interfaces"
		and not ifaceOpen
		and combat.midpointInterfaceClosedAt > 0
		and now - combat.midpointInterfaceClosedAt > 4000
		and (not portal or findForwardPortal() ~= nil) then
		combat.midpointActive = false
		combat.midpointStage = "idle"
		combat.status = "Returned to Shattered Worlds"
		print("Shattered Worlds: returned to the minigame at the checkpoint")
		resetAreaAfterCheckpoint()
		return false
	end

	-- Portal gone and no prompt, but we never clicked it: the normal 1867
	-- start flow moved the player instead.
	if not portal
		and not ifaceOpen
		and combat.midpointStage == "portal"
		and now - combat.midpointStartedAt > 5000 then
		combat.midpointActive = false
		combat.midpointStage = "idle"
		combat.status = "Returned to Shattered Worlds"
		print("Shattered Worlds: checkpoint handled by the match setup")
		resetAreaAfterCheckpoint()
		return false
	end

	if ifaceOpen then
		if combat.midpointButtonPhase == "skip" then
			if now - combat.midpointSkipAt >= MIDPOINT_BUTTON_COOLDOWN_MS then
				combat.midpointSkipAt = now
				combat.midpointButtonPhase = "action"
				if clickCheckpointButton(MIDPOINT_SKIP_COMPONENT) then
					combat.status = "Skipping checkpoint cutscene"
					print("Shattered Worlds: clicked checkpoint skip (1865:119)")
				else
					combat.status = "Waiting for checkpoint skip button"
				end
				return true
			end
		elseif now - combat.midpointActionAt >= MIDPOINT_BUTTON_COOLDOWN_MS then
			combat.midpointActionAt = now
			combat.midpointButtonPhase = "skip"
			if clickCheckpointButton(MIDPOINT_ACTION_COMPONENT) then
				combat.status = "Continuing Shattered Worlds"
				print("Shattered Worlds: clicked checkpoint continue (1865:103)")
			else
				combat.status = "Waiting for checkpoint continue button"
			end
			return true
		end
		return true
	end

	-- Claim the checkpoint reward chest before using the red portal.
	if combat.midpointStage == "portal" and not ifaceOpen and not setupOpen then
		if handleCheckpointChest(now, chest) then
			return true
		end
	end

	if portal and not setupOpen then
		-- If the 1865 prompt closed but the portal is still here and no normal
		-- world portal has loaded, the continue did not take us anywhere.
		if combat.midpointStage == "interfaces" and not findForwardPortal() then
			if combat.midpointInterfaceClosedAt > 0
				and now - combat.midpointInterfaceClosedAt <= 10000 then
				combat.status = "Waiting for the new world to load"
				return true
			end
			combat.midpointStage = "portal"
			combat.midpointPortalClickedAt = 0
			combat.midpointSawInterface = false
		elseif combat.midpointStage == "interfaces" then
			combat.status = "Returned to Shattered Worlds"
			combat.midpointActive = false
			combat.midpointStage = "idle"
			resetAreaAfterCheckpoint()
			return false
		end

		if combat.midpointStage == "portal" then
			if now - combat.midpointPortalClickedAt >= MIDPOINT_PORTAL_COOLDOWN_MS then
				combat.midpointPortalClickedAt = now
				local ok, result = pcall(
					API.DoAction_Object1,
					0x29,
					API.OFF_ACT_GeneralObject_route0,
					{ MIDPOINT_PORTAL_ID },
					MIDPOINT_PORTAL_MAX_DISTANCE
				)
				if ok and result == true then
					combat.midpointStage = "entering"
					combat.midpointEnteredAt = now
					combat.status = "Returning to Shattered Worlds..."
					print("Shattered Worlds: entered checkpoint portal " .. tostring(MIDPOINT_PORTAL_ID))
				else
					combat.status = "Checkpoint portal click failed - retrying"
				end
			else
				combat.status = "Returning to Shattered Worlds..."
			end
			return true
		elseif combat.midpointStage == "entering" then
			if now - combat.midpointEnteredAt > 12000 then
				-- The portal is still loaded: the click did not register.
				combat.midpointStage = "portal"
				combat.midpointPortalClickedAt = 0
			else
				combat.status = "Waiting for the Shattered Worlds checkpoint..."
			end
			return true
		end
	end

	if combat.midpointStage == "entering" then
		if now - combat.midpointEnteredAt > 10000 then
			-- The portal vanished and no prompt appeared: assume the teleport
			-- already put us back in the minigame.
			combat.midpointActive = false
			combat.midpointStage = "idle"
			combat.status = "Returned to Shattered Worlds"
			print("Shattered Worlds: returned to the minigame after the checkpoint")
			resetAreaAfterCheckpoint()
			return false
		end
		combat.status = "Waiting for the Shattered Worlds checkpoint..."
		return true
	end

	return true
end

local function maybeCheckpointTick(now)
	if not combat.midpointActive
		and now - (combat.lastMidpointCheck or 0) < 1000 then
		return false
	end
	combat.lastMidpointCheck = now
	return handleCheckpointTick(now)
end

local function readHudWorld()
	local hudOpen = false
	pcall(function()
		hudOpen = API.GetInterfaceOpenBySize(1866) == true
		if not hudOpen then
			hudOpen = API.Interface_IsOpen(1866, 64, -1) == true
		end
	end)
	if not hudOpen then
		return nil
	end
	if InterfaceComp5 == nil or type(InterfaceComp5.new) ~= "function" then
		return nil
	end

	local okComp, comp = pcall(InterfaceComp5.new, 1866, 64, -1, 0)
	if not okComp or comp == nil then
		return nil
	end
	local ok, info = pcall(API.ScanForInterfaceTest2Get2, true, comp)
	if not ok or info == nil then
		return nil
	end

	local row = nil
	local okLen, count = pcall(function()
		return #info
	end)
	if okLen and type(count) == "number" and count > 0 then
		row = info[1]
	end
	if not row then
		local okRow, first = pcall(function()
			return info[1]
		end)
		if okRow then
			row = first
		end
	end
	if not row then
		return nil
	end

	local text = cleanInterfaceText(row.textids)
	if not text then
		text = cleanInterfaceText(row.textitem)
	end
	if not text then
		return nil
	end
	local world = tonumber(string.match(text, "(%d+)"))
	return world, text
end

-- 1866:27:-1 is the LEVEL TARGET text ("Your exit portal is broken..."),
-- not a live completion flag: it stays on the repair text after the portal is
-- repaired. Completion is detected from the forward portal action
-- (Continue/Enter) or, for repair, from having the 3 kits. The text is used
-- only to identify the objective type.
local function readHudGoal()
	local hudOpen = false
	pcall(function()
		hudOpen = API.GetInterfaceOpenBySize(1866) == true
		if not hudOpen then
			hudOpen = API.Interface_IsOpen(1866, 27, -1) == true
		end
	end)
	if not hudOpen then
		return nil
	end
	if InterfaceComp5 == nil or type(InterfaceComp5.new) ~= "function" then
		return nil
	end
	local okComp, comp = pcall(InterfaceComp5.new, 1866, 27, -1, 0)
	if not okComp or comp == nil then
		return nil
	end
	local ok, info = pcall(API.ScanForInterfaceTest2Get2, true, comp)
	if not ok or info == nil then
		return nil
	end

	local row = nil
	local okLen, count = pcall(function()
		return #info
	end)
	if okLen and type(count) == "number" and count > 0 then
		row = info[1]
	end
	if not row then
		local okRow, first = pcall(function()
			return info[1]
		end)
		if okRow then
			row = first
		end
	end
	if not row then
		return nil
	end

	local text = cleanInterfaceText(row.textids)
	if not text then
		text = cleanInterfaceText(row.textitem)
	end
	return text
end

local function abilityEnabled(ability)
	if not ability then
		return false
	end
	if ability.enabled == true then
		return true
	end
	return tonumber(ability.enabled) == 1
end

local function inventoryFoodCount()
	local ok, items = pcall(function()
		return Inventory:GetItems()
	end)
	if not ok or items == nil then
		return 0
	end
	local count = 0
	for _, item in ipairs(toArray(items)) do
		local id = tonumber(item.id)
		if id and FOOD_IDS[id] then
			count = count + (tonumber(item.amount) or 1)
		end
	end
	if count > 0 then
		return count
	end
	local okFood, hasFood = pcall(function()
		return Inventory:HasFood()
	end)
	if okFood and (hasFood == true or hasFood == 1) then
		return 1
	end
	return 0
end

local function eatFood(force)
	local now = API.SystemTime()

	local okAbility, ability = pcall(API.GetABs_name1, "Eat Food")
	combat.foodAbility = okAbility and abilityEnabled(ability)
	if not combat.foodAbility then
		return false
	end

	-- The game leaves Eat Food enabled with an empty food stack. Never call
	-- the ability unless a real food item is in the inventory.
	local foodCount = inventoryFoodCount()
	combat.foodCount = foodCount
	if foodCount <= 0 then
		combat.status = "No food in inventory"
		return false
	end

	local cooldown = force and 600 or COMBAT_EAT_COOLDOWN_MS
	if now - combat.lastEat < cooldown then
		return false
	end

	local hp = nil
	if not force then
		local okHp
		okHp, hp = pcall(API.GetHPrecent)
		hp = okHp and tonumber(hp) or nil
		if not hp or hp >= COMBAT_EAT_AT then
			return false
		end
	end

	local ok, result = pcall(API.DoAction_Ability_Direct, ability, 1, API.OFF_ACT_GeneralInterface_route)
	if ok and result == true then
		combat.lastEat = now
		if force then
			combat.forceEatUntil = 0
			combat.status = "Ate food to free backpack space"
		else
			combat.status = string.format("Eating food (%d%% HP)", math.floor(hp or 0))
		end
		return true
	end
	return false
end

--------------------------------------------------------------------------------
-- Chat events
--------------------------------------------------------------------------------

-- Cursor-based reader from dung.lua: gather new chat events without draining
-- the client's shared ring when the non-destructive reader is available.
local chatState = {
	cursor = 0,
}

local function chatEventText(ev)
	if ev == nil then
		return nil
	end
	local parts = {}
	for _, key in ipairs({ "text", "name", "name2", "name3" }) do
		local ok, value = pcall(function()
			return ev[key]
		end)
		if ok and type(value) == "string" and value ~= "" then
			value = value:gsub("[^\32-\126]", "")
			if value ~= "" then
				parts[#parts + 1] = value
			end
		end
	end
	if #parts == 0 then
		return nil
	end
	return table.concat(parts, " ")
end

local function inventoryIsFull()
	local ok, full = pcall(function()
		return Inventory:IsFull()
	end)
	if ok then
		return full == true
	end
	local okFree, free = pcall(function()
		return Inventory:FreeSpaces()
	end)
	return okFree and tonumber(free) == 0
end

local function handleChatEvent(ev)
	local text = chatEventText(ev)
	if not text then
		return
	end
	local lower = string.lower(text)
	if string.find(lower, "new objective", 1, true) then
		combat.objectiveComplete = false
		combat.sweepForced = false
	end
	if string.find(lower, "objective complete", 1, true) then
		combat.objectiveComplete = true
		combat.sweepForced = false
		combat.status = "Objective complete - heading to portal"
		print("Shattered Worlds: chat reports objective complete")
	end
	if string.find(lower, "cannot progress until", 1, true)
		or string.find(lower, "completed your main objective", 1, true) then
		-- Clicking the exit portal before the objective is done gives this
		-- warning. Drop the portal wait and start a fresh map sweep.
		combat.objectiveComplete = false
		combat.sweepForced = true
		combat.areaCleared = false
		combat.forwardClicked = false
		combat.forwardClickedAt = 0
		combat.forwardPortalId = 0
		combat.emptyScans = 0
		combat.lastForwardClick = 0
		resetSweep()
		combat.status = "Objective incomplete - forcing map sweep"
		print("Shattered Worlds: portal warning - objective incomplete, forcing sweep")
	end
	if string.find(lower, "checkpoint reached", 1, true) then
		-- The game announces every set of five worlds. Force the next
		-- checkpoint scan immediately so the red portal is not missed.
		combat.lastMidpointCheck = 0
		combat.status = "Checkpoint reached - finding return portal"
		print("Shattered Worlds: chat reports checkpoint reached")
	end
	local needsSpace = string.find(lower, "backpack space", 1, true)
		or string.find(lower, "backback space", 1, true)
		or string.find(lower, "more space", 1, true)
	local portalRepair = string.find(lower, "portal repair", 1, true)
	if needsSpace and portalRepair then
		local now = API.SystemTime()
		combat.repairKitPending = true
		combat.repairKitPendingAt = now
		combat.lastRepairScan = 0
		if inventoryIsFull() then
			-- Do not eat until a ground kit is confirmed; the repair-kit
			-- handler will free exactly one slot if one is really waiting.
			print("Shattered Worlds: backpack full - checking for repair kits")
		else
			print("Shattered Worlds: backpack has room - no need to eat")
		end
	end
end

local function pollChat()
	local reader = API.GatherEvents_chat_read or GatherEvents_chat_read
	local readerType = type(reader)
	if readerType == "function" or readerType == "userdata" then
		local ok, result = pcall(reader, chatState.cursor)
		if not ok or type(result) ~= "table" then
			return
		end
		if type(result.seq) == "number" then
			chatState.cursor = result.seq
		end
		local events = result.events
		if type(events) ~= "table" then
			events = result
		end
		if type(events) == "table" then
			for _, event in ipairs(events) do
				handleChatEvent(event)
			end
		end
		return
	end

	if type(API.GatherEvents_chat_check) == "function" then
		local ok, result = pcall(API.GatherEvents_chat_check)
		if not ok or result == nil then
			return
		end
		if type(result) == "table" and (result.text ~= nil or result.name ~= nil) then
			handleChatEvent(result)
		elseif type(result) == "table" then
			for _, event in ipairs(result) do
				handleChatEvent(event)
			end
		end
	end
end

local REPAIR_KIT_ID = 50215
local REQUIRED_REPAIR_KITS = 3

local function scanRepairKits()
	local ok, list = pcall(API.ReadAllObjectsArray, { 3 }, {}, {}, -1)
	if not ok then
		return {}
	end
	local items = toArray(list)
	local kits = {}
	for _, item in ipairs(items) do
		local name = string.lower(tostring(item.Name or ""))
		if tonumber(item.Id) == REPAIR_KIT_ID
			or string.find(name, "portal repair kit", 1, true) then
			kits[#kits + 1] = item
		end
	end
	return kits
end

local function inventoryRepairKitCount()
	local ok, items = pcall(function()
		return Inventory:GetItems()
	end)
	if not ok or items == nil then
		return 0
	end
	local count = 0
	for _, item in ipairs(toArray(items)) do
		local id = tonumber(item.id)
		local name = string.lower(tostring(item.name or ""))
		if id == REPAIR_KIT_ID
			or string.find(name, "portal repair kit", 1, true) then
			count = count + (tonumber(item.amount) or 1)
		end
	end
	return count
end

-- Snapshot by item id, never by equipment slot. GetSlotData indexes its own
-- compact equipment array with ESlot values and can read out of bounds when a
-- slot is missing; the id list avoids that path entirely.
local function snapshotEquipment()
	local ok, items = pcall(function()
		return Equipment:GetItems()
	end)
	if not ok or items == nil then
		return nil
	end
	local snapshot = {}
	for _, item in ipairs(toArray(items)) do
		local id = tonumber(item.id)
		if id and id > 0 then
			snapshot[#snapshot + 1] = {
				id = id,
				name = tostring(item.name or ""),
			}
		end
	end
	return snapshot
end

local function ensureEquipment()
	local original = combat.equipmentSnapshot
	if type(original) ~= "table" then
		return false
	end

	local current = snapshotEquipment()
	if type(current) ~= "table" then
		return false
	end

	local currentIds = {}
	for _, item in ipairs(current) do
		currentIds[item.id] = true
	end

	for _, item in ipairs(original) do
		if not currentIds[item.id] then
			local found = false
			pcall(function()
				found = Inventory:InvItemFound(item.id) == true
			end)
			if found then
				local now = API.SystemTime()
				if now - (combat.lastReequip or 0) > 1000 then
					combat.lastReequip = now
					local equipped = false
					pcall(function()
						equipped = Inventory:Equip(item.id) == true
					end)
					if equipped then
						combat.status = "Re-equipping "
							.. (item.name ~= "" and item.name or tostring(item.id))
						return true
					end
				end
			end
		end
	end
	return false
end

local function ensureQuickPray()
	local now = API.SystemTime()
	local okQuick, quick = pcall(API.GetQuickPray)
	if okQuick then
		combat.quickPrayOn = (quick == true or quick == 1)
	end
	if combat.quickPrayOn then
		return false
	end
	if now - combat.lastQuickPray < COMBAT_QUICK_PRAY_COOLDOWN_MS then
		return false
	end

	local okPrayer, prayer = pcall(API.GetPray_)
	prayer = okPrayer and tonumber(prayer) or 0
	if prayer <= 0 then
		return false
	end

	combat.lastQuickPray = now
	pcall(API.DoAction_Button_QP)
	combat.status = "Enabling quick prayers"
	return true
end

local function attackNpc(npc)
	if not npc then
		return false
	end
	local ok, result = pcall(API.DoAction_NPC__Direct, 0x2a, API.OFF_ACT_AttackNPC_route, npc)
	return ok and result == true
end

local function playerInCombat()
	local ok, value = pcall(API.LocalPlayer_IsInCombat_)
	if ok then
		return value == true
	end
	local ok2, value2 = pcall(API.GetInCombBit)
	return ok2 and value2 == true
end

local function combatTick()
	local now = API.SystemTime()

	if combat.midpointActive then
		-- The checkpoint transition is being handled by maybeCheckpointTick in
		-- the main loop; do not fight or walk while it is in progress.
		return
	end

	if now - combat.lastPortalCheck >= COMBAT_PORTAL_INTERVAL_MS then
		combat.lastPortalCheck = now
		local wasInMinigame = combat.inMinigame
		combat.inMinigame = detectMinigame()
		if combat.inMinigame and not wasInMinigame then
			combat.scanDebug = false
			combat.objectiveComplete = false
			combat.sweepForced = false
			resetSweep()
			print("Shattered Worlds: in minigame (" .. tostring(combat.portalDebug) .. ")")
		end
		if combat.inMinigame then
			local goal = readHudGoal()
			if goal and goal ~= combat.goalText then
				print("Shattered Worlds: goal = " .. goal)
			end
			combat.goalText = goal
			local goalLower = string.lower(goal or "")
			combat.goalRepair = string.find(goalLower, "repair", 1, true) ~= nil

			local world = readHudWorld()
			if world then
				if combat.world ~= 0 and world ~= combat.world then
					combat.areaCleared = false
					combat.emptyScans = 0
					combat.forwardClicked = false
					combat.forwardClickedAt = 0
					combat.forwardPortalId = 0
					combat.lastForwardClick = 0
					combat.lastRepairAt = 0
					combat.lastRepairPortalId = 0
					combat.objectiveComplete = false
					combat.sweepForced = false
					combat.directTargetId = 0
					combat.directTargetSince = 0
					combat.stuckTargetId = 0
					combat.stuckFlushAt = 0
					combat.targetKey = nil
					combat.targetHasUnique = false
					combat.targetName = nil
					combat.targetHp = 0
					combat.targetCount = 0
					combat.rawNpcCount = 0
					combat.scanDebug = false
					resetSweep()
				end
				combat.world = world
			end
		end
	end

	if not combat.inMinigame then
		combat.status = "Waiting for Shattered Worlds area"
		combat.directTargetId = 0
		combat.directTargetSince = 0
		combat.stuckTargetId = 0
		combat.stuckFlushAt = 0
		combat.targetKey = nil
		combat.targetHasUnique = false
		combat.targetName = nil
		combat.targetHp = 0
		combat.targetCount = 0
		combat.targetDistance = 0
		combat.areaCleared = false
		combat.emptyScans = 0
		return
	end

	if now - (combat.lastFoodCheck or 0) > 1000 then
		combat.lastFoodCheck = now
		combat.foodCount = inventoryFoodCount()
	end

	ensureQuickPray()
	if now < (combat.forceEatUntil or 0) then
		-- Only keep force-eating while the inventory is actually full and
		-- real food is present. One food opens a slot for the kit stack.
		if not inventoryIsFull() then
			combat.forceEatUntil = 0
		elseif inventoryFoodCount() <= 0 then
			combat.forceEatUntil = 0
			combat.status = "No food to free backpack space"
		else
			eatFood(true)
		end
	else
		eatFood(false)
	end

	if not combat.repairKitPending and now - combat.lastRepairScan > 2000 then
		combat.lastRepairScan = now
		local foundKits = scanRepairKits()
		if #foundKits > 0 then
			combat.repairKitPending = true
			combat.repairKitPendingAt = now
			combat.status = string.format(
				"Found %d portal repair kit(s)",
				#foundKits
			)
		end
	end

	if combat.repairKitPending then
		local kits = scanRepairKits()
		local kitCount = #kits
		local nearestKit, nearestKitDistance = nil, nil
		for _, kit in ipairs(kits) do
			local distance = npcDistance(kit)
			if not nearestKitDistance or distance < nearestKitDistance then
				nearestKit, nearestKitDistance = kit, distance
			end
		end
		if kitCount == 0 then
			combat.repairKitPending = false
			combat.forceEatUntil = 0
			combat.status = "All portal repair kits collected"
		elseif now - combat.repairKitPendingAt > 60000 then
			combat.repairKitPending = false
			combat.status = "Portal repair kit collection timed out"
		elseif inventoryIsFull() then
			if inventoryFoodCount() > 0 then
				combat.forceEatUntil = now + 8000
				eatFood(true)
				combat.status = string.format(
					"Backpack full - eating food (%d kits left)",
					kitCount
				)
			else
				combat.forceEatUntil = 0
				combat.status = "No food to free backpack space"
			end
			return
		elseif nearestKit and nearestKitDistance and nearestKitDistance > 35 then
			-- The kit is outside loot range. Walk to it instead of retrying a
			-- loot click that cannot reach it.
			if now - combat.lastWalk > 1500 then
				local moving = false
				pcall(function()
					moving = API.ReadPlayerMovin2() == true
				end)
				if not moving then
					local goal = walkNearTile(nearestKit.Tile_XYZ, 3)
					if goal then
						API.DoAction_Tile(goal, 2)
						combat.lastWalk = now
					end
				end
			end
			combat.status = string.format(
				"Walking to repair kit (%d tiles)",
				math.floor(nearestKitDistance)
			)
			return
		elseif now - combat.lastRepairLoot > 1500 then
			combat.lastRepairLoot = now
			local ok, result = pcall(
				API.DoAction_Loot_w,
				{ REPAIR_KIT_ID },
				40,
				API.PlayerCoordfloat(),
				40
			)
			if ok and result == true then
				combat.status = string.format(
					"Collecting portal repair kits (%d left)",
					kitCount
				)
			else
				combat.status = string.format(
					"Looking for portal repair kits (%d left)",
					kitCount
				)
			end
			return
		else
			return
		end
	end

	if now - combat.lastEquipmentCheck > 1500 then
		combat.lastEquipmentCheck = now
		if ensureEquipment() then
			return
		end
	end

	if now - combat.lastScan < COMBAT_SCAN_INTERVAL_MS then
		return
	end
	combat.lastScan = now

	local npcs = scanCombatNpcs()
	combat.rawNpcCount = #npcs
	if not combat.scanDebug then
		combat.scanDebug = true
		print("Shattered Worlds: NPC scan raw=" .. tostring(#npcs))
		for i = 1, math.min(#npcs, 8) do
			local npc = npcs[i]
			print(string.format(
				"Shattered Worlds: npc %d name=%s id=%s life=%s action=%s cmb=%s bool1=%s dist=%s path=%s",
				i,
				tostring(npc.Name),
				tostring(npc.Id),
				tostring(npc.Life),
				tostring(npc.Action),
				tostring(npc.Cmb_lv),
				tostring(npc.Bool1),
				tostring(npc.Distance),
				tostring(npc.Starpath_Distance)
			))
		end
	end

	-- VC 2059 is the unique id of the NPC we are directly fighting.
	-- 0 means we are not in direct combat, so do not wait on a combat timeout.
	local directTargetId = readVarClient(COMBAT_TARGET_VC) or 0
	if directTargetId ~= combat.directTargetId then
		combat.directTargetId = directTargetId
		combat.directTargetSince = now
		combat.stuckTargetId = 0
		combat.stuckFlushAt = 0
	end
	local directStuck = directTargetId > 0
		and now - (combat.directTargetSince or now) > COMBAT_DIRECT_STUCK_MS

	if directStuck then
		if combat.stuckTargetId ~= directTargetId then
			combat.stuckTargetId = directTargetId
			combat.stuckFlushAt = now + COMBAT_STUCK_FLUSH_MS
		elseif now >= (combat.stuckFlushAt or 0) then
			-- Unique ids are reused. Flush the stuck id so the same numeric id
			-- can be considered again for a new NPC.
			combat.stuckTargetId = 0
			combat.stuckFlushAt = 0
			combat.directTargetSince = now
			directStuck = false
			if combat.targetHasUnique and combat.targetKey == directTargetId then
				combat.targetKey = nil
				combat.targetHasUnique = false
			end
			print("Shattered Worlds: flushed stuck target id " .. tostring(directTargetId))
		end
	else
		combat.stuckTargetId = 0
		combat.stuckFlushAt = 0
	end

	local directTargetNpc = nil
	if directTargetId > 0 and not directStuck then
		for _, npc in ipairs(npcs) do
			local uniqueId = tonumber(npc.Unique_Id)
			if uniqueId == directTargetId and (tonumber(npc.Life) or 0) > 1 then
				directTargetNpc = npc
				break
			end
		end
		if not directTargetNpc then
			-- The reachable list drops far/unreachable NPCs. The direct target
			-- must still be kept while VC 2059 reports a unique id > 0.
			local okAll, allNpcs = pcall(API.ReadAllObjectsArray, { 1 }, {}, {}, -1)
			if okAll then
				for _, npc in ipairs(toArray(allNpcs)) do
					if tonumber(npc.Unique_Id) == directTargetId
						and (tonumber(npc.Life) or 0) > 1 then
						directTargetNpc = npc
						break
					end
				end
			end
		end
	end

	if directStuck then
		combat.status = string.format(
			"VC 2059 stuck on %s - re-filtering NPCs",
			tostring(directTargetId)
		)
		if combat.targetHasUnique and combat.targetKey == directTargetId then
			-- Drop the sticky target so the filters can choose a new one.
			combat.targetKey = nil
			combat.targetHasUnique = false
		end
	end

	-- Sticky target: while the tracked NPC still has Unique_Id > 0 and is
	-- alive, do not switch to the highest-level/nearest NPC.
	local currentTarget = nil
	if combat.targetKey then
		if combat.targetHasUnique then
			for _, npc in ipairs(npcs) do
				local uniqueId = tonumber(npc.Unique_Id) or 0
				if uniqueId > 0
					and uniqueId == combat.targetKey
					and (tonumber(npc.Life) or 0) > 1 then
					currentTarget = npc
					break
				end
			end
		else
			for _, npc in ipairs(npcs) do
				if npcTargetKey(npc) == combat.targetKey
					and (tonumber(npc.Life) or 0) > 1 then
					currentTarget = npc
					break
				end
			end
		end
	end

	if combat.targetKey then
		local stillAlive = currentTarget ~= nil
		if not stillAlive and combat.targetHasUnique then
			-- The reachable scan drops distant NPCs. The tracked unique id may
			-- still be alive outside it: do not count a kill or switch.
			local okAll, allNpcs = pcall(API.ReadAllObjectsArray, { 1 }, {}, {}, -1)
			if okAll then
				for _, npc in ipairs(toArray(allNpcs)) do
					if tonumber(npc.Unique_Id) == combat.targetKey
						and (tonumber(npc.Life) or 0) > 1 then
						currentTarget = npc
						stillAlive = true
						break
					end
				end
			end
		end
		if not stillAlive then
			combat.kills = combat.kills + 1
			combat.targetKey = nil
			combat.targetHasUnique = false
			combat.targetName = nil
			combat.targetHp = 0
			combat.targetDistance = 0
		end
	end

	-- When VC 2059 is stuck, exclude that NPC from the normal filters so the
	-- bot can pick a different target.
	local selectionNpcs = npcs
	if directStuck and directTargetId > 0 then
		selectionNpcs = {}
		for _, npc in ipairs(npcs) do
			if tonumber(npc.Unique_Id) ~= directTargetId then
				selectionNpcs[#selectionNpcs + 1] = npc
			end
		end
	end

	local count = countAttackable(npcs)
	-- A live direct/sticky target is still work even when the reachable scan
	-- dropped it; do not declare the area clear or start sweeping.
	if count == 0
		and not directStuck
		and (directTargetId > 0 or currentTarget) then
		count = 1
	end
	combat.targetCount = count
	combat.closeNpcCount = 0
	for _, npc in ipairs(npcs) do
		if isAttackableNpc(npc) then
			local distance = tonumber(npc.Distance)
			if distance and distance < COMBAT_CLOSE_COMBAT_DISTANCE then
				combat.closeNpcCount = combat.closeNpcCount + 1
			end
		end
	end

	if count == 0 then
		local walkPortal = findForwardPortal()
		local portalDistance = walkPortal and npcDistance(walkPortal) or nil
		if not walkPortal then
			walkPortal, portalDistance = findAnyPortal()
		end

		-- Sweeping is the last resort: only search the map when the HUD goal
		-- is not complete and cannot already be finished with the portal we
		-- can see. The portal action is authoritative even when 1866:27 lags
		-- behind after a repair.
		local portalAction = walkPortal
			and string.lower(tostring(walkPortal.Action or ""))
			or ""
		local portalRepair = string.find(portalAction, "repair", 1, true) ~= nil
		local portalReady = string.find(portalAction, "continue", 1, true) ~= nil
			or string.find(portalAction, "enter", 1, true) ~= nil
		local repairGoal = combat.goalRepair or portalRepair
		local kitCount = inventoryRepairKitCount()
		local repairReady = repairGoal and kitCount >= REQUIRED_REPAIR_KITS
		local repairGrace = walkPortal
			and combat.lastRepairPortalId == tonumber(walkPortal.Id)
			and now - (combat.lastRepairAt or 0) < 15000
		local repairFinished = repairGoal and (portalReady or repairGrace)
		local skipSweep = not combat.sweepForced
			and (combat.objectiveComplete or repairReady or repairFinished)
		if not skipSweep then
			if sweepTick(now) then
				return
			end
		end

		-- More NPCs can stream in as the map loads. Walk to the forward
		-- portal first and keep scanning before declaring the area clear.
		if walkPortal and portalDistance and portalDistance > 8 then
			combat.emptyScans = 0
			combat.areaCleared = false
			combat.status = string.format(
				"Walking to portal to load NPCs (%d tiles)",
				math.floor(portalDistance)
			)
			local moving = false
			pcall(function()
				moving = API.ReadPlayerMovin2() == true
			end)
			if not moving and now - combat.lastWalk > 1500 then
				local goal = walkNearTile(walkPortal.Tile_XYZ, 3)
				if goal then
					if combat.walkDebugPortalId ~= walkPortal.Id then
						combat.walkDebugPortalId = walkPortal.Id
						print(string.format(
							"Shattered Worlds: walking toward portal %s (%d tiles)",
							tostring(walkPortal.Id),
							math.floor(portalDistance)
						))
					end
					API.DoAction_Tile(goal, 2)
					combat.lastWalk = now
				end
			end
			return
		end

		combat.emptyScans = combat.emptyScans + 1
		if combat.emptyScans >= COMBAT_CLEAR_CONFIRM_SCANS then
			combat.areaCleared = true
			combat.targetKey = nil
			combat.targetHasUnique = false
			combat.targetName = nil
			combat.targetHp = 0
			combat.targetDistance = 0

			if combat.forwardClicked then
				if now - (combat.forwardClickedAt or 0) > 10000 then
					combat.forwardClicked = false
					combat.forwardClickedAt = 0
					combat.emptyScans = 0
					combat.areaCleared = false
					combat.lastForwardClick = 0
					combat.status = "Forward portal did not work - searching"
				else
					combat.status = "Continuing to next area..."
				end
				return
			end
			if now - combat.lastForwardClick < 2500 then
				combat.status = "Area cleared - waiting for forward portal"
				return
			end
			combat.lastForwardClick = now

			local portal = findForwardPortal()
			if portal then
				local action = string.lower(tostring(portal.Action or ""))
				local isRepair = string.find(action, "repair", 1, true) ~= nil
				if isRepair then
					local kitCount = inventoryRepairKitCount()
					if kitCount < REQUIRED_REPAIR_KITS then
						combat.status = string.format(
							"Need portal repair kits (%d/%d)",
							kitCount,
							REQUIRED_REPAIR_KITS
						)
						return
					end
				end

				local ok, result = pcall(
					API.DoAction_Object1,
					0x29,
					API.OFF_ACT_GeneralObject_route0,
					{ portal.Id },
					25
				)
				if ok and result == true then
					combat.forwardPortalId = tonumber(portal.Id) or 0
					if isRepair then
						combat.lastRepairAt = now
						combat.lastRepairPortalId = tonumber(portal.Id) or 0
						combat.status = "Repairing forward portal..."
						print("Shattered Worlds: repairing forward portal " .. tostring(portal.Id))
					else
						combat.forwardClicked = true
						combat.forwardClickedAt = now
						combat.status = "Continuing to next area..."
						print("Shattered Worlds: continuing via portal " .. tostring(portal.Id))
					end
				else
					combat.status = isRepair
						and "Portal repair click failed - retrying"
						or "Forward portal click failed - retrying"
				end
			else
				combat.status = "Area cleared - waiting for forward portal"
			end
		else
			combat.areaCleared = false
			combat.status = "Checking for remaining NPCs"
		end
		return
	end

	combat.emptyScans = 0
	combat.areaCleared = false
	combat.forwardClicked = false
	combat.forwardClickedAt = 0
	combat.forwardPortalId = 0
	combat.lastForwardClick = 0

	local target, targetDistance = nil, nil
	if not directStuck and directTargetNpc then
		target = directTargetNpc
		targetDistance = npcDistance(directTargetNpc)
	elseif not directStuck and directTargetId > 0 then
		-- VC 2059 still names a target but the object is not in the scan.
		-- Keep waiting instead of switching to another NPC.
		combat.status = string.format(
			"Waiting for current target (unique id %s)",
			tostring(directTargetId)
		)
		return
	elseif not directStuck and currentTarget then
		target = currentTarget
		targetDistance = npcDistance(currentTarget)
	else
		-- Distance guard: any NPC already inside 8 tiles is fair game, and
		-- the strongest of those gets priority over farther NPCs.
		target, targetDistance = findHighestCombatLevel(selectionNpcs, COMBAT_CLOSE_COMBAT_DISTANCE)
		if not target then
			for _, radius in ipairs(COMBAT_SCAN_RADII) do
				target, targetDistance = findNearestAttackable(selectionNpcs, radius)
				if target then
					break
				end
			end
		end
	end

	if not target then
		target, targetDistance = findNearestAttackable(selectionNpcs, nil)
		if target then
			combat.targetKey = npcTargetKey(target)
			combat.targetHasUnique = (tonumber(target.Unique_Id) or 0) > 0
			combat.targetName = target.Name
			combat.targetHp = tonumber(target.Life) or 0
			combat.targetDistance = targetDistance or 0
			combat.lastHpChangeAt = now
			combat.status = string.format(
				"Walking to %s (%d tiles)",
				tostring(target.Name),
				math.floor(combat.targetDistance)
			)
			local moving = false
			pcall(function()
				moving = API.ReadPlayerMovin2() == true
			end)
			if not moving and now - combat.lastWalk > 1500 then
				local goal = walkNearTile(target.Tile_XYZ, 3)
				if goal then
					API.DoAction_Tile(goal, 2)
					combat.lastWalk = now
				end
			end
		end
		return
	end

	local key = npcTargetKey(target)
	local targetHasUnique = (tonumber(target.Unique_Id) or 0) > 0
	local hp = tonumber(target.Life) or 0
	if combat.targetKey ~= key or combat.targetHasUnique ~= targetHasUnique then
		combat.targetKey = key
		combat.targetHasUnique = targetHasUnique
		combat.targetHp = hp
		combat.lastHpChangeAt = now
		combat.lastAttack = 0
	elseif hp ~= combat.targetHp then
		combat.targetHp = hp
		combat.lastHpChangeAt = now
	end
	combat.targetName = target.Name
	combat.targetDistance = targetDistance or 0
	combat.targetHp = hp

	local moving = false
	pcall(function()
		moving = API.ReadPlayerMovin2() == true
	end)

	-- Use straight-line range for the attack check; Starpath_Distance can be
	-- larger around obstacles even when the NPC is already attackable.
	local targetRange = tonumber(target.Distance) or targetDistance or 9999

	local vcKnown = directTargetId ~= nil
	local directSelected = not directStuck
		and vcKnown
		and directTargetId > 0
		and directTargetNpc ~= nil
	local fallbackFighting = false
	if not vcKnown then
		fallbackFighting = playerInCombat()
	end

	if directSelected then
		if now - combat.lastHpChangeAt > 4000 and now - combat.lastAttack > COMBAT_ATTACK_COOLDOWN_MS then
			attackNpc(target)
			combat.lastAttack = now
			combat.status = string.format("Re-engaging %s (%d HP)", tostring(target.Name), hp)
		else
			combat.status = string.format("In combat: %s (%d HP)", tostring(target.Name), hp)
		end
	elseif fallbackFighting and now - combat.lastHpChangeAt <= 4000 then
		combat.status = string.format("In combat: %s (%d HP)", tostring(target.Name), hp)
	elseif moving and targetRange >= COMBAT_ATTACK_WHILE_MOVING_RANGE then
		combat.status = string.format(
			"Moving to %s (%d tiles)",
			tostring(target.Name),
			math.floor(combat.targetDistance)
		)
	elseif now - combat.lastAttack > COMBAT_ATTACK_COOLDOWN_MS then
		attackNpc(target)
		combat.lastAttack = now
		combat.status = string.format("Attacking %s (%d HP)", tostring(target.Name), hp)
	end
end

--------------------------------------------------------------------------------
-- GUI
--------------------------------------------------------------------------------

local function drawGUI()
	ImGui.SetNextWindowSize(340, 0, ImGuiCond.Always)
	ImGui.SetNextWindowPos(120, 120, ImGuiCond.FirstUseEver)

	ImGui.PushStyleColor(ImGuiCol.WindowBg, 0.05, 0.07, 0.09, 0.97)
	ImGui.PushStyleColor(ImGuiCol.TitleBg, 0.08, 0.12, 0.15, 1.0)
	ImGui.PushStyleColor(ImGuiCol.TitleBgActive, 0.11, 0.17, 0.20, 1.0)
	ImGui.PushStyleColor(ImGuiCol.CheckMark, 0.42, 0.76, 0.86, 1.0)
	ImGui.PushStyleColor(ImGuiCol.FrameBgHovered, 0.16, 0.25, 0.30, 1.0)
	ImGui.PushStyleVar(ImGuiStyleVar.WindowPadding, 14, 10)
	ImGui.PushStyleVar(ImGuiStyleVar.ItemSpacing, 6, 6)
	ImGui.PushStyleVar(ImGuiStyleVar.WindowRounding, 6)
	ImGui.PushStyleVar(ImGuiStyleVar.FrameRounding, 4)

	local visible = ImGui.Begin("Shattered Worlds###ShatteredWorldsGUI")
	if visible then
		ImGui.TextColored(0.65, 0.92, 0.98, 1.0, "Shattered Worlds")
		ImGui.Separator()

		ImGui.Text("Status:")
		ImGui.SameLine()
		local statusR, statusG, statusB = 0.85, 0.75, 0.35
		if string.find(runtime.status, "match", 1, true)
			or string.find(runtime.status, "Applied", 1, true)
			or string.find(runtime.status, "Selected mutator", 1, true)
			or string.find(runtime.status, "In new area", 1, true) then
			statusR, statusG, statusB = 0.42, 0.86, 0.55
		elseif string.find(runtime.status, "failed", 1, true)
			or string.find(runtime.status, "unavailable", 1, true)
			or string.find(runtime.status, "not available", 1, true)
			or string.find(runtime.status, "did not", 1, true)
			or string.find(runtime.status, "not found", 1, true)
			or string.find(runtime.status, "closed before", 1, true)
			or string.find(runtime.status, "rejected", 1, true)
			or string.find(runtime.status, "No allowed mutator", 1, true) then
			statusR, statusG, statusB = 0.95, 0.40, 0.40
		end
		ImGui.TextColored(statusR, statusG, statusB, 1.0, runtime.status)

		ImGui.Text("Interface:")
		ImGui.SameLine()
		if runtime.interfaceOpen then
			ImGui.TextColored(0.42, 0.86, 0.55, 1.0, "Open")
		else
			ImGui.TextColored(0.85, 0.75, 0.35, 1.0, "Closed")
		end
		ImGui.SameLine()
		ImGui.TextDisabled("(1867)")

		ImGui.Text("Mutator:")
		ImGui.SameLine()
		if runtime.mutatorOpen then
			ImGui.TextColored(0.42, 0.86, 0.55, 1.0, "Open")
		else
			ImGui.TextDisabled("Closed")
		end
		ImGui.SameLine()
		ImGui.TextDisabled("(1868)")
		if runtime.lastMutator then
			ImGui.Text("Last mutator: " .. runtime.lastMutator)
		end
		if runtime.mutatorOpen and runtime.mutatorChoices then
			ImGui.TextWrapped("Choices: " .. runtime.mutatorChoices)
		end
		if runtime.mutatorOpen then
			ImGui.TextDisabled(string.format("Scan attempts: %d", runtime.mutatorPolls or 0))
		end

		ImGui.Separator()
		ImGui.TextColored(0.65, 0.92, 0.98, 1.0, "Match setup")

		local changed, value = ImGui.Checkbox("Feed me##feed_me", settings.FeedMe)
		if changed then
			settings.FeedMe = (value == true or value == 1)
			attempts.FeedMe = 0
			saveSettings()
			runtime.status = "Feed me set to " .. (settings.FeedMe and "on" or "off")
		end

		changed, value = ImGui.Checkbox("Equip me##equip_me", settings.EquipMe)
		if changed then
			settings.EquipMe = (value == true or value == 1)
			attempts.EquipMe = 0
			saveSettings()
			runtime.status = "Equip me set to " .. (settings.EquipMe and "on" or "off")
		end

		ImGui.PushItemWidth(190)
		changed, value = ImGui.Combo("Equipment preset##preset", settings.Preset, presetLabels)
		if changed then
			settings.Preset = clampInteger(value, PRESET_MIN, PRESET_MAX, 0)
			attempts.Preset = 0
			saveSettings()
			runtime.status = "Preset set to " .. settings.Preset
		end

		changed, value = ImGui.Combo("World select##world_select", settings.World, worldLabels, 12)
		if changed then
			settings.World = clampInteger(value, WORLD_BAND_MIN, WORLD_BAND_MAX, 0)
			saveSettings()
			worldNeedsApply = true
			worldAttempts = 0
			worldIssue = nil
			runtime.status = "World select set to " .. worldLabels[settings.World + 1]
		end

		changed, value = ImGui.Checkbox("Repeat##repeat_world", settings.Repeat)
		if changed then
			settings.Repeat = (value == true or value == 1)
			if settings.Repeat then
				-- Apply the saved band immediately if a checkpoint setup is open.
				worldNeedsApply = true
				worldAttempts = 0
				worldIssue = nil
			end
			saveSettings()
			runtime.status = "Repeat at checkpoint "
				.. (settings.Repeat and "on" or "off")
		end
		ImGui.PopItemWidth()

		ImGui.Separator()
		if ImGui.Button("Apply now", 120, 0) then
			worldNeedsApply = true
			worldAttempts = 0
			worldIssue = nil
			resetAttempts()
			runtime.status = "Applying settings..."
		end
		ImGui.SameLine()
		ImGui.TextDisabled("Saved automatically")

		ImGui.Separator()
		local function varbitText(value)
			if value == nil then
				return "?"
			end
			return tostring(value)
		end
		ImGui.TextDisabled(string.format(
			"Varbits  Feed: %s  Equip: %s  Preset: %s",
			varbitText(runtime.feedVarbit),
			varbitText(runtime.equipVarbit),
			varbitText(runtime.presetVarbit)
		))
		ImGui.TextDisabled(string.format(
			"World action: 1867,5,%d",
			worldBandOption(settings.World)
		))

		ImGui.Separator()
		ImGui.TextColored(0.65, 0.92, 0.98, 1.0, "Combat")
		if combat.midpointActive then
			ImGui.TextColored(0.95, 0.75, 0.35, 1.0, "Checkpoint - returning to Shattered Worlds")
		elseif combat.inMinigame then
			if combat.world and combat.world > 0 then
				ImGui.TextColored(0.42, 0.86, 0.55, 1.0, string.format("In area - World %d", combat.world))
			else
				ImGui.TextColored(0.42, 0.86, 0.55, 1.0, "In Shattered Worlds")
			end
		else
			ImGui.TextColored(0.85, 0.75, 0.35, 1.0, "Waiting for Shattered Worlds")
		end
		if combat.goalText and combat.goalText ~= "" then
			ImGui.TextWrapped("Target: " .. combat.goalText)
		end
		ImGui.Text(string.format(
			"NPCs  Attackable: %d  Under8: %d  Raw: %d",
			combat.targetCount or 0,
			combat.closeNpcCount or 0,
			combat.rawNpcCount or 0
		))
		ImGui.Text("Kills: " .. tostring(combat.kills or 0))
		ImGui.Text("Sweep remaining: " .. tostring(combat.sweepRemaining or 0))
		if combat.targetName then
			ImGui.Text(string.format(
				"Target: %s  %d HP  %d tiles",
				tostring(combat.targetName),
				math.floor(combat.targetHp or 0),
				math.floor(combat.targetDistance or 0)
			))
		end
		if combat.areaCleared then
			ImGui.TextColored(0.42, 0.86, 0.55, 1.0, "Area cleared - portal pending")
		else
			ImGui.TextColored(0.85, 0.75, 0.35, 1.0, tostring(combat.status))
		end
		ImGui.TextDisabled("Direct combat ID: " .. tostring(combat.directTargetId or 0))
		ImGui.TextDisabled("Portals: " .. tostring(combat.portalDebug))
		ImGui.TextDisabled(string.format(
			"Quick pray: %s   Eat food: %s   Food: %d",
			combat.quickPrayOn and "ON" or "OFF",
			combat.foodAbility and "OK" or "missing",
			combat.foodCount or 0
		))

		local currencyEarned = readVpBit(35835)
		local currencyStored = readVpBit(35842)
		ImGui.TextColored(
			0.95, 0.40, 0.40, 1.0,
			"Shat earned session: " .. tostring(currencyEarned or "?")
		)
		ImGui.TextColored(
			0.95, 0.10, 0.80, 1.0,
			"Total stored Shats: " .. tostring(currencyStored or "?")
		)

		ImGui.Separator()
		local contentWidth = ImGui.GetContentRegionAvail()
		ImGui.PushStyleColor(ImGuiCol.Button, 0.14, 0.52, 0.28, 1.0)
		ImGui.PushStyleColor(ImGuiCol.ButtonHovered, 0.20, 0.68, 0.36, 1.0)
		ImGui.PushStyleColor(ImGuiCol.ButtonActive, 0.10, 0.40, 0.22, 1.0)
		local startLabel = startFlow.active
			and "Starting...##start_new_game"
			or "Start New Game##start_new_game"
		if ImGui.Button(startLabel, contentWidth, 32) then
			if combat.inMinigame then
				runtime.status = "Already in Shattered Worlds"
			elseif startFlow.active then
				runtime.status = "Start already in progress"
			else
				startFlow.active = true
				startFlow.phase = "portal"
				startFlow.phaseStart = os.time()
				startFlow.portalClicked = false
				startFlow.startAttempts = 0
				startFlow.sawMutator = false
				startFlow.skipSettings = false
				worldNeedsApply = true
				worldAttempts = 0
				worldIssue = nil
				resetAttempts()
				runtime.status = "Starting new game..."
				print("Shattered Worlds: start new game requested")
			end
		end
		ImGui.PopStyleColor(3)
	end

	ImGui.End()
	ImGui.PopStyleVar(4)
	ImGui.PopStyleColor(5)
end

--------------------------------------------------------------------------------
-- Start
--------------------------------------------------------------------------------

loadSettings()
print("Shattered Worlds: settings loaded from " .. CONFIG_PATH)
print(string.format(
	"Shattered Worlds: FeedMe=%s EquipMe=%s Preset=%d World=%s",
	tostring(settings.FeedMe),
	tostring(settings.EquipMe),
	settings.Preset,
	worldLabels[settings.World + 1]
))

if type(DrawImGui) == "function" then
	if type(ClearRender) == "function" then
		pcall(ClearRender)
	end
	DrawImGui(drawGUI)
else
	print("Shattered Worlds: DrawImGui unavailable - running without GUI")
end

--------------------------------------------------------------------------------
-- Main loop
--------------------------------------------------------------------------------

-- Capture the worn equipment once, as soon as the script starts. It is kept
-- for the whole session so a later unequip can be compared against it.
local function captureStartEquipment()
	if combat.equipmentCaptured then
		return
	end
	local snapshot = snapshotEquipment()
	if type(snapshot) == "table" and next(snapshot) ~= nil then
		combat.equipmentSnapshot = snapshot
		combat.equipmentCaptured = true
		print("Shattered Worlds: equipment snapshot captured at start")
	end
end

captureStartEquipment()

local wasOpen = false
while API.Read_LoopyLoop() do
	pollChat()
	if not combat.equipmentCaptured then
		captureStartEquipment()
	end

	-- The checkpoint portal and its 1865 prompt have to be handled even while
	-- another interface (1867/1868) is open.
	maybeCheckpointTick(API.SystemTime())

	local open = interfaceOpen()
	runtime.interfaceOpen = open
	if not open then
		runtime.feedVarbit = nil
		runtime.equipVarbit = nil
		runtime.presetVarbit = nil
	end

	-- The mutator window always gets priority over the match setup.
	local mutatorOpen = mutatorWindowOpen()
	runtime.mutatorOpen = mutatorOpen

	if open and not wasOpen then
		worldNeedsApply = true
		worldAttempts = 0
		worldIssue = nil
		resetAttempts()
		runtime.status = "Restoring settings..."
		if not mutatorOpen then
			-- Let the interface finish building before clicking anything.
			API.RandomSleep2(600, 300, 400)
		end
	end
	local justClosed1867 = (not open and wasOpen)
	wasOpen = open

	if mutatorOpen then
		if not mutatorWasOpen then
			mutatorWasOpen = true
			mutatorSignature = nil
			mutatorAttempts = 0
			mutatorSelectedThisWindow = false
			mutatorScanDebug = false
			mutatorPollCount = 0
			runtime.mutatorPolls = 0
			runtime.status = "Mutator window open"
			-- Start polling the titles immediately.
			API.RandomSleep2(100, 20, 30)
		end

		if startFlow.active then
			if startFlow.phase == "starting" then
				startFlow.sawMutator = true
				setStartPhase("waitMutator", "Mutator window open")
			elseif startFlow.phase == "waitMutator" then
				startFlow.sawMutator = true
			end
		end

		handleMutatorWindow()
	else
		local mutatorJustClosed = mutatorWasOpen
		local mutatorWasSelected = mutatorSelectedThisWindow
		if mutatorJustClosed then
			mutatorWasOpen = false
			mutatorSignature = nil
			mutatorAttempts = 0
			runtime.mutatorChoices = nil
			if mutatorWasSelected and runtime.lastMutator then
				runtime.status = "Mutator selected: " .. runtime.lastMutator
			else
				runtime.status = "Mutator window closed"
			end
		end

		if startFlow.active then
			if mutatorJustClosed and startFlow.phase == "waitMutator" then
				setStartPhase("verifyArea", "Verifying new area...")
			else
				processStartFlow(open)
			end
		elseif open then
			if combat.midpointActive and not startFlow.active then
				-- Checkpoints keep the preset and world band, but Feed me and
				-- Equip me still have to match the GUI before Start.
				startFlow.active = true
				startFlow.skipSettings = true
				startFlow.phase = "prepare"
				startFlow.phaseStart = os.time()
				startFlow.portalClicked = true
				startFlow.startAttempts = 0
				startFlow.sawMutator = false
				runtime.status = "Checkpoint setup - checking Feed/Equip"
				print("Shattered Worlds: checkpoint match setup detected - checking Feed/Equip only")
			else
				applySettings(true)
			end
		else
			if justClosed1867 and not mutatorJustClosed then
				runtime.status = "Closed - will restore on reopen"
			end
			runtime.feedVarbit = nil
			runtime.equipVarbit = nil
			runtime.presetVarbit = nil
			combatTick()
		end

		if mutatorJustClosed then
			mutatorSelectedThisWindow = false
		end
	end

	if mutatorOpen then
		-- Poll quickly until the mutator titles are readable and selected.
		API.RandomSleep2(100, 10, 20)
	else
		API.RandomSleep2(LOOP_SLEEP, 250, 350)
	end
end

print("Shattered Worlds: stopped")
