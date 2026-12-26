# Momentum

A first-person grapple-swinging game made in Godot 4. You are Wren, a rooftop courier in Lanternfall, an endless city of curving streets. Each mouse button is a hand: hold to slow time and aim, let go to fire, tap to drop the line.

The city, the animation and the sounds are all made in code. The one art file, Wren's body, is built by a script (`tools/make_wren.py`, needs Blender).

## Run it

1. Install [Godot 4.8](https://godotengine.org/download/) (standard version).
2. Clone the repo: `git clone https://github.com/OmkaarDighe/Momentum.git`
3. In Godot, choose **Import**, pick `project.godot`, then press **F5**.

## Controls

| Key | Action |
|---|---|
| Left / right mouse | Left / right hand: hold to aim, let go to fire. On a line: tap to drop it, or hold to aim again |
| Mouse | Look, and steer in the air and on the line |
| W, S | Gain speed, brake |
| A, D | Steer |
| Space | Jump, or leap off the line |
| E | Zip to where you aim |
| Ctrl or C | Dive |
| R | Restart |
| V / B / H | Chase view / comfort mode / hide help |
| Esc | Pause and settings |

Keys can be changed in the settings. A controller is mapped but untested.

## Things you can grab

The streets and roofs are full of loose things. Aim a hand at one and let go: the line pulls it in. Then hold to wind up and let go to throw, or tap to drop. Each hand works alone, so you can swing on one and throw with the other.

- **One hand:** bottles, balls, cones, bags, signs, crates
- **Both hands:** bins, benches, scooters
- **Tow only:** parked cars

Flying or flicking the view as you throw adds speed. Carrying weight slows you down.

## Deliveries

Follow the marker to a parcel, pick it up, and get it onto the lit balcony. A long throw pays more than walking it in. Some parcels are fragile, heavy or on a timer. Turn jobs off in the settings if you just want to swing.

## Slingshot

Hold both hands, aim, and let both go within a moment of each other at two walls. Hold S to pull back, let go of S to launch where you look. Space drops you.

## How to swing well

- Aim high and ahead, at a wall beside the street. Aim at the sky or out of reach and you miss.
- Drop the line about halfway up the far side of the arc for a clean release and a speed boost.
- Fire the other hand mid-swing to swap lines.
- Reach across your body (right hand, left wall) to whip in toward the wall. Use the same-side hand for a wider arc.
- Only speed straight into a surface hurts. Skimming a wall is safe; flying into one ends the run.
