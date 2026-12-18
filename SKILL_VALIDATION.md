# Skill estimation across four seats

**2,758 of 3,360 profiles (82.08%)** were within 75 Elo by game three. After measuring, the player finished first in 30.32% and in the top two in 59.58% of 21,963 normal games. Level 19 was the only pooled group below 70%. Its [matched replays](#level-19) show a systematic underestimate.

[The calibration commands](README.md#refit-and-validate-skill-after-a-ladder-change) reproduce the fit and both live checks. The study covers all 28 levels from 800 to 2,508 Elo. Every level through 26 keeps its previous rating. See [table calibration](Training/Results/SEATING.md) for independent games at fixed ratings.

## Fitting move quality

`fit-skill 256 20261228` produced 7,168 games, 28,672 individual performances and 488,294 decisions. Each round puts all 28 levels in seven groups and rotates each group through all four colours. Every third round mixes the whole ladder. In local rounds the two levels on either side of each group boundary shuffle. This keeps the distance between any two local players below eight levels. The original circular schedule put the champion in the same local group as level 1 in 272 of its first 512 observations.

| Human colour | Games | Decisions |
| --- | ---: | ---: |
| Blue | 7,168 | 124,786 |
| Yellow | 7,168 | 123,291 |
| Red | 7,168 | 120,888 |
| Green | 7,168 | 119,329 |

The level-24 analyser uses the pre-move position. It compares each choice with the immediate evaluations, reply searches and forecasts. Only the selected player's distinct, informative decisions count. Stronger policies can accept an immediate loss to pursue an alternative in the wider, 32-candidate shortlist. The upper model uses the frequency and cost of these alternatives across phases. It requires evidence from the early, middle and late turns to distinguish levels 25–28. With fewer observations, it uses the pooled estimate. The model has no input for the table rating or opponent levels.

Five validation folds hold out whole rounds. Each level contributes 1,024 held-out estimates, including 256 in each colour. The two classifiers control the weight of the deep curve. The training pass adjusts the reference curve by its weighted error and fits a shared intercept change for the classifiers. This preserves the mean of the deep players after bounding the prediction. The largest permitted performance is 2,551.5 Elo. A second run with three game workers reproduced all input observations and the [generated calibration](Sources/KadoMatchmaking/CalibratedPerformance.swift) byte for byte.

The estimated uncertainty of a performance uses the number of decisions and how much the applicable curves disagree. At each blend, the variance is the weighted average of both component variances plus the weighted squared distance between their ratings. Regressing squared held-out error times decision count on this variance gives a baseline of 96,421.52 and a slope of 9.2766. Divide the fitted variance by decision count and take the square root for the standard deviation in Elo. At 16 decisions with complete agreement this gives 77.63 Elo.

### Upper-level prediction errors

These are individual games against the fit schedule. Bias is predicted performance minus published Elo. SD describes variation in that signed error.

| Level | Elo | Bias | SD |
| ---: | ---: | ---: | ---: |
| 21 | 2,049 | +45.9 | 123.1 |
| 22 | 2,113 | +12.5 | 101.1 |
| 23 | 2,174 | +30.9 | 37.6 |
| 24 | 2,245 | +31.4 | 43.7 |
| 25 | 2,307 | +30.6 | 89.3 |
| 26 | 2,357 | +8.9 | 98.4 |
| 27 | 2,421 | −19.5 | 104.5 |
| 28 | 2,508 | −44.3 | 95.0 |

Centering the blend improved the biases at 27 and 28 from −34.7 and −58.5 Elo. The overall root mean square error of one performance rose slightly from 87.21 to 87.45 Elo. We preferred this tradeoff after checking how estimates combined. In an exploratory comparison using three separate rounds in the same held-out fold, the root mean square error after three performances fell from 52.98 to 50.23 Elo with the centered blend and calibrated uncertainty. These development samples reuse observations. The independent acceptance runs below play new games and update the rating from both performances and results.

## Analysis budget

The fit runs without a deadline. Replaying the same decisions produced the same generated coefficients with three and four workers. Across the two runs the median was 0.37–0.40 ms and p99 was 7.96–10.28 ms on the development Mac. The largest unbounded observation was 1,128.49 ms. The live comparison uses the app’s 250 ms wall-clock deadline for each decision by the human proxy. A timeout allows one retry from the original position during settlement, with two concurrent retries at most and 375 ms total on the Mac. The app allows 1.5 seconds for that work. Analysis errors and verification mismatches are ineligible for retries.

The game policies use their fixed work budgets in the simulation. The timers cover decision analysis. The simulation does not model phone contention or the animations. The iPhone timing allowance remains an estimate.

## Convergence with deadlines

Both seeds pair the adaptive profile with a results-only profile. They share the same human colour, computer roles and game seed at each step and select their next levels independently. The first game is blue with shuffled opponents. Every subsequent block of four games contains all four colours, with different colours across block boundaries. The analysis deadline and retry policy are active for every adaptive decision.

There are four equally weighted styles. The ordinary ladder uses published ratings. The three variants model occasional two-turn lapses, a preference for larger pieces and shorter reach in the first four moves. They never enter training. Each variant gets a fresh reference Elo from rotated games against fixed anchors, with 160 games per level in the main check and 320 in the repeat. Reference errors cluster the three pairwise observations by game. Each accuracy measure counts absolute rating error of at most 75 Elo, including both boundaries.

| Run | Profiles | Games each | In range at 3 | Results only at 3 | In range at 5 |
| --- | ---: | ---: | ---: | ---: | ---: |
| `validate-live 10 20270115` | 1,120 | 25 | 922 (82.32%) | 11.25% | 87.05% |
| `measure-live 20 20270117` | 2,240 | 5 | 1,836 (81.96%) | 10.76% | 89.11% |
| Combined | 3,360 | | 2,758 (82.08%) | 10.92% | 88.42% |

The adaptive players made 680,928 decisions in 39,200 timed games. All returned before the deadline. There were no analysis errors or verification mismatches. Tests separately exercise expired decisions, cancellation and the shared retry cap.

| Completed games | Median absolute error | 80th percentile | Within 75 Elo | Results alone |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 55.17 | 108.40 | 63.15% | 9.35% |
| 2 | 41.05 | 81.92 | 76.34% | 10.27% |
| 3 | 35.61 | 71.44 | 82.08% | 10.92% |
| 4 | 33.61 | 65.73 | 85.71% | 12.32% |
| 5 | 31.20 | 61.24 | 88.42% | 13.60% |
| 25, main only | 29.0 | 55.4 | 90.45% | 22.77% |

At game three the next rival matched the rival at the reference rating in 45.74% of profiles and was within one level in 90.83%. These rose to 51.52% and 94.11% after game five. Both comparisons use the profile’s actual normal or relief mode. After measuring, the mean absolute change was 9.80 Elo and the largest was 25.38. None of the 1,120 longer runs crossed from more than 75 Elo too high to more than 75 too low, or vice versa, twice from game three onward.

## Accuracy by level

Each level has 120 profiles, 30 per style. “In range” and “Bias 3” refer to game three. Bias is signed error in Elo. The last four columns use normal games 6–25 from the longer run. Shared places count for every tied player. A tie with the rival earns half a point. The [per-style data](Training/Results/Seating/skill.csv) include both reference estimates, standard errors and miss counts in each direction.

| Level | Elo | In range | After 3 | After 5 | Bias 3 | Normal games | First | Top two | Rival |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 800 | 110/120 | 91.67% | 93.33% | -15.7 | 763 | 24.51% | 49.80% | 33.29% |
| 2 | 852 | 112/120 | 93.33% | 98.33% | 3.0 | 771 | 26.07% | 52.79% | 36.71% |
| 3 | 914 | 108/120 | 90.00% | 97.50% | -5.0 | 782 | 27.24% | 56.78% | 37.28% |
| 4 | 980 | 87/120 | 72.50% | 87.50% | -16.0 | 783 | 30.65% | 59.64% | 39.08% |
| 5 | 1043 | 98/120 | 81.67% | 85.83% | -19.9 | 779 | 31.07% | 61.23% | 38.06% |
| 6 | 1096 | 97/120 | 80.83% | 86.67% | -14.6 | 788 | 30.46% | 60.28% | 38.20% |
| 7 | 1152 | 98/120 | 81.67% | 90.00% | -22.3 | 788 | 31.09% | 60.79% | 38.83% |
| 8 | 1213 | 101/120 | 84.17% | 92.50% | -19.5 | 787 | 30.75% | 60.99% | 37.74% |
| 9 | 1275 | 99/120 | 82.50% | 90.00% | -17.0 | 791 | 29.84% | 60.68% | 37.17% |
| 10 | 1331 | 106/120 | 88.33% | 90.83% | -14.4 | 791 | 28.57% | 61.69% | 37.10% |
| 11 | 1396 | 104/120 | 86.67% | 90.83% | -19.4 | 786 | 29.77% | 62.21% | 38.30% |
| 12 | 1460 | 101/120 | 84.17% | 90.00% | -12.9 | 781 | 26.89% | 59.03% | 38.86% |
| 13 | 1517 | 112/120 | 93.33% | 96.67% | -16.7 | 786 | 30.66% | 60.69% | 40.78% |
| 14 | 1575 | 109/120 | 90.83% | 96.67% | 9.9 | 784 | 27.68% | 59.06% | 36.54% |
| 15 | 1628 | 95/120 | 79.17% | 87.50% | 9.8 | 788 | 28.05% | 57.49% | 36.23% |
| 16 | 1683 | 103/120 | 85.83% | 94.17% | -18.4 | 788 | 30.08% | 57.11% | 37.44% |
| 17 | 1744 | 92/120 | 76.67% | 84.17% | -44.1 | 789 | 33.21% | 63.37% | 41.89% |
| 18 | 1815 | 86/120 | 71.67% | 83.33% | -47.6 | 793 | 30.39% | 63.93% | 38.15% |
| 19 | 1904 | 67/120 | 55.83% | 62.50% | -66.4 | 789 | 35.99% | 64.64% | 42.33% |
| 20 | 1991 | 99/120 | 82.50% | 87.50% | -40.1 | 786 | 32.82% | 63.10% | 43.51% |
| 21 | 2049 | 103/120 | 85.83% | 86.67% | 20.8 | 783 | 29.37% | 57.60% | 38.76% |
| 22 | 2113 | 101/120 | 84.17% | 93.33% | 3.4 | 786 | 30.79% | 59.29% | 37.60% |
| 23 | 2174 | 108/120 | 90.00% | 97.50% | 33.7 | 778 | 30.72% | 57.84% | 36.76% |
| 24 | 2245 | 85/120 | 70.83% | 72.50% | 49.6 | 784 | 27.55% | 55.48% | 34.06% |
| 25 | 2307 | 85/120 | 70.83% | 85.83% | 12.5 | 787 | 31.77% | 59.59% | 37.93% |
| 26 | 2357 | 92/120 | 76.67% | 82.50% | -4.7 | 785 | 30.96% | 58.73% | 36.69% |
| 27 | 2421 | 106/120 | 88.33% | 89.17% | -16.0 | 783 | 34.99% | 61.81% | 42.66% |
| 28 | 2508 | 94/120 | 78.33% | 82.50% | 0.7 | 784 | 36.86% | 61.99% | 49.81% |

### Level 19

Both seeds showed the shortfall. Game-three success was 22/40 and 45/80. All 53 misses were below the reference by more than 75 Elo. The overall 67/120 (55.83%) rose to 75/120 (62.50%) at game five. At game 25, 31/40 (77.50%) of the longer runs were in range.

We [reproduced the first three games](Training/Results/Seating/level19.csv) of all 120 level-19 profiles without deadlines. The estimates and performance errors matched all 360 original records within 0.000001 Elo. We then replayed those games with the standard level-19 policy on the same sequence of tables, seats and game seeds. These controls kept the original opponents even when the control’s new estimate would have selected a different table. The control was within 75 of its fixed 1,904 rating in 94/120 profiles (78.33%).

| Variant | In range | Control in range | Control bias | Style effect | Reference adjustment | Observed bias |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Ordinary | 23/30 | 23/30 | −40.05 | 0.00 | 0.00 | −40.05 |
| Lapses | 17/30 | 25/30 | −39.24 | −33.03 | +0.05 | −72.22 |
| Larger pieces | 17/30 | 25/30 | −30.91 | +3.18 | −29.35 | −57.07 |
| Cautious opening | 10/30 | 21/30 | −44.28 | −17.99 | −33.78 | −96.05 |
| All | 67/120 | 94/120 | −38.62 | −11.96 | −15.77 | −66.35 |

Control bias measures the control estimate minus 1,904. The style effect measures the change in estimate when using the variant. The reference adjustment is 1,904 minus that variant’s independently fitted rating. The three components add to the observed error, subject to rounding.

The first estimate already tends low. In a separate first-game comparison, replacing the welcome opponents with normal opponents at 1,904 Elo while keeping the same seeds and seats raised mean predicted performance from 1,837.25 to 1,852.92. The difference reached 40.46 Elo for cautious openings. That style chooses the shorter reach of two legal candidates on the first four turns. Agreement with the reference reply search fell from 44% in its matched controls to 36% in those openings, while the variant’s measured strength was higher. Lapses reduced estimated skill by 33 Elo with almost no change in measured strength. The gap appeared across all colours on games two and three.

This sensitivity can put a capable player at an easier table. Level 19 finished first in 35.99% of its normal games. The validation profiles and their styles stayed out of fitting. We kept the measured error visible and applied no level-specific bonus.

In the smaller individual runs, levels 24 and 25 reached 26/40 and 27/40 in the main check. At 24 all 14 misses were overestimates on variant policies. At 25 seven were high and six were low. In the repeat, level 18 reached 53/80, with 26 underestimates among 27 misses. These three levels cleared 70% in the combined check.

## Normal placements after measurement

The longer check played 20 additional games per profile, with five complete four-colour cycles. Of 22,400 games, 437 had relief opponents. Normal games have slightly different counts by colour because a streak can trigger relief at any seat.

| Human seat | Games | First | Top two | Against rival |
| --- | ---: | ---: | ---: | ---: |
| Blue | 5,476 | 41.87% | 71.27% | 49.87% |
| Yellow | 5,481 | 32.73% | 64.95% | 42.04% |
| Red | 5,493 | 25.80% | 54.94% | 34.12% |
| Green | 5,513 | 20.97% | 47.23% | 28.61% |
| All | **21,963** | **30.32%** | **59.58%** | **38.64%** |

| Style | Within 75 at 3 | Within 75 at 5 | Normal games | First | Top two | Against rival |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Ordinary | 86.55% | 93.45% | 5,493 | 30.02% | 59.55% | 37.88% |
| Lapses | 78.45% | 85.36% | 5,487 | 29.93% | 57.99% | 37.92% |
| Larger pieces | 83.57% | 88.45% | 5,498 | 30.83% | 60.64% | 39.50% |
| Cautious opening | 79.76% | 86.19% | 5,485 | 30.52% | 60.13% | 39.27% |

The adaptive profile selects opponents from its current estimate. At level 28 these selections produced 36.86% first and 61.99% top two. The [independent ceiling checks](Training/Results/SEATING.md#combined-ceiling-checks) hold the rating at 2,508 and always select the capped table. In all cases the players are computer proxies. Human placement rates remain unmeasured.
