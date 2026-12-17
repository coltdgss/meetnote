#!/bin/sh
# Runs the PDF layout checks (android/app/src/androidTest) on a running
# emulator and copies the rendered pages out to lite/golden-out/.
# Run from lite/ after: flutter build apk --debug --target-platform android-x64
# and: (cd android && ./gradlew :app:assembleDebug :app:assembleDebugAndroidTest -Ptarget-platform=android-x64)
set -eu
APP=build/app/outputs/apk/debug/app-debug.apk
TEST=build/app/outputs/apk/androidTest/debug/app-debug-androidTest.apk
adb uninstall com.meetnote.lite.test >/dev/null 2>&1 || true
adb install -r -g "$APP"
adb install -r -g "$TEST"
adb shell am instrument -w com.meetnote.lite.test/androidx.test.runner.AndroidJUnitRunner | tee instrument.txt
mkdir -p golden-out
cp instrument.txt golden-out/
adb shell getprop ro.build.version.sdk > golden-out/sdk.txt
for f in $(adb shell run-as com.meetnote.lite ls files/golden | tr -d '\r'); do
  adb exec-out run-as com.meetnote.lite cat "files/golden/$f" > "golden-out/$f"
done
ls -la golden-out
# am instrument exits 0 even when a test fails.
grep -q '^OK (' instrument.txt
