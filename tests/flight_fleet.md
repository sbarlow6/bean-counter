# Input drone benchmark

Godot 4.8 stable, Windows, headless, fixed 60 Hz. Three seeds per scenario (42, 137, 911). The baseline is the working tree before this task, including the branch's uncommitted reservations, scoop, flight, and delivery work. Tests ran serially. Times are wall-clock CPU-side measurements, not rendered FPS. Simulated durations are in game seconds. Each cell shows baseline → revised. Means and P99s are averaged across seeds, maxima are the worst single sample, and late counts are summed. Differences in isolated spikes and small percentage changes can reflect host scheduling. Rates average individual run rates.

## Full headless game loop

Eight standard sorters with mixed drone speeds and alternating spare scoops start empty around 721 beans. Includes game updates, physics, sound triggers, sorting and test instrumentation. Sorted means deposited into sorter outputs. Output pickup and sale are outside this test. The last nonempty source tick approximates pile clearance. Completion is sampled once per game second. The batch rate includes startup and the last sorter finishing.

| Scenario | Sorted by 120 s | Pile clear (s) | All sorted (s) | Beans/min | Mean µs | P99 µs | Max µs | ≥16.67 ms |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 721 beans | 622.67 → 631.67 | 106.97 → 88.64 | 158.33 → 151.33 | 274.22 → 286.21 | 468.43 → 464.1 | 1299.33 → 1305 | 2915 → 3034 | 0 → 0 |

## Eight drones

Timed region includes fills, mound updates and drone steps. Production also runs live sorter ticks for 120 seconds with eight equipped fast sorters preloaded with 22 beans each. Its rate counts sorted output and both time columns show the observation window. Other cases empty inputs at landing and measure supply to that point. Recall removes 820 beans at 3.5 seconds. Refill restores them half a second later. Recall has no delivery. End means all idle for finite supply tests. Speeds vary by drone and every second drone has a spare.

| Scenario | Beans/min | Last delivery (s) | End (s) | Launches | Mean µs | P99 µs | Max µs | ≥16.67 ms |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 bean | 4.14 → 4.06 | 14.5 → 14.78 | 16.4 → 16.9 | 1 → 1 | 29.94 → 32.5 | 85.33 → 90.67 | 2408 → 2046 | 0 → 0 |
| 45 beans | 181.14 → 178.94 | 14.91 → 15.09 | 16.81 → 17.21 | 1 → 1 | 35.42 → 36.82 | 212.33 → 214.67 | 2517 → 1820 | 0 → 0 |
| 721 beans | 593.37 → 584.3 | 73.42 → 74.49 | 74.57 → 75.99 | 9.67 → 9.67 | 165.17 → 153.6 | 686 → 659.67 | 3299 → 2441 | 0 → 0 |
| Recall | 0 → 0 | 0 → 0 | 13.05 → 13.29 | 8 → 4 | 98.23 → 58.53 | 318 → 185.33 | 3066 → 1990 | 0 → 0 |
| Refill | 568.66 → 581.11 | 86.52 → 84.94 | 88.19 → 86.4 | 19 → 14.67 | 175.54 → 159.71 | 815.67 → 756.67 | 2987 → 2619 | 0 → 0 |
| Production | 362 → 408.33 | 120 → 120 | 120 → 120 | 14 → 16 | 339.47 → 402.47 | 1085 → 1143.67 | 4917 → 7000 | 0 → 0 |

## Sixteen drones

Same finite scenarios on a radius of 32 game units instead of 16. All 16 machines can request work. The number airborne depends on available beans, reservations and dispatch policy.

| Scenario | Beans/min | Last delivery (s) | End (s) | Launches | Mean µs | P99 µs | Max µs | ≥16.67 ms |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 721 beans | 582.03 → 624.59 | 74.84 → 69.26 | 76.1 → 70.81 | 9.33 → 9 | 184.56 → 171.49 | 818 → 819.33 | 4810 → 4247 | 0 → 0 |
| Recall | 0 → 0 | 0 → 0 | 13.58 → 13.35 | 9 → 4 | 114.96 → 71.47 | 331.67 → 204 | 4829 → 4411 | 0 → 0 |
| Refill | 590.1 → 574.62 | 83.6 → 85.67 | 84.92 → 87.11 | 19.33 → 14.67 | 204.33 → 179.61 | 946 → 921.33 | 3821 → 4718 | 0 → 0 |

## Full pile supply

51,000 beans, 30-second warmup and 120-second sample. Standard drones with immediate unloading. This existing microbenchmark manually advances updates without waiting for physics frames. Compare these costs within this table only. The first timing columns cover drone updates alone.

