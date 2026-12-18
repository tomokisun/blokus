# Core AI measurements

These measurements use the Apple M5 Max development Mac, macOS 27.0.1, Xcode 27.3 RC and an optimised Swift 6 build. The [reproduction steps](../README.md) include the teacher, training and conversion seeds. The [training record](training.json) contains the dataset checksums, validation trajectory, final holdout metrics and conversion errors.

## Training

The fixed-budget teachers played 16,384 complete games in 1,207,257 decisions. All replays matched the stored scores. Every packed row also passed the occupancy, inventory, legal index and final ownership checks. Re-exporting the first 32 games produced identical bytes after sharing the tournament code with the neural players.

| Split | Games | Positions | Non-forced level 23–24 targets |
| --- | ---: | ---: | ---: |
| Training | 14,336 | 1,056,462 | 730,333 |
| Validation | 1,024 | 75,435 | 52,110 |
| Test | 1,024 | 75,360 | 52,129 |

The selected network has 238,545 parameters, a 48-channel stem and four residual blocks. It learns from the teachers' selected legal moves, the score of each seat relative to the table mean, and the future owner of each open cell. On 4,096 prototype games, adding the ownership objective with a narrower tower reduced held-out mean absolute margin error from 4.06 to 3.95 points.

The full MPS run took 10 epochs. Epoch 8 minimised the joint validation objective. The separate test set gave a margin MAE of 3.795 points, RMSE of 5.696 points and correlation of 0.703. Predicting zero margin gave RMSE 8.010. The policy's first choice matched the teacher 62.04% of the time, compared with 62.54% for the territory prior. The policy alone did not improve top-choice agreement. The match tests measure the combination of policy, value and search.

## Conversion and packaging

The Float32 asset contains the single-position and four-position functions. The table compares the original CPU PyTorch checkpoint with the system Core AI runtime. The 32 single inputs are also included in the 512 batched inputs.

| Function | Positions | Scalars | Mean absolute difference | Maximum absolute difference |
| --- | ---: | ---: | ---: | ---: |
| main | 32 | 64,800 | 1.82e-07 | 3.87e-06 |
| batch | 512 | 1,036,800 | 2.34e-07 | 5.19e-06 |

The asset occupies 976,070 bytes. An arm64 iOS 27 Release client linked against the pre-experiment package measured 345,968 bytes. Linking the neural player and its session measured 541,408 bytes plus 976,721 bytes for the model bundle. The combined increase was 1,172,161 bytes. The probe does not build or sign the production app.

## Initial timing and strength check

The [timing data](first-timing.json) cover 411 positions from six games, one decision at a time after prewarming. The same positions and seeds were used with default and CPU-only specialization. All latencies below are milliseconds. The phone column uses four times the slower maximum for each candidate. It includes CPU fallback and is an estimate for an A14-class device. No phone was connected.

| Candidate | Default mean | p95 | Max | CPU mean | p95 | Max | Phone estimate |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| forecast | 17.72 | 40.28 | 97.11 | 11.90 | 25.13 | 92.04 | 388.4 |
| immediate8 | 11.97 | 28.97 | 66.43 | 9.27 | 19.76 | 90.02 | 360.1 |
| immediate16 | 13.46 | 30.37 | 61.78 | 10.99 | 22.80 | 90.06 | 360.2 |
| reply8 | 16.49 | 36.95 | 81.11 | 14.60 | 33.46 | 94.79 | 379.1 |
| reply16 | 18.20 | 39.29 | 76.78 | 27.10 | 90.78 | 138.42 | 553.7 |
| capture | 20.87 | 46.15 | 88.47 | 24.45 | 85.13 | 124.50 | 498.0 |
| defend | 21.80 | 49.95 | 102.70 | 21.85 | 80.76 | 170.20 | 680.8 |

An earlier implementation waited for an in-flight framework call even after the search timer fired. It recorded a 964 ms CPU-only decision. A later trace captured 800 ms in one inference during an 814 ms turn. The session now owns bounded inference workers, allowing the caller to abandon a response while the native call finishes. A regression test verifies that the next request cannot receive a late result. The table reports the revised implementation. A wall-clock check cannot prevent arbitrary OS suspension.

The first version with session-scoped inference stopped launching batches after 40 ms. On 1,344 rotated mixed tables the highest fitted candidate was `reply16` at 2,338 Elo. Its separate 1,024-game challenge produced 1,707 wins, 211 ties and 1,154 losses against level 24. The 59.00% point rate gave **+63.2 Elo** with a game-clustered standard error of 8.0. That missed the +100 threshold. See the [first calibration](first-calibration.json).

