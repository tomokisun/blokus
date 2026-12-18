# Kado 2.0 — Product Spec

Zero-based rebuild of the App Store app `com.tomokisun.blokus` (App Store Connect app id 6739541530, team AV9FQ3YF56). Version 2.0.0; build numbers restart for 2.0.0 (TestFlight build 1 was the first).

## Release plan

**2.0.0 ships the current state, submitted now** (PO decision, 2026-12-19). It contains:
- the rules;
- levels 1–28 with the adaptive tables and skill estimation;
- shuffled seating;
- English and Japanese.

**Postponed to the next update:**
- the sections "Computer turns: thinking time and presentation", "Motion, transitions and haptics" and "Adapting to the player's habits";
- App Preview videos.

**AI program.** It runs as continuous PDCA cycles on the engine branch:
- a Rust self-play engine;
- a first-principles network and search design;
- RunPod GPUs within the approved budget.

New strength ships in later updates, as levels above 28 that clear the adoption gate. Levels 1–28 stay bit-exact.

## Product decisions

- Name: **Kado** (角, "corner"). Home-screen display name `Kado`. App Store name `Kado: Corner Block Battle` (localized per locale, max 30 chars). The word "Blokus" and any Mattel branding, artwork, or wording must not appear anywhere: app UI, user-visible identifiers, store metadata, keywords, screenshots. The rules below are the standard rules of this classic four-player corner-placement game; only the mechanics are used.
- One mode only: a **four-player game, you against three computer players**.
- iPhone only, portrait only, **iOS 27.0+** (PO decision; enables Core AI). Offline. No accounts, analytics, ads, tracking, or network access.

## Rules (standard four-player game, implemented exactly)

- Board of 400 squares: **20×20**.
- **Four colours, 21 pieces each** (84 pieces). Each colour has one piece of every free polyomino of size 1–5: 1 one-square, 1 two-square, 2 three-square, 5 four-square, 12 five-square pieces (89 squares per colour). Pieces may be rotated and flipped.
- Seats and corners, clockwise: **blue** bottom-left, **yellow** top-left, **red** top-right, **green** bottom-right. Play order is **blue, yellow, red, green**.
- The human's colour, and with it their place in the play order, changes from game to game; the three computers take the other colours. The welcome game seats the human as blue, so a newcomer's first move is on an empty board. After that, colours come from a shuffled cycle of all four, so each colour comes up once in every four games and no one keeps the same seat disadvantage for several games.
- The board is always drawn rotated so the human's corner is at the bottom-left, next to their pieces; the play order still runs clockwise around the board.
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

- Computer strength levels: `1…20` search-only, `21…24` deeper search, `25…26` neural (see Core AI), and long-think neural levels above 26 if they pass their gate. Each level has an Elo rating measured by self-play calibration (four-player games with mixed levels and rotated seats on macOS, pairwise results fitted with Bradley–Terry, checked in as a table). Ratings strictly increase, adjacent levels roughly 50–100 Elo apart. Level 1 is beatable by someone playing their first game while still making legal, plausible-looking moves. Level 20 is the strongest the device can compute within the time budget.
- Player rating: Elo, updated after each game from the three pairwise results against the computers (beat = higher final score, equal = half) and, as described below, from move quality. Starts at the Elo of level 4.
- Table selection: from the player's rating, pick the rival and the two other levels using offsets tuned by simulation to hit the placement targets above (normal, relief, welcome). Normal and relief targets hold on average over the four seats as the shuffled cycle deals them; the welcome table is tuned with the human as blue. The tuned offsets are part of the calibration output.
- Shown to the user: each computer seat's `Lv N`, the player's rating with its change after each game, placement history (1st/2nd/3rd/4th counts). No manual difficulty picker.
- Resigning ends the game immediately as a 4th place.

## Computer intelligence (Core AI)

