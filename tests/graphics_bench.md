# Rendered sorter benchmark

Run from the project root after importing the project in Godot 4.8. Use the
console executable so PowerShell waits for the report. Keep the window visible,
at its original size, with the same display refresh rate
across runs. Do not play another game instance during a comparison.

```powershell
$godot = "$HOME\Desktop\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe"
# Three sequential runs and an automatic comparison with the checked-in baseline
python tests/run_graphics.py $godot

# Single raw run without the Python wrapper
& $godot --log-file .godot/graphics-run.log --resolution 1920x1080 --windowed --audio-driver Dummy -s tests/graphics_bench.gd
```

## Reference and comparisons

The wrapper needs Python 3.9+ and Git. It records the branch, HEAD, working
tree status and benchmark script hash in both reports. It rejects engine
errors, invalid checks, mismatched environments and different sets of
views. Occlusion may differ across a comparison. Each timestamped directory
gets a fleet comparison.txt. The last also gets median.json and
median-comparison.txt. Deltas are (candidate / reference) - 1. A positive
FPS delta means faster, a positive time delta means slower. A zero reference
has no relative delta. The aggregate takes the median of each metric across
runs, including percentiles, without pooling raw frames. An unavailable
metric in any run stays unavailable. Use --runs 1 for a quick check.

To record a new reference on another machine, choose a fresh path.

```powershell
python tests/run_graphics.py $godot --record --baseline .godot/local-reference.json
python tests/run_graphics.py $godot --baseline .godot/local-reference.json
```

The benchmark requests disabled VSync and uncapped FPS in its own process.
Keep the window unobstructed and avoid competing workloads. The wrapper
leaves one engine log per run under .godot. Raw runs use the specified log.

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

The initial fixed_idle view looks inward from radius 39 behind the first
Arduino. It gets two seconds to settle and eight measured seconds before
the machines receive upgrades and vehicles. Tick zero starts the warm-up.

After 90 simulation seconds of warm-up, eight 8-second legs cover the front
arc facing the sorters, a gap heading out, the rear arc facing in, then the
same rear arc looking out. The camera retraces the route in reverse. The first
interval of each leg is discarded. The FPS figure uses measured wall time.
The all group includes only those eight moving legs.

Seven more eight-second stationary legs follow. fixed_front faces outward
from radius 25. fixed_rear, fixed_rear_optical and fixed_rear_industrial
face inward from radius 39 directly behind each design. fixed_gap looks
between two sorters. fixed_away faces away from the table. fixed_deliveries
looks inward from radius 47 during autonomous operation. overlapping_flights
is a subset of that view with at least two beans in flight, potentially from
one delivery. The run requires that subset to exist. Workload varies with
simulation timing. The fleet sequence lasts 220 simulation seconds.

## Interpreting the data

Viewport CPU and GPU render timings are independent, can overlap and may
arrive late. Avoid adding them or assigning a GPU spike to an exact tick.
Blank CSV cells and JSON null denote missing measurements. Timing sample
counts show coverage. Memory figures are engine counters in bytes sampled
once per second and held between samples, as is the count of visible
occluder nodes with resources. These are frame-weighted means. The bean
count in the CSV is the active prefix of the world MultiMesh before culling.
It does not count beans that actually reached the screen. Frame budget
percentages use the exact intervals for 120, 60 and 30 Hz.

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

## Pre-occlusion reference on Performance-occlusion

The checked-in graphics_baseline.json records three runs on game revision
a77f8fc with this benchmark pending commit, hence dirty=true. Only benchmark
files changed. Godot 4.8 debug, Windows OpenGL Compatibility, Ryzen 7 4800H,
GTX 1660 Ti, 1080p, VSync off, no frame cap, no occluders. All 84 action
checks passed in each run. Every measured fleet frame had both render times.

| View | FPS run 1 | Run 2 | Run 3 | Median FPS | Median p99 ms | CPU render ms | GPU render ms |
|---|---:|---:|---:|---:|---:|---:|---:|
| Moving route | 141.64 | 139.22 | 154.31 | 141.64 | 28.58 | 2.22 | 1.04 |
| Moving rear | 70.14 | 59.32 | 78.83 | 70.14 | 33.30 | 5.82 | 2.68 |
| Fixed Arduino rear | 81.25 | 76.99 | 77.03 | 77.03 | 27.42 | 5.59 | 2.27 |
| Fixed optical rear | 63.47 | 58.46 | 77.00 | 63.47 | 29.76 | 5.56 | 2.70 |
| Fixed industrial rear | 72.20 | 68.91 | 72.91 | 72.20 | 28.25 | 5.72 | 2.97 |

Render times are medians of per-run means. Check the fixed Arduino and
industrial rear views alongside the moving rear view given the observed
spread. The overlapping flight subset varied from 77 to 217 frames and
23 to 221 mean active flights. Treat it as a workload diagnostic. Compare
similar flight counts before attributing a timing change to rendering.
The earlier historical runs used a different protocol.
