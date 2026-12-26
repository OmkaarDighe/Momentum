# Momentum: notes for Claude

First-person grapple-swinging game. Godot **4.8 stable** (moved up from 4.0), GDScript, Forward+. Everything is made in code, with no audio files; the one art file is `assets/wren.glb`, built by `tools/make_wren.py`. See `README.md` for controls.

It is an original game: hero Wren, city Lanternfall. Keep it free of existing superhero names, logos and costumes.

## Where things are

| File | Job |
|---|---|
| `scripts/main.gd` | Builds the scene, input map, sky, HUD, restart |
| `scripts/player.gd` | All movement: swing physics, aiming, zip, wall running, crashes. Tuning values at the top |
| `scripts/swing_camera.gd` | First-person and chase cameras |
| `scripts/hero.gd`, `body.gd` | Decides the pose; puts the one rigged body into it for both views |
| `scripts/props.gd` | Loose things: spawning, grabbing, carrying, towing, throwing, breaking |
| `scripts/courier.gd`, `marker.gd` | Delivery jobs; the on-screen pointer to them |
| `tools/` | Blender scripts: `make_wren.py` builds the body, `view_pose.py` draws saved poses |
| `scripts/tether.gd`, `air_fx.gd`, `sounds.gd` | Line, dust and streaks, synthesized audio |
| `scripts/city.gd` | Endless city, built one block at a time |
| `scripts/time_of_day.gd` | Day, evening, night |
| `scripts/settings_menu.gd` | Pause menu, key rebinding, saving to `user://settings.cfg` |
| `scripts/game_over.gd` | Run stats, crash screen, best distance in `user://best.cfg` |
| `tests/` | `moves.gd` (checks), `bot.gd` (plays and measures), `times.gd` (time of day) |

## Decisions the user made

- One mouse button per hand, and the hands are fully independent: each has its own aim, slow-motion clock and cooldown. **No automatic aiming.** The line goes exactly where the crosshair is.
- Press: the hand reaches out and time slows. Let go: it fires. Slow motion running out never fires by itself. The line then holds with no button down.
- Pressing a hand that is on a line drops the line and starts aiming again; a quick tap only drops it.
- Hands also grab things with the same press and let go. Holding something: press winds up, let go throws, a tap drops it.
- A slingshot needs both hands aiming together. A quick left-right swap must never trigger it.
- Hand over: when the other hand catches a wall, the first line lets go.
- A shot across the body (right hand, left wall) whips you in toward that wall; the same-side hand swings wider (`line_cross`, `_whip`).
- Looking alone steers, in the air and on the line, but not while aiming (`_carve`).
- Automated tests must run headless: never open a window on the user's screen.
- Simple graphics are fine. Swing feel matters most.
- High-speed impacts with walls or ground end the run.
- Remaining swing assists are marked `ASSIST` in `player.gd`. Those for wall pull, wall steering and ground clearance can be changed in settings.

## Things that will bite you

- `to_grid()` in `city.gd` and in `shaders/street.gdshader` must stay identical, or roads and buildings drift apart.
- Godot 4.0 cannot infer types from untyped values: write `var x: float = ...`, not `:=`. A parse error in one script stops the whole game, so do a short run first.
- `Engine.time_scale` drops while aiming. In 4.0 the physics tick count stays the same and `dt` shrinks. Use real time for anything the player waits on.
- 4.0 has no 3D physics interpolation, so visuals use `player.render_pos`.
- Node order in `main.gd` matters: hero, camera, props, body, line.
- Physics is Jolt. Its ground plane is only 2 km wide, so `city.gd` moves it with the player.
- Collision layers: 1 city, 2 player, 4 props, 8 props that stop the player (cars), 16 lamp posts (aiming only).
- After changing `make_wren.py`, rebuild: `blender --background --python tools/make_wren.py`
- Tests use temporary settings files and must never touch the player's own.

## Testing

`GODOT` is the path to the Godot 4.0 executable. Run these from the repo root; they can run at the same time.

```
GODOT --headless --path . --fixed-fps 60 -- --moves --menu   # all pass/fail checks, settings included
GODOT --headless --path . --fixed-fps 60 -- --bot            # follows a street for 75 s
GODOT --headless --path . --fixed-fps 60 -- --bot --turns    # same, with sharp turns
GODOT --path . --resolution 1280x720 -- --times --shots=DIR  # day, evening, night
```

`--things` (30-odd checks of the body, props, slingshot, lamp posts and deliveries) runs like `--moves`. To look at poses without a window: run it with `--poses=DIR`, then `blender --background --python tools/view_pose.py -- OUT DIR/*.json`.

Add `--shots=DIR` (an existing folder) to a windowed `--moves` or `--bot` run to save screenshots, and look at them: several bugs only showed up there. Headless runs print harmless `!m` mesh errors.

The bot also takes `--cross` (reach across the body every time) and `--seed=N`.

Last results: all `--moves --menu` (56) and `--things` (31) checks pass. Bot crashes in 75 s over 4 seeds: 1 to 3 following a street, 3 to 6 with sharp turns, 1 to 5 with `--cross`. About 113 fps at 1280x720 on an RTX 3050 laptop, measured before crashes were added.

## Not tested yet

- Swings near the 130 m reach: run `--bot --long`. Also never run.
- How any of it feels to play since the independent hands, and how the props, balconies and HUD look: checked headless only. The body's poses were looked at in Blender.
- Sound by ear, controller, comfort mode, and how crash limits feel to a person.

## Next

1. Tune from the user's play test: whip strength, look steering, throw speed, body.
2. **Mumbai map**, proposed but not yet approved: real streets and building outlines for about 2 x 2 km of Lower Parel and Worli from OpenStreetMap, chosen in settings beside Lanternfall. Many heights will need estimating. The game must credit "© OpenStreetMap contributors". Ask before starting.
3. Ideas discussed: trick combos, drones to knock down, ghost races, a new city layout each run, lines that wrap around corners.
