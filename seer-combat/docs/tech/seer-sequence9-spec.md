# Seer (Sequence 9): combat and movement spec

Project: `projects/seer-lab` (Rojo, strict Luau, R6, server-authoritative). Reference: Roblox 3D Vault note "Seer combat reference sheet" (`References/Images/2026-11-14 Seer combat reference sheet.jpg`).
Status 2026-11-14 (part 2): installed in the open Studio place and playtested in Play Solo against 3 dummies; 19 R6 clips made in Blender (`blender/seer_anims.py`, `SeerRig.blend`) and loaded as KeyframeSequences that play through Studio temp ids (not uploaded); `SeerFrames.spec` 33/33; no console errors. Values marked P are proposals that still need a real playtest.

Re-install or update after editing code: `python tools/make_bundle.py`, then run `tools/install_bundle.luau` in Studio (Edit mode) and pick `build/SeerLab.bundle.txt`. R6 starter character: `tools/make_starter_character.luau`. Re-export clips: in Blender run `blender/seer_anims.py` then `build_all(); export_all()`.

## 0. IP note (read first)
The power-path names (Seer, Sequence 9, Beyonder pathways) come from *Lord of the Mysteries*, a published novel with an official game. The vault decision in "Open-world style - Victorian occult fantasy" (2026-11-13) is to keep an original world with our own names. Every player-facing name of this kit lives in one table, `src/shared/Config/Seer/SeerKit.luau` → `Display`, so a rename is one file. Code ids (`DangerSense`, `DivinationProbe`, `SpiritVisionBurst`) are generic. Rename before any public release.

## 1. Architecture (Rojo)

```
ReplicatedStorage.Shared   (src/shared)
  Config/Seer/SeerKit         display names, input bindings, palette
  Config/Seer/SeerFrames      ALL timing and numbers (frames at 60 fps)
  Config/Seer/SeerAnimations  clip ids, priority, fades, weights, markers
  Combat/StateMachine         combat states and allowed transitions (server + client)
  Combat/Gait                 pure locomotion gait choice with hysteresis
  Combat/Status               status attribute names + readers (absolute server times)
  Combat/Shapes               cone / radius hit shapes (server, client, tests)
  Net/Remotes                 the remote list (created by the server)
ServerScriptService.Server (src/server)
  Main.server                 starts CombatService (+ Studio-only dummies)
  Guards/Guard                rate limit -> shape -> bounds helpers, rejection counters
  Systems/Combat/CombatService  intent dispatch, M1 bank pacing, Mist Step, interrupts
  Systems/Combat/HitService     spatial query at hit time, PvP rewind (20 Hz history, cap 250 ms)
  Systems/Combat/DamageCore     the only damage path (i-frames, Divined bonus, reactions, knockback)
  Systems/Combat/StatusService  the only status writer (ladder, hitstun cap, diminishing returns)
  Systems/Seer/SeerSkills       Danger Sense, Divination Probe, Spirit Vision Burst, Spirituality
StarterPlayerScripts.Client (src/client)
  SeerClient.client           boots modules, routes the FX remote
  Seer/Locomotion             gait clips + the ONE WalkSpeed/JumpHeight writer
  Seer/CombatController       M1 buffer, chain clips, Mist Step mover, reactions
  Seer/SkillController        skill input, target pick, clips
  Seer/SenseView              Danger Sense highlights, warnings, Divination read-out, blind screen
  Seer/SkillBar               HUD (Spirituality, cooldowns, feedback)
  Effects/Seer/*              VFX specs, timelines, SeerFX player (vault skill VFXBuilder/VFXController)
StarterCharacterScripts    (src/character)
  Animate.client              replaces the default Animate script with Seer/Locomotion
ServerStorage.Tests        (tests)  SeerFrames.spec: data == markers, pacing, gait, state machine
```

Studio setting (not scriptable): `Workspace.PlayerCharacterDestroyBehavior = Enabled`.

