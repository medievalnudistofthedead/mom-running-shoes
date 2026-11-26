-- MOM_RUNNING_SHOES: Mom hands over a pair of RUNNING SHOES in Gold, Silver
-- and Crystal, which never had any.
--
-- The first rival battle (OPP_RIVAL1, Cherrygrove City) unlocks it; the next
-- time the player talks to Mom she gives them over, no question asked.  From
-- then on, holding B on foot walks at the bicycle's pace -- 8 frames a tile,
-- the same figure Prism's own run uses.
--
-- Running also raises the wild encounter rate on land (RUN ENCOUNTERS in the
-- mod options, +25% by default).
--
-- No engine file is touched:
--   * Mom's four objects (one per time of day) get a talk override that falls
--     back to the cartridge's own MomScript on every branch it does not own;
--   * `battle.ended` notices the rival;
--   * `movement.speed` makes the shoes do something;
--   * `world.tick` speeds the leg cadence up to match a run;
--   * `encounter.roll` scales the rate for a step that was a run.
local MapScripts = require("src.script.MapScripts")
local GameVersion = require("src.core.GameVersion")
local Flags = require("src.script.Flags")

-- flags a mod writes are MOD_-prefixed, so a save never confuses them with
-- the cartridge's EVENT_G2_ namespace
local RIVAL_FOUGHT = "MOD_MOM_RUNNING_SHOES_RIVAL_FOUGHT"
local GIVEN = "MOD_MOM_RUNNING_SHOES_GIVEN"

-- EVENT_GAVE_MYSTERY_EGG_TO_ELM.  Only reachable after the Cherrygrove rival,
-- so a save that was already past that battle when the mod was installed is
-- not locked out of the shoes.  MomScript itself branches on this flag.
local PAST_RIVAL = "EVENT_G2_0031"

-- The map's id in maps.lua is PLAYERS_HOUSE1_F, but MapScripts canonicalizes
-- every lookup to PLAYERS_HOUSE_1F (normalizeMapId) while the mod registry
-- keys a contribution exactly as written -- so a talk override registered
-- under the maps.lua spelling is never found.  Register under the spelling
-- the lookup uses.
local HOUSE = "PLAYERS_HOUSE_1F"
-- Mom is four objects on the same floor (MOM1 plus the morning, day and
-- night variants); pokegold and pokecrystal lay them out identically
local MOM_TEXTS = {
  "TEXT_PLAYERS_HOUSE1_F_OBJ_001",
  "TEXT_PLAYERS_HOUSE1_F_OBJ_002",
  "TEXT_PLAYERS_HOUSE1_F_OBJ_003",
  "TEXT_PLAYERS_HOUSE1_F_OBJ_004",
}

local SUPPORTED = { gold = true, silver = true, crystal = true }

-- RUN ENCOUNTERS: extra wild-encounter chance per step while running, in
-- percent.  GSC roll a byte against the map's rate (25/256 on nearly every
-- grass route), so +25% makes that 31/256.  Running already covers twice the
-- ground per second, so this is on top of meeting Pokemon twice as often.
local RUN_ENCOUNTERS = "runEncounters"
local RUN_ENCOUNTERS_DEFAULT = 25
local RUN_ENCOUNTERS_MAX = 200

local function supported()
  return SUPPORTED[GameVersion.get()] == true
end

local function flag(save, name)
  return save ~= nil and save.flags ~= nil and save.flags[name] == true
end

