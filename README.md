# Volleyball — Ultimate Volleyball Simulator (Android first)

Godot 4.3+ project. Design and roadmap: `docs/ARCHITECTURE.md`. Progress and honest status: `docs/DEVLOG.md`.

## Run
```
godot --path .                       # play (mouse emulates touch; arrow keys move)
godot --headless --path . -s tests/test_ball_physics.gd     # unit tests
python3 -I tools/physics_check.py    # Python reference for the ball model (no Godot needed)
```

## Stage 2 controls (you are blue, first to 25, win by 2)
Stick/arrows move the highlighted player. The big context button changes with the situation: SERVE, PASS/DIG, SET, SPIKE/FREE BALL, BLOCK.
TIP (when you can attack) and DIVE (when receiving) appear only when legal. TARGET cycles AUTO/zone for your serves and attacks.
SERVE toggles float/jump. ASSIST ON auto-switches to the next player to touch the ball and auto-contacts when the ball is in reach
(movement stays yours via the stick); OFF = you time every contact. SWITCH PLAYER, GFX (Low/Medium/High), NEW MATCH.

## Tests
```
godot --headless --path . -s tests/test_ball_physics.gd
godot --headless --path . -s tests/test_match_sim.gd
python3 -I tools/physics_check.py      # executed reference for the ball model
python3 -I tools/rally_ref.py          # executed reference for the rally logic (~2 min)
```
GitHub: `.github/workflows/tests.yml` runs all of the above on push; `android.yml` builds a debug APK artifact (download it from the Actions run).

## Android export (one-time setup)
Install Android SDK + JDK 17, Godot export templates, set paths in Editor Settings → Export → Android, then Project → Export → Android.
