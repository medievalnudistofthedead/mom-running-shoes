# Modding findings: Gen2Recomped, Gold/Silver/Crystal

Notes from building this mod: how the engine's mod API behaves in practice,
the traps I hit, and the workarounds. Useful for anyone writing a Gen 2 mod.

All paths and line numbers refer to the Gen2Recomped engine at commit
`42aa3b81` (engine 0.7.6, mod API 2). They will drift as the engine changes;
search for the named function if a line number no longer matches.

## Contents

1. [Engine bugs and traps](#1-engine-bugs-and-traps)
2. [Talking to NPCs in Gen 2](#2-talking-to-npcs-in-gen-2)
3. [Story flags](#3-story-flags)
4. [Battles](#4-battles)
5. [Movement speed and running](#5-movement-speed-and-running)
6. [Wild encounter rate](#6-wild-encounter-rate)
7. [The walk animation](#7-the-walk-animation)
8. [Mod options](#8-mod-options)
9. [Testing a mod headlessly](#9-testing-a-mod-headlessly)
10. [Tooling: modkit, packaging, releases](#10-tooling-modkit-packaging-releases)

---

## 1. Engine bugs and traps

### Map script overrides must use the normalized map ID

`mod.content.map_scripts:register(mapId, ...)` stores the contribution under
the ID exactly as you write it. But every lookup (`MapScripts.get`,
`talkScript`, `baseTalk`) first passes the ID through `normalizeMapId`
(`src/script/MapScripts.lua:25`). That function rewrites a trailing `1_F` to
`_1F`, among other things.

So the player's house, which `maps.lua` calls `PLAYERS_HOUSE1_F`, is looked
up as `PLAYERS_HOUSE_1F`. A talk override registered under the `maps.lua`
spelling **loads without any error and is never used**. The vanilla script
just keeps running.

**Workaround:** register under the normalized spelling (`PLAYERS_HOUSE_1F`).
`normalizeMapId` is local to the module, so apply its two rules by hand: a
trailing `<digits>_F` or `<digits>_B` loses its underscore (`1_F` → `1F`),
then an underscore goes in front of any run of digits that follows a letter
other than `B` (`HOUSE1F` → `HOUSE_1F`). Checked against the real function:

| `maps.lua` ID | Looked up as |
|---|---|
| `PLAYERS_HOUSE1_F` | `PLAYERS_HOUSE_1F` |
| `SPROUT_TOWER2_F` | `SPROUT_TOWER_2F` |
| `ROUTE29` | `ROUTE_29` |
| `ROUTE29_ROUTE46_GATE` | `ROUTE_29_ROUTE_46_GATE` |
| `UNION_CAVE_B1F` | `UNION_CAVE_B1F` (unchanged) |
| `CHERRYGROVE_CITY` | `CHERRYGROVE_CITY` (unchanged) |

To check any ID yourself from a headless script, reach the local function
through the module:

```lua
local MapScripts = require("src.script.MapScripts")
local normalize
for i = 1, 20 do
  local name, value = debug.getupvalue(MapScripts.get, i)
  if not name then break end
  if name == "normalizeMapId" then normalize = value end
end
print(normalize("PLAYERS_HOUSE1_F"))  --> PLAYERS_HOUSE_1F
```

A test that checks `MapScripts.talkScript` returns *your* rows also catches a
wrong spelling immediately.

**Proper fix (engine):** normalize the ID inside the `map_scripts` registry's
register/patch path, so both spellings work.

### Wrapping `encounter.roll` changes Gen 4/5 behaviour

`OverworldState:rollEncounter` has two paths
(`src/world/OverworldController.lua:13297`). With no hook registered, it calls
`Encounter.roll` with a per-generation slot picker (Gen 4 lead abilities,
Gen 5 swarms). Once **any** mod wraps `encounter.roll` or `encounter.species`,
it goes through `rollVanilla` (`:13265`), which does not pass that picker.

For Gen 1–3 the two paths are identical. For Platinum, HG/SS and B/W, merely
registering the hook drops those lead-ability and swarm rules. A mod that
wraps `encounter.roll` should stay out of Gen 4/5 (this one returns early
outside Gold/Silver/Crystal), or the engine should pass the picker through
`ctx`.

### `.gitignore` hides new mods

The engine's `.gitignore` ignores `/mods/*`. Only mods listed with a
`!/mods/<ID>/` line are tracked (DRAMATIC_SHAPE, EMERALD_3DS_VOXEL, NUZLOCKE).
A new mod folder doesn't show up in `git status` at all. Mods that ship with
releases are also listed in `scripts/bundled_mods.txt`.

This repo lives inside `mods/MOM_RUNNING_SHOES/` as its own git repository,
which the parent's ignore rule happens to make painless.

---

## 2. Talking to NPCs in Gen 2

- Gen 2 NPC conversations are the cartridge's own scripts, compiled by the
  script VM (`src/script/Gen2ScriptVM.lua`) into rows and attached as the
  **base** contribution for each map at boot (`data/scripts/init.lua`).
- They are keyed by the object's text constant, which for Gen 2 is
  `TEXT_<MAP>_OBJ_<NNN>` (one-based object index). Mom is objects 1–4 on
  `PLAYERS_HOUSE1_F`: one per time of day. Object 5 is the neighbour.
  pokegold and pokecrystal lay this floor out the same way.
- Talk dispatch is **single winner**: your override replaces the base script
  entirely, it doesn't run alongside it.
- To fall back to the original conversation, fetch it with
  `MapScripts.baseTalk(mapId, textConst)` (`MapScripts.lua:317`). For Gen 2 it
  returns a **row table**, not a function (the Gen 1 hand-ported scripts can
  be functions, which is what `example_lost_parcel` handles).
- Run those rows from inside your own command with
  `ctx.runner:exec(rows, ctx)` (`src/script/ScriptRunner.lua:177`). It runs
  them inside the current conversation's coroutine, with their own labels,
  and returns when they finish. The engine uses the same call itself
  (`src/script/Gen3Commands.lua:2204`).
- A command row passes its extra values as arguments:
  `{ "my_mod:vanilla", textConst }` calls `fn(ctx, textConst)`.
- Generic commands that work fine in Gen 2: `show_text` (a literal string,
  with `{PLAYER}`), `set_flag`, `check_flag`, `jump_if_true` /
  `jump_if_false`, `jump "end"`, `label`, and `play_sound` (the key-item jingle
  is `Get_Key_Item`).

## 3. Story flags

- Gen 2 event flags are stored as `EVENT_G2_%04d` (`src/script/Gen2Flags.lua`),
  numbered by the cartridge's own event index. `Gen2Flags.EVENT_FLAG_NAMES`
  maps indices to pokegold names.
- I checked the early indices against Crystal's compiled scripts: Crystal's
  Cherrygrove rival scene checks events 28 and 29, which the table names
  `EVENT_GOT_TOTODILE_FROM_ELM` and `EVENT_GOT_CHIKORITA_FROM_ELM`; Mom's own
  script branches on 31, `EVENT_GAVE_MYSTERY_EGG_TO_ELM`. So at least those
  match across Gold/Silver and Crystal.
- **Object visibility flags are not progress flags.** `EVENT_RIVAL_CHERRYGROVE_CITY`
  (`EVENT_G2_1726`) only says whether the rival's sprite is hidden. It's set
  on a brand-new game (the rival starts hidden), cleared when he walks in,
  and set again when he leaves. It can't tell "before the battle" from
  "after".
- Give your own flags a `MOD_` prefix (the example mods do this). They live in
  `save.flags` and save with the game.

## 4. Battles

- `battle.ended` is emitted for every battle (`src/battle/BattleState.lua:11234`),
  plus a second emit for a skipped loss (`:3724`, with `skipped = true`).
- The payload is `{ battle, result }`. For a trainer battle,
  `battle.oppClass` is the trainer class (`"OPP_RIVAL1"` for the Gen 2 rival's
  first fights) and `battle.partyIndex` is which party. `battle.game.save` is
  the save.
- In Crystal the story continues after losing the Cherrygrove rival battle,
  so if you key something on that battle, accept `"lose"` too.

## 5. Movement speed and running

- Gold, Silver and Crystal have no running at all. The engine's own run check
  (`OverworldState:runFrames`) refuses every Gen 2 game except Prism
  (`OverworldController.lua:6533`), and `Player.new` only reads a run speed
  for games whose version record sets `hasRunning`.
- The `movement.speed` hook (`src/world/Player.lua:547`) is the supported way
  in: `mod.hooks:wrap("movement.speed", function(next, frames, ctx) ... end)`.
  `frames` is the step's length (16 walking, 8 on the bike), and `ctx` has
  `onBike`, `surfing`, `player`, `input` (`ctx.input:isDown("b")`) and `save`.
- Return fewer frames to go faster. 8 is the bike's pace and Prism's run.
- After the hook, `Player:applyPace` marks any on-foot step shorter than a
  walk as `player.running = true` (`Player.lua:566`), so the rest of the
  engine treats a mod's speed-up as a real run.
- `mod.gameVersion` is the game the launcher booted (`"crystal"`, `"gold"`,
  …; `src/mods/Loader.lua:877`), available while the mod loads. Returning
  early when it's unsupported keeps every hook out of other games.
  Polished Crystal and Prism are also generation 2, so `"generations": [2]`
  in the manifest isn't enough on its own.

## 6. Wild encounter rate

- Gen 1/2 roll a byte (0–255) each step and start an encounter if it's below
  the map's rate. In Crystal's data, almost every grass route is 25
  (about 9.8% per step); caves are mostly 10 or 15; a few maps are 5.
- The `encounter.roll` hook gets a `ctx` whose `rateMod` and `rateOverride`
  feed straight into the roll (`rollVanilla`, `OverworldController.lua:13265`).
  `Encounter.rollTable` computes `floor(rate × rateMod[1] / rateMod[2])` and
  caps it at the roll's maximum (`src/world/Encounter.lua:79`). Setting
  `ctx.rateMod` is a clean way to scale the chance without re-rolling.
  Multiply any `rateMod` already there rather than replacing it.
- `ctx.rateOverride` already holds the Pokémon March (rate × 2), Pokémon
  Lullaby (÷ 2) and Cleanse Tag (÷ 2) results
  (`src/world/Gen2EncounterRules.lua`), so scaling `rateMod` stacks with them.
- `ctx.terrain` is `"water"` when surfing. Gen 2 caves use the same land
  table as grass.
- The Bug-Catching Contest rolls its own encounters (`src/world/BugContest.lua:193`)
  and doesn't go through this hook.
- See section 1 before wrapping this hook for Gen 4/5.

## 7. The walk animation

- Leg poses come from `player.animClock`, which `Player:update` advances by 1
  per frame while a step is in progress (`Player.lua:825`). The stride pose
  shows in the middle of each 16-tick cycle (`walkPhase`, `:875`), and the
  leading leg alternates every 16 ticks (`:977`).
- A walking step is 16 frames, so one leg per tile. The engine deliberately
  keeps this clock at 1 per frame for the bike (a fixed pedalling rate), so
  an 8-frame **running** step only plays half a leg: the body moves at
  running speed while the legs move at walking pace.
- Gen 2 has no running sprite sheet (`runSprite` exists for Hoenn and
  Sinnoh), so a run reuses the walking frames. Only the timing needs fixing.
- **Fix used here:** listen to `world.tick` and add extra ticks to
  `animClock` during running steps, scaled by `stepFrames / stepFramesCur`.
- **Frame order matters.** In `OverworldState:update`, `world.tick` fires
  (`:3918`) *before* input starts a step (`:4343`) and before
  `Player:update` (`:4426`). So a tick sees the update from the previous
  frame. On the frame after a step lands, `moving` is already false but
  `stepLanded` is still true. Checking only `moving` misses that frame and
  gives each running tile 15 ticks instead of 16, so the legs slowly drift out
  of step with the tiles.
- **Make it robust by counting the engine's clock, not events:** remember the
  clock you last saw, and pay the bonus on however much the engine advanced it
  since. A frame that skips the event (a map transition returns early) is
  caught up on the next one, and an event with no update in between pays
  nothing twice.

## 8. Mod options

- `mod.options:define({ ... })` adds rows under OPTIONS → MODS → your mod.
  Row types: `toggle`, `choice`, `number`, `text`, `action`
  (`src/mods/ManagerState.lua`).
- A `number` row (`ManagerState.lua:1080`) takes `default`, `min`, `max` and
  `step`. Left/right changes it by `step`; A opens a quantity box for typing
  a value. The quantity box starts at 1, so 0 is only reachable by stepping
  down. The menu shows the bare number (no unit), so put the unit in the
  row's `description`.
- `mod.options:get(key)` returns the stored value or the row's `default`.
  Options are global (the game's options file), not per save. Clamp and
  `tonumber` what you read; the stored value can be anything.

## 9. Testing a mod headlessly

- `tests/modkit` (in the engine) gives you `T.sdk.loadMod(dir, { data = Data })`,
  `T.eq`, `T.check`, `T.finish`, and `T.fixtures.fresh()` (a small ROM-free
  dataset). The engine's T4 test tier runs every `mods/<ID>/tests/` suite
  automatically.
- Point `Data:load()` at a real game cache with
  `POKEPORT_DATA_DIR=<save dir>/<game>/data/generated`. On Linux the desktop
  save dir is `~/.local/share/love/Gen2Recomp/`.
- Call `GameVersion.set(...)` **before** loading data, and require
  `data.scripts.init` **before** `loadMod`. The cartridge's scripts are the
  base your override composes on, and they must already be attached.
- Hooks and events registered by the mod are reachable from tests through
  `Runtime.call("<hook>", vanilla, ...)` and `Runtime.emit("<event>", payload)`.
- To drive a conversation, run its rows on a `ScriptRunner` with a fake game
  whose `stack` records pushed states, and close each text box or menu from
  outside the coroutine (see this mod's test or `example_lost_parcel`'s). A
  text box keeps every line in `pages`, so check all of them, not only the
  first. A fake NPC needs a `facePlayer` method, since Gen 2 scripts start
  with `face_player`.
- For the animation, a real `Player.new(Data, x, y, facing)` works headlessly.
  Drive it in the engine's frame order: emit `world.tick`, start the step,
  then `player:update()`.

## 10. Tooling: modkit, packaging, releases

- `python3 tools/modkit.py scaffold <ID> --profile content` creates the mod
  (plus an empty `assets/` folder you can delete).
- `modkit validate <dir> --base imported` loads the mod against an imported
  **Red** cache in the engine's `data/generated/`. For another game, set
  `POKEPORT_DATA_DIR=<save dir>/<game>/data/generated POKEPORT_VERSION=<game>`.
- `modkit lint` rejects (MK301) any file that even mentions the generated
  data folders, including test files and docs. List those files in
  `.modkitignore`, which takes **exact file paths**, one per line, not
  folders. Listed files are also left out of `pack`.
- `modkit pack <dir>` writes `<ID>-<version>.modpkg`: a plain zip with
  `manifest.json` at the top.
- **Launcher auto-update:** put `"github": "owner/repo"` in `manifest.json`.
  The launcher reads that repo's GitHub releases and installs the first zip
  asset named `<ID>-<version>.zip` (falling back to any `<ID>*.zip`, then any
  zip; `src/mods/ModUpdate.lua`). A packed `.modpkg` renamed to `.zip` is
  accepted: the installer finds `manifest.json` at the top or inside a single
  folder (`LauncherMods.locateRoot`, `src/mods/LauncherMods.lua:301`).
