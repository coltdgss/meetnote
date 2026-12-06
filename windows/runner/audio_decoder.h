#ifndef RUNNER_AUDIO_DECODER_H_
#define RUNNER_AUDIO_DECODER_H_

#include <cstdint>
#include <string>
#include <utility>
#include <vector>

// Decodes the given time ranges (seconds) of an audio file with Windows'
// own Media Foundation codecs (AAC/m4a, MP3, WAV, FLAC...) into 16 kHz mono
// 16-bit little-endian PCM, joined together. The Windows counterpart of
// AudioDecoder in the Android MainActivity, for on-device voice prints.
// Returns false and fills |error| on failure. Call from a worker thread.
bool DecodeRanges(const std::string& utf8_path,
                  const std::vector<std::pair<double, double>>& ranges,
                  std::vector<uint8_t>* out, std::string* error);

#endif  // RUNNER_AUDIO_DECODER_H_
