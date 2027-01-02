# Rendered sorter benchmark

Run from the project root after importing the project in Godot 4.8. Use the
console executable so PowerShell waits for the report. Keep the window visible,
at its original size, with the same display refresh rate and VSync settings
across runs. Do not play another game instance during a comparison.

```powershell
$godot = "$HOME\Desktop\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe"
& $godot --log-file .godot/graphics-run.log --resolution 1280x720 --windowed --audio-driver Dummy -s tests/graphics_bench.gd
```

The real table runs with 52,000 beans, seed 812, and four each of Arduino,
optical and industrial sorters. Each has maximum speed, a rover and a flyer,
both fully upgraded. The machines alternate around a 33-unit ring and face
inward. They collect and deliver their own beans. Audio uses the dummy driver.
Player and camera poses are scripted, so keyboard movement and collision
correction are excluded. The simulation runs at normal speed.

After 90 simulation seconds of warm-up, eight 8-second legs cover the front
arc facing the sorters, a gap heading out, the rear arc facing in, then the
same rear arc looking out. The camera retraces the route in reverse. The first
interval of each leg is discarded. The FPS figure uses measured wall time.
A run can take longer than 154 seconds if the simulation falls behind.

Each run creates a timestamped directory under .godot with frames.csv and
summary.json. Save copies outside .godot before clearing the import cache.
The separate engine log is overwritten on each launch. Check it for errors.
The normal gameplay frame log is untouched.

```powershell
$runs = Get-ChildItem .godot -Directory -Filter 'graphics-*' | Sort-Object Name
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
