# Skill validation for the 26-level ladder

After three games, **2,645 of 3,120 profiles (84.78%)** were within 75 Elo of their reference. Results alone reached 404 (12.95%). The pooled sample cleared the 80% overall target and the 70% target for each of the 26 levels. The lowest rate was 73.33% at level 18.

The separate confirmation seed reached **886 of 1,040 (85.19%)**. Its games were reserved until after the mapping was chosen. They are excluded from the pooled column.

| Check | Seed | Profile pairs | Within 75 | Results alone | Median / p80 | Results median / p80 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Main, 25 games | 20261219 | 1,040 | 81.83% | 12.60% | 35.8 / 71.5 | 476.8 / 993.2 |
| Repeat, 5 games | 20261220 | 2,080 | 86.25% | 13.12% | 33.8 / 64.3 | 497.1 / 1001.8 |
| Confirmation, 5 games | 20261221 | 1,040 | 85.19% | 13.08% | 33.8 / 65.9 | 470.2 / 988.6 |

In 20,402 normal games after measuring, blue placed first 30.07% of the time, reached the top two 58.46% of the time and earned 40.38% of the points against the rival.

## Study design

The [reproduction commands](README.md#refit-and-validate-skill-after-a-ladder-change) run on macOS 27 in Release. The 26 fixed Elo ratings range from 800 to 2,357. The three sets of table offsets are unchanged. Blue plays first. Each simulation compares two new profiles with the same player and game seeds. One profile combines move quality with pairwise results. The other uses results alone. Each selects its own opponents as it learns.

There are four equally represented styles. One plays the calibrated policy throughout. Three independent variants simulate two consecutive weaker decisions in half of their games, a preference for larger pieces or a more cautious opening. Only unmodified players contribute to the training set. Each variant’s reference rating comes from separate games against known players with seats rotated. Each variant uses 4,480 reference games in the main check, 8,960 in the repeat and 4,480 in the confirmation. Their ratings have sampling uncertainty. These are computer players, so the measurements cannot establish accuracy for people.

Each level has 40 new profiles in the main check and 80 in the repeat. The pooled rates count successes out of 120 per level. The main check continues through game 25 to measure the usual table after the first five games. The repeat ends at game five. A success counts only if the estimate is within 75 Elo immediately after the indicated game.

## Reference and fit

The `territory-playout-v1` reference still uses the level-24 search without any Core AI calls. It evaluates all legal placements and plays a deterministic continuation for each contender when the selected move is on the shortlist. It records reply agreement and development scores as well. Forced moves are ignored. The network chooses moves only for level 25 or 26, including blue when it simulates those levels. It never scores blue’s decisions for the estimator.

Many strong alternatives receive lower scores from this reference than the level-24 choice. Giving all six territory levels a single monotone curve can pool distinct levels. The fit retains separate development and territory curves. Two refinements use evidence already in the record.

- Consistent reply choices distinguish the upper development players. From level 17, the standard policy usually examines several responses. A classifier estimates how much weight to give a curve fitted to levels 17–20. It uses reply agreement, precision and the frequency with which the chosen move reaches the 16-candidate development shortlist. It requires at least four reply observations and evidence spanning the opening and middle game.
- The higher policies often consider alternatives within a shortlist of 32 placements. The strength of this signal depends on the immediate loss and how the choice also ranked in the forecast. An alternative by itself can be a mistake. A second classifier checks for the precision characteristic of levels 23–26 before that signal moves the estimate toward the top of the ladder. Only the training step sees the level labels.

Both refinements are fitted inside each training fold. The runtime mapping sees only blue’s decisions. The subsequent rating update also accounts for the table and pairwise results. Sparse records stay on the general curves. The analyser identifier and the contents of saved decisions are unchanged.

The fit used 128 rounds of 28 games. Each round adds two sampled levels to the full ladder, forms seven quartets and rotates each through all four seats. Five-fold validation holds out entire rounds. The 3,584 games contained 61,953 blue moves before filtering. Held-out single-game RMSE was 75.23 Elo. Uncertainty is `sqrt(94973.62 / decisions)` Elo, or 77.04 for 16 informative decisions. Measuring adds a 40 Elo model-mismatch term in quadrature.

A concurrency check found that overlapping requests on one default-specialized Core AI function could return different outputs for identical inputs. The corrected arena gives each active request its own function pair until the tensors have been copied. Separate two-worker and four-worker fits produced byte-identical [Swift coefficients](Sources/KadoMatchmaking/CalibratedPerformance.swift) with SHA-256 `7b16e7967260d9f6c8331c48ed004b97cee73c3ae6ce042d90b85bc56b58a92f`. Only runs with isolated inference are included here. Concurrent validation jobs shared at most six game workers and six corresponding inference slots. Each game searched its candidates serially.

## Effect of the refinements

Replaying the same 3,584 games through the two-curve fit from `9893d66` and the final fit gives the following round-held-out root mean squared errors in Elo. The final replay exactly reproduced the generated Swift source.

| Base levels | Games | Two curves | Final mapping |
| --- | ---: | ---: | ---: |
| 1–20 | 2,755 | 80.88 | 78.00 |
| 21–26 | 829 | 95.78 | 65.18 |
| 25–26 only | 276 | 115.49 | 74.63 |
| All | 3,584 | 84.56 | 75.23 |

The main and repeat seeds helped diagnose the initial wider-search fit. At level 18, 35 of 41 game-three misses were underestimates. At level 21, 31 of 40 were overestimates. The revised reply and precision signals address those two failure modes. The classifiers, coefficients and uncertainty use only the original training rounds.

## Analysis budget

A serial Release run of `benchmark-skill 10 602` completed all 4,836 blue decisions across 280 games within the public 250 ms deadline on the development Mac. Latency was 0.30 ms at the median, 4.37 ms at p95, 6.47 ms at p99 and 8.71 ms at the maximum. A previous run under load had a maximum of 76.49 ms. Fitting and the original offline checks disable the analysis deadline to keep the samples independent of scheduling.

The app records timeouts, analysis errors and verification mismatches separately. Only timeouts qualify for one retry during the final board pause. The app gives all remaining work a shared 1.5 seconds and permits two simultaneous retries. Older saves with ambiguous failures retain those as unknown. A settled result stays final.

## Convergence with deadlines

The Release simulations below used the app’s 250 ms deadline for each blue decision. Settlement had a shared 375 ms on the Mac, allowing for four times that duration on a phone. These simulations time the analysis itself. They do not model device contention during play. Physical iPhone timing remains unmeasured.

| Mode and seed | Profiles | Games per profile | Within 75 at game 3 | Results alone | Within 75 at game 5 |
| --- | ---: | ---: | ---: | ---: | ---: |
| `validate-live 10 60148623` | 1,040 | 25 | 83.94% | 12.79% | 88.46% |
| `measure-live 20 75933` | 2,080 | 5 | 86.39% | 12.26% | 93.03% |
| Pooled | 3,120 | | 85.58% | 12.44% | 91.51% |

Across the two seeds the shares within 75 Elo after games one through five were 66.47%, 78.81%, 85.58%, 89.13% and 91.51%. Blue placed first in 30.71% of 20,388 normal games after measuring, reached the top two in 59.00% and scored 41.07% against the rival.

Level 19 was the only level below 70% at game three on these seeds. It reached 79 of 120, with 40 underestimates among 41 misses. The cautious opening reached 15 of 30. Replaying all 120 profiles without the deadline produced identical estimates, changes and next rivals after each of the five games. The sensitivity to opening style also appears in the original confirmation below.

Three more `measure-live` checks repeated the original main, repeat and confirmation seeds with 10, 20 and 10 profiles per style and level. The reported medians, p80s and shares within 75 matched the original offline checks for all five games on each seed. Across all five timed runs, 996,701 blue decisions in 57,200 games produced one timeout. The retry succeeded in 10.37 ms. There were no analysis errors or verification mismatches.

A Debug simulator game produced six timeouts in a single record. Replaying that record with the two concurrent retries recovered all six in 0.897 s on iPhone SE (3rd generation) and 0.896 s on iPhone 17 Pro Max. Both estimates matched the unlimited replay.

## Accuracy by level

The numbers 3, 5 and 25 identify the completed game. Rates are the share within 75 Elo. Unmodified covers the 30 regular profiles per level in the pooled sample. Median and p80 refer to absolute game-three errors in the main check. Confirmation uses 40 profiles per level, so a single extra success changes its level rate by 2.5 percentage points.

| Level | Elo | Main 3 | Repeat 3 | Pooled 3 | Confirmation 3 | Unmodified 3 | Median / p80 | Pooled 5 | Main 25 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 800 | 92.50% | 91.25% | 91.67% | 82.50% | 100.00% | 17.9 / 54.7 | 95.83% | 100.00% |
| 2 | 852 | 82.50% | 90.00% | 87.50% | 87.50% | 76.67% | 30.3 / 60.3 | 90.83% | 92.50% |
| 3 | 914 | 85.00% | 91.25% | 89.17% | 82.50% | 96.67% | 35.2 / 60.9 | 95.83% | 87.50% |
| 4 | 980 | 85.00% | 87.50% | 86.67% | 80.00% | 93.33% | 26.3 / 72.7 | 94.17% | 77.50% |
| 5 | 1,043 | 70.00% | 88.75% | 82.50% | 77.50% | 80.00% | 52.8 / 84.0 | 90.83% | 92.50% |
| 6 | 1,096 | 80.00% | 93.75% | 89.17% | 87.50% | 90.00% | 31.8 / 65.0 | 94.17% | 92.50% |
| 7 | 1,152 | 77.50% | 88.75% | 85.00% | 87.50% | 90.00% | 44.2 / 75.6 | 90.83% | 90.00% |
| 8 | 1,213 | 80.00% | 85.00% | 83.33% | 77.50% | 66.67% | 40.2 / 72.2 | 89.17% | 90.00% |
| 9 | 1,275 | 77.50% | 75.00% | 75.83% | 85.00% | 80.00% | 33.2 / 78.3 | 85.83% | 100.00% |
| 10 | 1,331 | 85.00% | 87.50% | 86.67% | 90.00% | 93.33% | 35.3 / 55.4 | 92.50% | 92.50% |
| 11 | 1,396 | 80.00% | 86.25% | 84.17% | 90.00% | 83.33% | 42.0 / 65.4 | 93.33% | 80.00% |
| 12 | 1,460 | 85.00% | 86.25% | 85.83% | 87.50% | 90.00% | 36.2 / 58.8 | 94.17% | 95.00% |
| 13 | 1,517 | 92.50% | 90.00% | 90.83% | 97.50% | 83.33% | 26.6 / 44.1 | 95.83% | 87.50% |
| 14 | 1,575 | 90.00% | 98.75% | 95.83% | 87.50% | 96.67% | 26.2 / 57.1 | 95.00% | 75.00% |
| 15 | 1,628 | 75.00% | 81.25% | 79.17% | 92.50% | 80.00% | 44.2 / 87.0 | 85.83% | 75.00% |
| 16 | 1,683 | 92.50% | 92.50% | 92.50% | 85.00% | 90.00% | 25.9 / 56.1 | 95.83% | 97.50% |
| 17 | 1,744 | 85.00% | 82.50% | 83.33% | 90.00% | 93.33% | 24.1 / 67.5 | 93.33% | 97.50% |
| 18 | 1,815 | 65.00% | 77.50% | 73.33% | 72.50% | 86.67% | 49.4 / 92.3 | 84.17% | 100.00% |
| 19 | 1,904 | 75.00% | 76.25% | 75.83% | 60.00% | 76.67% | 37.9 / 78.5 | 83.33% | 95.00% |
| 20 | 1,991 | 67.50% | 92.50% | 84.17% | 80.00% | 96.67% | 56.4 / 105.8 | 85.83% | 97.50% |
| 21 | 2,049 | 82.50% | 71.25% | 75.00% | 90.00% | 90.00% | 26.8 / 64.4 | 83.33% | 75.00% |
| 22 | 2,113 | 87.50% | 80.00% | 82.50% | 82.50% | 90.00% | 27.7 / 58.2 | 95.00% | 90.00% |
| 23 | 2,174 | 95.00% | 91.25% | 92.50% | 95.00% | 96.67% | 33.5 / 51.6 | 98.33% | 82.50% |
| 24 | 2,245 | 85.00% | 86.25% | 85.83% | 95.00% | 100.00% | 38.8 / 68.8 | 86.67% | 72.50% |
| 25 | 2,307 | 75.00% | 85.00% | 81.67% | 90.00% | 93.33% | 46.8 / 87.3 | 86.67% | 62.50% |
| 26 | 2,357 | 80.00% | 86.25% | 84.17% | 82.50% | 80.00% | 41.8 / 72.4 | 87.50% | 90.00% |

### Differences across smaller samples

We replayed the groups that fell below 70% in an individual check with their original seeds and reference fits. The repeat cleared 70% at every level. The two other checks have 10 profiles per style and level.

- In the main check, level 18 was in range in 26 of 40 cases. All 14 misses were underestimates. The larger-piece variant accounted for six of them. Its independently fitted reference was 1,873 Elo, 58 above the regular player. Its game-three estimate averaged 92.5 Elo below that reference.
- Level 20 reached 27 of 40 in the main check. All 13 misses were underestimates. Six came from clustered lapses and five from larger pieces. The latter variant's 2,055 Elo reference exceeded the top of the development curve (2,020). The regular and cautious players each reached 9 of 10. In the repeat, level 20 reached 74 of 80.
- On the reserved seed, level 19 reached 24 of 40, with 15 underestimates and one overestimate. The cautious variant reached 2 of 10. Its first four moves favor a shorter reach and its independently fitted reference was 1,957 Elo, 53 above the unmodified player. Its average game-three estimate fell 119.5 Elo short. The unmodified, lapse and larger-piece variants reached 6, 9 and 7 of 10 respectively. These results reveal sensitivity to opening style. The reserved seed was kept out of further tuning.

## Opponents and normal placements

The next rival was within one level of the rival selected at the reference Elo in 2,865 cases (91.83%) after three games and 2,993 (95.93%) after five. Both comparisons use the same normal or relief mode. Exact and near counts are out of 120. Near includes exact matches. Bias and SD describe single-game performance minus reference Elo in the main check.

| Level | Bias | SD | Game 4 exact | Game 4 near | Game 6 exact | Game 6 near | Normal games | First | Top two | Against rival |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | -19.2 | 35.2 | 40 | 107 | 45 | 111 | 772 | 23.58% | 50.39% | 31.99% |
| 2 | +19.6 | 65.5 | 68 | 108 | 76 | 110 | 770 | 24.55% | 49.35% | 29.29% |
| 3 | -24.5 | 78.2 | 58 | 111 | 73 | 115 | 781 | 24.33% | 53.14% | 34.51% |
| 4 | +12.4 | 88.3 | 45 | 103 | 50 | 112 | 785 | 27.26% | 54.39% | 35.54% |
| 5 | -2.5 | 85.8 | 56 | 110 | 68 | 116 | 771 | 26.46% | 59.01% | 37.09% |
| 6 | -16.7 | 91.6 | 55 | 108 | 60 | 115 | 778 | 26.09% | 57.07% | 36.38% |
| 7 | -13.6 | 92.1 | 49 | 106 | 57 | 111 | 785 | 30.06% | 58.85% | 38.34% |
| 8 | -4.0 | 92.1 | 53 | 108 | 53 | 114 | 790 | 25.70% | 58.48% | 37.03% |
| 9 | -19.1 | 89.9 | 44 | 98 | 61 | 110 | 788 | 28.30% | 59.90% | 37.37% |
| 10 | -8.7 | 88.7 | 49 | 111 | 65 | 114 | 783 | 28.22% | 56.07% | 38.51% |
| 11 | +16.1 | 86.6 | 51 | 106 | 60 | 119 | 788 | 26.40% | 57.36% | 35.85% |
| 12 | -21.4 | 82.8 | 47 | 104 | 53 | 110 | 786 | 27.86% | 56.11% | 36.96% |
| 13 | +8.1 | 78.6 | 54 | 114 | 62 | 117 | 791 | 27.05% | 57.14% | 37.61% |
| 14 | +5.9 | 79.8 | 57 | 116 | 66 | 114 | 786 | 31.42% | 59.54% | 39.63% |
| 15 | +40.6 | 82.6 | 56 | 110 | 43 | 116 | 774 | 24.55% | 51.94% | 34.04% |
| 16 | -6.0 | 93.6 | 69 | 116 | 88 | 120 | 784 | 26.28% | 55.87% | 37.37% |
| 17 | -19.4 | 92.1 | 68 | 114 | 71 | 118 | 790 | 29.49% | 60.00% | 38.23% |
| 18 | -39.5 | 92.8 | 40 | 109 | 47 | 116 | 790 | 32.15% | 61.65% | 39.94% |
| 19 | -29.7 | 86.7 | 35 | 112 | 58 | 114 | 791 | 35.52% | 61.69% | 45.20% |
| 20 | -48.8 | 58.5 | 68 | 109 | 73 | 112 | 787 | 35.20% | 61.88% | 46.76% |
| 21 | +21.7 | 86.0 | 62 | 102 | 64 | 112 | 783 | 32.95% | 57.34% | 39.46% |
| 22 | +4.4 | 78.7 | 51 | 111 | 72 | 118 | 788 | 32.74% | 59.77% | 40.42% |
| 23 | +22.1 | 48.4 | 40 | 120 | 33 | 120 | 785 | 30.06% | 54.14% | 37.52% |
| 24 | +41.1 | 52.1 | 104 | 118 | 105 | 119 | 782 | 30.43% | 56.91% | 44.76% |
| 25 | -33.7 | 93.3 | 114 | 115 | 117 | 120 | 795 | 45.53% | 75.09% | 69.12% |
| 26 | -47.0 | 80.1 | 115 | 119 | 118 | 120 | 799 | 48.56% | 75.72% | 69.52% |

Normal placement targets apply across the ladder. At the upper limit, the rival cannot be stronger than level 26 even when the usual +135 Elo offset would call for it. The top two levels therefore win more often than the overall target. Shared places count for every tied player. A pairwise tie with the rival counts as half a point. Normal games include only games 6–25 and exclude relief.

| Style | Normal games | First | Top two | Against rival |
| --- | ---: | ---: | ---: | ---: |
| Calibrated players | 5,080 | 29.35% | 57.97% | 40.12% |
| Clustered lapses | 5,113 | 29.69% | 57.74% | 39.20% |
| Larger pieces | 5,111 | 29.70% | 58.68% | 40.07% |
| Cautious opening | 5,098 | 31.52% | 59.44% | 42.12% |
| All profiles | 20,402 | 30.07% | 58.46% | 40.38% |
| Results only | 20,621 | 67.62% | 83.54% | 72.02% |

## Proxy variation

SE is the mean game-clustered standard error of each variant’s measured reference Elo across levels. Regular players use fixed ratings. All accuracy columns refer to game three.

| Style | Main SE | Repeat SE | Confirmation SE | Main | Repeat | Pooled | Confirmation | Results alone, pooled |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Calibrated players | — | — | — | 86.54% | 89.04% | 88.21% | 90.38% | 12.18% |
| Clustered lapses | 23.4 | 16.4 | 23.2 | 81.92% | 83.08% | 82.69% | 81.15% | 13.72% |
| Larger pieces | 22.7 | 16.2 | 22.8 | 81.15% | 85.38% | 83.97% | 83.85% | 11.92% |
| Cautious opening | 23.0 | 16.2 | 23.4 | 77.69% | 87.50% | 84.23% | 85.38% | 13.97% |
| All profiles | — | — | — | 81.83% | 86.25% | 84.78% | 85.19% | 12.95% |

## Convergence in the main check

After measuring, the mean absolute rating change was 9.94 Elo and the largest was 24.14. Of the 1,040 profiles, 0 crossed from more than 75 Elo on one side to more than 75 on the other at least twice from game three onward.

| Game | Median | p80 | Within 75 | Results median | Results p80 | Results within 75 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 51.6 | 103.7 | 66.15% | 540.1 | 1057.1 | 9.71% |
| 2 | 39.9 | 77.8 | 78.37% | 507.3 | 1023.7 | 11.44% |
| 3 | 35.8 | 71.5 | 81.83% | 476.8 | 993.2 | 12.60% |
| 4 | 34.4 | 65.5 | 85.58% | 443.5 | 959.9 | 13.56% |
| 5 | 31.0 | 61.6 | 87.69% | 423.1 | 927.8 | 14.13% |
| 6 | 31.9 | 61.4 | 89.04% | 407.5 | 911.4 | 15.00% |
| 7 | 32.3 | 59.8 | 89.71% | 390.9 | 895.7 | 15.48% |
| 8 | 32.2 | 58.7 | 89.52% | 383.3 | 879.9 | 16.63% |
| 9 | 30.9 | 58.4 | 90.38% | 367.7 | 863.2 | 16.92% |
| 10 | 32.1 | 57.9 | 90.67% | 354.6 | 847.2 | 17.40% |
| 11 | 31.7 | 58.7 | 90.10% | 341.9 | 831.0 | 18.65% |
| 12 | 30.9 | 59.8 | 90.10% | 331.3 | 815.4 | 19.33% |
| 13 | 30.1 | 59.1 | 89.71% | 318.7 | 798.9 | 20.00% |
| 14 | 31.2 | 59.9 | 90.10% | 303.2 | 783.1 | 20.58% |
| 15 | 30.9 | 59.3 | 90.29% | 294.7 | 767.0 | 21.44% |
| 16 | 31.7 | 59.2 | 89.71% | 285.6 | 750.7 | 22.69% |
| 17 | 32.5 | 58.5 | 90.38% | 270.5 | 734.3 | 23.17% |
| 18 | 31.7 | 59.0 | 90.19% | 258.6 | 718.6 | 23.56% |
| 19 | 32.2 | 60.0 | 90.10% | 249.5 | 702.7 | 24.04% |
| 20 | 31.7 | 61.1 | 89.62% | 239.2 | 686.6 | 25.29% |
| 21 | 32.1 | 60.4 | 89.62% | 226.9 | 670.4 | 27.12% |
| 22 | 32.1 | 61.2 | 90.29% | 215.8 | 653.9 | 27.60% |
| 23 | 32.2 | 61.6 | 90.19% | 205.7 | 641.9 | 28.27% |
| 24 | 31.9 | 61.3 | 88.94% | 195.5 | 626.4 | 28.85% |
| 25 | 33.2 | 60.7 | 87.98% | 188.3 | 610.0 | 29.33% |
