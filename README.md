# Mom's Running Shoes

Gold, Silver and Crystal never had running shoes. With this mod, Mom gives you
a pair after your first rival battle, and holding **B** on foot runs at the
bicycle's speed (8 frames a tile instead of 16).

- **When:** after any battle against the first rival (`OPP_RIVAL1`, Cherrygrove
  City). Winning or losing both count. Saves that were already past that point
  when the mod was installed (the Mystery Egg handed to Elm) qualify too.
- **How:** go home and talk to Mom. She gives the shoes without asking. Every
  other conversation with her is her original dialogue.
- **Where it runs:** anywhere on foot. Running is off while biking or surfing.
- **Animation:** while running, the legs swing twice as fast, so each tile is
  still one full stride, just quicker. Walking, biking and surfing keep
  their usual cadence.
- **Games:** Gold, Silver and Crystal only. Polished Crystal and Prism have
  their own running rules and are left alone.

## Install

You need [Gen2Recomped](https://github.com/UNDERdecoded/Gen2Recomped) (engine
0.7.6 or newer, below 1.0) and your own Gold, Silver or Crystal ROM imported
in it. This mod contains no game data.

1. Download `MOM_RUNNING_SHOES-<version>.zip` from
   [Releases](https://github.com/medievalnudistofthedead/mom-running-shoes/releases).
2. Install it from the launcher's mods panel, or unzip it into the engine's
   `mods/MOM_RUNNING_SHOES/` folder.
3. Turn it on for Generation 2 in the launcher's mod list.

The launcher checks this repo's releases for updates, so later versions can be
installed from the mods panel.

To work on the mod, clone it straight into the engine's mods folder:

```sh
git clone https://github.com/medievalnudistofthedead/mom-running-shoes.git \
  <engine>/mods/MOM_RUNNING_SHOES
```

## Running through grass

Running is noisier. While running on land (tall grass and caves), each step has
a higher chance of a wild encounter. Walking, biking, surfing and fishing are
unchanged.

Set the boost in **OPTIONS → MODS → Mom's Running Shoes → RUN ENCOUNTERS**.
Left/right changes it by 5, and A lets you type any value from 1 to 200.

| RUN ENCOUNTERS | Typical route (rate 25/256 ≈ 9.8%) |
|---|---|
| 0 | off: same as walking |
| **25 (default)** | 31/256 ≈ 12.1% per step |
| 50 | 37/256 ≈ 14.5% |
| 100 | 50/256 ≈ 19.5% (as strong as the Pokémon March) |
| 200 | 75/256 ≈ 29.3% |

Running also covers twice the ground per second, so even at 0 you meet
Pokémon about twice as often per second as when walking. The boost stacks with
the Pokémon March, Pokémon Lullaby and Cleanse Tag, and the chance is capped
at 100%. The Bug-Catching Contest uses its own encounter code and isn't
affected.

No engine files are changed. The mod uses a talk override on Mom's four
objects that falls back to the original script, a `battle.ended` listener, a `world.tick`
listener for the leg cadence, and the `movement.speed` and `encounter.roll` hooks.

## Saved state

| Flag | Meaning |
|---|---|
| `MOD_MOM_RUNNING_SHOES_RIVAL_FOUGHT` | the first rival battle happened |
| `MOD_MOM_RUNNING_SHOES_GIVEN` | Mom handed the shoes over; B-run is on |

## Tests

Run from the engine's root folder (the tests use the engine's test kit):

```sh
# ROM-free: running speed, animation, encounter rate, rival unlock, offer gate
luajit mods/MOM_RUNNING_SHOES/tests/mom_running_shoes_test.lua

# plus Mom herself, through the original MomScript
POKEPORT_DATA_DIR=<save dir>/crystal/data/generated \
  luajit mods/MOM_RUNNING_SHOES/tests/mom_running_shoes_test.lua
```

On Linux the save dir is `~/.local/share/love/Gen2Recomp/`. Gold and Silver
caches (`gold/`, `silver/`) work the same way.

## Modding findings

[docs/FINDINGS.md](docs/FINDINGS.md) collects what I learned about the engine's
mod API while building this: an engine bug with map script IDs, how Gen 2 NPC
dialogue can be overridden, the encounter and animation internals, testing
mods headlessly, and releasing a mod with launcher auto-update.

## License

MIT, for this mod's own files. See [LICENSE](LICENSE).
