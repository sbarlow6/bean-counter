# Input drone collection order and loiter time

Godot 4.8 stable on Windows, headless at 60 fixed physics ticks per simulated second. Each pair shows the current branch working tree before this change → the revised scheduler. Trials used seeds 42, 137 and 911, with mixed speeds and alternating spare scoops. Eight drones started on a radius of 16 and sixteen on a radius of 32. Each fleet ran through both 721 and 2,400 beans. The supply test clears inputs on delivery, waits for actual physics frames, and ends after all drones dock. Wait statistics pool completed cuts. Throughput and timing columns average the trial values. Maxima are single observations. Timing includes fills, mound updates and drone steps, excluding measurement, unloading, rendering and downstream sorting.

## Wait per completed cut

The near-pile zone starts five game units beyond the mound radius. Loiter counts only ticks inside this zone below one unit per second in unassigned holding or assigned standby. Time from zone entry through scoop start also includes moving, descending, lining up and cable payout. Holding and standby are full state durations, including travel. Queued time starts on the first eligible tick at the pad. Requests withdrawn before launch and canceled trips are excluded from wait statistics.

| Seconds | Mean | P95 | Max |
|---|---:|---:|---:|
| Near-pile loiter | 9.64 → 5.66 | 22.37 → 8.28 | 44.48 → 9.27 |
| Zone entry to cut | 14.18 → 9.95 | 27.18 → 12.72 | 49.52 → 13.43 |
| Unassigned hold | 7.07 → 2.42 | 20.28 → 7.02 | 38.43 → 7.52 |
| Assigned standby | 9.40 → 9.07 | 12.62 → 11.97 | 15.05 → 15.70 |
| Launch to cut | 20.03 → 15.08 | 34.88 → 17.18 | 54.05 → 20.60 |
| Pad queue | 23.84 → 29.32 | 61.82 → 67.57 | 75.73 → 80.38 |
| Pad request to cut | 43.87 → 44.40 | 87.72 → 83.47 | 100.73 → 96.35 |

## Fairness and supply

A dispatch inversion counts each later launch that cut before a pending earlier launch. A zone inversion counts each later zone entry that cut before an earlier entry. A drone may enter the zone first while another already has a reserved position. Tied dispatch ticks use actual machine update order.

| Fleet / beans | Cuts | Dispatch inversions | Zone inversions | Mean loiter s | Max loiter s | Beans/min | Mean µs | P99 µs |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| All | 241 → 244 | 106 → 0 | 75 → 0 | 9.64 → 5.66 | 44.48 → 9.27 | 664.82 → 657.72 | 166.19 → 155.18 | 611.83 → 569.25 |
| 8 / 721 | 29 → 28 | 10 → 0 | 10 → 0 | 8.73 → 5.87 | 27.52 → 9.27 | 584.30 → 640.42 | 135.34 → 137.14 | 508.00 → 469.00 |
| 8 / 2400 | 93 → 94 | 41 → 0 | 41 → 0 | 12.01 → 6.47 | 44.48 → 9.07 | 717.67 → 716.17 | 173.24 → 159.40 | 547.67 → 516.33 |
| 16 / 721 | 27 → 28 | 10 → 0 | 5 → 0 | 6.78 → 4.38 | 24.22 → 9.25 | 624.59 → 574.95 | 157.46 → 144.48 | 710.67 → 644.00 |
| 16 / 2400 | 92 → 94 | 45 → 0 | 19 → 0 | 8.36 → 5.18 | 23.23 → 7.92 | 732.74 → 699.36 | 198.70 → 179.71 | 681.00 → 647.67 |

## Production and full-pile checks

The production check runs eight live sorters through 721 beans. Time to completion is sampled each game second. The profile advances a 51,000-bean pile with immediate unloading after 30 seconds of warmup for a 120-second sample. Its timing covers drone updates alone. These are CPU-side measurements and do not establish GPU performance.

| Workload | Beans/min | Mean µs | P99 µs | Worst µs |
|---|---:|---:|---:|---:|
| 8 sorters, full loop | 286.21 → 282.11 | 395.33 → 387.58 | 1014.00 → 1005.33 | 3638.00 → 4712.00 |
| 2 drones | 459.83 → 446.00 | 26.05 → 27.06 | 49.67 → 45.67 | 1673.00 → 1819.00 |
| 3 drones | 647.67 → 616.33 | 41.97 → 43.89 | 94.00 → 101.67 | 1775.00 → 1266.00 |
| 4 drones | 774.67 → 755.33 | 58.11 → 58.30 | 127.33 → 120.67 | 1938.00 → 1844.00 |

## Scheduler and tradeoffs

The table maintains collection order from reservation through cut completion or recall. A collector and two standby slots replace the previous four outstanding reservations. Followers awaiting a place leave the older approach clear, retain their priority across retries and match their approach to the aircraft ahead. Standby braking accounts for stopping distance. When a rover obstructs an unassigned drone for at least one second, a follower may claim a safe alternative during the retry window. A successful yield is limited to once per blocked trip. The separate queue test forces this exception and checks cancellation and promotion. No rover was present in the loiter benchmark.

Near-pile loiter fell by 41% on average and the longest observation fell by 79%. The reduction moves some waiting back to the pad. Mean total request-to-cut time rose by 0.53 seconds. In the 16-drone, 721-bean case, supply fell by 7.9%. The comparable 8-drone case gained 9.6%. Smaller loads and one additional flight can noticeably affect short trial rates. In one revised case (seed 42, 16 drones, 721 beans) an empty flight was recalled before cutting. It spent 4.43 seconds hovering near the pile and is excluded from the completed-cut statistics. The production check finished in 160, 144 and 157 seconds versus 144, 156 and 154 originally. All three stayed below the 16.67 ms headless frame budget. These are single runs per seed and layout. The measured maximum is not a hard bound.

