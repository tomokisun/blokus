# Kado 2.0 — Product Spec

Zero-based rebuild of the App Store app `com.tomokisun.blokus` (App Store Connect app id 6739541530, team AV9FQ3YF56). Version 2.0.0, build 32.

## Product decisions

- Name: **Kado** (角, "corner"). Home-screen display name `Kado`. App Store name `Kado: Corner Block Battle` (localized per locale, max 30 chars). The word "Blokus" and any Mattel branding, artwork, or wording must not appear anywhere: app UI, user-visible identifiers, store metadata, keywords, screenshots. The rules below are the standard rules of this classic four-player corner-placement game; only the mechanics are used.
- One mode only: a **four-player game, you against three computer players**.
- iPhone only, portrait only, **iOS 27.0+** (PO decision; enables Core AI). Offline. No accounts, analytics, ads, tracking, or network access.

## Rules (standard four-player game, implemented exactly)

- Board of 400 squares: **20×20**.
- **Four colours, 21 pieces each** (84 pieces). Each colour has one piece of every free polyomino of size 1–5: 1 one-square, 1 two-square, 2 three-square, 5 four-square, 12 five-square pieces (89 squares per colour). Pieces may be rotated and flipped.
- Seats and corners, clockwise: **blue** — the human — bottom-left corner; **yellow** — computer — top-left; **red** — computer — top-right; **green** — computer — bottom-right. Play order is **blue, yellow, red, green**, so the human always moves first.
- A colour's first piece must cover that colour's own corner square.
- Every later piece must touch at least one piece of the same colour **at a corner**, and must **never share an edge** with a piece of the same colour. There is no restriction on how pieces of different colours touch. Pieces never overlap and stay on the board. A placed piece never moves.
- A player who cannot place any piece must pass. Because the board only fills up, a player who has to pass is out for the rest of the game.
- The game ends when no player can place a piece (including players who have placed all 21 pieces).
- Scoring: each unit square left in a player's unplaced pieces is **−1 point**; a player who placed all 21 pieces gets **+15**, plus **+5** more if their last piece placed was the one-square piece. Highest score wins. Equal scores share the placement.

## Adaptive difficulty

PO hypothesis: a computer opponent slightly stronger than the player gives the best experience. Adopted, adjusted for a four-player table:

- With three computers, even an equal table gives the player only a 25% chance of finishing 1st; making all three "slightly stronger" would drop it to about one win in seven, which drives players away. So each table has one **rival** that is slightly stronger than the player (head-to-head the player wins about 40%), and the other two seats are tuned so the player's chance of finishing **1st is about 30%** and of finishing in the **top two about 60%**.
- **Streak relief**: after two consecutive 4th places the next table is one step easier (1st ≈ 40%). Relief continues only while the fourth-place streak lasts. Finishing 1st, 2nd or 3rd breaks the streak and restores the normal table.
- **Welcome game**: the very first table is set up so a newcomer is likely to finish 1st (≈ 60%), because a first win anchors retention.

Mechanics:

- Computer strength levels `1…20`. Each level has an Elo rating measured by self-play calibration (four-player games with mixed levels and rotated seats on macOS, pairwise results fitted with Bradley–Terry, checked in as a table). Ratings strictly increase, adjacent levels roughly 50–100 Elo apart. Level 1 is beatable by someone playing their first game while still making legal, plausible-looking moves. Level 20 is the strongest the device can compute within the time budget.
- Player rating: Elo, updated after each game from the three pairwise results against the computers (beat = higher final score, equal = half) and, as described below, from move quality. Starts at the Elo of level 4.
- Table selection: from the player's rating, pick the rival and the two other levels using offsets tuned by simulation to hit the placement targets above (normal, relief, welcome). The tuned offsets are part of the calibration output.
- Shown to the user: each computer seat's `Lv N`, the player's rating with its change after each game, placement history (1st/2nd/3rd/4th counts). No manual difficulty picker.
- Resigning ends the game immediately as a 4th place.

## Computer intelligence (Core AI)

- The computer players' top levels are powered by a small policy/value neural network run on device with **Core AI** (`AIModel`, `InferenceFunction`, `NDArray`; Neural Engine/GPU/CPU chosen by Core AI's default specialization).
- The network is trained offline on this Mac from self-play of the existing engine (distillation of the strongest search levels plus game outcomes), converted from PyTorch with `coreai-torch` to `.aimodel`, and shipped inside the app (no downloads).
- It is used as move priors and leaf evaluation for a time-bounded search, creating levels above the search-only ladder, calibrated on the same Elo scale. Levels 1…20 and the tuned table offsets stay as they are.
- Adoption gate for 2.0: ship the neural levels only if, at the same per-move budget, the best neural level beats the best search-only level by at least 100 Elo, the iPhone 12-class worst-case latency estimate stays within 0.8 s per move, and the app grows by at most 15 MB. Otherwise ship search-only and keep the work for a later version.
- Model specialization is pre-warmed at launch and never blocks Home or the human's turn.
- Not in 2.0: Foundation Models coaching text (Apple Intelligence devices only, uneven language coverage, risk of wrong advice).

## Skill estimation from move quality

