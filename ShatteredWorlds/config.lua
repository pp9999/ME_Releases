-- Script Manager configuration for Shattered Worlds.
-- The main window reads the same keys from CONFIG (and from
-- configs\ShatteredWorlds.lua.config.json) when it starts.

SM:AddTab("Shattered Worlds")

SM:Checkbox("Feed me", "FeedMe", false)
SM:Checkbox("Equip me", "EquipMe", false)

SM:Dropdown("Equipment preset", "Preset", {
    "0 (Current)", "1", "2", "3", "4", "5", "6", "7", "8", "9",
    "10", "11", "12", "13", "14", "15", "16", "17", "18",
}, "0 (Current)")

SM:Dropdown("World select", "World", {
    "1-5", "6-10", "11-15", "16-20", "21-25",
    "26-30", "31-35", "36-40", "41-45", "46-50",
    "51-55", "56-60", "61-65", "66-70", "71-75",
    "76-80", "81-85", "86-90", "91-95", "96-100",
    "101-105", "106-110", "111-115", "116-120", "121-125",
    "126-130", "131-135", "136-140", "141-145", "146-150",
    "151-155", "156-160", "161-165", "166-170", "171-175",
    "176-180", "181-185", "186-190", "191-195", "196-200",
}, "1-5")

SM:Checkbox("Repeat selected range at checkpoint", "Repeat", false)
