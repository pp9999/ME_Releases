--define members of userdata here
--some notes: Lua stores all numbers in 8 bytes size. In double actually
--string is text.
--any type: just pass any kind of data object, basically a pointer pass,

---@class returntext
---@field Name string
---@field Nr number

---@class QWPOINT
---@field bottom number
---@field right number
---@field left number
---@field top number

---@class FFPOINT
---@field x number
---@field y number
---@field z number
---@field fromLocal fun(localX: number, localY: number, plane: number): FFPOINT -- Convert local coords (0-63) to world coords

---@class Abilitybar
---@field slot number
---@field id number
---@field name string
---@field hotkey string
---@field cooldown_timer number
---@field info IInfo
---@field action string
---@field enabled boolean
---@field modkey number

---@class AllObject -- universal struct for NPCs, players, objects, ground items, projectiles, effects and decor
---@field Mem number -- memory address of the object data struct (passed with action dispatch); type 6/99 tiles: raw cell link byte address, or the deciding wall record address for type 99
---@field MemE number -- memory address of the entity render holder (used for orientation); type 6/99 tiles: mapSquare (occupancy word at +0xED70)
---@field TileX number -- raw unnormalized tile x (RS3: 512 units per tile, OSRS: 128; see Tile_XYZ)
---@field TileY number -- raw unnormalized tile y (RS3: 512 units per tile, OSRS: 128; see Tile_XYZ)
---@field TileZ number -- raw unnormalized tile z/height
---@field Id number -- entity/object id (item id for ground items, 1 for players); type 6/99 tiles: raw walk cell link byte (bit0 blocked, bit2 covered)
---@field Life number -- NPC life points/hitpoints (type-specific; objects store orientation here); type 6/99 tiles: occupancy word
---@field Anim number -- animation id for NPCs/players, noted flag for ground items (type-specific)
---@field Name string -- entity name (empty for unnamed types like projectiles)
---@field Action string -- first non-empty action/menu option text (empty when none)
---@field Floor number -- plane/height level
---@field Amount number -- stack amount for ground items; type 6/99 tiles: occupancy word
---@field Type number -- 0=Object 1=NPC 2=Player 3=GroundItem 4=Highlight 5=Projectile 6=WalkTile 8=Effect/Wall 9=Chunk 10=Platform 12=Decor 13=Scenery 17=Wall 99=CombinedBlocker (13/17 are OSRS-only; 6/9/10/99 are RS3 map data)
---@field Bool1 number -- per-type flag: 0 = has action text, 1 = no action available; type 6/99 tiles: 1 = whole tile blocked (red), 0 = standable (may still have direction cuts, see Cmb_lv)
---@field ItemIndex number -- legacy index into Parsed_ItemsL (unused, stays 0)
---@field ViewP number -- render holder screen timer/on-screen value
---@field ViewF number -- entity orientation in degrees (0-360)
---@field Distance number -- straight-line distance in normal tiles from the local player
---@field Starpath_Distance number -- actual walk distance in tiles along the StarPath walk grid (straight step = 1, diagonal = 1.4, local MAPLINK edges included); -1 when not computed (startpathreach = -1 or a type that is not path-probed: 4/5/6/8/99)
---@field Cmb_lv number -- combat level (NPCs/players); type 99 tiles: wall cut bits, low nibble N=1 E=2 S=4 W=8, bits 4-7 diagonal corner infill NW=1 NE=2 SE=4 SW=8 (0 when no wall cut the tile; solid tiles use Bool1 = 1)
---@field Unique_Id number -- unique entity instance id (object unique id for objects); type 6/99 tiles: walk-direction mask N=1 E=2 S=4 W=8 (on type 99 the wall-cut bits from Cmb_lv are already removed, so blocked dirs = ~Unique_Id & 0xF)
---@field CalcX number -- integer tile x used for action dispatch
---@field CalcY number -- integer tile y used for action dispatch
---@field Tile_XYZ FFPOINT -- normalized world tile coords (x,y = tile, z = floor)
---@field Pixel_XYZ FFPOINT -- on-screen canvas pixel coords
---@field Hitsplats FFPOINT[] -- recent damage splats on this entity (NPCs/players): x=splat type, y=amount, z=client frametime; only splats newer than ~100 frametime units are kept
---@field StatusBar1 number -- health bar fill 0-255, -1 when no bar is shown (players only)
---@field StatusBar2 number -- adrenaline/stamina bar fill 0-255, falls back to any other active bar, -1 when no bar is shown (players only)
---@field MovingPoints FFPOINT[] -- expected walk path of this entity: x,y = normal tile coords, z = speed (stand/walk/run)

---@class Bbar
---@field id number
---@field found boolean
---@field text string
---@field conv_text number

---@class VB
---@field state number
---@field addr number
---@field indexaddr_orig number
---@field id number
---@field valid boolean
---@field found boolean