- The computer players' top levels are powered by a small policy/value neural network run on device with **Core AI** (`AIModel`, `InferenceFunction`, `NDArray`; Neural Engine/GPU/CPU chosen by Core AI's default specialization).
- The network is trained offline on this Mac from self-play of the existing engine (distillation of the strongest search levels plus game outcomes), converted from PyTorch with `coreai-torch` to `.aimodel`, and shipped inside the app (no downloads).
- It is used as move priors and leaf evaluation for a time-bounded search, creating levels above the search-only ladder, calibrated on the same Elo scale. Levels 1…20 and the tuned table offsets stay as they are.
- Adoption gate for 2.0: ship the neural levels only if, at the same per-move budget, the best neural level beats the best search-only level by at least 100 Elo, the iPhone 12-class worst-case latency estimate stays within 0.8 s per move, and the app grows by at most 15 MB. Otherwise ship search-only and keep the work for a later version.
- Model specialization is pre-warmed at launch and never blocks Home or the human's turn. When computers move before the human at the start of a game, the opening transition covers the remaining warm-up: they wait briefly for the model instead of falling back to a weaker level.
- **Long-think levels** (above 26): use the extra thinking time the PO allowed, up to **10 s per computer move on an iPhone 12-class device**. Strength is defined by deterministic work budgets (nodes, playouts or network evaluations), not by wall-clock, so a level plays equally strong on every device; a 10 s wall-clock cap returns the best move found so far. Each new level is adopted only if it beats the previous level by at least +50 Elo (95% CI lower bound at least +25) and the median think time stays well under the cap. Total app growth from all models stays within 15 MB.
- Every level reports its thinking as it goes: the current leading candidate moves (up to three) and how far through its budget it is, throttled, never changing which move it finally picks. The game uses this for the thinking presentation.
- Not in 2.0: Foundation Models coaching text (Apple Intelligence devices only, uneven language coverage, risk of wrong advice).

## Skill estimation from move quality

- Every human decision is analysed in the background by a reference analyser (the strongest search-only evaluation, framework-free so it runs everywhere): how the chosen move ranks among the legal moves and how much value it gave up versus the best move. Forced or near-forced decisions are ignored. Analysis runs while the computers move and never delays play.
- A calibrated mapping turns a game's move-quality features into a performance rating on the same Elo scale, with a measured per-game uncertainty. It is fitted on computer proxy players with known ratings and validated on proxy players with human-like variation that were not used for fitting.
- **Measuring phase**: the first 5 eligible games. A completed game always counts. A resignation counts for measurement only after eight distinct, non-forced decisions by the human have been analysed. During measurement, an excluded resignation leaves the skill estimate, its uncertainty and the next table’s level choices unchanged. It still counts as fourth for the record and the consecutive-fourth streak, so it can trigger relief. The welcome table applies until the first eligible game unless relief applies. The rating is shown as measuring (n/5); tables for games 2–5 come from a combined estimate of move quality and pairwise results, so the table matches the player's level within about 3 games.
- **After measuring**, the shown rating follows pairwise results (K = 32) with a small bounded move-quality nudge that never flips the sign of the result-based change, so finishing 1st never lowers the rating and finishing 4th never raises it. Every resignation counts as fourth with the normal rating change.
- Acceptance by simulation: proxy players across the ladder converge within ±75 Elo of their true rating by game 3 in at least 80% of runs, and the table placement targets still hold over 20+ games.

## Experience

Screens:

1. **Home** — the app's mark, the next table (three computer levels, rival emphasised), the player's rating and record, one primary button (`Play`, or `Resume` when a game is in progress). Secondary: How to play, Settings. Nothing else.
2. **Game** — board on top, full width with small margins, the human's corner at the bottom-left. The compact header shows all four players in play order, their colour and shape, you or their level, a fill bar for squares placed, pieces left, whose turn it is, thinking or out status, and the rival star. Each square placed advances the bar. Tap a player to open that seat’s details, including exact remaining squares and pieces. Below the board: the human's 21 piece slots, all visible without scrolling on every supported iPhone, unplaceable pieces dimmed, plus a selected-piece area with rotate and flip. Menu with Resign (confirmation) and Home.
3. **Result** — final placement of all four with official scores (including bonuses), the human's placement and rating change, the next table, `Play again` primary, `Home` secondary. The final board stays visible behind it.
4. **How to play** — short illustrated cards: start in your corner; touch your own colour only at corners; never side-to-side with your own colour; anything goes with other colours; scoring.
5. **Settings** — computer speed (Normal / Fast, the base that tempo adaptation starts from), haptics, placement hints, reset progress (confirmation, also clears learned habits), privacy information, version.

