set -euo pipefail
grant=${1:?Provide a live Simlock lease JSON path}
product=${2:?Provide the Debug app path}
output=${3:?Provide an output directory outside the repository}
scenes="${0:a:h}/Scenes.json"
device=$(jq -er 'select(.device.spec.platform == "ios" and .device.spec.model == "iPhone 17 Pro Max" and .device.physical == false) | .device.address' "$grant")
bundle=$(plutil -extract CFBundleIdentifier raw "$product/Info.plist")
test -f "$product/Scenarios.json"
simlock simctl install "$device" "$product"
simlock simctl ui "$device" appearance light
simlock simctl status_bar "$device" override --time 9:41 --batteryState discharging --batteryLevel 100 --cellularMode active --cellularBars 4 --wifiMode active --wifiBars 3
for locale in en-US ja; do
  if [[ $locale == ja ]]; then
    language=ja
    region=ja_JP
  else
    language=en
    region=en_US
  fi
  mkdir -p "$output/$locale"
  while read -r id scenario color table; do
    flags=(-AppleLanguages "($language)" -AppleLocale "$region" -scenario "$scenario" -skip-coach)
    if [[ "$color" != "-" ]]; then
      flags+=(-human-color "$color")
    fi
    if [[ "$table" == mixed-long ]]; then
      flags+=(-mixed-long-table)
    fi
    simlock simctl launch --terminate-running-process "$device" "$bundle" "${flags[@]}"
    sleep 4
    simlock simctl io "$device" screenshot --type=png --mask=black "$output/$locale/$id.png"
  done < <(jq -r '.[] | [.id, .scenario, (.color // "-"), (.table // "-")] | @tsv' "$scenes")
done
