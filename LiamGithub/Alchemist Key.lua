local API = require("api")
local UTILS = require("utils")

local MAX_IDLE_TIME_MINUTES = 5
API.SetMaxIdleTime(MAX_IDLE_TIME_MINUTES)

---------------- CONFIGURATION ----------------
local KEY_ID = 52498
local CHEST_ID = 122065
-- Tile next to the bank, used to load the preset
local START_TILE = { x = 1787, y = 1301 }

-- Single walk from the bank (START_TILE) to the chest
local CHEST_TILE = { x = 1746, y = 1339 }
-- Tile where the player stands while opening the chest; the walk back to the bank starts from here
local CHEST_STAND_TILE = { x = 1748, y = 1339 }

-- Check each familiar's pouch ID and inventory slots in game
local FAMILIARS = {
    { name = "War tortoise",      pouch = 12031, slots = 18 },
    { name = "Pack yak",          pouch = 12093, slots = 32 },
    { name = "Spirit terrorbird", pouch = 12007, slots = 12 },
    { name = "Bull ant",          pouch = 12087, slots = 9 },
}

-- Bank: "Load preset" option
local BANK_ID = 115427
local BANK_ACTION = 0x33
local BANK_ROUTE = API.OFF_ACT_GeneralObject_route3

local useFamiliar = false
local familiar = FAMILIARS[1]

local startTime = os.time()
local keysUsed = 0
local status = "Starting"

---------------- SHUTDOWN TIMER ----------------
local TIMER_SETTINGS = {
    enableTimer = true,          -- enables the timer
    enableRandomTime = true,     -- true = random between min and max; false = uses min
    minTimerMinutes = 60,
    maxTimerMinutes = 120,
}

local function toBool(value)
    return value == true or value == "true" or value == 1
end

if CONFIG then
    for key, _ in pairs(TIMER_SETTINGS) do
        if CONFIG[key] ~= nil then TIMER_SETTINGS[key] = CONFIG[key] end
    end
end

local Timer = { stopTime = nil }

function Timer.start()
    Timer.stopTime = nil
    if not toBool(TIMER_SETTINGS.enableTimer) then return end
    local minM = tonumber(TIMER_SETTINGS.minTimerMinutes) or 60
    local maxM = tonumber(TIMER_SETTINGS.maxTimerMinutes) or 120
    if maxM < minM then minM, maxM = maxM, minM end
    local minutes = minM
    if toBool(TIMER_SETTINGS.enableRandomTime) then
        math.randomseed(os.time())
        minutes = math.random(minM, maxM)
    end
    Timer.stopTime = os.time() + minutes * 60
end

function Timer.remaining()
    if not Timer.stopTime then return "Disabled" end
    local left = math.max(0, Timer.stopTime - os.time())
    return string.format("%02d:%02d:%02d",
        math.floor(left / 3600), math.floor((left % 3600) / 60), math.floor(left % 60))
end

function Timer.check()
    if Timer.stopTime and os.time() >= Timer.stopTime then
        API.logInfo("Timer finished. Stopping script...")
        API.Write_LoopyLoop(false)
        return true
    end
    return false
end

---------------- PRICES AND PROFIT ----------------
local prices = {}            -- cache: [id] = { value, time }
local PRICE_EXPIRY = 3600    -- refresh every hour
local lootValue = 0
local unreadChests = 0
local lootReadReady = false -- true after the first successful read

-- Grand Exchange guide price (Weird Gloop API). Uses curl.
local function getPrice(id)
    local c = prices[id]
    if c and os.time() - c.time_ < PRICE_EXPIRY then return c.value end

    local ok, response = pcall(function()
        local url = "https://api.weirdgloop.org/exchange/history/rs/latest?id="
            .. math.floor(id)
        local pipe = io.popen('curl -s --max-time 5 -A "AlchemistKeysScript" "' .. url .. '"')
        local text = pipe:read("*a")
        pipe:close()
        return text
    end)

    local value = ok and tonumber(string.match(response or "", '"price"%s*:%s*(%d+)')) or nil
    if not value and c then value = c.value end
    prices[id] = { value = value, time_ = os.time() }
    return value
end

-- "Current Reward Value" text from the chest window
-- Returns value, windowOpen. windowOpen is true once the chest window shows its text.
local function readRewardValue(quiet)
    local ok, res = pcall(function()
        return API.ScanForInterfaceTest2Get2(false, { 168, 33, -1, 0 })
    end)
    if not ok or not res then
        if not quiet then print("Error reading reward: " .. tostring(res)) end
        return nil, false
    end

    -- Accepts a single element or a list of elements
    local text = res.textids
    if not text and res[1] then text = res[1].textids end
    if not text then return nil, false end

    local number = tostring(text):match("Reward Value:%D-(%d[%d,]*)")
    if not number then
        if not quiet then print("Unrecognized reward text: " .. tostring(text)) end
        return nil, true
    end
    return tonumber((number:gsub(",", ""))), true
