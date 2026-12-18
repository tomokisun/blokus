# Shuffled-seat calibration

These measurements use the 28 published levels. The old [blue-only study](LONG_THINK.md#normal-tables-near-the-ceiling) describes the adoption experiment. The current app deals a welcome game in blue, then shuffles all four human colours in blocks of four. No adjacent games share a human colour. The other three seats receive a random permutation of the rival and the two other opponents.

## Base offsets

Run `swift run -c release KadoCalibration tune 8192 20261229` to generate [Calibrated.swift](../../Sources/KadoMatchmaking/Calibrated.swift). All offsets are in Elo relative to the profile. The table takes the nearest rated opponent for each role. An exact tie goes to the lower level.

| Mode | Rival | Other 1 | Other 2 | Selection games | Held-out games |
| --- | ---: | ---: | ---: | ---: | ---: |
| Normal | +50 | −25 | −210 | 163,040 | 49,152 |
| Relief | −20 | −130 | −200 | 129,696 | 49,152 |
| Welcome | −100 | −190 | −210 | 73,760 plus 147,456 opening checks | 49,152 |

The initial grid uses 160 games per distinct lineup. The best 48 candidates proceed to 1,536 games per distinct lineup. Normal tables get a third pass with increments of five Elo and 3,072 games per lineup. The objective weights squared deviations for first place, top two and points against the rival by 1.5, 1 and 0.75 respectively. Relief and welcome optimize first place. All three include a penalty for variation across proxies. Welcome also prioritizes the starting level, with a separate check of 16,384 games per distinct opening lineup.

The six proxies are levels 4, 7, 10, 13, 16 and 18. Each plays 8,192 independent evaluation games per mode. For each shuffled table this gives exactly 2,048 games per human colour and level. Tied places count for every tied player. A pairwise tie scores half a point. [Results by level and seat](Seating/base.csv) include all three placement measures in percent.

| Seat | Normal first | Normal top two | Against rival | Relief first | Relief top two |
| --- | ---: | ---: | ---: | ---: | ---: |
| Blue | 37.38% | 68.41% | 49.04% | 48.76% | 77.32% |
| Yellow | 30.75% | 62.04% | 43.14% | 41.52% | 72.13% |
| Red | 26.15% | 54.87% | 37.70% | 36.63% | 65.91% |
| Green | 21.00% | 47.54% | 31.91% | 31.07% | 59.90% |
| All | 28.82% | 58.22% | 40.45% | 39.50% | 68.81% |

The welcome proxy always opens as blue. First place reached 60.34% and top two reached 84.55% across the six proxies. The actual starting level, 980 Elo, drew levels 1, 2 and 1 and won 58.41% of 8,192 games. These are proxy outcomes. Human play may differ.

## At the ceiling

Run `swift run -c release KadoCalibration ceiling 192 20261230` to screen [nine lineups](Seating/ceiling.csv) with both the human proxy and the rival at level 28. Each has 48 games per human colour. The logged normal loss includes a rival term for comparison with the base optimizer. At the cap the rival cannot be stronger. We chose the closest match to the two normal placement targets, giving first place the same 1.5 weight, and the closest first-place rate for relief.

| Mode | Rival, other 1, other 2 | First | Top two | Against rival |
| --- | --- | ---: | ---: | ---: |
| Normal | 28, 28, 27 | 30.21% | 58.33% | 46.61% |
| Relief | 28, 28, 26 | 38.02% | 65.10% | 50.52% |

The [ceiling rule](../../Sources/KadoMatchmaking/UpperTables.swift) linearly interpolates the three target ratings between levels 27 and 28 and holds them fixed above level 28. The ordinary offset fit applies through level 27. Interpolation keeps each target nondecreasing and the rival at least as strong as each other opponent. The star identifies the featured opponent when the strongest level is shared.

## Independent checks

The screen above selects settings. Use `swift run -c release KadoCalibration validate-ladder 256 20261231` for fresh games at every anchor with those settings. [Skill validation](../../SKILL_VALIDATION.md) reports the separate paired study with ratings updated after each game.
