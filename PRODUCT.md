# Kado 2.0 — Product Spec

Zero-based rebuild of the App Store app `com.tomokisun.blokus` (App Store Connect app id 6739541530, team AV9FQ3YF56). Version 2.0.0, build 32.

## Product decisions

- Name: **Kado** (角, "corner"). Home-screen display name `Kado`. App Store name `Kado: Corner Block Duel` (localized per locale, max 30 chars). The word "Blokus" and any Mattel branding, look, or wording must not appear anywhere: app UI, code identifiers shown to users, store metadata, keywords, screenshots.
- One mode only: **You vs Computer**, 1v1 duel on a **14×14 board**. Each side owns the full set of 21 free polyominoes of size 1–5 (89 squares).
- Rules: a side's first piece must cover its start square (human `(4,4)`, computer `(9,9)`, 0-indexed row/col). Every later piece must touch at least one same-color piece corner-to-corner and must never share an edge with a same-color piece. Pieces never overlap and stay inside the board. A side with no legal move passes for the rest of the game. The game ends when neither side can move.
- Scoring shown to the user is positive: squares placed. +15 bonus for placing all 21 pieces, +5 more if the monomino was the last piece placed. Higher score wins; equal is a draw.
- First move alternates between games (human first in game 1).
- iPhone only, portrait only, iOS 26.0+. Offline. No accounts, analytics, ads, tracking, or network access.

## Adaptive difficulty

PO hypothesis: an opponent slightly stronger than the player gives the best experience. Adopted with two adjustments so "slightly stronger" never turns into a losing spiral:

- Target the player's expected win rate at about **40%** rather than lower.
- **Streak relief**: after 2 consecutive losses the next opponent is matched evenly (50%); after 3 or more, slightly weaker (~60% expected win). Any win returns to the +40% target.
- **Welcome game**: the very first game is set up so a newcomer is likely to win (~70%), because a first win anchors retention.

Mechanics:

- Computer strength levels `1…20`. Each level has an Elo rating measured by self-play calibration (round-robin on macOS, results checked in as a table). Adjacent levels should be roughly 50–100 Elo apart, strictly increasing. Level 1 must be beatable by someone playing their first game; it still plays legal, plausible-looking moves. Level 20 is the strongest the device can compute in ≤1.5 s on an iPhone 12-class CPU.
- Player rating: Elo. Starts at the Elo of level 4. K = 64 for the first 5 games, 32 after.
- Opponent pick: target Elo = player rating + margin, where margin is the value giving the expected win rates above (≈ +70 normal, 0 after 2 losses, −70 after 3+ losses, −150 for the welcome game). Choose the level whose Elo is closest.
- Shown to the user: opponent as `Lv N`, the player's rating with the change after each game, and a W–L record. No manual difficulty picker.
- Resigning counts as a loss.

## Experience

Screens:

1. **Home** — the app's mark, the next opponent (`Lv N`), the player's rating and record, one primary button (`Play`, or `Resume` when a game is in progress). Secondary: How to play, Settings. Nothing else.
2. **Game** — board on top, full width with small margins. Compact score header: both sides' colour chip, score, pieces left, whose turn, computer "thinking" state. Below the board: the player's remaining pieces, all 21 visible without scrolling on a 6.1" iPhone, pieces with no legal placement dimmed, plus a selected-piece area with rotate and flip controls. Menu with Resign (confirmation) and Home.
3. **Result** — win/lose/draw, both scores, rating change, next opponent level, `Play again` as primary, `Home` secondary. The final board stays visible behind it.
4. **How to play** — three short illustrated cards: cover your start square; touch your own colour only at corners; never side-to-side with your own colour.
5. **Settings** — haptics, placement hints, reset progress (confirmation), privacy policy link, version.

Interaction:

- Primary input is drag and drop from the tray or the selected-piece area onto the board. While dragging, the piece is shown at board-cell scale, lifted above the finger so it is never hidden by it, snapped to the grid. Legal positions show in the player's colour; illegal positions show clearly as invalid. Releasing on a legal position places the piece (haptic + settle animation); anywhere else returns it.
- Tap a tray piece to select it; tap the selected piece to rotate 90°; a flip control mirrors it. A precise alternative to dragging must exist (for example, tap a board cell to position the selected piece, then confirm), so placement never depends on fine motor control.
- Placement hints (default on): the player's open corner cells are subtly marked; pieces with no legal placement are dimmed.
- Computer turn: input disabled, visible thinking state with a minimum 0.6 s so moves never feel instantaneous, the new piece animates in and stays highlighted briefly.
- When the human has no moves left, say so and play the computer's remaining moves out quickly, with a way to skip to the result.
- First game: lightweight coach marks that teach the three rules in context and disappear once satisfied.
- Games autosave after every move and resume after the app is killed.

## Visual design

- Original identity: calm, premium, tactile. Not toy-like primary plastic.
- Light: warm off-white background, board slightly inset with fine grid lines. Dark: deep ink background, same hierarchy.
- Player colour: a vivid blue. Computer colour: a warm orange. A colour-blind-safe pairing; computer pieces also carry a subtle shape mark so colour is never the only cue.
- Pieces render as one merged shape with soft rounded cells and a gentle highlight, not as loose squares.
- SF Pro Rounded for titles and numbers. iOS 26 Liquid Glass for floating controls.
- Motion uses springs and honours Reduce Motion.
- New original app icon: two corner-touching polyomino shapes in the two side colours; light, dark and tinted variants.

## Localization

All UI strings in a String Catalog: English (source), Japanese, French, Spanish, Simplified Chinese, Korean, Hindi. App Store metadata in the same 7 store locales (en-US, ja, fr-FR, es-ES, zh-Hans, ko, hi).

## Accessibility

Dynamic Type for all text outside the board, VoiceOver labels and values for controls and scores, a non-drag placement path, Reduce Motion, colour plus shape distinction.

## Engineering

- Swift 6, SwiftUI, Observation. No third-party dependencies.
- All previous code, tests, training tooling and docs are removed. The bundle id, team and Xcode signing settings are kept.
- Local Swift package with a pure rules target, an AI target, test targets runnable with `swift test` on macOS, and a macOS calibration executable. The iOS app target depends on it.
- AI runs off the main actor, is cancellable, and is deterministic for a given seed in tests.
- Persistence: Codable JSON in Application Support with atomic writes (profile, settings, in-progress game).
- `ITSAppUsesNonExemptEncryption = false`.
- No code comments. Express intent through names, extracted functions, types, test names and commit messages. Commit in small steps.
- Simulators only through `simlock`.

## Store

- App Store name, subtitle, description, keywords, promotional text and What's New rewritten for all 7 locales. Keywords contain no trademarks.
- iPhone 6.9" screenshots (1320×2868), 5 per locale, captured from the real app and framed with localized captions in the app's visual language. Old screenshot sets removed from the new version.
- Privacy policy and support pages live in `/docs` (GitHub Pages source) and describe the app accurately: no data collected.
- Archive locally with Xcode, upload, attach build 32 to version 2.0.0, submit for review with `asc`.
