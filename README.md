# Roblox Combat Portfolio

Melee combat systems and VFX for Roblox, written in strict Luau with a server-authoritative design.
The tools are mine too: Python and Luau pipelines that turn animation data into Roblox clips and draw the
VFX flipbooks frame by frame.

| Project | What it is |
|---|---|
| [`great-sword-and-twin-swords/`](great-sword-and-twin-swords) | Two weapon styles (great sword and twin swords) on R6: M1 combos, run attack, launcher, tornado special, buff, dodge, block/parry, sparring dummies |
| [`seer-combat/`](seer-combat) | A mage/occult combat kit (Rojo project): M1 chain, dash, three skills, status ladder, data-driven VFX timeline player |

![Great sword VFX overview](great-sword-and-twin-swords/vfx/greatsword/previews/overview.png)

## Great sword and twin swords

**Code** (`src/`)
- `server/GreatSword/CombatServer.server.luau`: the server owns every hit. Each move has hit windows from
  `MoveData`, and each window can hit each target once. Remotes are rate limited with a token bucket (12 burst,
  8 per second) before anything else runs. Includes training and sparring dummies.
- `client/GreatSword/CombatClient.client.luau`: input, combo chaining with cancel windows, root motion,
  hit feedback and NPC reactions. It is the only script that writes WalkSpeed.
- `shared/GreatSword/GreatSwordVFX.luau`: pooled client VFX. Slash panels follow the body's swing arc and the
  playing animation's time, so hit-stop freezes the effect too. Impacts, dodge afterimages, sprint streaks,
  block glint and parry clash, buff aura. Lower detail on touch devices.
- `shared/GreatSword/MoveData.luau` and `MoveData_twin.luau`: frame data (hit windows, cancel times, damage,
  reach, travel) generated from the animation clips by `tools/move_timing.py` and `tools/twin_moveset.py`.

**Tools** (`tools/`)
- `ue_anim_export.py`, `ue_to_r6.py`, `ue_to_r6_twin.py`: read bone tracks from Unreal animation files and
  retarget them to the R6 rig.
- `r6_polish.py`, `loop_seam.py`, `smooth_joint.py`, `r6_verify.py`: clean up the retargeted clips and check them.
- `gs_vfx16.py`, `gs_pack2x2.py`, `twin_vfx_gen.py`, `twin_recolor.py`: draw the VFX flipbooks and pack them
  under Roblox's 1024 px texture limit.
- `install_r6_bundle.luau`, `gs_test_runner.luau`: install a build into Studio and test it.

**VFX** (`vfx/`): every sheet was drawn by the tools above.

| | | | |
|---|---|---|---|
| ![](great-sword-and-twin-swords/vfx/greatsword/previews/gs_slash_heavy.gif) | ![](great-sword-and-twin-swords/vfx/greatsword/previews/gs_impact_star.gif) | ![](great-sword-and-twin-swords/vfx/greatsword/previews/gs_ground_crack.gif) | ![](great-sword-and-twin-swords/vfx/greatsword/previews/gs_whirl_ring.gif) |
| ![](great-sword-and-twin-swords/vfx/greatsword/previews/gs_aura_loop.gif) | ![](great-sword-and-twin-swords/vfx/greatsword/previews/gs_spark_burst.gif) | ![](great-sword-and-twin-swords/vfx/greatsword/previews/gs_uprush.gif) | ![](great-sword-and-twin-swords/vfx/greatsword/previews/gs_smoke_radial.gif) |

Twin swords, fire and ice:

![](great-sword-and-twin-swords/vfx/twinsword/hd/previews/ts_fire_ring_strip.png)
![](great-sword-and-twin-swords/vfx/twinsword/hd/previews/ts_ice_burst_strip.png)

The animations were retargeted from a licensed animation pack, so the clips and the sword models are not in this
repo. The code expects them in `ServerStorage.GreatSwordR6` and `ServerStorage.TwinSwordR6`.

## Seer combat

A Rojo project (`default.project.json`) with a clear split between data, server systems and client.

- `src/shared/Config/Seer/SeerFrames.luau`: all timing and numbers in one place (frames at 60 fps).
- `src/shared/Combat/StateMachine.luau`: combat states and allowed transitions, shared by server and client.
- `src/server/Guards/Guard.luau`: every remote goes rate limit, then shape, then bounds, then ownership and state.
  Rejections are counted, never kicked.
- `src/server/Systems/Combat/`: `CombatService` (intent dispatch, M1 chain pacing, dash checks), `HitService`
  (spatial queries with PvP lag compensation, 20 Hz history capped at 250 ms), `DamageCore` (the only damage
  path) and `StatusService` (the only status writer, with a hitstun cap and diminishing returns).
- `src/server/Systems/Seer/SeerSkills.luau`: three skills as data with one handler each. Cooldowns and costs use
  server time.
- `src/client/Effects/VFXTools/VFXController.luau`: a generic, frame-accurate VFX player. Each effect ships only
  a timeline. Pieces are pooled, one clock runs on the render step, and hit-stop freezes particles and
  animations together. Flashes are capped at 3 per second and skipped when reduced motion is on.
- `tests/SeerFrames.spec.luau`: checks on the frame data.
- `docs/tech/seer-sequence9-spec.md`: the full design and tech spec.

| | | | |
|---|---|---|---|
| ![](seer-combat/vfx-previews/h3_aoe_ring.gif) | ![](seer-combat/vfx-previews/h1_palm_impact.gif) | ![](seer-combat/vfx-previews/danger_rune_ring.gif) | ![](seer-combat/vfx-previews/probe_tarot_cards.gif) |

## Stack

Rojo, strict Luau (`--!strict`), server-authoritative combat, Blender for animation, Python for the asset pipelines.
