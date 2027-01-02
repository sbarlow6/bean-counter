# Ground delivery benchmark

Godot 4.8 stable, Windows headless. Compare ce65429 with the rover overhaul.
Run the same script in each tree after project import, three times per version.

    godot --headless -s tests/rover_bench.gd
    godot --headless -s tests/rover_traffic.gd

The benchmark simulates 120 seconds at 60 Hz with seed 812. Industrial machines
form a ring 33 units from the source. A moving player crosses the routes.
Each idle rover receives 40 rejects from the 8,000-bean source. The benchmark
counts beans restored to the source, including partially delivered loads, and
checks the final source, jar and in-flight counts sum to 8,000. This measures
delivery capacity under continuous demand, independent of sorting speed.

A delay is a distinct rover spending over 25 seconds on a single outbound or
return leg, including source access waits. Unresolved means still on such a leg
at cutoff. All flagged baseline legs recovered. Counts matched across repeats.

| Rovers | Beans before / after | Round trips | Delayed | Unresolved | Longest leg (s) |
|---|---|---|---|---|---|
| 1 | 200 / 200 | 5 / 5 | 0 / 0 | 0 / 0 | 8.80 / 8.07 |
| 6 | 1320 / 1360 | 30 / 31 | 0 / 0 | 0 / 0 | 20.05 / 12.80 |
| 12 | 1960 / 2240 | 45 / 50 | 2 / 0 | 0 / 0 | 29.00 / 24.82 |

Median of three runs in microseconds per fleet tick. Timing wraps all rover
step calls including jar animation. Refills, mound updates, rendering and
the rest of the game loop are excluded.

| Rovers | Mean before / after | p95 | p99 |
|---|---|---|---|
| 1 | 50.1 / 33.9 | 89 / 87 | 2168 / 115 |
| 6 | 336.8 / 247.8 | 2349 / 393 | 2693 / 635 |
| 12 | 748.0 / 574.9 | 2923 / 990 | 5290 / 1476 |

The separate traffic suite checks head-on, crossing, corner, occupied dock,
forced contact, faster follower, moving cart and narrow gap scenarios at
30, 60 and 120 Hz. All 24 completed. The fixed benchmark layout and seed
make comparisons repeatable but cannot establish worst-case performance for
other factory layouts or predict rendered FPS.
