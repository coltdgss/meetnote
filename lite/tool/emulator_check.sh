#!/usr/bin/env bash
# Runs integration_test/emulator_test.dart in the real app on the running
# emulator, with tool/emulator_helper.py serving the sample speech and
# collecting screenshots and results in emulator-out/.
# Usage (from lite/): tool/emulator_check.sh SPEECH_DIR FULL(true|false)
set -u
SPEECH="$1"
FULL="${2:-true}"
OUT=emulator-out
mkdir -p "$OUT"
TEST_APK=build/app/outputs/apk/androidTest/debug/app-debug-androidTest.apk
adb uninstall com.meetnote.lite.test >/dev/null 2>&1 || true
python3 tool/emulator_helper.py "$SPEECH" "$OUT" "$TEST_APK" > "$OUT/helper.log" 2>&1 &
HELPER=$!
sleep 2
adb shell settings put global window_animation_scale 0 || true
flutter test integration_test/emulator_test.dart -d emulator-5554 \
  --dart-define=FULL="$FULL" --timeout 240m --reporter expanded 2>&1 | tee "$OUT/test.txt"
STATUS=${PIPESTATUS[0]}
kill $HELPER || true
cat "$OUT/helper.log" | grep -v '^RESULT' || true
if [ "$STATUS" != 0 ]; then
  # Why did the app or test stop? Crash buffer, memory kills, process deaths.
  adb logcat -d > "$OUT/logcat.txt" 2>/dev/null || true
  echo "=== crash buffer ==="
  adb logcat -d -b crash 2>/dev/null | tail -80 || true
  echo "=== kills and deaths ==="
  grep -E "lowmemorykiller|lmkd|Killing|has died|FATAL|ANR in|Fatal signal|OutOfMemory|meetnote" "$OUT/logcat.txt" | grep -vE "SENDTO|TransitionRequestInfo" | tail -80 || true
  adb shell dumpsys meminfo com.meetnote.lite 2>/dev/null | head -30 || true
fi
exit $STATUS