return function(mod)
  -- the loader already knows which game it is loading into; a Polished
  -- Crystal or Prism boot (generation 2 as well) has its own running rules
  if mod.gameVersion and not SUPPORTED[mod.gameVersion] then return end

  -- ------- the unlock: any battle against the first rival class

  mod.events:on("battle.ended", function(ev)
    local battle = ev and ev.battle
    if not (supported() and battle and battle.oppClass == "OPP_RIVAL1") then
      return
    end
    local save = battle.game and battle.game.save
    -- win or lose: Crystal's story carries on either way, and so does Mom
    if save and not flag(save, RIVAL_FOUGHT) then
      Flags.set(save, RIVAL_FOUGHT)
    end
  end)

  -- ------- Mom: give the shoes once, otherwise be Mom

  mod.content.commands:register("mom_running_shoes:check_offer", {
    foreground = true,
    fn = function(ctx)
      local save = ctx.save
      ctx.lastCheck = supported()
        and not flag(save, GIVEN)
        and (flag(save, RIVAL_FOUGHT) or flag(save, PAST_RIVAL))
    end,
  })

  -- Talk dispatch is single-winner, so the override replaces MomScript
  -- outright.  baseTalk reaches the cartridge's rows still sitting behind it,
  -- and running them on the same context keeps every one of her branches
  -- (the Pokégear intro, the savings account, the egg-quest lines) intact.
  mod.content.commands:register("mom_running_shoes:vanilla", {
    foreground = true,
    fn = function(ctx, textConst)
      local base = MapScripts.baseTalk(HOUSE, textConst)
      if type(base) == "table" then
        ctx.runner:exec(base, ctx)
      elseif type(base) == "function" then
        local runner = ctx.runner
        base(ctx.game, ctx.overworld, ctx.npc, function() runner:resume() end)
        runner:yield()
      end
    end,
  })

  local talk = {}
  for _, textConst in ipairs(MOM_TEXTS) do
    talk[textConst] = {
      { "mom_running_shoes:check_offer" },
      { "jump_if_false", "vanilla" },
      { "show_text", "Oh, {PLAYER}!\nI heard you had\nyour first battle\nwith a trainer!" },
      { "show_text", "You'll be running\nall over JOHTO\nnow. Here, wear\nthese RUNNING\nSHOES!" },
      { "set_flag", GIVEN },
      { "play_sound", "Get_Key_Item" },
      { "show_text", "{PLAYER} switched\nshoes with the\nRUNNING SHOES." },
      { "show_text", "Hold the B Button\nto run. Take care,\nhoney!" },
      { "jump", "end" },

      { "label", "vanilla" },
      { "mom_running_shoes:vanilla", textConst },
    }
  end
  mod.content.map_scripts:register(HOUSE, { talk = talk })

  -- ------- the shoes themselves: hold B on foot to run

  mod.hooks:wrap("movement.speed", function(nextFn, frames, ctx)
    frames = nextFn(frames, ctx)
    if not (supported() and ctx and flag(ctx.save, GIVEN)) then return frames end
    if ctx.onBike or ctx.surfing then return frames end
    if not (ctx.input and ctx.input.isDown and ctx.input:isDown("b")) then
      return frames
    end
    -- half the walking pace: 16 -> 8, the bicycle's rate on foot
    return math.max(1, math.floor((tonumber(frames) or 16) / 2))
  end)

  -- ------- the legs keep up with the feet
  --
  -- The walk cycle runs on its own clock, `animClock`, which Player:update
  -- ticks once per frame while a step is under way: 16 ticks is one leg, and a
  -- walking step is 16 frames, so one leg per tile.  The engine keeps that
  -- clock at one tick a frame on purpose (the bicycle pedals at a fixed rate
  -- however fast it goes), so an 8-frame running step played half a leg and
  -- the player glided along at a walking cadence.  Adding the difference back
  -- makes a running tile 16 ticks, just like a walking one.
  --
  -- world.tick fires BEFORE handleInput and Player:update in the overworld's
  -- frame, so what this sees is the update that has just happened, one frame
  -- ago: `moving`, or `stepLanded` on the frame after the step's last one.
  -- Asking `moving` alone would miss that landing frame and give every
  -- running tile 15 ticks, drifting the legs out of step with the tiles.
  --
  -- The bonus is paid on the ticks the ENGINE added since this last looked,
  -- not once per event: a frame that skips the event is caught up on the
  -- next one, and an event with no update in between pays nothing twice.
  local seenPlayer, seenClock, carry = nil, 0, 0
  mod.events:on("world.tick", function(ev)
    local player = ev and ev.overworld and ev.overworld.player
    if not player then return end
    local clock = tonumber(player.animClock) or 0
    local walk = tonumber(player.stepFrames) or 16
    local cur = tonumber(player.stepFramesCur) or walk
    local runningStep = supported() and player.running
      and (player.moving or player.stepLanded) and cur > 0 and cur < walk
    local engineTicks = (player == seenPlayer) and (clock - seenClock) or 0
    if runningStep and engineTicks > 0 then
      carry = carry + engineTicks * (walk / cur - 1)
      local whole = math.floor(carry)
      carry = carry - whole
      clock = clock + whole
      player.animClock = clock
    elseif not runningStep then
      carry = 0
    end
    seenPlayer, seenClock = player, clock
  end)

  -- ------- running through the grass rustles it more

  if mod.options and mod.options.define then
    mod.options:define({
      { key = RUN_ENCOUNTERS, type = "number", label = "RUN ENCOUNTERS",
        default = RUN_ENCOUNTERS_DEFAULT, min = 0, max = RUN_ENCOUNTERS_MAX,
        step = 5,
        description = "Extra wild encounter chance per step while running, "
          .. "in percent (0 = off). Press A to type a custom value." },
    })
  end

  -- the option as a whole number in range, whatever the options file holds
  local function boostPercent()
    local value = mod.options and mod.options.get
      and tonumber(mod.options:get(RUN_ENCOUNTERS))
    if value == nil then value = RUN_ENCOUNTERS_DEFAULT end
    value = math.floor(value)
    if value < 0 then return 0 end
    if value > RUN_ENCOUNTERS_MAX then return RUN_ENCOUNTERS_MAX end
    return value
  end

  -- Scale the rate rather than re-roll: ctx.rateMod is the ratio the vanilla
  -- roll multiplies the map's rate (or the March / Cleanse Tag override) by,
  -- and it clamps the result to the roll's own denominator
  -- (Encounter.rollTable).  Never forces or suppresses an encounter.
  mod.hooks:wrap("encounter.roll", function(nextFn, encDef, ctx)
    if supported() and ctx and ctx.terrain ~= "water" then
      local Game = require("src.core.Game")
      local player = Game.overworld and Game.overworld.player
      local boost = boostPercent()
      -- `running` is the step that just landed, which is the step the
      -- cartridge rolls for; Player:applyPace sets it for any step on foot
      -- faster than a walk, so it is true exactly when the shoes ran
      if boost > 0 and player and player.running and flag(Game.save, GIVEN) then
        local mod1 = ctx.rateMod
        local a, b = 1, 1
        if mod1 and mod1[1] and mod1[2] and mod1[2] ~= 0 then a, b = mod1[1], mod1[2] end
        ctx.rateMod = { a * (100 + boost), b * 100 }
      end
    end
    return nextFn(encDef, ctx)
  end)
end
