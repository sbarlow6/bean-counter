# Rendered sorter benchmark

Run from the project root after importing the project in Godot 4.8. Use the
console executable so PowerShell waits for the report. Keep the window visible,
at its original size, with the same display refresh rate and VSync settings
across runs. Do not play another game instance during a comparison.

```powershell
$godot = "$HOME\Desktop\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe"
& $godot --log-file .godot/graphics-run.log --resolution 1920x1080 --windowed --audio-driver Dummy -s tests/graphics_bench.gd
```

## Gameplay actions

The first table runs a checked sequence before the fleet test. It starts with
52,000 beans and 50,000 coins. Scripted poses move between stations. The
sequence calls the same movement, targeting and click routines as the game,
drives upgrade-tree clicks locally and uses control signals for menu choices.
It checks game state after actions. This does not test OS input routing or
screen-coordinate accuracy for each button.

- Walk in four directions, look, release the cursor, zoom, jump and double
  jump. The double-jump check temporarily sets the delivered count to the
  unlock threshold and restores it before any beans are handled.
- Pick, miss, recover and sort by hand, upgrade grab capacity, multi-grab,
  buy the pan, scoop, sort and unload matching colors.
- Buy and place all three sorter types. Take, set down, recover and dock
  jars and buckets. Exchange compatible shells, fill an industrial input,
  empty sorted output, pour rejects into an Arduino and return rejects to
  the source.
- Open machine panels, change color, gates, thresholds, idle dispatch and
  receiver, buy speed and vehicle upgrades, go back and close menus.
- Stand in front of a moving rover and check its traffic sensor. Follow
  the industrial reject delivery through the pour and check every loaded
  bean by identity in the optical input. Stand under the flyer's crossing,
  measure horizontal separation and wait for the refill.

The run stops on failed checks. See actions.json for checks, counts and
timings per stage, and actions.csv for individual frames. Stages include
travel, menu dwell and animation waits. Use the same report type on both
sides of a comparison. Headless mode only checks behavior and skips pointer
capture and zoom. Restart, debug shortcuts and disabled worker purchases
are outside the sequence.

```powershell
# Run the actions alone with graphics
& $godot --windowed --resolution 1920x1080 --audio-driver Dummy --log-file .godot/actions.log -s tests/graphics_bench.gd -- --actions-only
# Accelerated behavior checks
& $godot --headless --fixed-fps 60 --log-file .godot/action-check.log -s tests/graphics_bench.gd -- --actions-only
```

## Fleet route

A fresh table runs with 52,000 beans, seed 812, and four each of Arduino,
optical and industrial sorters. Each has maximum speed, a rover and a flyer,
both fully upgraded. The machines alternate around a 33-unit ring and face
inward. They collect and deliver their own beans. Audio uses the dummy driver.
Player and camera poses are scripted, so keyboard movement and collision
correction are excluded. The simulation runs at normal speed.

After 90 simulation seconds of warm-up, eight 8-second legs cover the front
arc facing the sorters, a gap heading out, the rear arc facing in, then the
same rear arc looking out. The camera retraces the route in reverse. The first
interval of each leg is discarded. The FPS figure uses measured wall time.
The route takes 154 simulation seconds in addition to the action sequence.

Each run creates a timestamped directory under .godot with frames.csv and
summary.json. Save copies outside .godot before clearing the import cache.
The separate engine log is overwritten on each launch. Check it for errors.
The normal gameplay frame log is untouched.

```powershell
$runs = Get-ChildItem .godot -Directory -Filter 'graphics-*' | Where-Object { Test-Path "$($_.FullName)/summary.json" } | Sort-Object Name
python tests/compare_graphics.py "$($runs[-1].FullName)/actions.json"
python tests/compare_graphics.py "$($runs[-1].FullName)/summary.json"
# With two completed runs, compare the newest against the preceding run
python tests/compare_graphics.py "$($runs[-2].FullName)/summary.json" "$($runs[-1].FullName)/summary.json"
```

Use at least three runs per version before interpreting small changes.
Compare p95 and p99 frame times, the percentage over 16.67 ms, and time per
physics tick. Each sorter category sums four machine tick calls including
vehicle work. These are subsets of machines_ms. The post-draw interval
includes engine and display waits and cannot isolate GPU time. View averages
are frame-weighted. Check loaded inputs, non-idle rovers and bean activity
in the CSV since deliveries can coincide with a particular leg.

## 1080p results, 2027-01-02

Godot 4.8 stable, OpenGL Compatibility, GTX 1660 Ti, 1920×1080.
The benchmark sets this window size and rejects other final sizes. The
game's normal window settings are unchanged. The baseline used bdf46e4
with the benchmark resolution change. Runs 3 and 4 used identical code.

| Run | Overall FPS | Overall p99 ms | Rear FPS | Rear p99 ms | Rear draw calls | Rear frames over 16.67 ms | Industrial ms/tick |
|---|---:|---:|---:|---:|---:|---:|---:|
| 1. Baseline | 85.51 | 36.94 | 44.29 | 50.63 | 3184 | 69.97% | 3.51 |
| 2. Bean LOD, belt batching, hopper and drop updates | 100.24 | 30.70 | 54.94 | 33.96 | 2930 | 51.60% | 2.68 |
| 3. Added fixed mesh batching | 109.88 | 30.19 | 70.83 | 35.03 | 2049 | 18.02% | 2.50 |
| 4. Repeat | 104.60 | 31.10 | 71.38 | 36.06 | 2028 | 23.51% | 2.58 |

The rear view improved consistently on both final runs. Individual slow
frames remain. Input loads and vehicle timings varied across runs, so
small differences cannot be assigned to a particular code change.
