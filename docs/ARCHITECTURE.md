# Ultimate Volleyball Simulator — Architecture & Design

Status legend: **[built]** code exists, **[verified]** run and checked, **[design]** decided, not yet built.
Nothing here is marked verified unless it was actually executed (see DEVLOG.md).

## 1. Environment findings
Empty project directory. No Godot binary, no network for package installs in the authoring sandbox. Python 3.13, Node 22 and Java are present. Consequence: GDScript could be written but not executed here; the ball model was verified through a Python reference (`tools/physics_check.py`). First action on a machine with Godot: run `tests/test_ball_physics.gd` and the scene.

## 2. Engine: Godot 4.3+ (GDScript)
Reasons: first-class Android export, small footprint (≈30–40 MB export), Windows/Linux export from the same project, 3D + 2D UI in one engine, no licensing cost. Unity would add size and licensing without a decisive advantage for this game.
Rule: **simulation code is engine-agnostic.** Everything in `scripts/sim/` and `scripts/data/` is a `RefCounted`/`Resource` with no node or scene dependency, so it is headless-testable and can be moved to C# or a GDExtension if profiling demands. Nodes only present state.
Renderer: Mobile (Vulkan). Needed for 3D resolution scaling used by graphics presets. Fallback to Compatibility for old GPUs is a Stage 9/10 decision, to be made on device data.

## 3. Layers and folders
```
scripts/data/      Resources: PhysicalProfile now; Technical/Mental/Tendency/Personality/Signature later (Stage 4)
scripts/sim/       Pure logic: BallPhysics, Court, (later) RulesEngine, RallyState, Decision AI, Stats
scripts/entities/  Nodes that present sim state: PlayerActor
scripts/match/     Scene assembly: court builder, camera, match scene
scripts/ui/        Joystick, HUD (later: tactics panel, subs, stats overlay)
tests/             Headless GDScript tests (rules engine tests are Stage 3)
tools/             Python reference checks
```
Data flow per match tick: `Brains (input or AI) → intents → sim (physics, contacts) → events → RulesEngine → rally state → presentation`.
Persistence: JSON via a versioned `SaveService` (Stage 6); Resources export to JSON for import/export.

## 4. 2.5D court and camera [built, framing unverified]
True 3D scene with a locked broadcast camera (not sprites): depth cues come for free (perspective, ball shadow, row tinting).
- Axes: x = court length (net at x=0), z = width, y = up. Home x<0 facing +x; right-hand = +z.
- Camera on the +z side, elevated ≈8.5 m, 15.5 m back, looking at net centre. The net runs left-right, so the 18 m length fills landscape width and **depth separates front/back rows vertically**.
- `KEEP_WIDTH` aspect: whole court length visible on any phone aspect ratio. Horizontal shift follows the ball (20 % factor, clamped ±1.8 m).
- Readability aids: ball ground shadow (always on, even Low), player ground shadows, front-row zones tinted lighter than back-row, yellow ring on controlled player, chest marker for facing.
- Assets: procedural primitives now (no textures). Later low-poly rigged athletes ≤ 2.5k tris each, shared atlas.

## 5. Hybrid control system [Stage 5 target; Stage 2 already has: joystick, context button, tip, dive, block, assist/auto-switch, target zones]
Every athlete has a `Brain`. User-controlled athlete → `InputBrain` (joystick + context buttons); all others → `AIBrain`. Switching control = swapping brains at runtime, never pausing.
- Context buttons: a `ContextActionResolver` maps (role, rotation position, ball state, distance/height, abilities) → up to 3 visible actions (e.g. Serve; Pass/Set/Spike/Tip by ball phase; Block when at net with opposing attack incoming). Buttons that are not legal are hidden, not disabled stubs.
- Auto-switch: on opponent attack, control offers the best-placed back-row/blocker; manual switch always available (built: cycles players).
- Team tactics: a `TeamTactics` resource (formations, serve targets, attack distribution, block scheme, subs, timeouts) is read by AI brains each decision tick. The tactics panel is an overlay with an optional "tactical time" slow-down (0.3x) instead of a hard pause, so the match is not interrupted.

## 6. Ball physics [built; algorithm verified in Python reference]
- Model: gravity + quadratic drag (k = ½ρC_dA/m = 0.0346 m⁻¹, ρ=1.2, C_d=0.45, r=0.105 m, m=0.27 kg), semi-implicit Euler.
- Integration rate: **120 Hz**. Reference test: landing error vs 240 Hz is 0.07 m at 120 Hz but 0.21 m at 60 Hz. Project physics tick stays 60 Hz (battery); only the ball sub-steps twice.
- Terminal speed matches analytic √(g/k) = 16.83 m/s.
- Aim solvers (`solve_clearing`, `solve_attack`) choose launch speed by bisection for a chosen angle, with an angle sweep that picks the flattest net-clearing arc (serves/free balls) or the steepest legal arc under a speed cap (spikes). Speeds emerge from geometry: reference results float ≈16–23 m/s, jump ≈26 m/s, spike ≈26–31 m/s.
- **Execution error model (design):** a player's attempt = ideal solved aim + perturbation whose size comes from skill, fatigue, pressure and difficulty. That is how simulation produces outcomes from ability; it is not outcome-dice. Outcomes (ace, error, block, dig) arise from where the perturbed trajectory meets players and lines.
- Net (Stage 1): deflection below tape. Tape rolls, antenna, net-touch by players: Stage 2/3.

