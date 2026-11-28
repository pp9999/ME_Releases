# Shattered Worlds

Small GUI/helper for the Shattered Worlds match setup interface (`1867`) and
the mutator selection window (`1868`).

## Settings

| Setting | Config key | Values |
| --- | --- | --- |
| Feed me | `FeedMe` | `true` / `false` |
| Equip me | `EquipMe` | `true` / `false` |
| Equipment preset | `Preset` | `0` (Current) to `18` |
| World select | `World` | `0` = worlds 1-5, `1` = 6-10, ... `39` = 196-200 |
| Repeat at checkpoint | `Repeat` | `true` / `false` |

## How it works

- On startup the main window loads `CONFIG` from the Script Manager and
  `configs/ShatteredWorlds.lua.config.json`.
- Whenever the Shattered Worlds interface is open, the script checks the live
  varbits first:
  - `35708` - Feed me ticked
  - `35707` - Equip me ticked
  - `22179` - selected equipment preset (0-18)
- Only settings that differ from the GUI are clicked, so the script does not
  toggle a checkbox that is already correct.
- The world band has no known varbit, so it is selected once whenever the
  interface opens, the dropdown changes, or **Apply now** is pressed. If the
  game has not instantiated that band yet (the live interface only builds the
  bands around the account's progress), the status shows `worlds X-Y not
  available`.
- Settings changed in the GUI are saved back to
  `configs/ShatteredWorlds.lua.config.json` automatically.

## Mutator selection

The mutator window is handled before any `1867` match-setup action. When
`API.Interface_IsOpen(1868, 0, -1)` is true, the script reads the three title
components (`1868:10`, `1868:14`, `1868:18`) and picks the best one:

1. Positive priority:
   `Feeling Pumped > Electric > Zone of Restoration > Charged > Vampyric >
   Power Grows > Laser Lodestones > Blood Money > Explosive`
2. If none of those are offered, neutral/negative priority:
   `Hungry > Leeching > Static > Honourable > Zone of Suffering >
   Zombie Apocalypse > Combustion > Die Together > Volcanic / Rockfall`
3. Never selected:
   `Catastrophe`, `Unstable Rifts`, `Hydra`, `Freezing`, `Protect`

The matching is case-insensitive and tag-stripped, so titles like
`Catastrophe [b 1]` are still caught by the never-list. If all three choices
are on the never-list, the script leaves the window open and shows
`No allowed mutator` in the GUI.

## Start New Game button

The green button at the bottom of the window runs the whole start sequence:

1. Clicks the new-game portal:
   `API.DoAction_Object1(0x39, API.OFF_ACT_GeneralObject_route0, { 107344 }, 50)`
2. Waits for the player's movement/animation to finish (portal travel).
3. Waits for the `1867` match-setup interface to open, then applies the saved
   Feed me / Equip me / preset / world settings. The Start click waits until
   the varbits match and the world band has been selected.
4. Clicks Start:
   `API.DoAction_Interface(0x24, 0xffffffff, 1, 1867, 44, -1, API.OFF_ACT_GeneralInterface_route)`
5. The `1868` mutator window is then handled automatically by the priority
   rules above.
6. After the mutator window closes, the script verifies the player actually
   moved using `API.PlayerCoord()`, `API.PlayerRegion()`, and
   `API.InInstancedArea()`. Only then does the status become `In new area`.
   If the player is still at the old location, it reports
   `Start failed - player did not move` instead.

If a step fails, the status shows the reason and the flow stops so it can be
retried.

## Checkpoint / halfway return

Every 5 worlds the player is moved to a checkpoint. The chat line
`Checkpoint reached. Your active mutators have been reset and your stats
replenished.` triggers an immediate scan. The script then detects the red
`Red Portal` (id `107370`, action `Return to Shattered Worlds`) within 15 tiles
and takes over the transition. Both the chest and the portal always spawn in
the same small checkpoint room:

1. Claims the `Cracked chest` (id `107366`) first:
   `API.DoAction_Object1(0x31, API.OFF_ACT_GeneralObject_route0, { 107366 }, 50)`.
   If the `1186` options dialog opens, it selects component `8`
   (`Yes, open it now and do not ask me again`) with
   `API.DoAction_Interface(0xffffffff, 0xffffffff, 0, 1186, 8, -1, API.OFF_ACT_GeneralInterface_Choose_option)`.
   The dialog text is also checked with `API.Dialog_Option(...)`, so the
   confirmation is not selected blindly.
2. Clicks the red portal with
   `API.DoAction_Object1(0x29, API.OFF_ACT_GeneralObject_route0, { 107370 }, 50)`.
3. While the `1865` prompt is open, alternates:
   - skip: `API.DoAction_Interface(0x24, 0xffffffff, 1, 1865, 119, -1, API.OFF_ACT_GeneralInterface_route)`
   - continue/action:
     `API.DoAction_Interface(0x24, 0xffffffff, 1, 1865, 103, -1, API.OFF_ACT_GeneralInterface_route)`
4. If the checkpoint opens the normal `1867` match setup, it still checks the
   live Feed me (`35708`) and Equip me (`35707`) varbits and toggles them only
   if they differ from the GUI. The equipment preset is **not** touched.
5. If **Repeat** is enabled, the selected world band is re-applied at the
   checkpoint. Otherwise the game's own max-range selection is left alone.
   Start is clicked once Feed/Equip (and the repeated band, when enabled) are
   ready, or after 20 seconds if they cannot be confirmed.
6. Combat and walking stay paused until the chest, portal, and prompt are gone.

The transition times out after 120 seconds instead of leaving the bot stuck.

## Combat / area clearing

- Detects the minigame only when the `1866` HUD is open, confirmed by at least
  two portal-named objects with one `Exit` action or the instanced flag.
- Scans NPCs with `API.ReadAllObjectsArray({1}, {}, {}, 0)` so
  `Starpath_Distance` is populated and unreachable NPCs are dropped.
- Attackable NPCs are named NPCs with `Life > 1`.
- Target distance uses `Starpath_Distance` (actual walkable tiles), falling
  back to `.Distance` only if it is unavailable.
- Keeps the current target while its `Unique_Id` is still `> 0` and its
  `Life > 1`. It does not switch to the highest-level/nearest NPC mid-fight.
  If the reachable NPC scan drops the target, a broad NPC scan (no StarPath
  filter) finds it by `Unique_Id`. Direct targets from VC `2059` are also kept
  until the unique id clears. A live direct/sticky target counts as work for
  the area-clear check, so it cannot trigger a sweep or portal click beneath it.
- If VC `2059` stays on the same nonzero unique id for more than 15 seconds,
  the bot treats it as stuck: it drops the sticky target, excludes that NPC from
  the selection list, and runs the normal under-8 / nearest NPC filters to pick a
  new target.
- The stuck id is not blacklisted forever. After 5 seconds it is flushed and
  becomes eligible again, because the game reuses unique ids for new NPCs. It
  is also flushed whenever `2059` changes and on world/checkpoint resets.
- Distance guard: it first looks at attackable NPCs whose straight-line
  `.Distance` is under 8 tiles. If any exist, it targets the highest
  combat-level NPC among them (nearest on a level tie).
- Otherwise it targets the nearest NPC within 10, then 20, then 30 walkable
  tiles.
- If the nearest NPC is farther than 30 tiles, it tile-walks toward it and
  re-scans.
- Attacks with
  `API.DoAction_NPC__Direct(0x2a, API.OFF_ACT_AttackNPC_route, npc)`.
- If the target is within 11 tiles (straight-line range), the attack is sent
  even while the player is still moving. It no longer waits for movement to
  finish before trying to attack.
- The combat style is left alone: auto-retaliate / Revolution finishes the
  target.
- Uses the `Eat Food` action-bar ability below 60% HP when it is present and
  enabled.
- Before every Eat Food call it checks for real food:
  - Shattered Worlds chicken IDs `40133`-`40139` (Cooked through Puro puro).
  - `Inventory:HasFood()` fallback for player-brought food.
  - If the count is `0`, the ability is **not** used even though the game leaves
    it enabled. The GUI shows `Food: N`.
- Polls chat events with the cursor-based `GatherEvents_chat_read` reader
  (falling back to `GatherEvents_chat_check`).
- If chat reports `portal repair kits` and no `backpack space`, it flags the
  repair-kit collection. The `Eat Food` ability is force-used only when the
  inventory is actually full **and** a repair kit is confirmed on the ground;
  one slot is freed, then force-eating stops and the kit is collected. At full
  HP it does not eat if there is already inventory space. With no food it shows
  `No food to free backpack space` and does not call the ability.
- Scans ground items for `Portal repair kit` (id `50215`) and collects them
  directly with
  `API.DoAction_Loot_w({50215}, 40, API.PlayerCoordfloat(), 40)`.
- These kits do not open the area loot window; they go straight to the
  inventory from the ground click.
- It also scans for ground kits every 2 seconds, so leftovers are collected even
  if the chat message was missed.
- Kits farther than the 40-tile loot range are walked to instead of retrying a
  loot click that cannot reach them.
- It keeps collecting until no repair kits remain on the ground, eating another
  food whenever the inventory fills. It times out after 60 seconds if any kit
  stays unreachable.
- Area-clear/portal walking is paused while repair kits are still pending.
- Enables quick prayers with the quick-pray button while prayer points are
  available.
- GUI shows red `Currency earned` from `VP_FindPSettBit(35835)` and
  `Total stored currency` from `VP_FindPSettBit(35842)`.
- Snapshots equipped item IDs once at script start using
  `Equipment:GetItems()`. It never indexes `ReadEquipment()` by `ESlot`, so the
  `Equipment:GetSlotData` out-of-bounds bug cannot be hit. Every 1.5 seconds it
  compares the current equipped IDs against the snapshot; if an item was
  unequipped and is in the inventory, it re-equips it with
  `Inventory:Equip(id)`. The API resolves the correct Wear/Wield option per
  item; no operation-number override is needed.
- Reads the level target from `1866:27:-1`. This is only the objective type
  (e.g. `Your exit portal is broken...`); it does **not** change to a completion
  flag when the objective is finished.
- Completion is detected from chat:
  - `Objective complete! Proceed to the exit portal to advance.` sets the
    objective-complete flag.
  - `New Objective: ...` clears it for the next level.
- If chat reports `You cannot progress until you have completed your main
  objective.`, the portal click was premature. The bot clears the portal wait,
  resets the sweep map, and forces a fresh map sweep instead of clicking again.
- For the repair target, completion also comes from the portal action/kits:
  - `Continue` / `Enter` means the repaired portal is ready.
  - `Repair` with at least 3 portal repair kits is already achievable, so the
    bot goes straight to the portal.
- The forward portal action is authoritative when the HUD text lags:
  - `Continue` / `Enter` skips the sweep and uses the portal.
  - After a successful `Repair` click, sweeping is suppressed for 15 seconds
    for that same portal, giving the action time to change to `Continue`
    instead of consuming the kits and then re-sweeping.
- Sweeping is the **last resort** for an incomplete goal with no attackable
  NPCs. It builds a walk map from type 99 `CombinedBlocker` records named
  `Walk`. The map is kept for the current world and grows as the player moves
  (the client only emits nearby map tiles).
- The walk map respects each tile's direction mask (`Unique_Id`), so the sweep
  cannot path through wall faces. Reachable tiles near the player are marked
  visited, and the bot walks to the best unvisited tile. Boundary/corner tiles
  (fewer open walkable neighbours) score above interior tiles, then distance
  breaks ties. This covers the outside edges and corners, keeping distant NPCs
  loaded long enough to be killed and drop their repair kits.
- If the locally reachable component is fully covered and the goal is still
  incomplete, a last-resort pass targets Walk tiles outside the local BFS
  component (other rooms that may connect through a route outside the scanned
  area). `DoAction_Tile` decides whether each is actually reachable; rejected
  tiles are marked bad.
- Tile walks use `API.DoAction_Tile(tile, 2)`; the API's own reachability check
  replaces the old manual `StarPathReachable` pre-check.
- The walk map is reset on a HUD world change or checkpoint return. GUI shows
  the live goal and `Sweep remaining` for the unvisited tile count. A sweep that
  makes no progress falls back to the portal logic after 5 seconds, and each
  sweep phase (local reachable, then outer corners) is capped at 3 minutes so a
  bad map record cannot stall the run.
- After the sweep is complete, it walks toward the forward portal
  (`Continue`/`Enter`) or the broken forward portal (`Repair`), because more
  NPCs can still stream in. It never walks to the `Exit` portal and keeps
  scanning on the way.
- Only after reaching the portal area and confirming three scans with no
  attackable NPCs does it mark the area cleared.
- It then scans for the forward portal (`Portal` with action `Continue`,
  `Enter`, or `Repair`, not `Exit`).
- `Repair` is clicked only when the inventory holds at least **3 Portal repair
  kits** in total (the repair-kit stack amount). With fewer it shows
  `Need portal repair kits (x/3)` and keeps collecting instead of clicking.
- After the portal changes back to `Continue`/`Enter`, it is clicked again to
  move on.
- Portal clicks use
  `API.DoAction_Object1(0x29, API.OFF_ACT_GeneralObject_route0, { id }, 25)`.
- A HUD `World X` change resets the combat state for the next area.
- If the forward portal is not loaded yet, the status stays
  `Area cleared - waiting for forward portal` and retries.

## Interface actions used

- Goal status: read text from `1866, 27, -1`
- Portal: `DoAction_Object1(0x39, route0, {107344}, 50)`
- Checkpoint chest: `DoAction_Object1(0x31, route0, {107366}, 50)`
- Checkpoint chest confirm: `1186, 8` with op `0xffffffff/Choose_option`
- Checkpoint portal: `DoAction_Object1(0x29, route0, {107370}, 50)`
- Checkpoint skip: `1865, 119` with op `0x24`
- Checkpoint continue: `1865, 103` with op `0x24`
- Start: `1867, 44` with op `0x24`
- Feed me: `1867, 59` with op `0x2e`
- Equip me: `1867, 57` with op `0x2e`
- Preset: `1867, 31, <preset>`
- World band: `1867, 5, 2 + band * 5`
- Mutator slot 1: `1868, 5` with op `0x2e`
- Mutator slot 2: `1868, 1` with op `0x2e`
- Mutator slot 3: `1868, 0` with op `0x2e`