## 2. State machine

Two layers run at once:
- **Locomotion layer** (client, `Gait.decide`): Idle, Walk, Jog, Sprint, Jump, Fall, Land. Pure function of horizontal speed, Humanoid state and the previous gait, with 1 stud/s hysteresis on downshifts. Seated/Physics/Dead keep the previous gait (no T-pose flash).
- **Combat layer** (`StateMachine`, server authoritative, client predicts):

| From \ To | Idle | Attacking | Dashing | Casting | Channeling | Stunned | Dead |
|---|---|---|---|---|---|---|---|
| Idle | | yes | yes | yes | yes | yes | yes |
| Attacking | yes | yes (next step) | only after `cancelF` | | | yes | yes |
| Dashing | yes | yes (dash -> M1) | | | | no (i-frames) | yes |
| Casting | yes | | | | | yes | yes |
| Channeling | yes | | yes (cancels channel, half cooldown) | | | yes | yes |
| Stunned | yes | | | | | | yes |
| Dead | (respawn makes a new machine) | | | | | | |

Hitstun and stun are not stored as a state on the server: they are status attributes (`HitstunUntil`, `StunUntil`) and `Status.canAct` blocks every action while they run. A reaction of Stagger or higher (and every Stun) calls `CombatService.interrupt`, which drops pending hits (swing id bump), cancels casts (cast token bump) and channels.

Transition pseudocode (server, per intent):
```
on Intent(player, action, ...):
    rate limit(action name)            -- first, before anything else
    shape: known action, <= 3 args
    bounds: M1 step 1..3 / dash direction finite + normalised / skill id in registry
    ownership + state: alive, Status.canAct, StateMachine.can(state, target, ctx), cooldown, cost
    act: state change + schedule effect at (marker time - one-way latency)
```

## 3. Movement and animation

### 3.1 Speeds and gaits
| Gait | Speed (studs/s) | Clip | Loop length | Priority | Fade in/out | Playback |
|---|---|---|---|---|---|---|
| Idle | < 0.6 | Idle | 144 f (2.4 s) | Idle | 0.2 / 0.2 | 1 |
| Walk | <= 12 (Ctrl toggles walk mode, 9) | Walk | 60 f (1.0 s) | Movement | 0.15 / 0.15 | speed / 9, clamped 0.7-1.4 |
| Jog (default) | <= 20 (16) | Jog | 48 f (0.8 s) | Movement | 0.15 / 0.15 | speed / 16 |
| Sprint | > 20 (hold Shift, 24) | Sprint | 36 f (0.6 s) | Movement | 0.12 / 0.15 | speed / 24 |
| Jump | Humanoid Jumping | Jump | 21 f, one-shot | Movement | 0.08 / 0.1 | 1, hands over to Fall |
| Fall | Freefall | Fall | 36 f loop | Movement | 0.15 / 0.08 | 1 |
| Land | Landed | Land | 12 f, one-shot over the ground loop | Movement | 0.05 / 0.12 | 1 |

WalkSpeed = mode speed x action multiplier (M1: 1.0 / 0.6 / 0.4, probe 0.3, burst 0.2) x status multiplier (hitstun 0.5, stun 0, slow, channel). Written by `Locomotion` only. JumpHeight is 0 while any multiplier is below 0.95 or the character cannot act.

### 3.2 Pose plans for the Blender clips (R6, 60 fps)
Made in Blender, then exported to Studio (standing rule; vault "Blender to Roblox animation pipeline"). Rules for every clip: key the torso path first, then the striking arm, the off arm, the head last; bunch keys toward the contact; one overshoot key after contact; root forward on contact ("Punch animation posing - torso first"). Attack clips that play while moving have no leg keys. Every M1 starts on the previous swing's link pose and ends on the stance. Markers sit on keyframes.