| Scenario | Beans/min | Mean µs | P99 µs | P99.9 µs | Max µs | ≥16.67 ms | With mound µs |
|---|---:|---:|---:|---:|---:|---:|---:|
| 2 drones | 461.83 → 459.83 | 28.36 → 27.96 | 85.33 → 81 | 1057.33 → 957.67 | 1857 → 1468 | 0 → 0 | 74.49 → 72.26 |
| 3 drones | 649.5 → 647.67 | 46.55 → 44.58 | 134.67 → 122 | 1250 → 1035.67 | 1859 → 1967 | 0 → 0 | 119.17 → 109.37 |
| 4 drones | 776.67 → 774.67 | 63.16 → 61.39 | 176 → 161 | 1143 → 1113.33 | 3011 → 1882 | 0 → 0 | 145.66 → 136.27 |

## What changed

- Dispatch reserves whole buckets as before. A first-in, first-out queue limits outstanding pickup reservations to four across the table. This allows one collector, two standby positions and a replacement. Returning drones no longer hold a pickup reservation. Player removal and a busy input drop queued requests.
- Equipped drones aim to cover estimated travel time plus two seconds of stock. The initial estimate is 18 seconds. Each successful trip contributes 25% of the next estimate, including one second for the initial pour. The reorder point cannot exceed half an input. Standard drones still need an empty jar. The cut is limited to the receiver's physical headroom even if the sorter stalls after dispatch.
- A blocked next output suppresses early replenishment when the hopper has no admitted beans. An unloaded input cannot predict the next bean's color. A full or partly carried reject load waiting on an occupied receiver gets a bounded 3.1-second retry opportunity. Existing reservations are never preempted.
- Holding drones recheck after three seconds or relevant traffic changes. Standby planning skips the drag height scan on low piles. Handoffs recheck actual routes. Crossing drones account for standby descent and new holding lanes check staged traffic. Recalled drones yield to intersecting active home routes.
- A source rover and a collecting drone check the same projected stream and bucket corridor, including a bucket lowering at standby. Empty flights ease into waypoint speed. Hoist impulse uses flight speed and payload. The last 30 beans use a slower sweep. Candidate filtering uses squared distance and avoids an inverse transform for round bucket openings.

## Regression results and limits

The baseline breached the clearance checks during seed 137 production. The closest body, bucket, cross and cable-centerline distances were 1.25, 1.19, 0.51 and 0.42 respectively. The revised fleet runs passed the 1.85, 1.50, 1.45 and 1.00 checks. Finite tests checked remaining stock, total delivered, docking, empty cargo and released reservations. The shared traffic test combined three machine tiers with four actual reject pours, a blocked output and a canceled reject request. It held consumption stopped after dispatch to check capacity. It staged the rover at the pile and reloaded it between pours, so it does not cover a sustained closed-loop factory with rover navigation.

Do not assume every layout improves. Full-loop completion changed from 172 to 144 seconds, 153 to 156 seconds and 150 to 154 seconds by seed. A smaller mean comes mainly from the first seed. Refill and single-load cases also show costs. The four-request ceiling was chosen for this traffic layout and has not been optimized for every table. FIFO protects eligible requests while queued. A fresh burst of requests still enters in machine update order. The route model uses geometry and state transitions, with no continuous collision solver. Separate scene and audio randomness can affect repeated runs even with the same trial seed.

Some headless runs report ObjectDB and resource warnings at shutdown on both versions. An earlier verbose traffic run identified audio playback objects. No rendered frame times or GPU costs were measured.

## Reproduction

Run from the project root with Godot 4.8. Check for PASS markers, timeouts, assertion failures and script errors as well as process exit codes. The fleet test checks simultaneous pickup body, bucket, cross and body-to-centerline distances. The centerline is a cable approximation. It does not validate every bridle, blade, mesh or dock. Infinite minimum separation means only one flyer was active at a time.

```sh
godot --headless --fixed-fps 60 --script res://tests/flight_frames.gd
godot --headless --fixed-fps 60 --script res://tests/flight_fleet.gd
godot --headless --fixed-fps 60 --script res://tests/flight_fleet.gd -- --large
godot --headless --fixed-fps 60 --script res://tests/flight_throughput.gd -- --profile
godot --headless --fixed-fps 60 --script res://tests/flight_shared.gd
godot --headless --fixed-fps 60 --script res://tests/flight_depletion.gd
godot --headless --fixed-fps 60 --script res://tests/flight.gd
godot --headless --fixed-fps 60 --script res://tests/flight_traffic.gd
godot --headless --fixed-fps 60 --script res://tests/flight_recall.gd
godot --headless --fixed-fps 60 --script res://tests/reject_traffic.gd
godot --headless --fixed-fps 60 --script res://tests/reject_transfer.gd
```

