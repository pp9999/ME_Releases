-- Alchemist Chest Opener
-- Teleports with the Archaeology journal to the Archaeology Guild, uses the
-- bank chest "Load Last Preset from" option to get 28 Alchemist's keys, then
-- opens the Alchemist's chest in the hidden area until the keys run out.
--
-- The bank preset should contain Alchemist's keys (28 per trip is ideal) and
-- have an otherwise empty inventory. The bank interface is never opened.

local API = require("api")

local KEY_NAME           = "Alchemist's key"
local BANK_CHEST_ID      = 115427
local ANCIENT_DOOR_ID    = 119483
local ALCHEMIST_CHEST_ID = 122065

local KEYS_PER_TRIP      = 28
local ARCH_JOURNAL_ACTION = 1 -- 1 = Teleport on the Archaeology journal ability
local WALK_TILE_RANDOMNESS = 2

local BANK_TELEPORT_TILE = FFPOINT.new(3336, 3378, 0)
local DOOR_WALK_TILE     = FFPOINT.new(3331, 3453, 0)
local HIDDEN_TILE        = FFPOINT.new(1748, 1339, 0)

local LOOT_ID1, LOOT_ID2, LOOT_ID3 = 168, 27, -1

-- ---------------------------------------------------------------------------
-- Script state (read by the GUI)
-- ---------------------------------------------------------------------------
local currentStep = "Starting"
local withdrawals = 0
local chestsOpened = 0
local keysUsed = 0
local startedAt = os.time()
local finalReport = ""