The regression checks use geometric clearance estimates. They do not test every placement, the entire cable bridle, rendered motion or continuous obstructions. Some headless runs still log audio/resource warnings on shutdown.

## Reproduction

Run the following from the repository root. The loiter test prints individual trip records in ticks and fails for dispatch or zone inversions in scenarios without rover interference. Each TRIP row contains seed, fleet, initial beans, drone index, dispatch number, hold ticks, standby ticks, zone-to-cut ticks, launch-to-cut ticks, dispatch inversions, pad ticks, loiter ticks and zone inversions.

```sh
godot --headless --fixed-fps 60 --script res://tests/flight_loiter.gd
godot --headless --fixed-fps 60 --script res://tests/flight_queue.gd
godot --headless --fixed-fps 60 --script res://tests/flight_frames.gd
godot --headless --fixed-fps 60 --script res://tests/flight_throughput.gd -- --profile
```

## Individual trials

### pre loiter

```csv
seed,fleet,beans,cuts,bpm,mean_us,p99_us,max_us,min_trips,max_trips,min_body,min_bucket
42,8,721,9,649.87,138.96,478,2045,1,2,3.01,3.08
42,8,2400,31,733.94,178.48,554,2371,3,4,2.58,2.59
42,16,721,9,624.84,161.00,748,3211,0,1,2.96,3.04
42,16,2400,30,745.99,198.99,667,3725,1,2,2.55,2.31
137,8,721,10,554.50,139.56,596,2680,1,2,2.57,1.96
137,8,2400,31,705.54,172.13,515,2299,3,4,2.63,2.46
137,16,721,9,625.75,153.22,640,3159,0,1,3.19,3.15
137,16,2400,31,725.62,199.46,694,3326,1,3,2.64,1.96
911,8,721,10,548.52,127.50,450,1793,1,2,3.08,2.65
911,8,2400,31,713.52,169.11,574,2239,3,5,2.51,2.65
911,16,721,9,623.19,158.17,744,4219,0,1,3.03,3.12
911,16,2400,31,726.60,197.64,682,3291,1,2,2.68,2.09
```

### pre frames

```csv
seed,sorted120,last_pickup_s,sorted_s,mean_us,p99_us,max_us,late
42,641,81.83,144.00,392.01,932,2118,0
137,628,79.35,156.00,393.92,1141,3638,0
911,626,104.75,154.00,400.06,969,2434,0
```

### pre throughput

```csv
seed,drones,beans_per_minute,mean_us,p99_us,p999_us,max_us,over_16ms,with_mound_us
42,2,442.5,26.907,62,925,1673,0,66.430
42,3,653.5,42.860,102,948,1775,0,104.192
42,4,778.0,58.239,128,978,1062,0,126.679
137,2,495.0,24.889,42,965,1324,0,65.690
137,3,633.5,42.727,102,948,1302,0,100.009
137,4,779.5,59.248,135,1021,1938,0,135.571
911,2,442.0,26.340,45,914,1354,0,67.173
911,3,656.0,40.323,78,932,1756,0,95.152
911,4,766.5,56.856,119,980,1806,0,124.560
```

### verified loiter

```csv
seed,fleet,beans,cuts,bpm,mean_us,p99_us,max_us,min_trips,max_trips,min_body,min_bucket
42,8,721,9,658.78,133.08,411,1934,1,2,3.08,2.56
42,8,2400,31,705.25,160.69,544,2862,3,5,2.53,2.75
42,16,721,10,605.88,146.39,566,3145,0,2,3.05,3.16
42,16,2400,32,694.76,180.08,638,3059,1,3,2.56,2.94
137,8,721,9,659.28,149.60,574,2269,1,2,3.06,2.62
137,8,2400,31,701.75,155.56,489,2315,3,5,2.61,2.75
137,16,721,10,486.98,137.07,716,3410,0,1,3.03,3.14
137,16,2400,31,688.67,177.42,666,3092,1,2,2.59,2.96
911,8,721,10,603.21,128.75,422,1901,1,2,2.98,3.08
911,8,2400,32,741.50,161.95,516,2151,3,5,2.64,2.47
911,16,721,9,631.99,149.97,650,3366,0,1,2.68,2.75
911,16,2400,31,714.64,181.62,639,3061,1,2,2.56,2.90
```

### verified frames

```csv
seed,sorted120,last_pickup_s,sorted_s,mean_us,p99_us,max_us,late
42,614,97.45,160.00,360.43,911,2199,0
137,619,101.67,144.00,429.86,1138,4712,0
911,618,88.18,157.00,372.45,967,2905,0
```

### verified throughput

```csv
seed,drones,beans_per_minute,mean_us,p99_us,p999_us,max_us,over_16ms,with_mound_us
42,2,421.0,27.365,48,925,1819,0,65.161
42,3,613.5,44.612,106,988,1266,0,105.353
42,4,753.5,57.989,119,974,1844,0,129.633
137,2,477.5,27.009,47,920,1393,0,66.828
137,3,618.5,44.373,104,965,1116,0,108.220
137,4,767.5,58.491,119,982,1833,0,130.157
911,2,439.5,26.806,42,917,1293,0,66.312
911,3,617.0,42.684,95,939,991,0,97.984
911,4,745.0,58.414,124,978,1814,0,128.947
```