## 7. Player individuality architecture [design; PhysicalProfile stub built]
`PlayerProfile` aggregates Resources: `PhysicalProfile`, `TechnicalProfile` (independent 0–100 skills), `MentalProfile`, `Tendencies` (weight vectors over options), `Personality` (trait set), `Signatures[]`, `Development` (per-track rates), `Archetype` (label only).
Decision pipeline per AI decision (staggered 10–15 Hz):
1. **Perceive** – observed state = true state + noise scaled by court awareness / game reading; anticipation shifts positioning lead time.
2. **Evaluate** – utility(option) = expected success (from technical + physical + context) × tendency weight × tactics weight − risk × (1 − composure under pressure).
3. **Decide** – decision-making sets how well the best option is identified (mis-evaluation noise); creativity widens the option set; adaptability updates tendency weights during the match.
4. **Execute** – technical skill + fatigue + pressure → aim/timing perturbation.
Chemistry: pairwise matrix (setter↔hitter, block pairs, defensive coordination) modifies set-to-hitter timing error and block closure; grows with shared play, personality compatibility.
**Overall rating is derived for display only and never read by the simulation.** Archetype is a label computed from attributes; development can move a player anywhere. Tests (Stage 4) must prove that equal-overall profiles produce measurably different behaviour.

## 8. Rules engine [design]
Pure state machine, input = typed events from the sim (`Contact{team, player, time, position, kind}`, `BallLanded`, `NetTouch`, `CenterLineCross`, `ServiceContact`), output = `RuleDecision{fault, reason, point_to}`. Referee never rolls dice: it inspects states.
Modules: `RuleSet` (Resource: points to win, win-by-2, cap, best-of, deciding-set points, timeouts, libero count…), `RotationState`, `OverlapChecker` (evaluated at service contact), `ServiceOrder`, `ContactCounter` (3 hits, double contact, 4-hit, block-touch exceptions), `NetChecker`, `AttackRules` (back-row attack/block, libero restrictions), `SubstitutionManager`, `ScoreKeeper` (rally scoring, court switching, deciding-set switch). Table-driven headless tests precede UI work (Stage 3).

## 9. Android performance targets [design — none yet measured]
| Metric | Target |
|---|---|
| Frame rate | 60 fps on mid-range (Snapdragon 6-series class); 30 fps battery-saver mode |
| Frame time | ≤ 16 ms CPU+GPU |
| Peak memory | < 350 MB |
| Draw calls | < 150; triangles < 100k |
| APK/AAB size | < 80 MB |
| Per-frame allocations | none in hot paths (sim reuses typed arrays/Vector3 values) |
| AI cost | decisions staggered at 10–15 Hz; ≤ 1.5 ms/frame |
| Graphics presets | Low 0.6× 3D scale, no shadows/AA · Medium 0.85×, shadows · High 1.0×, 2× MSAA (built, unverified) |
| Battery | cap fps in menus/tactics panel; optional 30 fps; no always-on particle systems |
Measure with Godot profiler + Android GPU Inspector on real devices in Stage 10; adjust targets from data.

## 10. Roadmap and exit criteria
| Stage | Content | Exit criterion |
|---|---|---|
| 1 Foundation | court, camera, movement, ball physics, basic HUD | scene runs on device; serves land on targets; tests pass |
| 2 Playable [built, Python twin verified, GDScript unrun] | serve, receive, set, attack, block, dig, rally scoring | one full rally loop playable vs AI |
| 3 Rules | rotation, overlap, faults, subs, libero, scoring, rules editor | rules test suite green; referee decisions traceable to state |
| 4 Individuality | all profile layers, development | measurable behaviour difference tests pass |
| 5 Hybrid | brains, context actions, tactics panel, teammate AI | switch control mid-rally with no stall |
| 6 Management | teams, rosters, customization, import/export | save/load roundtrip tests |
| 7 Careers | player + coaching careers | season playable |
| 8 Tournaments | formats, persistent world | all formats produce valid brackets (tests) |
| 9 Presentation | stats, animation, optimisation | perf targets met on reference device |
| 10 Release | Android testing, APK/AAB | signed build installs and plays |