Interaction:

- Cells are about 18 pt on a 6.1" iPhone, so placement must be precise without fine motor control:
  - Drag and drop from the tray or the selected-piece area. While dragging, the piece is shown at board-cell scale, lifted above the finger so it is never hidden, snapped to the grid. Magnetic assist: if the raw position is illegal but a legal placement of the same orientation exists within 1 cell, snap to the nearest legal one. Legal positions show in the player's colour; illegal ones clearly as invalid. Releasing on a legal position places the piece (haptic + settle animation); anywhere else returns it.
  - The board supports pinch-to-zoom and pan (up to about 2.5×) for players who want bigger cells.
  - Precise path: tap a tray piece to select, tap the selected piece to rotate 90°, flip control mirrors it; tap a board cell to position a ghost there (same magnetic assist), adjust, then confirm. Fully usable with VoiceOver.
- Placement hints (default on): the human's open corner cells are subtly marked; pieces with no legal placement are dimmed.
- Computer turns: see "Computer turns" below.
- When the human has no moves left, say so and play the computers' remaining moves quickly, with a way to skip to the result.
- First game: lightweight coach marks that teach the rules in context and disappear once satisfied.
- Games autosave after every move and resume after the app is killed.

## Computer turns: thinking time and presentation

The player must never feel they are waiting.

- Thinking time: lower levels decide almost instantly; their moves are *performed* at a followable pace (about 0.8–1.6 s per move on Normal, shorter on Fast). A typical round of three computer moves stays under about 5 s below the long-think tier. Long-think levels may think longer, never more than 10 s per move.
- Honest thinking show: the thinking seat breathes in its colour and, for longer thinks, shows a thin progress ring. On the board, translucent ghosts of that computer's real leading candidates (from its live search) appear in its colour, the leader most solid, moving when the search changes its mind. At the decision the chosen ghost solidifies, the piece lands with a settle and a soft haptic, and stays outlined until the next move. The rival has its own subtle motif.
- Plan while you wait: during computer turns the player can pick up, rotate, flip and lay a piece on the board as a plan (clearly not placed). When the turn comes back, a plan that is still legal is ready to confirm with one tap; a plan a computer blocked is released gently.
- Tapping the board during computer turns hurries the presentation, never the calculation.
- Reduce Motion: crossfades and opacity instead of movement, same information.

## Motion, transitions and haptics

Every interaction is designed, from launch to result.

- One motion system: a few named springs and durations used everywhere, interruptible, smooth at 120 Hz, nothing linear except progress. Reduce Motion alternatives for each.
- Moments:
  - Launch → Home: the mark's four corner pieces settle into place.
  - Home → Game: the board grows out of Play; the four start corners light up in turn order.
  - Pick up: the piece lifts (scale and shadow); its slot keeps a soft outline.
  - Drag: magnetic snapping with a short spring; legal and illegal states change smoothly; the corner contacts that make a placement legal are highlighted.
  - Rotate and flip: real rotation and mirror animations.
  - Place: settle with a slight squash, cells ripple outward, the fill bar grows, newly opened corners fade in.
  - Invalid release: the piece springs back to its slot.
  - Pass or out of moves: the seat quietly dims and locks.
  - Game end: the board settles; placements are revealed from 4th to 1st, scores count up, the rating rolls to its new value. 1st place gets a short celebration in the four colours; other placements get a calm, encouraging finish.
  - Play again: the board clears and the new table's seats turn over into place.
  - Sheets and menus: consistent Liquid Glass transitions.
- Haptics are a first-class part of the feel (PO: use them generously). Core Haptics patterns with varied intensity and sharpness, started on the same frame as the motion they belong to, so the player feels the physics:
  - Touch and drag: touch-down on a piece (soft), lift (a short rising swell), a faint tick for each cell the piece crosses (rate-limited), a crisp click when it snaps into a legal position, a dull soft bump when it moves into an illegal one, a gentle bump at the edges of the board and at the zoom limits.
  - Shape: rotate (one ratchet tick per quarter turn), flip (a double tick).
  - Place: a firm thud with a short decaying settle, followed by a light cascade that follows the ripple across the new cells; invalid release (a soft rubber-band pull back).
  - Turns: the computers' landings (soft, the rival's with its own texture), a very light tick when a thinking computer's leading candidate changes (rate-limited), your turn starting (two gentle taps), a plan blocked by a computer (soft double), pass or out of moves (a soft descending pattern).
  - Screens: Play and Play again (press), the board appearing (a swell, then four ticks as the start corners light up in play order), settings toggles (selection), lessons completed (success).
  - Game end: one beat per placement revealed, ticks as scores count up and the rating rolls, a celebratory crescendo for 1st place, a calm single beat otherwise.
  - Rich, never noisy: nothing buzzes continuously, overlapping events are merged, and the same event never repeats faster than it can be felt.
  - Settings › Haptics: Full (default), Subtle, Off. The system's haptics setting is always respected.
