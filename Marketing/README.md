# Kado store screenshots

The five scenes in `Scenes.json` use the app’s Debug scenarios. Each scene selects a real game state, a player color when needed, a poster palette and one headline and caption per language. The thinking scene uses the mixed long-think table. Its Debug pause holds the computer’s reply so the real candidate pieces remain visible.

## Capture on macOS

Run `simlock whoami`, `simlock instructions` and `simlock catalog`. With a running Simlock lease for an iPhone 17 Pro Max on iOS 27, set `GRANT` to the path of its JSON grant and `WORK` to an output directory outside the repository. Run these commands from the repository root with Xcode 27 and jq installed. The capture script installs the Debug app on the leased simulator and overrides its appearance and status bar.

```zsh
device=$(jq -er .device.address "$GRANT")
deviceSet=$(jq -r '.environment.SIMLOCK_IOS_DEVICE_SET // empty' "$GRANT")
destination=(-destination "platform=iOS Simulator,id=$device")
if [[ -n "$deviceSet" ]]; then
  destination+=("-DVTSimulatorSetLocation=$deviceSet")
fi
xcodebuild build -project App/Kado.xcodeproj -scheme Kado -configuration Debug \
  "${destination[@]}" -derivedDataPath "$WORK/DerivedData"
zsh Marketing/capture.zsh "$GRANT" "$WORK/DerivedData/Build/Products/Debug-iphonesimulator/Kado.app" "$WORK/captures"
simlock simctl status_bar "$device" clear
simlock release "$(jq -er .lease.id "$GRANT")"
```

## Compose and verify

```zsh
swiftc Marketing/Compose.swift -o "$WORK/compose"
"$WORK/compose" Marketing/Scenes.json "$WORK/captures" "$WORK/store-shots"
for locale in en-US ja; do
  mkdir -p "$WORK/staging/$locale"
  cp "$WORK/store-shots/$locale"/0[1-5]-*.png "$WORK/staging/$locale/"
  asc screenshots validate --path "$WORK/staging/$locale" --device-type IPHONE_69
done
```

Review each language’s `contact-sheet.png`, then inspect the ten opaque 1320 × 2868 PNGs. Upload only the five numbered files in each staging directory. The compositor checks text bounds and scales each complete capture uniformly. The device mask comes from the simulator. Generated files stay outside Git.