---@class IInfo
---@field x number
---@field xs number
---@field y number
---@field ys number
---@field box_x number
---@field box_y number
---@field scroll_y number
---@field id1 number
---@field id2 number
---@field id3 number
---@field itemid1 number
---@field itemid1_size number
---@field itemid2 number
---@field hov boolean
---@field textids string
---@field textitem string
---@field memloc number
---@field memloctop number
---@field index number
---@field fullpath string
---@field fullIDpath string
---@field notvisible boolean
---@field OP number
---@field xy number

---@class InterfaceComp5
---@field id1 number
---@field id2 number
---@field id3 number
---@field memloc number

---@class IG_answer
---@field box_name string
---@field box_start FFPOINT{0,0,0}
---@field box_size FFPOINT{0,0,0}
---@field colour ImColor{0,0,0}
---@field radius number
---@field thickness number
---@field how_many_sec number
---@field box_ticked boolean
---@field return_click boolean
---@field remove boolean
---@field int_value number
---@field mem_local number
---@field mem_global number
---@field string_value string
---@field stringsArr userdata --vector<string>
---@field string_input string

---@class ImColor
---@field red number
---@field green number
---@field blue number
---@field alpha number

---@class Skill
---@field interfaceIdx number
---@field id number
---@field name string
---@field xp number
---@field level number
---@field boostedLevel number
---@field vb number

---@class inv_Container_struct -- is shared by various functions
---@field item_id number -- filled by container
---@field item_stack number -- filled by container
---@field item_slot number  -- filled by container
---@field item_name string  -- filled by InventoryClass
---@field item_cat number  -- filled by InventoryClass
---@field item_gelimit number  -- filled by InventoryClass
---@field item_highalch number  -- filled by InventoryClass
---@field item_noted boolean  -- filled by InventoryClass
---@field item_stackable boolean  -- filled by InventoryClass
---@field item_tradeable boolean  -- filled by InventoryClass
---@field item_bankable boolean  -- filled by InventoryClass
---@field item_interface FFPOINT  -- filled by InventoryClass
---@field item_xyz FFPOINT  -- filled by InventoryClass
---@field Pmap table<number>  -- filled by InventoryClass
---@field Extra_mem table<number> -- by debug so never
---@field Extra_ints table<number>  -- filled by container

---@class General_Container
---@field id number -- filled by container
---@field ID_stack inv_Container_struct -- contains loose info at item_id, item_stack, item_slot, Extra_ints, rest are reserved for InventoryClass

---@class PerkInfo
---@field perkId number
---@field perkName string

---@class GizmoInfo
---@field gizmoNumber number
---@field perks PerkInfo[]

---@class AugmentedItem
---@field itemId number
---@field itemName string
---@field slot number
---@field itemExp number
---@field itemLevel number
---@field gizmoCount number
---@field gizmos GizmoInfo[]
---@field isEquipped boolean
---@field containerType number

---@class TrackedSkill
---@field id number
---@field name string
---@field startXP number
---@field currentXP number
---@field color ImColor{0,0,0}

---@class EventData
---@field name string --there was up to 3 depending on chat
---@field name2 string
---@field name3 string
---@field chat_type string --chat name if any
---@field text string --chat text
---@field timestamp1 number --millisecs
---@field timestamp2 string --date
---@field timestamp3 number --tick
---@field skillIndex number
---@field skillName string
---@field exp number
---@field ItemID number
---@field ItemAM number

---@class EmbedFooter
---@field text string
---@field icon_url string
---@field proxy_icon_url string

---@class EmbedImage
---@field url string
---@field proxy_url string
---@field height number
---@field width number

---@class EmbedThumbnail
---@field url string
---@field proxy_url string
---@field height number
---@field width number

---@class EmbedAuthor
---@field name string
---@field url string
---@field icon_url string
---@field proxy_icon_url string

---@class EmbedField
---@field name string
---@field value string
---@field inline boolean

---@class HttpResponse
---@field statusCode number
---@field body string
---@field GetBodyAsJson fun(): table

---@class Target_data
---@field Target_Name string -- Target entity name
---@field Hit_percent number -- Hit chance percentage
---@field Cmb_lv number -- Combat level
---@field Hitpoints number -- Current hitpoints
---@field Buff_stack TargetBuff[] -- All buffs/debuffs on target

---@class TargetBuff
---@field id number -- Varbit value (stack count, duration, etc.)
---@field varbitId number -- Varbit ID
---@field spriteId number -- Sprite/icon ID (BuffID)
---@field name string -- Buff/debuff name
---@field isDebuff boolean -- true = debuff, false = buff

---@class Varbit
---@field id number
---@field varp number
---@field startBit number
---@field endBit number
---@field domain number

---@class SkillData
---@field id number
---@field level number