- No audio in 2.0: sound quality cannot be verified in this production setup, and a silent, haptic game is better than poor sound.

## Adapting to the player's habits

All learning stays on the device and is cleared by Reset progress.

- Orientation memory: a picked-up piece starts in the orientation this player most often places it in.
- Hand and finger: the dragging hand and the lift offset are learned from touches and from adjustments after drops; rotate and flip sit on the side of the dominant thumb.
- Tempo: the computer presentation speed follows the player's own tempo and their hurry taps; the Settings speed is the base.
- Guidance: rule reminders appear only when this player repeatedly tries the same kind of illegal placement, and fade once they stop.
- The tray order never changes, to keep spatial memory.

## Visual design

- Original identity: calm, premium, tactile. Not translucent toy plastic.
- Four refined player colours in the blue / yellow / red / green families, tuned to be distinguishable for common colour-vision deficiencies; each colour also carries its own subtle shape mark so colour is never the only cue.
- Light: warm off-white background, board slightly inset with fine grid lines. Dark: deep ink background, same hierarchy.
- Pieces render as one merged shape with soft rounded cells and a gentle highlight, not as loose squares. Corner start squares are marked in each colour until covered.
- SF Pro Rounded for titles and numbers. iOS 27 Liquid Glass for floating controls. Springs, honouring Reduce Motion.
- New original app icon built from corner-touching polyomino shapes in the four colours; light, dark and tinted variants.

## Localization

English (source) and Japanese only, both written natively, in a String Catalog. App Store metadata in en-US and ja only; the other localizations of the old app are removed.

## Accessibility

Dynamic Type for all text outside the board, VoiceOver labels and values for controls, players and scores, a non-drag placement path, Reduce Motion, colour plus shape distinction.

## Engineering

- Swift 6, SwiftUI, Observation, Core AI. No third-party dependencies in the app. Training tooling (Python, PyTorch, coreai-torch) lives under `Training/` and never ships.
- All previous code, tests, training tooling and docs are removed. Bundle id, team and Xcode signing settings are kept.
- Local Swift package: a pure rules target, an AI target, a matchmaking target, test targets runnable with `swift test` on macOS, and a macOS calibration executable. The iOS app target depends on it.
- AI time budget per computer move: ≤ 0.8 s on an iPhone 12-class device for levels 1…26, ≤ 10 s for long-think levels. Runs off the main actor, cancellable, deterministic for a given seed in tests.
- Persistence: Codable JSON in Application Support with atomic writes (profile, settings, in-progress game).
- `ITSAppUsesNonExemptEncryption = false`.
- No code comments. Express intent through names, extracted functions, types, test names and commit messages. Commit in small steps.
- Simulators only through `simlock`.

## Store

- App Store name, subtitle, description, keywords, promotional text and What's New rewritten for en-US and ja. Keywords contain no trademarks.
- iPhone 6.9" screenshots (1320×2868), 5 per locale, captured from the real app and framed with localized captions in the app's visual language. Old screenshot and preview sets removed from the new version.
- 2.0.0 ships screenshots only. The App Preview video for each locale arrives with the motion update. Each is 6.9", 15–30 s, captured from the real app, and shows picking up, snapping, placing, the computers' thinking show and a 1st-place finish.
- Privacy policy and support pages live on the orphan `gh-pages` branch (the GitHub Pages source, English and Japanese) and describe the app accurately: no data collected, everything stays on the device.
- Archive locally with Xcode, upload, attach the build to version 2.0.0, submit for review with `asc`. Automatic release after approval with phased release.