## Per-seed results

### frames pre

```csv
seed,sorted120,last_pickup_s,sorted_s,mean_us,p99_us,max_us,late
42,601,94.60,172.00,419.02,1218,2704,0
137,629,116.63,153.00,496.03,1315,2915,0
911,638,109.67,150.00,490.25,1365,2658,0
```

### frames post

```csv
seed,sorted120,last_pickup_s,sorted_s,mean_us,p99_us,max_us,late
42,641,81.83,144.00,479.65,1296,2745,0
137,628,79.35,156.00,455.22,1353,3034,0
911,626,104.75,154.00,457.42,1266,2471,0
```

### fleet pre

```csv
seed,case,beans,bpm,last_s,idle_s,launches,mean_us,p99_us,max_us,late,min_body,min_load,min_cross,min_cable
42,one,1,4.14,14.50,16.40,1,29.933,86,2408,0,inf,inf,inf,inf
42,tail,45,181.01,14.92,16.82,1,34.122,205,1935,0,inf,inf,inf,inf
42,mixed,721,665.88,64.97,66.50,9,172.486,720,3299,0,2.72,1.94,1.83,1.83
42,recall,0,0.00,0.00,13.12,8,97.287,289,2155,0,3.38,2.61,2.84,2.84
42,refill,820,571.21,86.13,87.35,19,192.119,970,2987,0,2.84,1.89,2.58,2.58
42,production,724,362.00,120.00,120.00,15,333.038,1032,4131,0,2.51,2.51,2.47,2.47
137,one,1,4.14,14.50,16.40,1,28.989,86,1904,0,inf,inf,inf,inf
137,tail,45,181.01,14.92,16.82,1,34.969,202,1822,0,inf,inf,inf,inf
137,mixed,721,557.23,77.63,78.38,10,156.180,661,2832,0,2.89,1.94,1.72,1.72
137,recall,0,0.00,0.00,12.92,8,103.325,422,3066,0,3.38,2.61,2.93,2.91
137,refill,820,570.43,86.25,88.15,19,171.239,708,2585,0,2.90,2.58,2.55,2.55
137,production,732,366.00,120.00,120.00,14,354.925,1209,4917,0,1.25,1.19,0.51,0.42
911,one,1,4.14,14.50,16.40,1,30.890,84,1830,0,inf,inf,inf,inf
911,tail,45,181.41,14.88,16.78,1,37.165,230,2517,0,inf,inf,inf,inf
911,mixed,721,557.00,77.67,78.82,10,166.847,677,2183,0,2.81,2.18,2.58,2.58
911,recall,0,0.00,0.00,13.10,8,94.081,243,2002,0,3.38,2.61,2.46,2.46
911,refill,820,564.33,87.18,89.08,19,163.249,769,2250,0,3.02,2.58,2.46,2.46
911,production,716,358.00,120.00,120.00,13,330.448,1014,4212,0,2.68,2.88,2.58,2.58
```

### fleet post

```csv
seed,case,beans,bpm,last_s,idle_s,launches,mean_us,p99_us,max_us,late,min_body,min_load,min_cross,min_cable
42,one,1,4.06,14.78,16.90,1,34.355,115,2046,0,inf,inf,inf,inf
42,tail,45,178.81,15.10,17.22,1,36.742,212,1797,0,inf,inf,inf,inf
42,mixed,721,649.87,66.57,68.68,9,155.854,636,2441,0,3.01,3.08,3.03,3.01
42,recall,0,0.00,0.00,13.33,4,57.481,191,1777,0,5.80,5.18,5.49,5.49
42,refill,820,535.75,91.83,93.03,15,149.295,720,2053,0,3.07,3.08,2.55,2.55
42,production,824,412.00,120.00,120.00,16,393.218,1131,3754,0,2.59,2.51,2.48,2.48
137,one,1,4.06,14.78,16.90,1,31.731,68,1701,0,inf,inf,inf,inf
137,tail,45,178.81,15.10,17.22,1,36.879,213,1740,0,inf,inf,inf,inf
137,mixed,721,554.50,78.02,79.22,10,155.867,704,2138,0,2.57,1.96,1.76,1.76
137,recall,0,0.00,0.00,13.22,4,58.422,179,1990,0,7.04,6.52,5.56,5.56
137,refill,820,609.04,80.78,81.85,14,162.690,809,2619,0,2.93,2.53,2.97,2.88
137,production,815,407.50,120.00,120.00,16,420.426,1234,7000,0,2.51,2.41,2.08,2.08
911,one,1,4.06,14.78,16.90,1,31.403,89,1759,0,inf,inf,inf,inf
911,tail,45,179.20,15.07,17.18,1,36.838,219,1820,0,inf,inf,inf,inf
911,mixed,721,548.52,78.87,80.07,10,149.075,639,2252,0,3.08,2.65,2.88,2.88
911,recall,0,0.00,0.00,13.32,4,59.680,186,1782,0,6.34,5.81,6.45,6.29
911,refill,820,598.54,82.20,84.32,15,167.133,741,2032,0,2.97,2.57,2.42,2.42
911,production,811,405.50,120.00,120.00,16,393.769,1066,5379,0,2.77,2.98,2.61,2.61
```

