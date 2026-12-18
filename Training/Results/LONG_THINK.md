# Kado long-think experiments

The [thinking interface](../../THINKING.md) was released independently at `cc84c90070341f01367360d831bd27b04cb243dd` on `renewal/v2-thinking`. The app forwards one `Opponent(level:).thinking(in:seed:)` sequence from its computer-turn driver. It consumes ranked legal placements and work progress from each snapshot, then applies the single decision. Launch-time model registration stays in the existing cancellable session.

## Evaluation protocol

A four-seat rotation uses four different game seeds. Ties count as half a point against each opponent. The challenger plays equally often from every seat. The standard error treats the entire game as a cluster, since finishing first against three rivals does not give three independent observations. The 95% interval uses the estimate plus or minus 1.96 game standard errors. A separate Python implementation resamples complete four-seat groups 5,000 times.

Exploration games choose which settings earn a separate test. Each adoption test uses a fresh seed and holds every rating through the previous champion fixed. Half the games put the challenger against three copies of the champion. One quarter use two champions and the preceding level. The other quarter use one of each of the three strongest existing levels. Rival positions are shuffled before rotation. The direct estimate pools only comparisons with the previous champion. The Bradley–Terry estimate uses all three opponents at their fixed ratings. Both estimates must reach +50 Elo with a 95% lower limit of at least +25.

Elapsed time includes generating legal moves, encoding, inference, tree search and playouts. The model is warm. The phone estimate multiplies the slowest measured Mac decision by four, including CPU fallback. This retains the previous allowance for an older A14-class CPU and unavailable accelerators. The estimate is not a device measurement. A Mac maximum over 2,500 ms fails the 10-second condition.

## Search experiments

These are development sets with fresh seeds for each run. The performance column uses direct comparisons with level 26. Several experiments shared a table with another challenger, so their opponent mixes differ.

| Variant | Games | Elo gap vs 26 | 95% interval |
| --- | ---: | ---: | ---: |
| 32 proposals, wider terminal race | 192 | +0.9 | −41.2 to +43.0 |
| More endgame playouts | 192 | +15.4 | −24.7 to +55.5 |
| One value-guided rival cycle | 160 | +42.6 | −1.3 to +86.4 |
| Three response samples with a choice of follow-ups | 160 | +64.8 | +20.1 to +109.5 |
| Same follow-ups, separate three-champion check | 768 | +24.9 | +6.9 to +43.0 |
| Single max-n line after initial screening | 160 | +28.3 | −16.9 to +73.5 |
| Branch to a second future mover turn | 160 | +31.6 | −13.4 to +76.6 |
| Two cycles of policy-guided play | 192 | +37.5 | −0.4 to +75.4 |
| Policy tree, 16 roots | 256 | +80.1 | +48.4 to +111.8 |

A two-line max-n prototype exceeded the timing limit in a loaded 64-position run. Its slowest Mac decision took 2,706.2 ms, including 2,502.2 ms waiting on inference, for a 10.82-second phone estimate. It was excluded before playing the single-line version.

## Reproduction

Run the Release executable from the package root. Each self-play process uses up to four game workers. Fixed-work matches remove the short live deadline from the anchors. The long search retains a safety deadline. The archived experiment revisions can be read from the repository history.

| Revision | Arguments after `KadoCalibration neural` |
| --- | --- |
| `b1eb3fa` | `compare 48 271102 breadth finish 26 26` |
| `2e2f8f8` | `compare 40 271103 anticipate followup 26 26` |
| `2e2f8f8` | `compare 192 271104 followup 26 26 26` |
| `38533b9` | `benchmark 1 271106 maxN horizon` |
| `37b17ca` | `compare 40 271107 principal horizon 26 26` |
| `275155b` | `compare 64 271109 tree 26 26 26` |
| `16187d0` | `--cpu compare 48 271113 trajectory 26 26 26` |