end

-- Waits until the chest window is open (up to timeoutSec). Returns value, windowOpen.
local function waitForChestWindow(timeoutSec)
    local deadline = os.time() + timeoutSec
    while API.Read_LoopyLoop() and os.time() < deadline do
        local value, open = readRewardValue(true)
        if open then return value, true end
        API.RandomSleep2(300, 100, 100)
    end
    return nil, false
end

-- Adds the value read from a chest that consumed a key
local function addReward(value)
    if value then
        lootValue = lootValue + value
        lootReadReady = true
        print("Chest reward: " .. value)
    else
        unreadChests = unreadChests + 1
    end
end

local function formatGP(n)
    local sign = n < 0 and "-" or ""
    local text = tostring(math.floor(math.abs(n)))
    text = text:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return sign .. text .. " gp"
end

---------------- INTERFACE ----------------
local function createBox(name, x, y, width, height)
    local box = API.CreateIG_answer()
    box.box_name = name
    box.box_start = FFPOINT.new(x, y, 0)
    box.box_size = FFPOINT.new(width, height, 0)
    return box
end

local function startMenu()
    local background = createBox("##fondo", 20, 40, 320, 190)
    background.colour = ImColor.new(20, 20, 25, 240)

    local check = createBox("Enable familiar", 35, 55, 0, 0)

    local combo = createBox("Familiar##combo", 35, 90, 220, 0)
    local names = {}
    for _, f in ipairs(FAMILIARS) do
        table.insert(names, f.name)
    end
    combo.stringsArr = names
    combo.string_value = names[1]

    local button = createBox("START", 35, 140, 120, 30)

    local started = false
    while API.Read_LoopyLoop() and not started do
        API.DrawSquareFilled(background)
        API.DrawCheckbox(check)
        API.DrawComboBox(combo, false)
        API.DrawBox(button)
        if button.return_click then
            button.return_click = false
            started = true
        end
        API.RandomSleep2(100, 20, 20)
    end

    useFamiliar = check.box_ticked
    for _, f in ipairs(FAMILIARS) do
        if f.name == combo.string_value then
            familiar = f
        end
    end

    background.remove = true
    check.remove = true
    combo.remove = true
    button.remove = true

    return started
end

-- Reads familiar settings from config.lua (CONFIG). Returns false if there is no config.
local function loadFamiliarConfig()
    if not CONFIG then return false end
    useFamiliar = toBool(CONFIG.useFamiliar)
    for _, f in ipairs(FAMILIARS) do
        if f.name == CONFIG.familiarName then
            familiar = f
        end
    end
    return true
end

---------------- UTILITIES ----------------
local function countKeys()
    local total = 0
    for _, item in ipairs(Inventory:GetItems()) do
        if item.id == KEY_ID then
            total = total + item.amount
        end
    end
    return total
end

local function formatRunTime(seconds)
    return string.format("%02d:%02d:%02d",
        math.floor(seconds / 3600),
        math.floor((seconds % 3600) / 60),
        math.floor(seconds % 60))
end

local function drawStats()
    local keyPrice = getPrice(KEY_ID)
    local cost = keyPrice and keyPrice * keysUsed or nil

    local loot, profit, perHour = "Pending", "Pending", "Pending"
    if lootReadReady then
        loot = formatGP(lootValue)
        if cost then
            local gain = lootValue - cost
            local hours = math.max(os.time() - startTime, 1) / 3600
            profit = formatGP(gain)
            perHour = formatGP(gain / hours)
        end
    end

    API.DrawTable({
        { "Alchemist Keys", "Version: LIAM" },
        { "-------", "-------" },
        { "Runtime:", formatRunTime(os.time() - startTime) },
        { "Time Remaining:", Timer.remaining() },
        { "- Keys used", tostring(keysUsed) },
        { "- Familiar", useFamiliar and familiar.name or "Disabled" },
        { "- Status", status },
        { "-------", "-------" },
        { "Key price:", keyPrice and formatGP(keyPrice) or "No price" },
        { "Key cost:", cost and formatGP(cost) or "No price" },
        { "Loot value:", loot },
        { "Profit:", profit },
        { "Profit/hour:", perHour },
        { "Unread chests:", tostring(unreadChests) },
    })
    API.Write_ScripCuRunning0("Alchemist Keys | " .. status .. " | Remaining: " .. Timer.remaining())
end

local function gameStateChecks()
    local gameState = API.GetGameState2()
    if gameState ~= 3 then
        API.logError("Not ingame with state: " .. tostring(gameState))
        API.Write_LoopyLoop(false)
        return false
    end
    return true
end

local function stopScript(message)
    print(message)
    API.Write_LoopyLoop(false)
end

---------------- WALKING ----------------
local function isOnTile(tile, margin)
    local p = API.PlayerCoord()
    return math.abs(p.x - tile.x) <= margin and math.abs(p.y - tile.y) <= margin
end

