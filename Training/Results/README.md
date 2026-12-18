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

The asset occupies 976,070 bytes. An arm64 iOS 27 Release client linked against the pre-experiment package measured 345,968 bytes. Linking the neural player and its session measured 530,552 bytes plus 976,721 bytes for the model bundle. The combined increase was 1,161,305 bytes. The probe does not build or sign the production app.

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