### large pre

```csv
seed,case,beans,bpm,last_s,idle_s,launches,mean_us,p99_us,max_us,late,min_body,min_load,min_cross,min_cable
42,mixed,721,529.28,81.73,82.67,10,179.131,813,3702,0,2.97,2.88,2.55,2.55
42,recall,0,0.00,0.00,13.58,9,116.272,332,4829,0,7.66,7.51,7.22,7.22
42,refill,820,563.25,87.35,88.50,19,189.421,924,3821,0,2.85,2.86,2.66,2.66
137,mixed,721,646.96,66.87,68.77,9,201.765,826,4810,0,3.14,2.56,2.30,2.30
137,recall,0,0.00,0.00,13.58,9,115.644,329,3270,0,7.45,6.96,7.22,7.22
137,refill,820,573.98,85.72,87.62,20,200.808,941,3773,0,2.98,2.86,2.64,2.64
911,mixed,721,569.84,75.92,76.85,9,172.786,815,3767,0,3.06,2.56,2.59,2.59
911,recall,0,0.00,0.00,13.58,9,112.975,334,3566,0,7.66,7.51,7.22,7.22
911,refill,820,633.07,77.72,78.65,19,222.758,973,3627,0,3.09,2.68,2.65,2.65
```

### large post

```csv
seed,case,beans,bpm,last_s,idle_s,launches,mean_us,p99_us,max_us,late,min_body,min_load,min_cross,min_cable
42,mixed,721,624.84,69.23,70.78,9,170.569,763,3899,0,2.96,3.04,2.98,2.96
42,recall,0,0.00,0.00,13.35,4,73.091,211,4310,0,7.51,7.19,7.26,7.26
42,refill,820,586.65,83.87,85.42,15,181.920,876,3638,0,3.33,3.36,3.14,3.14
137,mixed,721,625.75,69.13,70.68,9,169.216,747,3382,0,3.19,3.15,3.01,3.01
137,recall,0,0.00,0.00,13.35,4,70.869,209,4411,0,8.04,7.84,7.94,7.94
137,refill,820,581.79,84.57,86.12,15,182.493,936,3623,0,3.25,3.28,3.25,3.24
911,mixed,721,623.19,69.42,70.97,9,174.695,948,4247,0,3.03,3.12,3.10,3.03
911,recall,0,0.00,0.00,13.35,4,70.462,192,3755,0,8.21,8.03,8.16,8.15
911,refill,820,555.41,88.58,89.78,14,174.403,952,4718,0,3.02,3.09,3.04,3.02
```

### profile pre

```csv
seed,drones,beans_per_minute,mean_us,p99_us,p999_us,max_us,over_16ms,with_mound_us
42,2,476.5,29.215,92,936,1857,0,75.937
42,3,653.5,45.179,122,1051,1825,0,113.554
42,4,778.0,61.658,173,998,1454,0,137.485
137,2,467.0,26.847,75,1280,1523,0,72.138
137,3,650.5,46.096,130,1358,1760,0,114.936
137,4,755.5,64.076,171,1061,1837,0,149.139
911,2,442.0,29.006,89,956,1471,0,75.397
911,3,644.5,48.378,152,1341,1859,0,129.005
911,4,796.5,63.737,184,1370,3011,0,150.367
```

### profile post

```csv
seed,drones,beans_per_minute,mean_us,p99_us,p999_us,max_us,over_16ms,with_mound_us
42,2,442.5,29.063,85,957,1468,0,73.273
42,3,653.5,45.519,121,1004,1814,0,113.914
42,4,778.0,61.293,151,1044,1599,0,134.072
137,2,495.0,26.497,81,967,1374,0,70.199
137,3,633.5,45.590,127,1015,1525,0,110.487
137,4,779.5,62.579,182,1186,1817,0,140.713
911,2,442.0,28.308,77,949,1348,0,73.307
911,3,656.0,42.633,118,1088,1967,0,103.708
911,4,766.5,60.293,150,1110,1882,0,134.025
```