- **Idle (144 f, loop):** upright, coat still, chin level, weight even. Right hand loose at the hip (cane hand), left hand half-raised at the waist, palm up (divination readiness). f0 / f72: chest rises 2 deg, shoulders 1 deg; head drifts 3 deg left at f36, back at f72, 3 deg right at f108. Markers `AuraPulse` f0, `AuraPulse2` f72. No limb travel over 4 deg: "composed".
- **Walk (60 f):** light-footed, minimal bob: root bob 0.08 studs (half a normal walk), legs +-28 deg, arms +-12 deg with the left hand kept near the waist, torso yaw +-4 deg counter to the hips, head steady (counter-rotate). Contacts f0 (`StepL`) / f30 (`StepR`).
- **Jog (48 f):** legs +-42 deg, arms +-30 deg bent 70 deg, lean forward 8 deg, bob 0.15, head steady. `StepL` f0, `StepR` f24.
- **Sprint (36 f):** lean 18 deg, legs +-60 deg, arms +-50 deg, coat-tail feel from a 6 deg torso pitch wobble. `StepL` f0, `StepR` f18. Sprint VFX: the air trail and dash streaks only; no constant trail on the ground.
- **Jump (21 f):** crouch f0-4 (knees via leg pitch +20, torso -10), push f5-8, tuck-light f9-21 (legs +15/-25, arms out 20 deg for balance). `TrailOn` f4.
- **Fall (36 f, loop):** arms out 25-35 deg, slow 4 deg sway, legs offset 10/-20, cloak-like calm: graceful, not flailing.
- **Land (12 f):** absorb f0-3 (torso -8, legs +18), recover f4-12. `TrailOff` f0, `Dust` f1.
- **Mist Step (22 f, Action2):** f0-2 brace (torso leans into the direction 10 deg), `DashStart` f2: body low and flat-ish (torso pitch -25 toward travel), arms trailing, head level and looking at the threat (the "analytical" read); `DashEnd` f13: plant, f13-22 rise to stance. `VFX` f0.

### 3.3 M1 chain (Action priority, fade 0.04 in / 0.06 out)
| Step | Clip | Length | Startup | Active | Recovery | Cancel (dash) | Reach / cone | Damage | Reaction | Extra |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 Palm Strike | M1_PalmStrike | 25 f (0.417 s) | f0-11 | f12-14 (`Hit` f12 = 0.200 s) | f15-24 | f22 | 8 studs / 50 deg | 1.0 x 8 | Flinch 0.35 s | upper body only |
| 2 Counter-Pivot | M1_CounterPivot | 27 f (0.450 s) | f0-12 | f13-15 (`Hit` f13 = 0.217 s) | f16-26 | f24 | 8.5 / 70 | 1.0 x 8 | Flinch 0.35 s | target slowed to 0.5x for 0.8 s; self 0.6x |
| 3 Cane Sweep | M1_CaneSweep | 37 f (0.617 s) | f0-17 | f18-21 (`Hit` f18 = 0.300 s) | f22-36 | f33 | 10 / 90 | 1.6 x 8 | Stagger 0.6 s | knockback 22 studs/s, Exposed 2.5 s; self 0.4x |

Pacing (server bank, `Frames.gapAfter`): next start no earlier than 0.42 / 0.45 / 1.317 s after the previous start (the finisher adds 0.6 s chain lag plus the 0.10 s hit-time difference to H1). Combo window 0.9 s after the clip ends. Input buffer 0.15 s. Up to 2 bunched presses are delayed, never refused.

