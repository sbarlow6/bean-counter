# Input drone performance

Godot 4.8 headless, fixed 60 Hz, 51,000 beans, standard sorters, stock drones and two standby slots. Each run warms up for 30 simulated seconds and measures 120 seconds (7,200 ticks). The baseline is the branch workspace immediately before the surface cache, angle search and reservation changes. The earlier committed flight implementation differs from this baseline.

Run the current version from the project root with `godot --headless --fixed-fps 60 --script res://tests/flight_throughput.gd -- --profile`.

The timer covers all drone updates together. The last column also includes active scoops and mound updates. Sorter inputs are emptied on delivery to isolate supply. Rendering, downstream sorting and input clearing are outside the measurements. A late tick here means the drone updates alone took at least 16,667 µs. These measurements do not predict rendered FPS.

| Version | Seed | Drones | Beans/min | Mean µs | P99 µs | P99.9 µs | Max µs | Late ticks | Mean with mound µs |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Before | 42 | 2 | 479 | 48.037 | 77 | 7710 | 15865 | 0 | 90.804 |
| Before | 42 | 3 | 664 | 81.907 | 132 | 8013 | 14833 | 0 | 144.964 |
| Before | 42 | 4 | 767 | 108.775 | 159 | 8642 | 31345 | 1 | 181.041 |
| Before | 137 | 2 | 467 | 48.808 | 63 | 7698 | 29644 | 3 | 92.57 |
| Before | 137 | 3 | 631 | 99.733 | 115 | 14925 | 35801 | 6 | 161.972 |
| Before | 137 | 4 | 780.5 | 106.823 | 145 | 10897 | 15917 | 0 | 186.421 |
| Before | 911 | 2 | 444 | 52.737 | 68 | 8036 | 31238 | 2 | 97.13 |
| Before | 911 | 3 | 693.5 | 103.988 | 120 | 25807 | 38414 | 10 | 174.015 |
| Before | 911 | 4 | 792.5 | 105.011 | 150 | 8067 | 21524 | 1 | 180.892 |
| After | 42 | 2 | 476.5 | 29.22 | 80 | 932 | 1430 | 0 | 76.303 |
| After | 42 | 3 | 653.5 | 43.122 | 110 | 966 | 1814 | 0 | 108.597 |
| After | 42 | 4 | 778 | 58.094 | 136 | 987 | 1467 | 0 | 130.525 |
| After | 137 | 2 | 467 | 26.032 | 61 | 952 | 1367 | 0 | 70.145 |
| After | 137 | 3 | 650.5 | 43.199 | 113 | 970 | 1414 | 0 | 108.907 |
| After | 137 | 4 | 755.5 | 60.704 | 149 | 1056 | 1928 | 0 | 141.199 |
| After | 911 | 2 | 442 | 26.935 | 66 | 950 | 1376 | 0 | 70.163 |
| After | 911 | 3 | 644.5 | 46.981 | 140 | 1331 | 2108 | 0 | 122.154 |
| After | 911 | 4 | 796.5 | 59.175 | 146 | 1150 | 1851 | 0 | 140.894 |
