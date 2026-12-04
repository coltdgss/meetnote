#!/usr/bin/env bash
# Runs the integration test on a booted emulator.
#
# `flutter test` may uninstall and reinstall the app (for example when the
# signature differs), which drops permissions granted at install time. The
# test cannot tap the system permission dialog, so keep granting the
# permissions in the background for as long as the test runs.
set -u
PKG=com.meetnote.app
(
  while true; do
    adb shell pm grant $PKG android.permission.RECORD_AUDIO >/dev/null 2>&1
    adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS >/dev/null 2>&1
    sleep 1
  done
) &
GRANTER=$!
trap 'kill $GRANTER 2>/dev/null' EXIT

adb install -r -g build/app/outputs/flutter-apk/app-debug.apk || true
flutter test integration_test/app_test.dart -d emulator-5554 --reporter expanded