Pose plans:
- **Palm Strike:** f0 stance; f6 wind-up: torso yaw -20 (right shoulder back), right arm pulled to the ribs, palm open; f10 drive: torso yaw +10, root +0.3 forward; **f12 contact**: right arm straight forward at chest height, palm flat, wrist up, torso yaw +18, head into the strike; f15 overshoot +4 deg; f18-25 settle to the link pose (arm half back). `VFX` f9, `Hit` f12.
- **Counter-Pivot:** starts from the palm link pose. f0-6 side-step: root 0.6 studs to the left, torso yaw -35 coil, left elbow raised; f10 pivot: hips turn back, legs keyed; **f13 contact**: left forearm/elbow sweeps across at elbow height (the crescent), torso yaw +30, head follows; f16 overshoot; f20-27 recover with the right hand bringing the cane forward. `VFX` f10, `Hit` f13.
- **Cane Sweep:** f0-10 load: cane hand high behind the right shoulder, torso pitch back 8, yaw -40; f14 commit: root +0.5 forward; **f18 contact**: near-vertical downward diagonal sweep, cane tip ending low in front, torso pitch +20, knees bent; f20 `GroundRing` (ring on the floor); f22 overshoot; f24-37 heavy recovery (weight shown in the recovery: the cane drags, the body straightens). `VFX` f12, `Hit` f18, `GroundRing` f20.

### 3.4 Skills
| Skill | Clip(s) | Timing | Effect | Cooldown / cost |
|---|---|---|---|---|
| Danger Sense (Z) | Skill_DangerSense 48 f, upper body | `Activate` f30 (0.5 s) | 8 s buff: every Humanoid model within 60 studs highlighted (max 24, nearest first), red if it targets you or hit you in the last 5 s, blue otherwise; `SeerHidden`-tagged things within 60 studs shown as yellow markers; incoming-attack warnings (highlight flash + edge arrow) when you stand in an attack's shape + 6 studs | 18 s / 20 |
| Divination Probe (X) | Skill_ProbeCast 18 f -> Skill_ProbeChannel loop -> Skill_ProbeRelease 20 f | `ChannelStart` f12, channel 1.2 s (0.6 s on an Exposed target) | Target within 40 (+5) studs with line of sight. Channel: move 0.3x, interruptible (Stagger+, stun) or cancel by dashing (cooldown 7 s). Success: target Divined 6 s (+15% damage taken from everyone), read-out above it (HP %) for the caster | 14 s / 25 |
| Spirit Vision Burst (C) | Skill_SpiritBurst 60 f | `Charge` f6, `Hit` f27 (0.45 s) | Radius 12 around the caster: 1.2 x 8 damage, stun 0.6 s (rooted, no actions), blind 1.5 s (players: desaturated blurred screen; NPCs: `BlindUntil` attribute for the AI), diminishing returns 1 / 0.5 / 0.25 / immune per category, reset 15 s | 16 s / 35 |

Spirituality: 100 max, regen 4/s after 1.5 s without casting (server only, published as the `Spirit` attribute).

Skill pose plans: **Danger Sense** f0-18 hand rises to the temple, eyes close (head pitch -6); f30 `Activate`: head snaps up, hand sweeps out at eye level; f30-48 settle. **Probe cast** left hand fans three cards at chest height by f12; **channel loop** cards held out toward the target, small 2 deg hand tremble, `CardFlick` f20; **release** wrist flick f4. **Burst** f0-6 hands together at the chest, f6-24 crouch and gather (torso -10), f27 `Hit`: arms thrown wide, chest up, f27-60 hold then settle.