- Every human decision is analysed in the background by a reference analyser (the strongest search-only evaluation, framework-free so it runs everywhere): how the chosen move ranks among the legal moves and how much value it gave up versus the best move. Forced or near-forced decisions are ignored. Analysis runs while the computers move and never delays play.
- A calibrated mapping turns a game's move-quality features into a performance rating on the same Elo scale, with a measured per-game uncertainty. It is fitted on computer proxy players with known ratings and validated on proxy players with human-like variation that were not used for fitting.
- **Measuring phase**: the first 5 eligible games. A completed game always counts. A resignation counts for measurement only after eight distinct, non-forced blue decisions have been analysed. All resignations count as fourth for the record and streak. Game 1 is the welcome table. The rating is shown as measuring (n/5); tables for games 2–5 come from a combined estimate of move quality and pairwise results, so the table matches the player's level within about 3 games.
- **After measuring**: the shown rating follows pairwise results (K = 32) with a small bounded move-quality nudge that never flips the sign of the result-based change, so finishing 1st never lowers the rating and finishing 4th never raises it.
- Acceptance by simulation: proxy players across the ladder converge within ±75 Elo of their true rating by game 3 in at least 80% of runs, and the table placement targets still hold over 20+ games.

## Experience

Screens:

1. **Home** — the app's mark, the next table (three computer levels, rival emphasised), the player's rating and record, one primary button (`Play`, or `Resume` when a game is in progress). Secondary: How to play, Settings. Nothing else.
2. **Game** — board on top, full width with small margins, the human's corner at the bottom-left. Compact header with all four players: colour, remaining squares, pieces left, whose turn, computer "thinking" state, passed/out state, rival marked. Below the board: the human's 21 piece slots, all visible without scrolling on every supported iPhone, unplaceable pieces dimmed, plus a selected-piece area with rotate and flip. Menu with Resign (confirmation) and Home.
3. **Result** — final placement of all four with official scores (including bonuses), the human's placement and rating change, the next table, `Play again` primary, `Home` secondary. The final board stays visible behind it.
4. **How to play** — short illustrated cards: start in your corner; touch your own colour only at corners; never side-to-side with your own colour; anything goes with other colours; scoring.
5. **Settings** — computer speed (Normal / Fast), haptics, placement hints, reset progress (confirmation), privacy policy link, version.

Interaction:

- Cells are about 18 pt on a 6.1" iPhone, so placement must be precise without fine motor control:
  - Drag and drop from the tray or the selected-piece area. While dragging, the piece is shown at board-cell scale, lifted above the finger so it is never hidden, snapped to the grid. Magnetic assist: if the raw position is illegal but a legal placement of the same orientation exists within 1 cell, snap to the nearest legal one. Legal positions show in the player's colour; illegal ones clearly as invalid. Releasing on a legal position places the piece (haptic + settle animation); anywhere else returns it.
  - The board supports pinch-to-zoom and pan (up to about 2.5×) for players who want bigger cells.
  - Precise path: tap a tray piece to select, tap the selected piece to rotate 90°, flip control mirrors it; tap a board cell to position a ghost there (same magnetic assist), adjust, then confirm. Fully usable with VoiceOver.
- Placement hints (default on): the human's open corner cells are subtly marked; pieces with no legal placement are dimmed.
- Computer turns: input disabled; each computer move is shown one at a time with a visible thinking state (minimum ~0.45 s Normal, ~0.15 s Fast), the new piece animates in and stays outlined briefly so the player can follow what happened.
- When the human has no moves left, say so and play the computers' remaining moves quickly, with a way to skip to the result.
- First game: lightweight coach marks that teach the rules in context and disappear once satisfied.
- Games autosave after every move and resume after the app is killed.

## Visual design

- Original identity: calm, premium, tactile. Not translucent toy plastic.
- Four refined player colours in the blue / yellow / red / green families, tuned to be distinguishable for common colour-vision deficiencies; each colour also carries its own subtle shape mark so colour is never the only cue.
- Light: warm off-white background, board slightly inset with fine grid lines. Dark: deep ink background, same hierarchy.
- Pieces render as one merged shape with soft rounded cells and a gentle highlight, not as loose squares. Corner start squares are marked in each colour until covered.
- SF Pro Rounded for titles and numbers. iOS 26 Liquid Glass for floating controls. Springs, honouring Reduce Motion.
- New original app icon built from corner-touching polyomino shapes in the four colours; light, dark and tinted variants.

## Localization

All UI strings in a String Catalog: English (source), Japanese, French, Spanish, Simplified Chinese, Korean, Hindi. App Store metadata in the same 7 store locales (en-US, ja, fr-FR, es-ES, zh-Hans, ko, hi).

## Accessibility

Dynamic Type for all text outside the board, VoiceOver labels and values for controls, players and scores, a non-drag placement path, Reduce Motion, colour plus shape distinction.

## Engineering

- Swift 6, SwiftUI, Observation, Core AI. No third-party dependencies in the app. Training tooling (Python, PyTorch, coreai-torch) lives under `Training/` and never ships.
- All previous code, tests, training tooling and docs are removed. Bundle id, team and Xcode signing settings are kept.
- Local Swift package: a pure rules target, an AI target, a matchmaking target, test targets runnable with `swift test` on macOS, and a macOS calibration executable. The iOS app target depends on it.
- AI time budget per computer move: ≤ 0.8 s on an iPhone 12-class device (≤ 0.35 s on the development Mac). Runs off the main actor, cancellable, deterministic for a given seed in tests.
- Persistence: Codable JSON in Application Support with atomic writes (profile, settings, in-progress game).
- `ITSAppUsesNonExemptEncryption = false`.
- No code comments. Express intent through names, extracted functions, types, test names and commit messages. Commit in small steps.
- Simulators only through `simlock`.

## Store

- App Store name, subtitle, description, keywords, promotional text and What's New rewritten for all 7 locales. Keywords contain no trademarks.
- iPhone 6.9" screenshots (1320×2868), 5 per locale, captured from the real app and framed with localized captions in the app's visual language. Old screenshot sets removed from the new version.
- Privacy policy and support pages live in `/docs` (GitHub Pages source) and describe the app accurately: no data collected.
- Archive locally with Xcode, upload, attach the build to version 2.0.0, submit for review with `asc`. Automatic release after approval with phased release.
