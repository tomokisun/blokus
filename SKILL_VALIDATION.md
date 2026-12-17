# Skill validation

The combined estimate was within 75 Elo after three games in **1,088 of 1,280 runs (85.00%)**, compared with **211 (16.48%)** for results alone. In 25,088 normal games after measuring, blue finished first 29.19% of the time and in the top two 58.94% of the time.

This snapshot covers the 20 calibrated levels from 800 to 1991 Elo. The [reproduction commands](README.md#refit-and-validate-skill-after-a-ladder-change) use separate seeds for fitting, validation and timing. All games ran in Release on the development Mac. These tests use computer proxies. Performance on human moves and iPhone latency remain unmeasured.

## Calibration and time

The fit used 5,120 rotated games. Holding out entire rounds gave a one-game RMSE of 85.41 Elo. Estimated performance uncertainty is `sqrt(120498.88 / decisions)` Elo. With 16 usable decisions that is 86.78 Elo. The five-game update adds 40 Elo of model mismatch in quadrature.

With the public 150 ms deadline, all **3,370 of 3,370 decisions** completed across 200 games. Serial latency was 0.0151 ms median, 1.3653 ms p95, 17.5960 ms p99 and 103.4214 ms maximum. The analyser throws on expiry, so callers can omit late results without waiting.

The offline fit disables the deadline for reproducibility. Three six-worker fits of 85,944 decisions each produced byte-identical Swift files. Their slowest decisions took 147.41, 211.17 and 199.37 ms. The deadline is cooperative and cannot guarantee when the OS schedules a suspended task.

## Held-out styles

Each style started 320 pairs of fresh profiles. Regular proxies used their calibrated ratings. Each other style used 5,120 independent, seat-balanced games to estimate its reference ratings. SE is the average game-clustered standard error of those references. Bias and SD describe signed single-game performance minus reference Elo across 32,000 games. The two success columns show the share within 75 Elo after game three.

| Style | Reference SE | Bias | SD | Combined | Results only |
| --- | ---: | ---: | ---: | ---: | ---: |
| Calibrated ladder | — | -3.2 | 85.9 | 87.81% | 16.25% |
| Clustered lapses | 18.7 | -14.2 | 92.4 | 85.00% | 18.44% |
| Large pieces | 18.4 | -18.0 | 85.3 | 81.88% | 15.62% |
| Cautious opening | 18.9 | -16.8 | 84.5 | 85.31% | 15.62% |
| All | — | -13.0 | 87.3 | 85.00% | 16.48% |

## Convergence

The two profiles in each of 1,280 pairs used the same game seeds and selected their own tables. The errors below are absolute Elo differences from the reference. The p80 error stayed between 50.4 and 53.6 Elo after measuring. After measuring, the mean absolute update was 9.9 Elo and the largest was 24.0. From game three onwards, 0 of 1,280 runs crossed from outside one edge of the ±75 band to beyond the other edge and back.

| Game | Combined median | p80 | Within 75 | Results-only median | p80 | Within 75 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 51.0 | 100.2 | 67.27% | 371.0 | 702.7 | 12.58% |
| 2 | 39.4 | 77.9 | 78.12% | 337.6 | 669.3 | 15.55% |
| 3 | 34.6 | 67.4 | 85.00% | 319.8 | 660.1 | 16.48% |
| 4 | 30.3 | 60.0 | 88.98% | 290.4 | 628.5 | 17.42% |
| 5 | 28.0 | 54.9 | 91.09% | 267.1 | 596.0 | 20.08% |
| 6 | 27.8 | 53.6 | 91.88% | 254.6 | 580.4 | 21.09% |
| 7 | 27.3 | 51.4 | 91.09% | 244.3 | 563.7 | 21.48% |
| 8 | 27.0 | 50.7 | 92.58% | 233.2 | 547.7 | 22.27% |
| 9 | 26.0 | 51.3 | 92.89% | 221.2 | 531.6 | 23.44% |
| 10 | 26.0 | 53.0 | 93.12% | 214.7 | 519.7 | 24.77% |
| 11 | 26.2 | 51.5 | 93.12% | 206.4 | 503.2 | 25.16% |
| 12 | 25.3 | 50.4 | 92.73% | 197.2 | 487.5 | 26.64% |
| 13 | 26.4 | 53.1 | 92.89% | 187.3 | 471.5 | 28.12% |
| 14 | 26.9 | 51.7 | 93.75% | 178.7 | 460.7 | 28.67% |
| 15 | 25.2 | 52.3 | 92.89% | 170.2 | 444.6 | 29.45% |
| 16 | 26.1 | 51.8 | 93.44% | 161.7 | 428.3 | 29.77% |
| 17 | 26.8 | 51.5 | 93.67% | 154.5 | 411.9 | 30.63% |
| 18 | 26.6 | 52.0 | 92.81% | 150.5 | 396.2 | 31.48% |
| 19 | 26.6 | 51.2 | 93.36% | 140.7 | 381.5 | 33.52% |
| 20 | 26.7 | 50.7 | 93.98% | 133.6 | 365.9 | 33.75% |
| 21 | 27.0 | 50.4 | 93.36% | 126.6 | 352.1 | 36.48% |
| 22 | 26.2 | 51.5 | 93.36% | 121.8 | 338.5 | 37.89% |
| 23 | 27.3 | 51.3 | 93.36% | 117.8 | 327.1 | 38.52% |
| 24 | 28.0 | 51.2 | 92.19% | 114.4 | 311.1 | 40.16% |
| 25 | 27.5 | 52.0 | 93.12% | 110.3 | 296.1 | 40.62% |

## Normal tables

These counts cover games 6–25 and exclude relief. Shared places count for both participants. Ties against the rival count as half.

| Style | Games | First | Top two | Against rival |
| --- | ---: | ---: | ---: | ---: |
| Calibrated ladder | 6,255 | 27.98% | 57.25% | 37.07% |
| Clustered lapses | 6,275 | 30.26% | 59.63% | 39.19% |
| Large pieces | 6,287 | 29.30% | 59.74% | 38.65% |
| Cautious opening | 6,271 | 29.23% | 59.13% | 39.20% |
| All | 25,088 | 29.19% | 58.94% | 38.53% |
| Results only | 25,309 | 57.90% | 78.68% | 63.55% |

### By starting proxy level

The rows pool 64 runs across all four styles at each base level. Levels 10, 18, 19 and 20 fell below 80% individually. At level 20 the single-game estimate averaged 66.3 Elo too low. There is also no stronger rival at the top of this ladder. Recheck this range when extending the scale.

| Level | Within 75 after game 3 | First | Top two | Against rival |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 100.00% | 25.02% | 52.89% | 32.84% |
| 2 | 90.62% | 25.90% | 55.54% | 35.34% |
| 3 | 92.19% | 25.62% | 55.79% | 33.36% |
| 4 | 85.94% | 27.00% | 59.05% | 36.26% |
| 5 | 84.38% | 27.66% | 59.55% | 36.13% |
| 6 | 90.62% | 27.82% | 56.52% | 35.41% |
| 7 | 85.94% | 27.56% | 59.11% | 37.14% |
| 8 | 84.38% | 29.44% | 57.28% | 37.73% |
| 9 | 89.06% | 28.17% | 59.78% | 38.19% |
| 10 | 78.12% | 28.04% | 60.13% | 38.68% |
| 11 | 89.06% | 27.38% | 56.90% | 35.44% |
| 12 | 84.38% | 28.45% | 57.21% | 37.42% |
| 13 | 96.88% | 31.06% | 58.87% | 39.22% |
| 14 | 95.31% | 27.98% | 57.87% | 37.77% |
| 15 | 85.94% | 27.87% | 56.45% | 34.84% |
| 16 | 81.25% | 28.61% | 59.52% | 39.08% |
| 17 | 81.25% | 29.48% | 59.75% | 39.78% |
| 18 | 73.44% | 28.79% | 60.85% | 37.08% |
| 19 | 76.56% | 39.32% | 65.35% | 48.58% |
| 20 | 54.69% | 42.36% | 70.08% | 59.76% |

## Independent check

With the model fixed, `swift run -c release KadoCalibration validate-skill 10 20261220` used fresh reference games and 800 new pairs of profiles. The three-game target held in 669 runs (83.62%) compared with 139 (17.38%) for results alone. Median and p80 absolute errors were 36.4 and 68.5 Elo compared with 311.5 and 625.4. No run crossed both sides of the band and back. Over 15,687 normal tables, first place was 29.43%, top two 59.71% and the score against the rival 39.50%.

| Style | Reference SE | Bias | SD | Within 75 after game 3 |
| --- | ---: | ---: | ---: | ---: |
| Calibrated ladder | — | -2.7 | 85.6 | 88.00% |
| Clustered lapses | 24.1 | -17.4 | 93.8 | 77.50% |
| Large pieces | 23.5 | -13.6 | 83.9 | 85.50% |
| Cautious opening | 23.8 | -22.7 | 85.5 | 83.50% |

The 80% criterion applies across the ladder. Clustered lapses fell below it in the independent check, and level 20 reached 75.00%. These subgroups need particular attention when the ladder grows.
