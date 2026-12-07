#ifndef RUNNER_SYSTEM_AUDIO_H_
#define RUNNER_SYSTEM_AUDIO_H_

#include <atomic>
#include <cstdint>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

// Records what the computer is playing (Zoom, Teams, Slack, a browser, any
// app) through WASAPI loopback on the default speakers or headphones, as
// 16 kHz mono 16-bit little-endian PCM. Follows the default output when the
// user switches it, e.g. plugs in a headset. Nothing is written while
// nothing plays; the Dart side fills those gaps with silence.
class SystemAudioCapture {
 public:
  ~SystemAudioCapture();

  // Starts the capture thread. Returns false and fills |error| if Windows
  // has no output device or refuses loopback.
  bool Start(std::string* error);
  void Stop();
  // Takes everything captured since the last call.
  std::vector<uint8_t> Drain();

 private:
  void Run();
  void Append(const float* mono, size_t frames, uint32_t rate);

  std::thread thread_;
  std::atomic<bool> running_{false};
  std::mutex mutex_;
  std::vector<uint8_t> buffer_;
  // Resampler state carried between packets.
  double phase_ = 0;
  float last_ = 0;
  // Start-up result, handed from the thread to Start().
  std::mutex start_mutex_;
  bool started_ = false;
  bool start_done_ = false;
  std::string start_error_;
};

#endif  // RUNNER_SYSTEM_AUDIO_H_
