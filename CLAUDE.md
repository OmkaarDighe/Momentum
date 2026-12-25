# Momentum: notes for Claude

First-person grapple-swinging game. Godot **4.0 stable**, GDScript, Forward+. Everything is procedural: no art or audio files. See `README.md` for controls.

It is an original game: hero Wren, city Lanternfall. Keep it free of existing superhero names, logos and costumes.

## Where things are

| File | Job |
|---|---|
| `scripts/main.gd` | Builds the scene, input map, sky, HUD, restart |
| `scripts/player.gd` | All movement: swing physics, aiming, zip, wall running, crashes. Tuning values at the top |
| `scripts/swing_camera.gd` | First-person and chase cameras |
| `scripts/view_arms.gd`, `hero.gd` | First-person arms; full body and its shadow |
| `scripts/tether.gd`, `air_fx.gd`, `sounds.gd` | Line, dust and streaks, synthesized audio |
| `scripts/city.gd` | Endless city, built one block at a time |
| `scripts/time_of_day.gd` | Day, evening, night |
| `scripts/settings_menu.gd` | Pause menu, key rebinding, saving to `user://settings.cfg` |
| `scripts/game_over.gd` | Run stats, crash screen, best distance in `user://best.cfg` |
| `tests/` | `moves.gd` (checks), `bot.gd` (plays and measures), `times.gd` (time of day) |

## Decisions the user made

- One mouse button per hand. **No automatic aiming.** The line goes exactly where the crosshair is.
- Pressing slows time briefly to aim; the line fires when that window ends. Letting go early cancels.
- Simple graphics are fine. Swing feel matters most.
- High-speed impacts with walls or ground end the run.
- Remaining swing assists are marked `ASSIST` in `player.gd`. Those for wall pull, wall steering and ground clearance can be changed in settings.

## Things that will bite you

- `to_grid()` in `city.gd` and in `shaders/street.gdshader` must stay identical, or roads and buildings drift apart.
- Godot 4.0 cannot infer types from untyped values: write `var x: float = ...`, not `:=`. A parse error in one script stops the whole game, so do a short run first.
- `Engine.time_scale` drops while aiming. In 4.0 the physics tick count stays the same and `dt` shrinks. Use real time for anything the player waits on.
- 4.0 has no 3D physics interpolation, so visuals use `player.render_pos`.
- Node order in `main.gd` matters: hero, camera, arms, line.
- Tests use temporary settings files and must never touch the player's own.

## Testing

`GODOT` is the path to the Godot 4.0 executable. Run these from the repo root; they can run at the same time.

```
GODOT --headless --path . --fixed-fps 60 -- --moves          # 36 pass/fail checks
GODOT --headless --path . --fixed-fps 60 -- --bot            # follows a street for 75 s
GODOT --headless --path . --fixed-fps 60 -- --bot --turns    # same, with sharp turns
GODOT --path . --resolution 1280x720 -- --times --shots=DIR  # day, evening, night
```

Add `--shots=DIR` (an existing folder) to a windowed `--moves` or `--bot` run to save screenshots, and look at them: several bugs only showed up there. Headless runs print harmless `!m` mesh errors.

Last results: 36 of 36 checks pass. Bot crashes in 75 s: 1 following a street, 4 with sharp turns. About 113 fps at 1280x720 on an RTX 3050 laptop, measured before crashes were added.

## Not tested yet

- Key rebinding and most settings: run `--moves --menu`. This has never been run, so expect to fix the test too.
- Swings near the 130 m reach: run `--bot --long`. Also never run.
- Sound by ear, controller, comfort mode, and how crash limits feel to a person.

## Next

1. Run the two untested checks above.
2. **Mumbai map**, proposed but not yet approved: real streets and building outlines for about 2 x 2 km of Lower Parel and Worli from OpenStreetMap, chosen in settings beside Lanternfall. Many heights will need estimating. The game must credit "© OpenStreetMap contributors". Ask before starting.
3. Ideas: a new city layout each run, lines that wrap around corners, firing on button release.