The follow-up changed just the latest time to start a batch from 40 to 75 ms. The response timer and rollout cutoff remained at 90 ms. After the timing run, the mixed-table rating and independent challenge both used fresh seeds. This separates selecting the candidate from testing its advantage.

## Later batch starts

[Second timing run](timing.json) on the same 411 positions, in milliseconds. The estimated phone maximum uses the same fourfold factor. All candidates stayed below the 350 ms Mac limit and the 800 ms phone estimate limit. These are sampled maxima, which include elapsed time waiting for an inference.

| Candidate | Default mean | p95 | Max | CPU mean | p95 | Max | Phone estimate |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| forecast | 13.40 | 28.62 | 96.27 | 6.14 | 10.07 | 14.17 | 385.1 |
| immediate8 | 9.07 | 16.89 | 68.07 | 7.07 | 13.71 | 102.32 | 409.3 |
| immediate16 | 10.16 | 20.74 | 44.55 | 9.25 | 20.37 | 73.54 | 294.2 |
| reply8 | 13.50 | 25.16 | 53.67 | 12.28 | 34.88 | 105.08 | 420.3 |
| reply16 | 18.71 | 36.18 | 79.44 | 12.03 | 26.26 | 38.95 | 317.8 |
| capture | 15.08 | 33.50 | 52.12 | 12.91 | 27.35 | 52.10 | 208.5 |
| defend | 16.68 | 33.03 | 64.44 | 12.77 | 25.92 | 34.23 | 257.8 |

## Independent evaluation

The final window used fresh seeds for both the [mixed-table fit and independent challenge](calibration.json). The fit used 1,344 games. Levels 1–24 were fixed at their checked-in ratings. Each experimental player appeared in 384 games. The error column is the standard error of its gap to the fixed level-24 rating, clustered by game.

| Candidate | Elo | Gap to level 24 | Standard error | Pairwise points vs 24 at mixed tables |
| --- | ---: | ---: | ---: | ---: |
| forecast | 2,263 | +18 | 13.8 | 51.43% |
| immediate8 | 2,298 | +53 | 14.0 | 54.82% |
| immediate16 | 2,307 | +62 | 13.2 | 57.94% |
| reply8 | 2,329 | +84 | 14.1 | 62.89% |
| reply16 | 2,357 | +112 | 14.2 | 66.15% |
| capture | 2,349 | +104 | 14.2 | 65.10% |
| defend | 2,348 | +103 | 14.1 | 66.80% |

The mixed-table leader, `reply16`, then played 1,024 new games against three level-24 opponents. Each seat was used 256 times. The candidate came first, including shared finishes, in 450 games. It won 1,893 comparisons, drew 191 and lost 988. Counting draws as half points yields 64.73% and **+105.5 Elo**. The standard error is 8.1 Elo. The approximate 95% interval of +89.7 to +121.3 includes the +100 threshold, so the point estimate clears the threshold with limited margin.

In an additional 256 games with levels 23 and 24, `reply16` beat `immediate16` 133 times, tied 24 and lost 99. This represents 56.64% of the pairwise points or +46.4 Elo. The corresponding mixed-table fit separates these two profiles by 50 Elo.

## Adoption decision

**Pass.** The model is enabled at level 25 (`immediate16`, 2,307 Elo) and level 26 (`reply16`, 2,357 Elo). These presets add 62 and 50 Elo respectively. Selecting two distinct strengths avoids exposing redundant levels. The previous 24 ratings and all three sets of table offsets are unchanged.

After integration, the production `Opponent(level:)` path played a second independent 1,024-game challenge using the same checkpoint, time policy and seats. This tests the actual model registration, move dispatch and level mapping. The initial evaluation used the named candidate directly. Each challenge had a fresh seed. Both rotated every seat equally against three level-24 opponents.

| Run | Games | Pairwise W / D / L | Points | Elo gap ± game SE |
| --- | ---: | ---: | ---: | ---: |
| Named candidate | 1,024 | 1,893 / 191 / 988 | 64.73% | +105.5 ± 8.1 |
| Production level 26 | 1,024 | 1,957 / 181 / 934 | 66.65% | +120.3 ± 8.3 |
| Combined | 2,048 | 3,850 / 372 / 1,922 | 65.69% | +112.8 ± 5.8 |

The combined normal-approximation 95% interval is +101.5 to +124.2 Elo. It treats each game as one cluster with three comparisons. Level 26 finished first, including ties, in 927 of these 2,048 games. A separate 64-game integration smoke check produced 114 wins, 10 draws and 68 losses. Including that check would give +112.0 Elo.

