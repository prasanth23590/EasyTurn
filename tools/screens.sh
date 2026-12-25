#!/bin/bash
# Simulator check on a Mac: new screens, a simulated ride, and the real share sheet. Results go to shots/.
set -eu
UDID=$(xcrun simctl list devices available -j | python3 -c "import json,sys; d=json.load(sys.stdin)['devices']; c=[x for r,v in sorted(d.items()) if 'iOS' in r for x in v if x['name'].startswith('iPhone') and 'Pro' in x['name'] and 'Max' not in x['name']]; print(c[-1]['udid'])")
xcrun simctl boot "$UDID" & xcodebuild build-for-testing -project EasyTurn.xcodeproj -scheme EasyTurn \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build ARCHS=arm64 CODE_SIGNING_ALLOWED=NO > screens-build.log 2>&1 \
  || { grep -E "error:" screens-build.log | sort -u | head -40; exit 1; }
wait; xcrun simctl bootstatus "$UDID" > /dev/null
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100
APP=build/Build/Products/Debug-iphonesimulator/EasyTurn.app
BID=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Info.plist")
mkdir -p shots; xcrun simctl install "$UDID" "$APP"
if [ "${ONLY:-}" = film ]; then exec bash tools/film.sh "$UDID" "$BID"; fi
shoot () { xcrun simctl terminate "$UDID" "$BID" 2>/dev/null || true; xcrun simctl launch "$UDID" "$BID" -demo "$2" > /dev/null; sleep 4; xcrun simctl io "$UDID" screenshot "shots/$1.png" 2> /dev/null; }
crashes () { mkdir -p shots; cp "$HOME"/Library/Logs/DiagnosticReports/EasyTurn* shots/ 2>/dev/null || true; }
trap crashes EXIT
if [ "${ONLY:-}" = guide ] || [ "${ONLY:-}" = guide+film ]; then   # pictures for README and docs/HOW-TO.md, with sample data only
  set +e   # one slow screen must not cost the others
  xcrun simctl privacy "$UDID" grant location "$BID"; xcrun simctl ui "$UDID" appearance dark
  snap () { xcrun simctl io "$UDID" screenshot "$1" 2> /dev/null; }
  stop () { xcrun simctl terminate "$UDID" "$BID" 2> /dev/null; }
  # The launch screen stays up while the app waits for a debugger: that picture means "not ready yet".
  xcrun simctl launch --wait-for-debugger "$UDID" "$BID" > /dev/null; sleep 6; snap /tmp/launch.png; LAUNCH=$(shasum < /tmp/launch.png); stop
  # settled <name> <seconds>: until the app shows something and has stopped changing, at most that long.
  settled () {
    local last="" now end=$((SECONDS + $2))
    while [ $SECONDS -lt $end ]; do
      sleep 1.5; snap "shots/$1.png"; now=$(shasum < "shots/$1.png")
      [ "$now" != "$LAUNCH" ] && [ "$now" = "$last" ] && { echo "$1 ready"; return; }
      last=$now
    done
    echo "$1 still changing after $2 s"
  }
  demo () { stop; xcrun simctl launch "$UDID" "$BID" -demo "$1" -AppleLocale en_IN > /dev/null; settled "$1" "${2:-30}"; }
  demo welcome 120
  for name in terms choose confirm done home planner handlebar bikecheck trips tripsend trip garage garageend settings privacy check practice waiting issue about; do demo "$name"; done
  # The same in light mode, the main screens only.
  xcrun simctl ui "$UDID" appearance light; mkdir -p shots/light
  for name in welcome terms choose home planner trips trip garage settings; do
    mv "shots/$name.png" "shots/$name-dark.png"; demo "$name"; mv "shots/$name.png" "shots/light/$name.png"; mv "shots/$name-dark.png" "shots/$name.png"
  done; xcrun simctl ui "$UDID" appearance dark
  xcrun simctl location "$UDID" set 18.9388,72.8354
  demo pin 60
  DATA=$(xcrun simctl get_app_container "$UDID" "$BID" data)
  live () { stop; rm -f "$DATA/Documents/route.txt"; xcrun simctl launch "$UDID" "$BID" -demo live -AppleLocale en_IN "$@" > /dev/null; }
  planned () { for _ in $(seq 90); do [ -s "$DATA/Documents/route.txt" ] && return 0; sleep 1; done; echo "no route"; return 1; }
  live -to "https://maps.google.com/?q=18.9220,72.8347"; planned; settled route 25
  live -start -to "https://maps.google.com/?q=18.9220,72.8347"
  if planned; then
    sleep 8; xcrun simctl location "$UDID" start --speed=12 --interval=1 - < "$DATA/Documents/route.txt"
    for s in 1 2 3 4; do sleep 10; [ $s = 3 ] && xcrun simctl ui "$UDID" appearance light && sleep 2; snap "shots/ride-$s.png"; done
  fi
  if [ -n "${TEXT:-}" ]; then   # a shared link to try, never written down here
    xcrun simctl location "$UDID" set 18.9388,72.8354; live -to "$TEXT"; settled link 60
  fi
  ls -la shots; stop; xcrun simctl location "$UDID" clear
  [ "$ONLY" = guide+film ] && exec bash tools/film.sh "$UDID" "$BID"
  exit 0
fi
if [ -n "${ONLY:-}" ]; then   # a quick look at a few screens: ONLY="trip garage"
  xcrun simctl privacy "$UDID" grant location "$BID"; xcrun simctl location "$UDID" set 18.9388,72.8354
  shoot warmup welcome
  for name in $ONLY; do shoot "$name" "$name"; for s in 4 5 10; do sleep $s; xcrun simctl io "$UDID" screenshot "shots/$name-plus$s.png" 2> /dev/null; done; top -l 2 -n 6 -o cpu -stats command,cpu | tail -7; done
  exit 0
fi
shoot warmup welcome; shoot 01-terms terms; shoot 02-welcome welcome; shoot 03-practice practice; shoot 04-home home
shoot 05-settings settings; shoot 06-privacy privacy; shoot 07-policy policy
shoot 08-trips trips; shoot 09-trip trip; shoot 10-garage garage; shoot 11-bikecheck bikecheck; shoot 12-handlebar handlebar
bash tools/simulated-ride.sh "$UDID" "$BID" 2>&1 | tee ride-check.log
set +e
xcodebuild test-without-building -project EasyTurn.xcodeproj -scheme EasyTurn -destination "id=$UDID" \
  -only-testing:UITests/ShareTests -derivedDataPath build -resultBundlePath share.xcresult CODE_SIGNING_ALLOWED=NO > share-test.log 2>&1
RESULT=$?
mkdir -p shots/share && xcrun xcresulttool export attachments --path share.xcresult --output-path shots/share > /dev/null 2>&1
grep -E "error:|Test Case|UITEST" share-test.log | tail -20
exit $RESULT
