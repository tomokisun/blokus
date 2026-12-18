# Shuffled-seat calibration

These measurements use the 28 published levels. The old [blue-only study](LONG_THINK.md#normal-tables-near-the-ceiling) describes the adoption experiment. The current app deals a welcome game in blue, then shuffles all four human colours in blocks of four. No adjacent games share a human colour. The other three seats receive a random permutation of the rival and the two other opponents, including in the first game.

## Base offsets

Run `swift run -c release KadoCalibration tune 8192 20261229`, then `swift run -c release KadoCalibration refine-normal 1024 20270105` to generate [Calibrated.swift](../../Sources/KadoMatchmaking/Calibrated.swift). All offsets are in Elo relative to the profile. The table takes the nearest rated opponent for each role. An exact tie goes to the lower level.

| Mode | Rival | Other 1 | Other 2 | Selection games | Held-out games |
| --- | ---: | ---: | ---: | ---: | ---: |
| Normal | +85 | −30 | −240 | 163,040 plus 417,792 refinement games | 49,152 |
| Relief | −20 | −130 | −200 | 129,696 | 49,152 |
| Welcome | −130 | −190 | −190 | 65,152 plus 114,688 opening checks | 49,152 |

The initial grid uses 160 games per distinct lineup. The best 48 candidates proceed to 1,536 games per distinct lineup. Normal tables get a third pass with increments of five Elo and 3,072 games per lineup. The objective weights squared deviations for first place, top two and points against the rival by 1.5, 1 and 0.75 respectively. Relief and welcome optimize first place. All three include a penalty for variation across proxies. Welcome also prioritizes the starting level, with a separate check of 16,384 games per distinct opening lineup.

The first exact-anchor pass gave +50, −25 and −210. Testing it across 28 anchors yielded 28.75% first and 56.88% top two. With ratings updated between games, first place reached 32.56%. The large swing exposed the importance of rounding to discrete opponent levels.

The refinement evaluates 800 combinations across levels 3–18 at five estimated ratings each. The offsets from each player's true rating are −60, −30, 0, +30 and +60 Elo. It minimizes the sum of the normal objective at the exact anchors and across all five estimates. The 408 distinct lineups each play 1,024 games. The loss dropped from 0.001669 to 0.000159. First and top two reached 29.93% and 60.51% at the anchors and 29.87% and 59.93% across the five estimates.

The separate base test uses `validate 8192 20270106`. The six proxies are levels 4, 7, 10, 13, 16 and 18. Each plays 8,192 independent evaluation games per mode. For each shuffled table this gives exactly 2,048 games per human colour and level. Tied places count for every tied player. A pairwise tie scores half a point. [Results by level and seat](Seating/base.csv) include all three placement measures in percent.

| Seat | Normal first | Normal top two | Against rival | Relief first | Relief top two |
| --- | ---: | ---: | ---: | ---: | ---: |
| Blue | 38.66% | 71.04% | 47.44% | 48.44% | 77.25% |
| Yellow | 32.24% | 64.81% | 41.44% | 42.06% | 72.52% |
| Red | 27.04% | 57.31% | 35.58% | 36.88% | 65.88% |
| Green | 22.71% | 51.37% | 30.84% | 31.31% | 58.40% |
| All | 30.16% | 61.13% | 38.82% | 39.67% | 68.51% |

The welcome proxy always opens as blue. First place reached 60.75% and top two reached 84.85% across the six proxies. The actual starting level, 980 Elo, drew a level-2 rival and two level-1 opponents. With the rival shuffled among yellow, red and green, the proxy won 60.28% of 8,192 games. These are proxy outcomes. Human play may differ.

## At the ceiling

Run `swift run -c release KadoCalibration ceiling 192 20261230` to screen [nine lineups](Seating/ceiling.csv) with both the human proxy and the rival at level 28. Each has 48 games per human colour. The logged normal loss includes a rival term for comparison with the base optimizer. At the cap the rival cannot be stronger. We chose the closest match to the two normal placement targets, giving first place the same 1.5 weight, and the closest first-place rate with only one maximum-level opponent for relief. The initial 28/28/26 relief table reached 38.02% in screening but only 31.64% in the first follow-up. Keeping two maximum-strength opponents did not reliably make this seat mix easier.

| Mode | Rival, other 1, other 2 | First | Top two | Against rival |
| --- | --- | ---: | ---: | ---: |
| Normal | 28, 28, 27 | 30.21% | 58.33% | 46.61% |
| Relief | 28, 26, 26 | 42.19% | 67.19% | 50.78% |

The [ceiling rule](../../Sources/KadoMatchmaking/UpperTables.swift) linearly interpolates the three target ratings between levels 27 and 28 and holds them fixed above level 28. The ordinary offset fit applies through level 27. Interpolation keeps each target nondecreasing and the rival at least as strong as each other opponent. The star identifies the featured opponent when the strongest level is shared.

## Independent checks

Use `swift run -c release KadoCalibration validate-ceiling 512 20270103` for the [independent ceiling check](Seating/confirmation.csv). The endpoint lineups depend only on the final targets. Changing the underlying normal offsets leaves these level-28 tests unchanged.

| Level-28 seat | Normal first | Normal top two | Against rival | Relief first | Relief top two |
| --- | ---: | ---: | ---: | ---: | ---: |
| Blue | 52.34% | 80.47% | 71.09% | 64.84% | 85.94% |
| Yellow | 35.16% | 78.12% | 60.55% | 45.31% | 78.91% |
| Red | 26.56% | 46.09% | 41.80% | 28.91% | 55.47% |
| Green | 22.66% | 39.06% | 39.06% | 20.31% | 45.31% |
| All | 34.18% | 60.94% | 53.12% | 39.84% | 66.41% |

The normal first-place rate exceeds the 30% target by 4.18 percentage points at the cap, where the rival has the same rating. Over 512 games per mode, relief raised first place by 5.66 points. With just 128 games per colour and mode, the smaller changes within one colour have substantial sampling error. For example, the observed first-place rate for green fell by three wins even though its top-two rate increased.


The screen above selects settings. Use `swift run -c release KadoCalibration validate-ladder 256 20270111` for fresh games at every anchor with those settings. [Skill validation](../../SKILL_VALIDATION.md) reports the separate paired study with ratings updated after each game.
