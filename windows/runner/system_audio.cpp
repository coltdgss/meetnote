#include "system_audio.h"

#include <windows.h>
#include <audioclient.h>
#include <mmdeviceapi.h>
#include <ksmedia.h>
#include <wrl/client.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <sstream>

using Microsoft::WRL::ComPtr;

namespace {

constexpr uint32_t kOutRate = 16000;
// Keep at most 30 s if Dart stops reading, so memory cannot run away.
constexpr size_t kMaxBuffer = kOutRate * 2 * 30;
std::condition_variable g_started;

std::string Hr(const char* what, HRESULT hr) {
  std::ostringstream o;
  o << what << " failed (0x" << std::hex << static_cast<uint32_t>(hr) << ")";
  return o.str();
}

std::wstring DefaultId(IMMDeviceEnumerator* e) {
  ComPtr<IMMDevice> dev;
  if (FAILED(e->GetDefaultAudioEndpoint(eRender, eConsole, &dev))) return L"";
  LPWSTR id = nullptr;
  if (FAILED(dev->GetId(&id)) || !id) return L"";
  std::wstring s(id);
  ::CoTaskMemFree(id);
  return s;
}

enum class Sample { kFloat, kInt16, kInt24, kInt32, kUnknown };

Sample KindOf(const WAVEFORMATEX* f) {
  WORD tag = f->wFormatTag;
  if (tag == WAVE_FORMAT_EXTENSIBLE) {
    const auto* x = reinterpret_cast<const WAVEFORMATEXTENSIBLE*>(f);
    if (x->SubFormat == KSDATAFORMAT_SUBTYPE_IEEE_FLOAT) {
      tag = WAVE_FORMAT_IEEE_FLOAT;
    } else if (x->SubFormat == KSDATAFORMAT_SUBTYPE_PCM) {
      tag = WAVE_FORMAT_PCM;
    }
  }
  if (tag == WAVE_FORMAT_IEEE_FLOAT && f->wBitsPerSample == 32) {
    return Sample::kFloat;
  }
  if (tag == WAVE_FORMAT_PCM) {
    switch (f->wBitsPerSample) {
      case 16: return Sample::kInt16;
      case 24: return Sample::kInt24;
      case 32: return Sample::kInt32;
    }
  }
  return Sample::kUnknown;
}

// Mixes one frame of any supported format down to a single float.
float FrameToMono(const BYTE* p, Sample kind, int channels, int bytes) {
  float sum = 0;
  for (int c = 0; c < channels; c++) {
    const BYTE* s = p + c * bytes;
    switch (kind) {
      case Sample::kFloat:
        sum += *reinterpret_cast<const float*>(s);
        break;
      case Sample::kInt16:
        sum += *reinterpret_cast<const int16_t*>(s) / 32768.0f;
        break;
      case Sample::kInt24: {
        int32_t v = (s[0] << 8) | (s[1] << 16) | (s[2] << 24);
        sum += (v >> 8) / 8388608.0f;
        break;
      }
      case Sample::kInt32:
        sum += *reinterpret_cast<const int32_t*>(s) / 2147483648.0f;
        break;
      default:
        break;
    }
  }
  return channels > 0 ? sum / channels : 0;
}

}  // namespace

SystemAudioCapture::~SystemAudioCapture() { Stop(); }

bool SystemAudioCapture::Start(std::string* error) {
  Stop();
  {
    std::lock_guard<std::mutex> lock(mutex_);
    buffer_.clear();
  }
  phase_ = 0;
  last_ = 0;
  {
    std::lock_guard<std::mutex> lock(start_mutex_);
    started_ = false;
    start_done_ = false;
    start_error_.clear();
  }
  running_ = true;
  thread_ = std::thread([this]() { Run(); });
  std::unique_lock<std::mutex> lock(start_mutex_);
  g_started.wait_for(lock, std::chrono::seconds(10),
                     [this]() { return start_done_; });
  if (!start_done_ || !started_) {
    *error = start_done_ ? start_error_ : "system audio did not start";
    lock.unlock();
    Stop();
    return false;
  }
  return true;
}

void SystemAudioCapture::Stop() {
  running_ = false;
  if (thread_.joinable()) thread_.join();
}

std::vector<uint8_t> SystemAudioCapture::Drain() {
  std::lock_guard<std::mutex> lock(mutex_);
  std::vector<uint8_t> out;
  out.swap(buffer_);
  return out;
}

