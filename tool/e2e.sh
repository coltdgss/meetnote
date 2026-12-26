#!/usr/bin/env bash
# Runs the integration test on a booted emulator.
#
# `flutter test` may uninstall and reinstall the app (for example when the
# signature differs), which drops permissions granted at install time. The
# test cannot tap the system permission dialog, so keep granting the
# permissions in the background for as long as the test runs.
#
# If the test fails or hangs, save a screenshot, the foreground activity and
# the log to e2e-debug/ so the workflow can upload them.
set -u
PKG=com.meetnote.app
(
  while true; do
    adb shell pm grant $PKG android.permission.RECORD_AUDIO >/dev/null 2>&1
    adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS >/dev/null 2>&1
    # Yes to "start recording or casting?", asked for the device sound.
    adb shell appops set $PKG PROJECT_MEDIA allow >/dev/null 2>&1
    sleep 1
  done
) &
GRANTER=$!
trap 'kill $GRANTER 2>/dev/null' EXIT

# Make sure the emulator is awake and unlocked, otherwise the app's
# activity can stay behind the lock screen and the test never connects.
adb wait-for-device
adb shell svc power stayon true || true
adb shell input keyevent KEYCODE_WAKEUP || true
adb shell wm dismiss-keyguard || true
adb shell input keyevent 82 || true

adb logcat -b all -c || true
timeout 20m flutter test integration_test/app_test.dart --flavor full -d emulator-5554 --reporter expanded
STATUS=$?
# 124: the run hung (the emulator stopped answering), not a failed check.
# Keep what it showed, then try once more on a woken emulator.
if [ $STATUS -eq 124 ]; then
  mkdir -p e2e-debug/hang
  adb exec-out screencap -p > e2e-debug/hang/screen.png || true
  adb logcat -d -t 3000 > e2e-debug/hang/logcat.txt || true
  echo "::warning::e2e hung after 20 minutes; trying once more"
  adb shell input keyevent KEYCODE_WAKEUP || true
  adb shell wm dismiss-keyguard || true
  adb logcat -c || true
  timeout 15m flutter test integration_test/app_test.dart --flavor full -d emulator-5554 --reporter expanded
  STATUS=$?
fi
# The app died inside Flutter's drawing thread: the emulator draws in software
# and that sometimes crashes, whatever the app does. Say what happened, then run
# the whole test once more. Any other failure, or a second crash, still fails.
if [ $STATUS -ne 0 ] && [ $STATUS -ne 124 ]; then
  CRASH=$(adb logcat -d -b crash 2>/dev/null)
  if grep -q "name: [0-9]*\.raster .*$PKG" <<<"$CRASH" &&
    grep -q "#00 .*libflutter\.so" <<<"$CRASH"; then
    mkdir -p e2e-debug/raster-crash
    echo "$CRASH" > e2e-debug/raster-crash/crash.txt
    grep -E "Fatal signal|signal [0-9]+|Abort message|Cause:|name:|#0[0-9]" <<<"$CRASH" | head -20
    echo "::warning::the app crashed in Flutter's drawing thread on the emulator; trying once more"
    adb logcat -b all -c || true
    timeout 20m flutter test integration_test/app_test.dart --flavor full -d emulator-5554 --reporter expanded
    STATUS=$?
  fi
fi
if [ $STATUS -ne 0 ]; then
  mkdir -p e2e-debug
  adb exec-out screencap -p > e2e-debug/screen.png || true
  adb shell dumpsys activity activities | grep -iE "resumed|topResumed" > e2e-debug/activity.txt || true
  cat e2e-debug/activity.txt || true
  adb logcat -d -t 3000 > e2e-debug/logcat.txt || true
  grep -E "flutter|E2E|meetnote|ActivityTaskManager|AndroidRuntime|Fatal signal|Abort message" e2e-debug/logcat.txt | tail -80 || true
fi
exit $STATUS