| Gate | Required | Measured or estimated |
| --- | --- | --- |
| Level 26 vs 24 | At least +100 Elo | +112.8 from independent challenges, +112 from the mixed fit |
| Mac decision | At most 350 ms | 79.44 ms maximum in the matched benchmark for `reply16` |
| iPhone 12-class decision | At most 800 ms | 317.8 ms estimated for level 26 and 294.2 ms for level 25 |
| Added app size | At most 15 MB | 1,172,161 bytes in the arm64 link and bundle comparison |

Both players receive the same outer deadline. Neural work also reserves time for outstanding inference. The default compute selection and CPU-only fallback are timed separately. The phone estimates multiply the larger maximum by four. Specialization is a launch operation outside the per-turn measurements.

As a separate integration check, the public API was benchmarked on the same 411 positions with a different sequence of move seeds. With default specialization, level 25 took 12.32 / 29.77 / 61.98 ms and level 26 took 12.36 / 25.60 / 41.27 ms for mean / p95 / maximum. These numbers are corroborating measurements. The gate uses the matched-seed runs above.

## Integration recheck with isolated Core AI calls

An integration stress test found inconsistent predictions when two calls overlapped on a single default-specialized function. Independent function pairs now stay checked out until the final output row is copied. Repeating 64 boards across single and four-position inputs, one, two and four concurrent requests, and default and CPU-only specialization gave 9,216 predictions identical to serial execution. The phone uses one pair.

We repeated the two [timed challenges](../README.md#reproduce-the-evaluation) with the same seeds and four isolated workers. Each game seats one challenger and three level-24 opponents. The following results stand on their own because the original challenges used these seeds too.

| Challenge | Games | Pairwise W / D / L | Points | Elo gap ± game SE |
| --- | ---: | ---: | ---: | ---: |
| `neural duel 256 271230 reply16` | 1,024 | 1,925 / 200 / 947 | 65.92% | +114.6 ± 8.2 |
| `duel 256 271233` | 1,024 | 1,967 / 197 / 908 | 67.24% | +124.9 ± 8.3 |
| Combined | 2,048 | 3,892 / 397 / 1,855 | 66.58% | +119.7 ± 5.8 |

The 95% interval with errors clustered by game is **+108.3 to +131.1 Elo**. The challenger placed first, including shared firsts, in 961 games. In the instrumented challenge, 0 of 19,627 challenger turns and 4 of 56,240 reference turns reached the 185 ms cutoff. The recheck supports the original adoption decision. The mixed-table ratings remain 2,307 and 2,357.

Unsigned arm64 iPhone Release archives of the app before and after integration contained 2,097,443 and 3,208,525 bytes of app files. The increase of **1,111,082 bytes** includes 134,336 bytes of executable growth and 976,746 bytes for the resource bundle. The model itself is 976,070 bytes. All three model files match the source byte for byte. The only additional file is the resource bundle's property list. The app links Core AI and excludes the training tools, test vectors, simulator implementation and debug launch overrides. These counts exclude signatures, archive debug symbols and store compression.

### Timing after integration

The integrated Release benchmark replayed the same 411 positions on macOS with `neural benchmark 6 260403 24 immediate16 reply16`. These are whole decisions after warmup, in milliseconds. The public API check used `benchmark 6 260403` and its own sequence of move seeds.

| Level | Default mean / p95 / max | CPU only mean / p95 / max | Public API mean / p95 / max |
| --- | ---: | ---: | ---: |
| 24 | 6.27 / 17.17 / 22.54 | 6.63 / 17.94 / 26.63 | 6.29 / 17.02 / 23.23 |
| 25 | 5.42 / 12.18 / 15.51 | 4.95 / 10.91 / 14.51 | 6.16 / 12.87 / 19.13 |
| 26 | 8.48 / 17.52 / 38.69 | 8.46 / 17.31 / 37.98 | 10.69 / 20.95 / 26.24 |

Fresh installs opened directly on a blue turn with `-scenario opening -neural-table`. Time from app initialization to input eligibility and model readiness was 145 / 174 ms on iPhone 17 Pro Max and 180 / 631 ms on iPhone SE (3rd generation). These are optimized Debug simulator measurements. The simulator SDK lacks Core AI, so the simulator used the [equivalent Accelerate graph](../README.md#core-ai) with the same bundled weights. The phone archive uses Core AI. No physical phone was timed.

At seed 7039, two normal games on Pro Max and a fast game on SE each ran 71 moves. All 57 computer turns with choices used accepted predictions, and one forced turn required none. No move fell back to level 24. Complete three-seat rounds took 2.77 seconds at the median and 3.10 seconds at the maximum on Normal, and 0.55 and 0.86 seconds respectively on Fast. The computer move with the longest computation took 61.61 ms. The [skill report](../../SKILL_VALIDATION.md#analysis-budget) covers blue’s separate background analysis.