-- ---------------------------------------------------------------------------
-- Small helpers
-- ---------------------------------------------------------------------------
local function formatDuration(seconds)
    local hours = math.floor(seconds / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    local secs = seconds % 60
    if hours > 0 then
        return string.format("%d:%02d:%02d", hours, minutes, secs)
    end
    return string.format("%02d:%02d", minutes, secs)
end

local function countKeys()
    local ok, total = pcall(function()
        return Inventory:InvItemcountStack_Strings({ KEY_NAME })
    end)
    if ok and type(total) == "number" then
        return total
    end
    return 0
end

local function waitUntil(predicate, timeoutSeconds, pollMs)
    local deadline = os.time() + (timeoutSeconds or 5)
    while API.Read_LoopyLoop() and os.time() < deadline do
        local ok, result = pcall(predicate)
        if ok and result then
            return true
        end
        API.RandomSleep2(pollMs or 200, 50, 100)
    end
    return false
end

local function waitWhileMoving(timeoutSeconds)
    local deadline = os.time() + (timeoutSeconds or 20)
    while API.Read_LoopyLoop() and API.ReadPlayerMovin2() and os.time() < deadline do
        API.RandomSleep2(150, 50, 100)
    end
end

local function randomizeTile(tile, radius)
    local dx = math.random(-radius, radius)
    local dy = math.random(-radius, radius)

    -- Sometimes only x, sometimes only y, sometimes both.
    local mode = math.random(1, 3)
    if mode == 1 then
        dy = 0
    elseif mode == 2 then
        dx = 0
    end

    return FFPOINT.new(tile.x + dx, tile.y + dy, tile.z)
end

local function walkTo(tile, tolerance, timeoutSeconds)
    -- A reachable-looking random tile can still be blocked in practice.
    -- Try a few fresh random tiles; succeed once we are close enough to the
    -- original destination for the caller's interaction range.
    for _ = 1, 4 do
        if not API.Read_LoopyLoop() then
            return false
        end

        local target = randomizeTile(tile, WALK_TILE_RANDOMNESS)
        API.DoAction_Walker(target,50)
        waitWhileMoving(timeoutSeconds or 20)

        if API.Dist_FLP(tile) <= tolerance + WALK_TILE_RANDOMNESS then
            return true
        end

        API.RandomSleep2(500, 150, 300)
    end

    return false
end

local function chestInterfaceOpen()
    return API.Interface_IsOpen(LOOT_ID1, LOOT_ID2, LOOT_ID3)
end

local function waitForKeysSettled(timeoutSeconds)
    local deadline = os.time() + (timeoutSeconds or 8)
    local lastCount = -1
    while os.time() < deadline do
        local count = countKeys()
        if count > 0 and count == lastCount then
            return count
        end
        lastCount = count
        API.RandomSleep2(400, 100, 150)
    end
    return countKeys()
end

local function stopWithReport(reason)
    API.Write_LoopyLoop(false)
    currentStep = reason
    finalReport = string.format(
        "Alchemist chest opener: %s | withdrawals=%d | chests=%d | keys used=%d | runtime=%s",
        reason, withdrawals, chestsOpened, keysUsed, formatDuration(os.time() - startedAt)
    )
    print(finalReport)
end

-- ---------------------------------------------------------------------------
-- Steps
-- ---------------------------------------------------------------------------
local function atBank()
    return API.Dist_FLP(BANK_TELEPORT_TILE) < 20
end

local function teleportToBank()
    -- Already at the Archaeology Guild bank area: do not burn another teleport.
    if atBank() then
        return true
    end

    currentStep = "Using Archaeology journal teleport"

    local ok = API.DoAction_Ability(
        "Archaeology journal", ARCH_JOURNAL_ACTION,
        API.OFF_ACT_GeneralInterface_route, true
    )
    if not ok then
        print("Warning: Archaeology journal ability not found")
    end

    waitWhileMoving(12)

    -- Wait for the destination instead of firing the journal again too early.
    if waitUntil(atBank, 15, 250) then
        API.RandomSleep2(1200, 300, 500)
        return true
    end

    return false
end

local function loadBankPreset()
    currentStep = string.format("Walking to bank chest (%d-key preset)", KEYS_PER_TRIP)

    -- Direct engine action: it cannot be refused. One call is enough; the
    -- player walks to the chest and the preset is loaded when in range.
    API.DoAction_Object1(
        0x33, API.OFF_ACT_GeneralObject_route3,
        { BANK_CHEST_ID }, 40
    )
    waitWhileMoving(30)

    if not waitUntil(function() return countKeys() > 0 end, 10, 250) then
        return 0
    end

    local keys = waitForKeysSettled(3)
    currentStep = string.format("Withdrew %d keys", keys)
    if keys < KEYS_PER_TRIP then
        print(string.format("Warning: preset returned %d keys (expected %d)", keys, KEYS_PER_TRIP))
    end
    return keys
end

local function enterHiddenArea()
    if API.Dist_FLP(HIDDEN_TILE) < 80 then
        return true
    end

    currentStep = "Walking to Ancient door"
    if not walkTo(DOOR_WALK_TILE, 4, 20) then
        return false
    end

    currentStep = "Entering Ancient door"
    API.DoAction_Object1(
        0x39, API.OFF_ACT_GeneralObject_route0,
        { ANCIENT_DOOR_ID }, 20
    )

    -- Door transition / area loading.
    API.RandomSleep2(5000, 500, 1000)

    if API.Dist_FLP(HIDDEN_TILE) < 80 then
        return true
    end

    return waitUntil(function() return API.Dist_FLP(HIDDEN_TILE) < 80 end, 5, 250)
end

local function walkToAlchemistChest()
    currentStep = "Walking to Alchemist's chest"
    local ok = walkTo(HIDDEN_TILE, 4, 20)
    return ok and API.Dist_FLP(HIDDEN_TILE) <= 6
end

local function openChestOnce()
    if API.Dist_FLP(HIDDEN_TILE) >= 6 then
        walkToAlchemistChest()
    end

    local keysBefore = countKeys()
    if keysBefore <= 0 then
        return false
    end

    currentStep = "Opening Alchemist's chest"
    API.DoAction_Object1(
        0x31, API.OFF_ACT_GeneralObject_route0,
        { ALCHEMIST_CHEST_ID }, 6
    )

    if not waitUntil(chestInterfaceOpen, 4, 150) then
        return false
    end

    API.RandomSleep2(250, 50, 100)
    API.DoAction_Interface(
        0x24, 0xffffffff, 1,
        LOOT_ID1, LOOT_ID2, LOOT_ID3,
        API.OFF_ACT_GeneralInterface_route
    )

    if not waitUntil(function() return not chestInterfaceOpen() end, 4, 150) then
        return false
    end

    if not waitUntil(function() return countKeys() < keysBefore end, 4, 150) then
        return false
    end

    chestsOpened = chestsOpened + 1
    keysUsed = keysUsed + (keysBefore - countKeys())
    return true
end

local function openAllChests()
    while API.Read_LoopyLoop() and countKeys() > 0 do
        API.DoRandomEvents()
        currentStep = string.format("Opening chests (%d keys left)", countKeys())

        if not openChestOnce() then
            return false
        end
    end
    return countKeys() == 0
end

-- ---------------------------------------------------------------------------
-- GUI
-- ---------------------------------------------------------------------------
local function drawGUI()
    ImGui.SetNextWindowSize(330, 0, ImGuiCond.FirstUseEver)
    ImGui.SetNextWindowPos(120, 120, ImGuiCond.FirstUseEver)

    ImGui.PushStyleColor(ImGuiCol.WindowBg, 0.05, 0.07, 0.09, 0.97)
    ImGui.PushStyleColor(ImGuiCol.TitleBg, 0.08, 0.12, 0.15, 1.0)
    ImGui.PushStyleColor(ImGuiCol.TitleBgActive, 0.11, 0.17, 0.20, 1.0)
    ImGui.PushStyleVar(ImGuiStyleVar.WindowPadding, 14, 10)
    ImGui.PushStyleVar(ImGuiStyleVar.ItemSpacing, 6, 6)
    ImGui.PushStyleVar(ImGuiStyleVar.WindowRounding, 6)
    ImGui.PushStyleVar(ImGuiStyleVar.FrameRounding, 4)

    local visible = ImGui.Begin("Alchemist Chest Opener###AlchemistChestOpener")
    if visible then
        ImGui.TextColored(0.65, 0.92, 0.98, 1.0, "Alchemist Chest Opener")
        ImGui.Separator()

        ImGui.Text("Current step:")
        local stepR, stepG, stepB = 0.95, 0.85, 0.40
        if string.find(currentStep, "failed", 1, true) or string.find(currentStep, "Could not", 1, true) then
            stepR, stepG, stepB = 0.95, 0.40, 0.40
        end
        ImGui.TextColored(stepR, stepG, stepB, 1.0, tostring(currentStep))

        ImGui.Separator()
        ImGui.Text("Withdrawals made: " .. tostring(withdrawals))
        ImGui.Text("Chests opened: " .. tostring(chestsOpened))
        ImGui.Text("Keys in inventory: " .. tostring(countKeys()))
        ImGui.Text("Keys used: " .. tostring(keysUsed))
        ImGui.Text("Run time: " .. formatDuration(os.time() - startedAt))

        if finalReport ~= "" then
            ImGui.Separator()
            ImGui.TextWrapped(finalReport)
        end

        ImGui.Separator()
        if ImGui.Button("Stop", 100, 24) then
            stopWithReport("Stopped by user")
        end
    end

    ImGui.End()
    ImGui.PopStyleVar(4)
    ImGui.PopStyleColor(3)
end

if type(DrawImGui) == "function" then
    if type(ClearRender) == "function" then
        pcall(ClearRender)
    end
    DrawImGui(drawGUI)
else
    print("DrawImGui unavailable - running without GUI")
end

-- ---------------------------------------------------------------------------
-- Main loop
-- ---------------------------------------------------------------------------
while API.Read_LoopyLoop() do
    API.DoRandomEvents()

    -- 1) Teleport to the Archaeology Guild bank chest.
    if not teleportToBank() then
        stopWithReport("Could not teleport to bank")
        break
    end

    -- 2) Load the preset (28 keys) without opening the bank interface.
    local keys = loadBankPreset()
    if keys <= 0 then
        stopWithReport("No keys left in bank preset - finished")
        break
    end
    withdrawals = withdrawals + 1

    -- 3/4) Walk to the Ancient door and enter the hidden area.
    if not enterHiddenArea() then
        stopWithReport("Could not enter the hidden area")
        break
    end

    -- 5) Walk to the Alchemist's chest.
    -- 6/7) Open chests until every key has been used.
    if not walkToAlchemistChest() then
        stopWithReport("Could not reach the Alchemist's chest")
        break
    end
    if not openAllChests() then
        stopWithReport("Chest opening failed")
        break
    end

    currentStep = "All keys used - returning to bank"
    API.RandomSleep2(800, 200, 300)
end