void SystemAudioCapture::Append(const float* mono, size_t frames,
                                uint32_t rate) {
  if (frames == 0 || rate == 0) return;
  // Linear resample to 16 kHz, continuing smoothly across packets.
  const double step = static_cast<double>(rate) / kOutRate;
  std::vector<uint8_t> out;
  out.reserve(static_cast<size_t>(frames / step + 2) * 2);
  double p = phase_;
  while (p < static_cast<double>(frames)) {
    const auto j = static_cast<int64_t>(std::floor(p));
    const float a = j < 0 ? last_ : mono[j];
    const float b = j + 1 < static_cast<int64_t>(frames) ? mono[j + 1] : a;
    const double t = p - std::floor(p);
    double v = (a + (b - a) * t) * 32768.0;
    v = std::clamp(v, -32768.0, 32767.0);
    const auto s = static_cast<int16_t>(v);
    out.push_back(static_cast<uint8_t>(s & 0xff));
    out.push_back(static_cast<uint8_t>((s >> 8) & 0xff));
    p += step;
  }
  phase_ = p - static_cast<double>(frames);
  last_ = mono[frames - 1];
  std::lock_guard<std::mutex> lock(mutex_);
  buffer_.insert(buffer_.end(), out.begin(), out.end());
  if (buffer_.size() > kMaxBuffer) {
    buffer_.erase(buffer_.begin(),
                  buffer_.begin() + (buffer_.size() - kMaxBuffer));
  }
}

void SystemAudioCapture::Run() {
  const HRESULT co = ::CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  bool first = true;
  auto report = [this](bool ok, const std::string& err) {
    std::lock_guard<std::mutex> lock(start_mutex_);
    if (start_done_) return;
    started_ = ok;
    start_error_ = err;
    start_done_ = true;
    g_started.notify_all();
  };

  ComPtr<IMMDeviceEnumerator> enumerator;
  HRESULT hr = ::CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                  CLSCTX_ALL, IID_PPV_ARGS(&enumerator));
  if (FAILED(hr)) {
    report(false, Hr("audio devices", hr));
    running_ = false;
  }

  // One pass per output device; a new pass starts when the default output
  // changes or the device disappears.
  while (running_) {
    std::string err;
    ComPtr<IMMDevice> device;
    ComPtr<IAudioClient> client;
    ComPtr<IAudioCaptureClient> capture;
    WAVEFORMATEX* format = nullptr;
    const std::wstring id = DefaultId(enumerator.Get());
    hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device);
    if (FAILED(hr)) err = Hr("no speakers or headphones", hr);
    if (err.empty()) {
      hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                            reinterpret_cast<void**>(client.GetAddressOf()));
      if (FAILED(hr)) err = Hr("audio client", hr);
    }
    if (err.empty()) {
      hr = client->GetMixFormat(&format);
      if (FAILED(hr)) err = Hr("mix format", hr);
    }
    if (err.empty() && KindOf(format) == Sample::kUnknown) {
      err = "unsupported output format";
    }
    if (err.empty()) {
      // 200 ms buffer, polled every 10 ms.
      hr = client->Initialize(AUDCLNT_SHAREMODE_SHARED,
                              AUDCLNT_STREAMFLAGS_LOOPBACK, 2000000, 0,
                              format, nullptr);
      if (FAILED(hr)) err = Hr("loopback", hr);
    }
    if (err.empty()) {
      hr = client->GetService(IID_PPV_ARGS(&capture));
      if (FAILED(hr)) err = Hr("capture service", hr);
    }
    if (err.empty()) {
      hr = client->Start();
      if (FAILED(hr)) err = Hr("start", hr);
    }
    if (!err.empty()) {
      if (format) ::CoTaskMemFree(format);
      if (first) {
        report(false, err);
        break;
      }
      // A device in the middle of switching: try again shortly.
      ::Sleep(500);
      continue;
    }
    if (first) {
      report(true, "");
      first = false;
    }

    const Sample kind = KindOf(format);
    const int channels = format->nChannels;
    const int bytes = format->wBitsPerSample / 8;
    const uint32_t rate = format->nSamplesPerSec;
    std::vector<float> mono;
    auto last_check = std::chrono::steady_clock::now();
    bool restart = false;
    while (running_ && !restart) {
      ::Sleep(10);
      UINT32 packet = 0;
      hr = capture->GetNextPacketSize(&packet);
      while (SUCCEEDED(hr) && packet > 0) {
        BYTE* data = nullptr;
        UINT32 frames = 0;
        DWORD flags = 0;
        hr = capture->GetBuffer(&data, &frames, &flags, nullptr, nullptr);
        if (FAILED(hr)) break;
        mono.assign(frames, 0.0f);
        if (!(flags & AUDCLNT_BUFFERFLAGS_SILENT)) {
          const int frame_bytes = channels * bytes;
          for (UINT32 i = 0; i < frames; i++) {
            mono[i] = FrameToMono(data + i * frame_bytes, kind, channels,
                                  bytes);
          }
        }
        capture->ReleaseBuffer(frames);
        Append(mono.data(), mono.size(), rate);
        hr = capture->GetNextPacketSize(&packet);
      }
      if (FAILED(hr)) restart = true;  // e.g. AUDCLNT_E_DEVICE_INVALIDATED
      const auto now = std::chrono::steady_clock::now();
      if (now - last_check > std::chrono::seconds(1)) {
        last_check = now;
        if (DefaultId(enumerator.Get()) != id) restart = true;
      }
    }
    client->Stop();
    ::CoTaskMemFree(format);
  }
  if (first) report(false, "system audio stopped");
  enumerator.Reset();
  if (SUCCEEDED(co)) ::CoUninitialize();
}
