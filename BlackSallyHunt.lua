local API = require("api")
print("Run script.")

--shared script state (read/written by the GUI render callback)
local workrange = 3
local currentStatus = "Starting"
local trapsCleaned = 0

--determine if object is suitable
local function scanObjAct(names,action,playerPosition,maxDistance,statusText)
	local ok, list = pcall(API.ReadAllObjectsArray, { 0,12 }, {}, names, 1)
    if ok and list then       
        for i, v in ipairs(list) do
            if v.Bool1 == 0 and API.Math_Distance(playerPosition,v.Tile_XYZ) < maxDistance and v.Action == action then
                print(statusText .. " Tile " .. v.Tile_XYZ.x .. ":" .. v.Tile_XYZ.y)
                API.DoAction_Object_Direct(0x1,API.OFF_ACT_GeneralObject_route0,v)
            return true
           end
        end
    end
	return false
end

local function waitforAnimationEnd()
API.RandomSleep2(300, 1, 1)
    while (API.CheckAnim(40) or API.ReadPlayerMovin2()) do
        API.RandomSleep2(100, 1, 1)
    end
API.RandomSleep2(600, 300, 400)
end

local prev_xp_check = 0
local last_xp_time = os.time()
local XP_TIMEOUT_SECONDS = 300
local function CheckXP_flow()
    local current_xp_check = API.GatherEvents_xp_check()
    if (#current_xp_check > 0 and prev_xp_check ~= current_xp_check[1].exp) then
        prev_xp_check = current_xp_check[1].exp
        last_xp_time = os.time()
    end
    local secondsSinceXp = os.difftime(os.time(), last_xp_time)
    if (secondsSinceXp >= XP_TIMEOUT_SECONDS) then
        currentStatus = "Stopped: no XP for 300s"
        print("Stopped: no XP for 300s")
        API.Write_LoopyLoop(false)
    end
end

local playerStartPosition = API.PlayerCoord()
API.SetDrawTrackedSkills(true)

local function drawGUI()
    ImGui.SetNextWindowSize(300, 0, ImGuiCond.FirstUseEver)
    ImGui.SetNextWindowPos(100, 100, ImGuiCond.FirstUseEver)

    ImGui.PushStyleColor(ImGuiCol.WindowBg, 0.05, 0.07, 0.09, 0.97)
    ImGui.PushStyleColor(ImGuiCol.TitleBg, 0.08, 0.12, 0.15, 1.0)
    ImGui.PushStyleColor(ImGuiCol.TitleBgActive, 0.11, 0.17, 0.20, 1.0)
    ImGui.PushStyleColor(ImGuiCol.SliderGrab, 0.42, 0.76, 0.86, 1.0)
    ImGui.PushStyleColor(ImGuiCol.SliderGrabActive, 0.65, 0.92, 0.98, 1.0)
    ImGui.PushStyleVar(ImGuiStyleVar.WindowPadding, 14, 10)
    ImGui.PushStyleVar(ImGuiStyleVar.ItemSpacing, 6, 6)
    ImGui.PushStyleVar(ImGuiStyleVar.WindowRounding, 6)
    ImGui.PushStyleVar(ImGuiStyleVar.FrameRounding, 4)

    local visible = ImGui.Begin("Black Sally Hunter###BlackSallyHuntGUI")
    if visible then
        ImGui.TextColored(0.65, 0.92, 0.98, 1.0, "Black Sally Hunter")
        ImGui.Separator()

        ImGui.Text("Status:")
        ImGui.SameLine()
        local statusR, statusG, statusB = 0.42, 0.86, 0.55
        if string.find(currentStatus, "Stopped", 1, true) then
            statusR, statusG, statusB = 0.95, 0.40, 0.40
        end
        ImGui.TextColored(statusR, statusG, statusB, 1.0, tostring(currentStatus))

        ImGui.Text("Traps cleaned: " .. tostring(trapsCleaned))
        ImGui.Separator()

        ImGui.PushItemWidth(200)
        local changed, newValue = ImGui.SliderInt("Work range (tiles)##workrange", workrange, 1, 15)
        if changed then
            workrange = newValue
        end
        ImGui.PopItemWidth()
    end

    ImGui.End()
    ImGui.PopStyleVar(4)
    ImGui.PopStyleColor(5)
end

if type(DrawImGui) == "function" then
    if type(ClearRender) == "function" then
        pcall(ClearRender)
    end
    DrawImGui(drawGUI)
else
    print("DrawImGui unavailable - running without GUI")
end

::continue::
while API.Read_LoopyLoop() do
    CheckXP_flow()
    API.DoRandomEvents(true)
    if not Inventory:IsFull() then
        print("Picking up the rope 1")
        --Check Inventory for needed hunting equipment
        if Inventory:InvItemcountStack_Strings({"Small fishing net","Rope"}) < 10 then
            currentStatus = "Picking up rope/net 2"
            print("Picking up the rope 2")
            API.DoAction_Loot_p({}, {"Small fishing net","Rope"}, workrange+2, FFPOINT.new(0,0,0), 0, {})
            --goto continue
        end
    end
    --Check Inventory status
    if Inventory:FreeSpaces() < 8 then
        currentStatus = "Inventory full"
        print("Inventory full")
        if API.Interface_IsOpen(1473,9,1) then
            currentStatus = "Disassembling Black salamander"
            print("Attempting to dissamble using AB bar")
            API.DoAction_Ability("Disassemble",0,API.OFF_ACT_Bladed_interface_route,true)
            API.DoAction_DontResetSelection()
            Inventory:DoAction("Black salamander",0,API.OFF_ACT_GeneralInterface_route1)
            waitforAnimationEnd()
        else
           currentStatus = "Releasing Black salamander"
           print("Attempting to release")
           Inventory:DoAction("Black salamander",7,API.OFF_ACT_GeneralInterface_route2)
        end
        goto continue
    end
    --Clean caught traps
    currentStatus = "Cleaning caught traps"
    if scanObjAct({"Net trap"},"Check",playerStartPosition,workrange+1,currentStatus) then
        trapsCleaned = trapsCleaned + 1
        waitforAnimationEnd()
        goto continue
    end
     if Inventory:Contains({"Small fishing net","Rope"}) then
        --Setup traps in range
        currentStatus = "Setting traps"
        if scanObjAct({"Young tree"},"Set-trap",playerStartPosition,workrange,currentStatus) then
            waitforAnimationEnd()
            goto continue
        end
    end

currentStatus = "Waiting"
API.RandomSleep2(1200, 3000, 5000)
--API.Write_LoopyLoop(false)
end