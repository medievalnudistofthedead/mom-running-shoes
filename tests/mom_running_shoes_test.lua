-- MOM_RUNNING_SHOES: the unlock, the gift and the run.
--
--   luajit mods/MOM_RUNNING_SHOES/tests/mom_running_shoes_test.lua
--     ROM-free (CI): the speed hook, the rival unlock and the offer gate,
--     against the committed fixture dataset.
--   POKEPORT_DATA_DIR=<save dir>/crystal/data/generated \
--     luajit mods/MOM_RUNNING_SHOES/tests/mom_running_shoes_test.lua
--     ...and Mom herself, talked to through the cartridge's own MomScript
--     (gold/ and silver/ caches work the same way).
package.path = "./?.lua;./?/init.lua;" .. package.path

local T = require("tests.modkit")
local Runtime = require("src.mods.Runtime")
local GameVersion = require("src.core.GameVersion")
local Commands = require("src.script.Commands")

-- the game the dataset is (<root>/<game>/data/generated); the fixture set
-- stands in for Crystal when no cache is given
local dir = os.getenv("POKEPORT_DATA_DIR") or ""
local version = dir:gsub("\\", "/"):match("([%w_]+)/data/generated/?$")
GameVersion.set((version and version ~= "Gen2Recomped") and version or "crystal")

local Data = require("src.core.Data")
local real = dir ~= "" and pcall(Data.load, Data)
if not real then Data = T.fixtures.fresh() end
-- the cartridge's scripts are the base contribution the override composes
-- on top of, so they attach before the mod loads (as they do at boot)
if real then
  require("src.render.Font").load(Data)
  require("data.scripts.init")
end