---@class QuestData
---@field id number
---@field name string
---@field list_name string alternative name seen in the sorting screen (often the same name, but not always)
---@field members boolean
---@field category number
---@field difficulty number
---@field points_reward number how many points received as an award for completing the quest
---@field points_required number how many quest points are required to start
---@field progress_start_bit number starting step number of quest
---@field progress_end_bit number final step number of quest
---@field progress_varbit number vb/varp for tracking progress (the :getProgess() function checks this for you)
---@field required_quests QuestData[] Returns a table of QuestData objects for the Quests that are required to start this quest
---@field required_skills SkillData[] Returns a table of SkillData objects providing the skill ID <> level required to start the quest
---@field getProgress function Returns the progress of the quest as a number
---@field isStarted function Returns true if the quest is started
---@field isComplete function Returns true if the quest is complete
---@field getVarbits function Returns a table of IDs, represting the varbit IDs linked to this Quest indirectly

---@class ItemData
---@field id number
---@field name string
---@field tradeable boolean
---@field category number Item Category ID, see some example IDs below
---@field ge_limit number Item limit for buying in GE
---@field high_alch number High alch value
---@field low_alch number Low alch value
---@field value number Item value
---@field stackable boolean if item is stackable or not
---@field bankable boolean if item is bankable or not
---@field alchable boolean if item is alchable or not
---@field noted boolean if the item is the noted version or not
---@field HasParam fun(self: ItemData, param: number|string): boolean @ Checks if item has a parameter by ID or name
---@field GetParam fun(self: ItemData, param: number): string|number @ Gets raw parameter value by ID
---@field GetParamInt fun(self: ItemData, param: number): number @ Gets integer parameter value by ID
---@field GetParamString fun(self: ItemData, param: number): string @ Gets string parameter value by ID
---@field GetAllParams fun(self: ItemData): table<number, string|number> @ Gets table of all parameters

---@class AchievementData
---@field id number
---@field name string
---@field description string
---@field members boolean
---@field category number
---@field sub_category number
---@field getProgress function Returns the progress of the Achievement as a number
---@field isStarted function Returns true if the Achievement is started
---@field isCompleted function Returns true if the Achievement is complete

---@class StructData
---@field id number
---@field params table<string, string|number>
---@field isCompleted function Returns true if the Achievement is complete

---@class DBRowData
---@field id number
---@field tableId number
---@field GetInt function Returns the first int value at column index, or default (0)
---@field GetString function Returns the first string value at column index, or default ("")
---@field GetIntArray function Returns all int values at column index as a table
---@field GetStringArray function Returns all string values at column index as a table
---@field GetColumnIds function Returns all column indices that have data

---@class LootOptions
---@field allowStackablesAlreadyHeld boolean Loot stackables already in inventory (default: false)
---@field allowCoins boolean Loot coins even if not in ids (default: false)
---@field coinMinAmount number Minimum coin stack size (default: 300)
---@field sleepOffset number Global sleep offset in ms (default: 500)
---@field maxItemsToLoot number Max items to loot, 0=unlimited (default: 0)
---@field reserve number Keep this many inventory slots free (default: 0)
---@field useLootAll boolean Allow loot-all optimization (default: true)
---@field lootAmmoSlot boolean Auto-loot items matching equipped ammo slot (default: false)
---@field useKeybindToOpen boolean Use keybind to attempt to open loot window (default: false)
---@field keybindVK number Virtual key code for keybind (e.g., 0x24 for Delete)
---@field lootAllWhenFull boolean Use loot-all when inventory full with stackables (default: false)
---@field debug boolean Extra debug logging (default: false)

---@class StarPathLocation
---@field name string
---@field category string city|guild|skilling|boss|cave|dungeon|altar|other
---@field x number
---@field y number
---@field z number
---@field available boolean
---@field aliases string[]

---@class StarPathRoute
---@field found boolean
---@field goal FFPOINT
---@field points FFPOINT[]
---@field actions table
---@field cost number
---@field report string

---@class StarPathResult
---@field found boolean
---@field direct boolean
---@field used_classic_link boolean
---@field cost number
---@field report string
---@field map_link_index number
---@field map_link_object number
---@field link_path_index number
---@field map_link_destination_unknown boolean
---@field map_link_fallback boolean
---@field path FFPOINT[]

---@class StarPath
---@field Plan fun(self: StarPath, start: FFPOINT, goal: FFPOINT, allow_map_links: boolean|nil): StarPathResult
---@field Find fun(self: StarPath, goal: FFPOINT, allow_map_links: boolean|nil): StarPathResult
---@field CanReach fun(self: StarPath, goal: FFPOINT, allow_map_links: boolean|nil, tolerance: integer|nil): boolean
---@field Walker fun(self: StarPath, goal: FFPOINT): boolean
---@field WalkToLocation fun(self: StarPath, name: string): boolean
---@field CanReachLocation fun(self: StarPath, name: string): boolean
---@field Locations fun(self: StarPath): StarPathLocation[]
---@field LocationNames fun(self: StarPath): string[]
---@field RouteToLocation fun(self: StarPath, name: string): StarPathRoute