Reactions (played on the victim's client from status): React_Flinch 18 f (Action3, weight 0.8, upper body), React_Stagger 36 f (Action3), React_Stun 30 f loop (Action4) until `StunUntil`.

### 3.5 Priorities and blending summary
Idle < Movement (gaits, jump/fall/land) < Action (M1, skills) < Action2 (Mist Step) < Action3 (flinch, stagger) < Action4 (stun). Priority is per joint, so upper-body clips (no leg keys) let the gait loop keep the legs. Equal priorities only meet during crossfades (0.12-0.2 s locomotion, 0.04/0.06 s chain).

## 4. Hit detection and network model

```
Client (attacker)                         Server                                   All clients
press M1 -> buffer 0.15 s
StateMachine.can? pacing ok?
play clip, FireServer("M1", step) ───────► rate limit -> shape -> bounds
                                          bank: wait = nextAllowed - now (queue <= 2)
                                          state Attacking, swingId += 1
                                          schedule at hitTime - oneWay(ping/2, cap 0.25 s)
"VFX" marker -> swing VFX (predicted)     broadcast "Swing" to others ────────────► swing VFX (lite)
                                          notifyAttack -> Danger Sense "Warn"
                                          at hit time: still Attacking + swingId same + canAct?
                                          GetPartBoundsInRadius -> Humanoid models
                                          cone test now OR at (now - rewind<=0.25 s) for players
                                          DamageCore.hurt per model (once per swing)
                                            i-frames? -> "Dodged"
                                            TakeDamage (x1.15 if Divined)
                                            StatusService.react (ladder, 2.5 s cap, DR)
                                            knockback: player -> its own client; NPC -> server
                                          broadcast "Hit" ─────────────────────────────► impact star
```

- The client never sends damage, origin, hit lists or positions. Intents: `("M1", step)`, `("Dash", direction)`, `("Skill", id, target?)`.
- Hit time comes from data (`SeerFrames`) and a test checks it equals the clip's `Hit` marker.
- Lag compensation: query shortened by one-way latency (clamped 0-0.25 s); player targets also tested at their position up to 250 ms ago (20 Hz history); reach grace = target radius 1.5 + 1.5 studs.
- Mist Step: applied on the client (LinearVelocity, horizontal force only); the server grants i-frames for 0.40 s from receipt, enforces the 2 s cooldown, and after the dash checks the distance (14 + sprint drift + 3 studs slack) and moves the character back to the furthest legal point if exceeded.
- Pacing and limits: token buckets per action (M1 4 cap / 4.5 per s, Dash 2 / 1, Skill 3 / 2); rejections counted per player and reason, never kicked; a honeypot remote (`AdminGrantItem`) counts callers.
- Statuses are absolute server times on character attributes, merged with max; clients read the same values (no countdown remotes, nothing can get stuck).
- Danger Sense data is private to the caster (`FireClient`), sent at 2 Hz while active. Hidden things are sent as positions only; keep real hidden objects out of the client (ServerStorage or streamed out) or Danger Sense is not needed to see them.

## 5. VFX
Built at client start from `SeerVFX.spec.luau` with the vault skill's `VFXBuilder`, played with `VFXController` (pooled pieces, render-frame clock, hit-stop 140 ms per 0.6 s budget, max 3 flashes per second, reduced motion respected, Emit scaled by detail). Palette: white core `#FFFFFF`, spirit blue `#4FB8FF` / `#9AD8FF`, navy ink `#0A1A3A`; red-orange `#FF4A2E` only for danger.

| Effect | Tier | Pieces |
|---|---|---|
| SeerPalm (H1) | light, no stop | star burst, glow, 12 streak sparks at the palm |
| SeerPivot (H2) | light, no stop | 170 deg Beam crescent (ink / body / core), tip sparks |
| SeerCane (H3) | finisher: 75 ms stop, 1-frame impact flash, trauma 0.35, 1 light | 200 deg near-vertical crescent, impact star, ground shock ring + dust |
| SeerImpact | on every confirmed hit | star, glow, sparks at the target |
| SeerBurst | heavy AOE, no stop, 1-frame flash and trauma 0.25 for the caster | gather, 3 rings revealed inner to outer, floor shockwave (24 studs), spray |
| SeerDash / SeerDodge | | mist puff + streaks / thin mist |
| Attached | | idle aura at the feet (6/s), air trail + mist while airborne, Danger Sense rune ring (8 curved beams, red/blue, spinning) + eye glow, probe chains (3 noise-wobbled beams) + 3 orbiting cards |

Other players' effects: full detail without screen effects within 160 studs, half detail to 220, none beyond. Sounds are not wired yet (no licensed sound assets); add `Sounds/...` events to the timelines when they are uploaded.

## 6. Not done yet
1. **Animations:** none of the clips exist; ids in `SeerAnimations.luau` are empty, so clips are skipped and markers fall back to data timing. Make them in Blender from section 3, export, upload, paste ids, run the test.
2. **Studio run:** nothing has been run. Open a place, sync with Rojo (or paste), play solo with the 3 dummies, run `require(game.ServerStorage.Tests["SeerFrames.spec"])()`.
3. **Sounds** for swings, impacts, burst, probe, Danger Sense.
4. **NPC AI** must read `BlindUntil`, `StunUntil`, `InterruptedAt`, and call `SeerSkills.notifyAttack` on its own wind-ups so Danger Sense warns about NPC attacks.
5. **Playtest the P values** (damage, hitstun, cooldowns, Burst's value versus M1 spam: the test prints the comparison).

## 7. Vault verification log
Sources: Roblox 3D Vault and the vault skill `vfx-video-rebuild` only.

| Vault source | Used for |
|---|---|
| Learnings/Melee combat frame data | M1 hit times 0.20/0.217/0.30 rhythm, 0.42 s min gap, 0.9 s combo window, 0.15 s buffer, cancel at ~70% recovery, finisher 0.6 s hitstun, dash i-frames 0.40 s and cooldown 2 s, ability timing at marker minus latency, reaction ladder, 2.5 s hitstun cap + 0.5 s immunity, DR 1/0.5/0.25/immune per 15 s, ability value rule, server split |
| Learnings/Server combat system rules | spatial query at hit time (no Touched), one-way latency clamp, bank pacing, one damage path, absolute-time statuses with one owner, single WalkSpeed writer, per-player cleanup |
| Learnings/Guard order for every remote | guard order, token buckets at ~2x honest rate, rejection counting, honeypot, intent-only payloads, reach/rewind caps |
| Learnings/Reusable ability and projectile modules | skills as data + one handler each, one remote, cooldowns as server times, status owner |
| Learnings/Blender to Roblox animation pipeline | Blender authoring, markers on keyframes, chain fades 0.04/0.06, no leg keys on upper-body clips |
| Learnings/Punch animation posing - torso first | pose order and spacing for the M1 pose plans |
| Learnings/Studio combat VFX style | palette (three tones, red only for danger), tiers and budgets, finisher 75 ms, culling distances, flash rules |
| Learnings/Combat feel kit | hit tiers, one strength per hit, finisher-only stop |
| Learnings/Beam crescents for slash VFX | crescent formula, radial SecondaryAxis, Danger Sense rune ring |
| Learnings/Particle emitter settings that matter; Built-in particle textures and wind streaks | burst + drag, late fades, texture paths, VelocityParallel + negative Squash streaks, VelocityPerpendicular Speed 0.01 rings, unique child names |
| Learnings/Aura and transformation rig template; Particles inside a part are hidden by it | attached idle aura at the feet, ZOffset 2.5, Brightness 4, client-rendered |
| Learnings/Client-only lighting and fades | client-only blind screen effect, outline-led highlights |
| Learnings/Choosing a combat style - parry, combo or simple; Roblox RPG combat fairness checklist | dodge with i-frames as the safe answer, infinite-combo cap, input buffer, hitboxes only in active frames |
| Learnings/Battlegrounds moveset structure; RPG class and ability design; Magic combat design patterns | kit shape (M1 + dash + 3 skills), cooldown + resource, class identity (perception), skill + melee synergy (Cane Sweep Exposed -> faster probe) |
| Learnings/Open-world style - Victorian occult fantasy | IP note (own names) |
| Learnings/Combat and ambient audio rules | sound plan (not wired yet) |
| Roblox_VFX_Rules + vault skill references/studio-build.md, scripts/VFXBuilder.luau, scripts/VFXController.luau | pooled VFX, render-frame flashes and hit-stop, spec format, built-in texture traps |
| References/Seer combat reference sheet | movement states, M1 shapes, skill visuals, palette |