local run = T.sdk.loadMod("mods/MOM_RUNNING_SHOES", { data = Data })
T.eq(#run.errors, 0, "loads clean (" .. tostring(run.errors[1]) .. ")")
T.check(Commands.resolve(Data, "mom_running_shoes:check_offer") ~= nil,
  "the offer gate verb merged")
T.check(Commands.resolve(Data, "mom_running_shoes:vanilla") ~= nil,
  "the vanilla fall-through verb merged")

local GIVEN = "MOD_MOM_RUNNING_SHOES_GIVEN"
local RIVAL_FOUGHT = "MOD_MOM_RUNNING_SHOES_RIVAL_FOUGHT"

-- ------- the run

local function input(bHeld)
  return { isDown = function(_, button) return bHeld and button == "b" end }
end

local function pace(save, opts)
  opts = opts or {}
  return Runtime.call("movement.speed", function(f) return f end, 16, {
    onBike = opts.onBike or false,
    surfing = opts.surfing or false,
    input = input(opts.b ~= false),
    save = save,
  })
end

local shod = { flags = { [GIVEN] = true } }
T.eq(pace({ flags = {} }), 16, "no shoes: holding B still walks")
T.eq(pace(shod, { b = false }), 16, "shoes, B released: walks")
T.eq(pace(shod), 8, "shoes, B held: runs at the bicycle's pace")
T.eq(pace(shod, { onBike = true }), 16, "on the bicycle the shoes stay out of it")
T.eq(pace(shod, { surfing = true }), 16, "surfing: no running on the water")

local current = GameVersion.get()
GameVersion.set("polishedcrystal")
T.eq(pace(shod), 16, "a game outside Gold/Silver/Crystal is left alone")
GameVersion.set(current)

-- ------- the unlock

local function offered(save)
  local fn = Commands.resolve(Data, "mom_running_shoes:check_offer")
  local ctx = { save = save }
  fn(ctx)
  return ctx.lastCheck == true
end

local function fight(save, oppClass, result)
  Runtime.emit("battle.ended", {
    battle = { oppClass = oppClass, game = { save = save } },
    result = result,
  })
end

do
  local save = { flags = {} }
  T.check(not offered(save), "a new game has nothing to offer")
  fight(save, "OPP_YOUNGSTER", "win")
  T.check(not offered(save), "any other trainer does not unlock the shoes")
  fight(save, "OPP_RIVAL1", "lose")
  T.check(save.flags[RIVAL_FOUGHT] == true, "the rival battle is remembered")
  T.check(offered(save), "losing to the rival still unlocks them")
  save.flags[GIVEN] = true
  T.check(not offered(save), "once given, never offered again")
end

do
  local save = { flags = {} }
  fight(save, "OPP_RIVAL1", "win")
  T.check(offered(save), "beating the rival unlocks them")
end

do
  local save = { flags = { EVENT_G2_0031 = true } }
  T.check(offered(save), "a save already past the Mystery Egg is not locked out")
end

-- ------- the legs keep up with the feet

do
  local Player = require("src.world.Player")

  -- One overworld frame in the engine's own order: world.tick, then
  -- handleInput (which may start a step -- here, straight down), then
  -- Player:update.  `frames` and `running` are what applyPace would decide.
  local function frame(p, step)
    Runtime.emit("world.tick", { overworld = { player = p } })
    if step and not p.moving then
      p.targetX, p.targetY = p.cellX, p.cellY + 1
      p.moving, p.progress = true, 0
      p.stepFramesCur, p.running = step.frames, step.running
      step.started = (step.started or 0) + 1
    end
    p:update()
  end

  -- walk `tiles` tiles back to back; returns the clock at the moment each
  -- tile starts, the walk phases seen during each, and the clock once the
  -- last tile has been credited (the tick after it lands)
  local function walk(tiles, step)
    local p = Player.new(Data, 5, 5, "down")
    p.stepFrames, p.animClock = 16, 0
    local starts, phases = {}, {}
    for n = 1, 400 do
      local before = step.started or 0
      if before >= tiles and not p.moving then break end
      -- `skip`: every Nth frame returns before the event (a transition)
      if not (step.skip and n % step.skip == 0) then
        Runtime.emit("world.tick", { overworld = { player = p } })
      end
      if not p.moving and before < tiles then
        starts[#starts + 1] = p.animClock
        phases[#phases + 1] = {}
        p.targetX, p.targetY = p.cellX, p.cellY + 1
        p.moving, p.progress = true, 0
        p.stepFramesCur, p.running = step.frames, step.running
        step.started = before + 1
      end
      p:update()
      local seen = phases[#phases]
      if seen then seen[p:walkPhase()] = true end
    end
    Runtime.emit("world.tick", { overworld = { player = p } })
    return starts, phases, p.animClock, p
  end

  local starts, phases, final = walk(4, { frames = 8, running = true })
  T.eq(final, 64, "four running tiles are four whole leg cycles (16 ticks each)")
  for i = 2, #starts do
    T.eq(starts[i] - starts[i - 1], 16,
      ("running tile %d is 16 ticks, the same as a walking tile"):format(i - 1))
  end
  for i, seen in ipairs(phases) do
    T.check(seen[0] and seen[1],
      ("running tile %d shows the stride frame and the standing frame"):format(i))
  end
  local flips = {}
  for i, clock in ipairs(starts) do flips[i] = math.floor(clock / 16) % 2 end
  T.check(flips[1] ~= flips[2] and flips[2] ~= flips[3] and flips[3] ~= flips[4],
    "the leading leg alternates every running tile, as it does walking")

  local _, _, caught = walk(4, { frames = 8, running = true, skip = 3 })
  T.eq(caught, 64, "frames that skip the event are caught up on the next one")

  local _, _, walked = walk(4, { frames = 16, running = false })
  T.eq(walked, 64, "walking is untouched: 16 ticks a tile")
  local _, _, biked = walk(4, { frames = 8, running = false })
  T.eq(biked, 32, "the bicycle keeps its fixed pedalling rate")

  -- standing after a run: the last step's `running` lingers, but nothing moves
  local _, _, stood, p = walk(1, { frames = 8, running = true })
  for _ = 1, 30 do frame(p, nil) end
  T.eq(p.animClock, stood, "standing still after a run adds nothing")

  local version = GameVersion.get()
  GameVersion.set("polishedcrystal")
  local _, _, other = walk(4, { frames = 8, running = true })
  T.eq(other, 32, "a game outside Gold/Silver/Crystal is left alone")
  GameVersion.set(version)
end

-- ------- running through the grass

do
  local Encounter = require("src.world.Encounter")
  local Game = require("src.core.Game")
  local savedOverworld, savedSave = Game.overworld, Game.save
  local player = { running = false }
  Game.overworld = { player = player }
  Game.save = { flags = { [GIVEN] = true } }

  local function setBoost(value)
    run.loader.modOptions = run.loader.modOptions or {}
    run.loader.modOptions.MOM_RUNNING_SHOES = { runEncounters = value }
  end

  -- one step on a GSC grass route (rate 25 of 256), with the byte the
  -- cartridge rolls fixed at `byte`; the slot roll after it is always 0
  local GRASS = { grass = { rate = 25, slots = { { species = "PIDGEY", level = 2 } } } }
  local function step(byte, opts)
    opts = opts or {}
    local draws = 0
    local rng = function()
      draws = draws + 1
      return draws == 1 and byte or 0
    end
    local ctx = { terrain = opts.terrain or "grass", rng = rng,
                  rateMod = opts.rateMod, rateOverride = opts.rateOverride }
    return Runtime.call("encounter.roll", function(encDef, c)
      return Encounter.roll(encDef, c.rng, c.rateMod, c.rateOverride)
    end, opts.def or GRASS, ctx) ~= nil
  end

  -- the default, with no stored option: +25%, so 25 -> 31
  setBoost(nil)
  player.running = false
  T.check(not step(25), "walking: the map's own 25/256")
  T.check(step(24), "walking: a roll under 25 still finds one")
  player.running = true
  T.check(step(30), "running (+25% default): 30 is now under the rate")
  T.check(not step(31), "running: 31/256, not more")

  setBoost(50)
  T.check(step(36) and not step(37), "+50%: 25 -> 37")
  setBoost(100)
  T.check(step(49) and not step(50), "+100%: 25 -> 50")
  setBoost(0)
  T.check(not step(25), "0: the option turns it off")
  setBoost(-40)
  T.check(not step(25), "a negative value reads as off")
  setBoost(999)
  T.check(step(74) and not step(75), "a value past 200 is held at 200 (x3)")
  setBoost("35")
  T.check(step(32) and not step(33), "a stored string still reads as a number")
  setBoost(25)

  T.check(not step(25, { terrain = "water" }), "surfing: the water is left alone")
  Game.save = { flags = {} }
  T.check(not step(25), "no shoes, no boost (even if something else ran)")
  Game.save = { flags = { [GIVEN] = true } }

  -- it multiplies whatever ratio is already there rather than replacing it
  T.check(step(61, { rateMod = { 2, 1 } }) and not step(62, { rateMod = { 2, 1 } }),
    "an existing x2 modifier and +25% give 25 -> 62 (x2.5)")
  -- ...and the Pokemon March / Cleanse Tag override is what gets scaled
  T.check(step(61, { rateOverride = 50 }) and not step(62, { rateOverride = 50 }),
    "the March's 50 becomes 62")
  -- ...and the roll's own cap still holds
  T.check(step(255, { def = { grass = { rate = 250, slots = GRASS.grass.slots } } }),
    "a rate pushed past 256 is clamped, not wrapped")

  current = GameVersion.get()
  GameVersion.set("polishedcrystal")
  T.check(not step(25), "a game outside Gold/Silver/Crystal is left alone")
  GameVersion.set(current)

  Game.overworld, Game.save = savedOverworld, savedSave
end

-- ------- Mom, through the cartridge's own MomScript

local MapScripts = require("src.script.MapScripts")
local ScriptRunner = require("src.script.ScriptRunner")
local HOUSE = "PLAYERS_HOUSE1_F"
local MOM = {
  "TEXT_PLAYERS_HOUSE1_F_OBJ_001", "TEXT_PLAYERS_HOUSE1_F_OBJ_002",
  "TEXT_PLAYERS_HOUSE1_F_OBJ_003", "TEXT_PLAYERS_HOUSE1_F_OBJ_004",
}

if not (real and MapScripts.baseTalk(HOUSE, MOM[1])) then
  print("skip: Mom talk-through (point POKEPORT_DATA_DIR at a gold/, silver/ "
        .. "or crystal/ data/generated cache to run it)")
else
  for _, textConst in ipairs(MOM) do
    T.check(type(MapScripts.baseTalk(HOUSE, textConst)) == "table",
      textConst .. ": the cartridge's MomScript is behind the override")
  end

  local function newGame(flags)
    local game = { data = Data, save = {
      flags = flags or {}, inventory = {}, modData = {}, money = 3000,
      player = { name = "GOLD", rival = "SILVER" },
    } }
    local stack = { states = {} }
    function stack:push(state) self.states[#self.states + 1] = state end
    function stack:pop() return table.remove(self.states) end
    function stack:top() return self.states[#self.states] end
    game.stack = stack
    game.shown = {}
    return game
  end

  -- answer whatever box is on top: text boxes close, menus and YES/NO boxes
  -- take their first option
  local function settle(game)
    local top = table.remove(game.stack.states)
    if not top then return false end
    if top.pages then
      -- every line of every page, so a word on the third line still counts
      local lines = {}
      for _, page in ipairs(top.pages) do
        for _, line in ipairs(page) do lines[#lines + 1] = tostring(line) end
      end
      game.shown[#game.shown + 1] = table.concat(lines, " ")
    end
    if top.items then
      local item = top.items[1]
      if item and item.onSelect then item.onSelect() end
    elseif top.onChoose then
      top.onChoose(true)
    elseif top.onDone then
      top.onDone()
    end
    return true
  end

  local function talk(game, textConst)
    local rows = MapScripts.talkScript(HOUSE, textConst)
    local ow = { map = { id = HOUSE, def = { label = Data.maps[HOUSE].label } } }
    local runner = ScriptRunner.new(game, ow)
    local ok, err = pcall(function()
      runner:run(rows, { mapId = HOUSE, npc = { def = { text = textConst }, facePlayer = function() end },
                         source = MapScripts.talkSource(HOUSE, textConst) })
      for _ = 1, 400 do
        if not runner:isRunning() then break end
        if not settle(game) then runner:update() end
      end
    end)
    T.check(ok, textConst .. ": the conversation runs (" .. tostring(err) .. ")")
    T.check(not runner:isRunning(), textConst .. ": the conversation completes")
  end

  local function mentionsShoes(game)
    for _, line in ipairs(game.shown) do
      if tostring(line):find("RUNNING", 1, true) then return true end
    end
    return false
  end

  -- before the rival: every Mom is just Mom
  for _, textConst in ipairs(MOM) do
    local game = newGame({ EVENT_G2_0026 = true })
    talk(game, textConst)
    T.check(not game.save.flags[GIVEN], textConst .. ": no shoes before the rival")
    T.check(not mentionsShoes(game), textConst .. ": no shoe talk before the rival")
    T.check(#game.shown > 0, textConst .. ": her vanilla line still plays")
  end

  -- after the rival: every Mom hands them over, then goes back to being Mom
  for _, textConst in ipairs(MOM) do
    local game = newGame({ EVENT_G2_0026 = true, [RIVAL_FOUGHT] = true })
    talk(game, textConst)
    T.check(game.save.flags[GIVEN] == true, textConst .. ": the shoes are given")
    T.check(mentionsShoes(game), textConst .. ": she says what they are")

    game.shown = {}
    talk(game, textConst)
    T.check(not mentionsShoes(game), textConst .. ": the second talk is vanilla")
    T.check(#game.shown > 0, textConst .. ": ...and her vanilla line plays")
  end
end

run.release()
T.finish("MOM_RUNNING_SHOES")
