# Development Log

## 2026-12-08 — Stage 1 started

**Environment:** empty directory; no Godot binary; Bash network disabled (no installs). Python 3.13, Node 22, Java present.

**Decisions:** Godot 4.3+ / GDScript; sim code kept engine-agnostic (`scripts/sim`, `scripts/data`); Mobile renderer; 60 Hz project tick with 120 Hz ball sub-stepping.

**Verified (Python reference `tools/physics_check.py`, executed):**
- Terminal velocity of the drag model matches the analytic value (16.83 m/s).
- 120 Hz integration is within 0.07 m of 240 Hz; 60 Hz is 0.21 m off → ball sub-steps at 120 Hz.
- Speed-bisection + angle sweep finds net-clearing arcs landing on target (err < 0.01 m) for float serves (≈16–23 m/s), jump serves (≈26 m/s), spikes (≈26–31 m/s).

**Bugs found while verifying (in my own first draft of the check):**
1. Solver minimised landing error at fixed speed → produced 62–68° lobs, not serves. Fixed: solve *speed* for a chosen angle.
2. Reported "ALL OK" while serves failed net clearance because arcs were hand-picked. Fixed: arc selection (flattest clearing arc / steepest capped attack arc).
3. Landing point overshot floor by up to dt·vx (≈0.25 m at 30 m/s). Fixed: interpolate to the floor contact point (also in `Ball._check_floor`).

**Written, NOT yet executed:** all GDScript (`scripts/**`, `tests/test_ball_physics.gd`, `scenes/main.tscn`, `project.godot`). Expect first-run syntax/API fixes.

**Known simplifications / remaining for Stage 1 sign-off:**
- Away team are stationary placeholders; home players move with joystick but have no actions beyond serve.
- Serve start is a fixed contact point above the server; no legality check (Stage 3).
- Net is a deflecting plane; no tape rolls/antenna.
- Players are capsules; no animation (Stage 9).
- Camera framing, UI sizes, preset costs, and FPS are unmeasured; need a device.
- `solve_clearing` cost in GDScript is unprofiled (worst case ≈ 36 angles × 18 iterations × ~150 steps); cache or coarsen if it spikes on low-end phones.

**Next:** run tests + scene in Godot; fix first-run issues; export a debug APK; then Stage 2 (receive/set/attack).

## 2026-12-08 — Stage 2: playable volleyball

**Built (GDScript, not yet run):** `MatchSim` (serve, reception/dig, set, attack incl. tip, block, rally scoring to 25 win-by-2,
rotation on side-out), `SimPlayer`, `SkillSet`, `RosterFactory`, new HUD with context buttons (SERVE/PASS/DIG/SET/SPIKE/FREE BALL/BLOCK,
TIP, DIVE), assist mode (auto-switch to the next contactor, auto-contact), serve/attack target zones, float/jump serve.
Stage 1 `Ball` and `PlayerActor` became pure views; physics and movement moved into the sim.

**Method:** the rally logic was written and run first as a Python twin (`tools/rally_ref.py`), then ported. The GDScript port has not
executed; `tests/test_match_sim.gd` + the `Tests` GitHub workflow will be its first run.

**Executed results of the Python twin (8 matches x 60 rallies, AI vs AI, equal teams):**
- All 480 rallies terminate; 2 sides split points 242/238.
- Attributes matter: away team with +0.12 on every skill won 53.1% of points (modest, see backlog).
- Outcome mix: kills 52.5%, dropped balls 22.5%, attack errors 6.9%, out attacks 4.0%, serve out 3.5%, aces 0.6%, block points 1.9%.
- Mean 9.9 contacts per rally; 42 of 480 rallies > 20 contacts (longest 40).

**Bugs found while verifying:**
1. Free ball played at the net had no net-clearing arc (angle cap 45 deg). Fixed: sweep to 75 deg, then fallback lob (`_over`).
2. Contact reach for set/overhead was too strict, making dropped balls 29%. Widened to 1.25 m (22.5% now).
3. First tuning pass gave 0 aces and 0.4% serve errors; serve targets made more aggressive and receivers' reaction delayed for serves (jump/float flight is hard to read).

**Known gaps / tuning backlog (honest):**
- Not realistic yet: aces 0.6% (real ~5%), serve errors 3.5% (real ~8-10%), dropped balls 22% (real <8%), rallies too long. Dropped balls are mostly
  bad digs that land beside the digger (cannot touch twice) with no teammate covering: needs a cover system (Stage 5 teammate AI).
- Teleport to formation after every point (no walking back).
- No libero, no overlap/rotation-order faults, no back-row attack fault, no substitutions, no double-contact/net-touch by players: Stage 3.
- Set distribution weights and block-read logic are fixed constants; tendencies/personality are Stage 4.
- Single set only; AI is the same for both teams (identity differences are Stage 4/5).
- Solver cost: serves/attacks run up to ~40 angle steps x 14 iterations of ~150 integration steps in GDScript. Unprofiled on phones.
- Camera framing/UI sizes/perf still unmeasured on a device.
- `.github/workflows/android.yml` is written from the godot-ci documentation and has never run; SDK/JDK paths inside the image may need adjusting from the first log.