local function walkTo(tile, attempts)
    for _ = 1, attempts or 3 do
        if not API.Read_LoopyLoop() then return false end
        API.DoAction_Tile(WPOINT.new(tile.x, tile.y, 0))
        API.RandomSleep2(1200, 300, 300)
        API.WaitUntilMovingEnds(20, 2)
        if isOnTile(tile, 2) then return true end
    end
    return false
end

local function walkToChest()
    status = "Walking to chest"
    drawStats()
    if not walkTo(CHEST_TILE, 8) then
        stopScript("Could not reach the chest tile " .. CHEST_TILE.x .. "," .. CHEST_TILE.y)
        return false
    end
    return true
end

local function goToStart()
    for _ = 1, 5 do
        if not API.Read_LoopyLoop() then return false end
        if isOnTile(START_TILE, 0) then return true end
        API.DoAction_Tile(WPOINT.new(START_TILE.x, START_TILE.y, 0))
        API.RandomSleep2(1200, 300, 300)
        API.WaitUntilMovingEnds(20, 2)
    end
    return isOnTile(START_TILE, 0)
end

---------------- FAMILIAR ----------------
local function checkFamiliar()
    if not useFamiliar then return end

    if not API.CheckFamiliar() then
        -- Summons from the pouch in the inventory
        API.DoAction_Inventory1(familiar.pouch, 0, 1, API.OFF_ACT_GeneralInterface_route)
        API.RandomSleep2(2000, 500, 500)
    elseif UTILS.getFamiliarDuration() < 5 then
        API.DoAction_Button_FO(7)
        API.RandomSleep2(2000, 500, 500)
    end
end

---------------- CHEST ----------------
local function openChests()
    local failedAttempts = 0

    status = "Opening chest"
    while API.Read_LoopyLoop() and countKeys() > 0 do
        if Timer.check() then return end
        if not gameStateChecks() then return end
        API.DoRandomEvents()
        checkFamiliar()

        local before = countKeys()
        API.DoAction_Object1(0x31, API.OFF_ACT_GeneralObject_route0, { CHEST_ID }, 50)
        API.RandomSleep2(1000, 300, 300)
        API.WaitUntilMovingEnds(20, 2)

        -- Wait for the chest window instead of a fixed sleep (value is read before "bank all")
        local value, windowOpen = waitForChestWindow(8)
        local used = 0
        if windowOpen then
            API.DoAction_Interface(0x24, 0xffffffff, 1, 168, 27, -1, API.OFF_ACT_GeneralInterface_route)
            API.RandomSleep2(1000, 500, 500)
            used = before - countKeys()
        else
            print("Chest window did not open, clicking the chest again")
        end

        if used > 0 then
            addReward(value)
            keysUsed = keysUsed + used
            failedAttempts = 0
        else
            failedAttempts = failedAttempts + 1
            if failedAttempts >= 5 then
                stopScript("5 attempts without using a key: check the chest or inventory")
                return
            end
        end

        if useFamiliar and API.Invfreecount_() == familiar.slots then
            API.DoAction_Button_FO(9)
            UTILS.randomSleep(600)
        end

        drawStats()
    end
    print("No keys in inventory")
end

---------------- BANK ----------------
local function loadPreset()
    status = "Loading preset"
    drawStats()
    if not (BANK_ID and BANK_ACTION and BANK_ROUTE) then
        stopScript("Bank is not configured (BANK_ID, BANK_ACTION, BANK_ROUTE)")
        return false
    end

    for _ = 1, 3 do
        if not API.Read_LoopyLoop() then return false end
        API.DoAction_Object1(BANK_ACTION, BANK_ROUTE, { BANK_ID }, 50)
        API.RandomSleep2(1500, 300, 300)
        API.WaitUntilMovingEnds(20, 2)
        API.RandomSleep2(1200, 300, 300)
        if countKeys() > 0 then return true end
    end

    stopScript("No keys after loading preset. Check the bank")
    return false
end

local function returnToBank()
    status = "Returning to bank"
    drawStats()
    -- From the chest tile (CHEST_STAND_TILE) a single walk to the tile next to the bank
    if not walkTo(START_TILE, 8) then
        stopScript("Could not walk back to the bank tile " .. START_TILE.x .. "," .. START_TILE.y)
        return false
    end
    return true
end

---------------- MAIN ----------------
-- With config.lua the settings come from the interface; otherwise the in-game menu is shown
local ready = loadFamiliarConfig() or startMenu()

if ready then
    startTime = os.time()
    Timer.start()

    if not goToStart() then
        stopScript("Could not reach tile " .. START_TILE.x .. "," .. START_TILE.y .. ". Move closer and try again")
    end

    while API.Read_LoopyLoop() do
        if Timer.check() then break end
        if not gameStateChecks() then break end
        if not loadPreset() then break end
        checkFamiliar()
        if not walkToChest() then break end
        openChests()
        if not API.Read_LoopyLoop() then break end
        if not returnToBank() then break end
    end
end
