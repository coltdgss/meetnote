/// How long a recording can go on before the phone's storage is full.
library;

/// Space kept free for the meeting's text, the app and the phone itself.
const storageReserveBytes = 50 * 1000 * 1000;

/// Bytes one second of recording takes in the file the app writes:
/// [ext] is the audio file's extension (wav, ogg or m4a).
double recordingBytesPerSecond(String ext, {bool high = false}) =>
    switch (ext) {
      // 16 kHz 16-bit mono, kept raw for live transcription.
      'wav' => 32000,
      // Opus 32 / 64 kbit/s.
      'ogg' => high ? 8000 : 4000,
      // AAC 48 / 128 kbit/s (Windows: 96 / 160).
      _ => high ? 20000 : 12000,
    };

/// Whole minutes of recording that still fit in [freeBytes].
int minutesLeft(int freeBytes, double bytesPerSecond) {
  final usable = freeBytes - storageReserveBytes;
  if (usable <= 0 || bytesPerSecond <= 0) return 0;
  return usable ~/ bytesPerSecond ~/ 60;
}

/// Below this, recording does not start.
const minStartMinutes = 5;

/// Below this, the record screen and the notification warn.
const warnMinutes = 30;

/// Below this, the recording is stopped and saved before the storage is
/// full, so the file is never cut off in the middle of a write.
const stopMinutes = 1;
