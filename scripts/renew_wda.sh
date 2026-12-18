#!/usr/bin/env bash
# Renew the free 7-day WDA signature and restart WDA.
#
# Run it a day or so BEFORE the old signature expires (the cron line in the README does every 6 days).
# Xcode keeps reusing its cached free-team profile until that profile has expired, so a plain rebuild
# on day 6 changes nothing; the profile then runs out on day 7, and once every app from your developer
# account on the phone has an expired profile, iOS drops the Developer App trust and you have to tap
# Trust again. This script deletes the cached profile first, so Xcode issues a fresh one while the old
# one is still valid, and the trust stays.
#
# The first WDA start after a renewal asks for the phone passcode once (iOS wants it before it lets a
# newly installed runner turn on automation). Run this when the phone is at hand; later restarts don't ask.
set -e
WDA_DIR="${WDA_PROJECT_DIR:-$HOME/Desktop/WebDriverAgent}"
DEVICE="${WDA_DEVICE_ID:?Set WDA_DEVICE_ID environment variable}"
BUNDLE="${WDA_BUNDLE_ID:-}"

drop_free_profile() {
  # only the 7-day (free team) profile of the WDA runner; paid-team profiles are left alone
  local dir f name made ends
  for dir in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$HOME/Library/MobileDevice/Provisioning Profiles"; do
    [ -d "$dir" ] || continue
    for f in "$dir"/*.mobileprovision; do
      [ -e "$f" ] || continue
      name=$(security cms -D -i "$f" 2>/dev/null | plutil -extract Name raw -o - - 2>/dev/null) || continue
      if [ -n "$BUNDLE" ]; then
        [ "$name" = "iOS Team Provisioning Profile: $BUNDLE" ] || continue
      else
        case "$name" in *WebDriverAgentRunner.xctrunner) ;; *) continue ;; esac
      fi
      made=$(security cms -D -i "$f" 2>/dev/null | plutil -extract CreationDate raw -o - - 2>/dev/null)
      ends=$(security cms -D -i "$f" 2>/dev/null | plutil -extract ExpirationDate raw -o - - 2>/dev/null)
      made=$(date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$made" +%s 2>/dev/null || echo 0)
      ends=$(date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$ends" +%s 2>/dev/null || echo 0)
      if [ $((ends - made)) -le $((8 * 86400)) ]; then
        rm -f "$f" && echo "==> Removed cached 7-day profile: $name"
      fi
    done
  done
}

echo "==> Dropping the cached free-team profile so Xcode issues a fresh one ..."
drop_free_profile
echo "==> Rebuilding WDA for device $DEVICE ..."
cd "$WDA_DIR"
xcodebuild build-for-testing -project WebDriverAgent.xcodeproj -scheme WebDriverAgentRunner -destination "id=$DEVICE" -allowProvisioningUpdates
echo "==> Build done. Starting WDA (the phone will ask for its passcode once) ..."
pkill -f "xcodebuild.*test-without-building" 2>/dev/null || true
nohup xcodebuild test-without-building -project WebDriverAgent.xcodeproj -scheme WebDriverAgentRunner -destination "id=$DEVICE" > /tmp/wda_run.log 2>&1 &
echo "==> WDA starting in background. Check /tmp/wda_run.log"
