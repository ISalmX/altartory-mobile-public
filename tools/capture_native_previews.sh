#!/bin/bash
set -euo pipefail
mkdir -p build/previews
xcrun simctl list devices available -j > build/simulator-devices.json
SIMULATOR_ID=$(python3 - <<'PY'
import json
j=json.load(open('build/simulator-devices.json'))
devices=[d for group in j['devices'].values() for d in group if d.get('isAvailable') and d['name'].startswith('iPhone')]
devices.sort(key=lambda d:(not d['name'].startswith('iPhone 16 Pro'),d['name']))
if not devices:raise SystemExit('No iPhone simulator available')
print(devices[0]['udid'])
PY
)
xcrun simctl boot "$SIMULATOR_ID" || true
xcrun simctl bootstatus "$SIMULATOR_ID" -b
xcodebuild -quiet -project AlTartoryEV.xcodeproj -scheme AlTartoryEV -configuration Debug -sdk iphonesimulator -destination "id=$SIMULATOR_ID" -derivedDataPath build/Simulator CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG build
SIMULATOR_APP=build/Simulator/Build/Products/Debug-iphonesimulator/AlTartoryEV.app
codesign --force --deep --sign - "$SIMULATOR_APP"
BUNDLE_ID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$SIMULATOR_APP/Info.plist")
xcrun simctl install "$SIMULATOR_ID" "$SIMULATOR_APP"
xcrun simctl status_bar "$SIMULATOR_ID" override --time '9:41' --batteryState charged --batteryLevel 100
collect_diagnostics() {
  mkdir -p build/previews/diagnostics
  find "$HOME/Library/Logs/DiagnosticReports" -maxdepth 2 -type f -name 'AlTartoryEV*' -exec cp {} build/previews/diagnostics/ \; || true
  find "$HOME/Library/Developer/CoreSimulator/Devices/$SIMULATOR_ID/data/Library/Logs" -type f -name '*AlTartoryEV*' -exec cp {} build/previews/diagnostics/ \; || true
  xcrun simctl spawn "$SIMULATOR_ID" log show --last 2m --style compact --predicate 'process == "AlTartoryEV"' > build/previews/diagnostics/runtime.log 2>&1 || true
}
# Exercise the production PDF renderer and inspect the generated PDF's pixels.
SIMCTL_CHILD_TARTORY_DESIGN_SCREEN=customer-invoice-pdf-proof xcrun simctl launch "$SIMULATOR_ID" "$BUNDLE_ID"
APP_DATA=$(xcrun simctl get_app_container "$SIMULATOR_ID" "$BUNDLE_ID" data)
for PDF_ATTEMPT in $(seq 1 45); do
  if [ -f "$APP_DATA/Documents/invoice122-proof.done" ] || [ -f "$APP_DATA/Documents/invoice122-proof.failed" ]; then break; fi
  sleep 1
done
for PDF_FILE in "$APP_DATA"/Documents/invoice122-proof.*; do
  if [ -f "$PDF_FILE" ]; then cp "$PDF_FILE" build/previews/; fi
done
if [ ! -f build/previews/invoice122-proof.done ]; then
  if [ -f build/previews/invoice122-proof.failed ]; then cat build/previews/invoice122-proof.failed; fi
  collect_diagnostics
  exit 1
fi
cat build/previews/invoice122-proof.json
for SCREEN in customer-live139 staff-live139 owner-live139 owner-navigation128 owner-operations128 owner-customers128 owner-finance128 customer-benefits128 owner-policy126 owner-policy-settings126 owner-policy-decisions126 owner-policy-faults126 auth-login auth-register owner-settings-form owner-services owner-finance-services owner-fleet-services owner-home owner-chargers owner-sessions owner-load owner-management owner-vehicles owner-points customer-notifications customer-notice-settings customer-queue customer-wallet customer-help customer-manual customer-security customer-services customer-statement customer-rescue customer-coupons staff-requests customer-invoice customer-home customer-home-active customer-session customer-account customer-fleet-manager customer-fleet-history customer-fleet-driver customer-fleet-unlinked customer-fleet-error staff-home staff-wallets; do
  xcrun simctl terminate "$SIMULATOR_ID" "$BUNDLE_ID" >/dev/null 2>&1 || true
  sleep 1
  LAUNCHED=false
  for ATTEMPT in 1 2 3; do
    if SIMCTL_CHILD_TARTORY_DESIGN_SCREEN="$SCREEN" xcrun simctl launch "$SIMULATOR_ID" "$BUNDLE_ID"; then
      LAUNCHED=true
      break
    fi
    sleep 3
  done
  if [ "$LAUNCHED" != true ]; then
    mkdir -p build/previews/diagnostics
    find "$HOME/Library/Logs/DiagnosticReports" -maxdepth 1 -name 'AlTartoryEV*' -exec cp {} build/previews/diagnostics/ \; || true
    exit 1
  fi
  sleep 3
  if ! pgrep -x AlTartoryEV >/dev/null; then
    echo "FAIL: app exited before capture on $SCREEN"
    collect_diagnostics
    exit 1
  fi
  xcrun simctl io "$SIMULATOR_ID" screenshot "build/previews/$SCREEN.png"
done
printf '%s\n' 'Actual SwiftUI iPhone simulator screenshots. Example fixture data only; network and commands disabled in this DEBUG preview. Fixtures excluded from Release IPA.' > build/previews/README.txt






