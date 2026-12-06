#include "audio_decoder.h"

#include <windows.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <wrl/client.h>

#include <algorithm>
#include <cmath>
#include <sstream>

using Microsoft::WRL::ComPtr;

namespace {

constexpr int kOutRate = 16000;
constexpr DWORD kAudio =
    static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM);

std::wstring Widen(const std::string& s) {
  if (s.empty()) return std::wstring();
  int n = ::MultiByteToWideChar(CP_UTF8, 0, s.data(),
                                static_cast<int>(s.size()), nullptr, 0);
  std::wstring w(n, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                        w.data(), n);
  // Dart joins paths with "/"; Media Foundation wants a plain Windows path.
  std::replace(w.begin(), w.end(), L'/', L'\\');
  return w;
}

std::string Hr(const char* what, HRESULT hr) {
  std::ostringstream o;
  o << what << " failed (0x" << std::hex << static_cast<uint32_t>(hr) << ")";
  return o.str();
}

// Linear resample to 16 kHz, written as 16-bit PCM (same as Android).
void AppendResampled(const std::vector<float>& mono, UINT32 rate,
                     std::vector<uint8_t>* out) {
  if (mono.empty() || rate == 0) return;
  const double step = static_cast<double>(rate) / kOutRate;
  const size_t n = static_cast<size_t>(mono.size() / step);
  out->reserve(out->size() + n * 2);
  for (size_t i = 0; i < n; i++) {
    const double p = i * step;
    const size_t j = static_cast<size_t>(p);
    const float a = mono[j];
    const float b = j + 1 < mono.size() ? mono[j + 1] : a;
    double v = (a + (b - a) * (p - j)) * 32768.0;
    v = std::clamp(v, -32768.0, 32767.0);
    const int16_t s = static_cast<int16_t>(v);
    out->push_back(static_cast<uint8_t>(s & 0xff));
    out->push_back(static_cast<uint8_t>((s >> 8) & 0xff));
  }
}

bool DecodeWithReader(IMFSourceReader* reader,
                      const std::vector<std::pair<double, double>>& ranges,
                      std::vector<uint8_t>* out, std::string* error) {
  HRESULT hr = reader->SetStreamSelection(
      static_cast<DWORD>(MF_SOURCE_READER_ALL_STREAMS), FALSE);
  if (SUCCEEDED(hr)) hr = reader->SetStreamSelection(kAudio, TRUE);
  if (FAILED(hr)) {
    *error = Hr("no audio track", hr);
    return false;
  }
  // Ask for 32-bit float samples; rate and channels stay as in the file.
  ComPtr<IMFMediaType> want;
  hr = MFCreateMediaType(&want);
  if (SUCCEEDED(hr)) hr = want->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
  if (SUCCEEDED(hr)) hr = want->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_Float);
  if (SUCCEEDED(hr)) hr = reader->SetCurrentMediaType(kAudio, nullptr, want.Get());
  if (FAILED(hr)) {
    *error = Hr("decoder for this audio format", hr);
    return false;
  }
  ComPtr<IMFMediaType> got;
  hr = reader->GetCurrentMediaType(kAudio, &got);
  if (FAILED(hr)) {
    *error = Hr("GetCurrentMediaType", hr);
    return false;
  }
  const UINT32 rate = MFGetAttributeUINT32(got.Get(),
                                           MF_MT_AUDIO_SAMPLES_PER_SECOND, 0);
  const UINT32 channels =
      MFGetAttributeUINT32(got.Get(), MF_MT_AUDIO_NUM_CHANNELS, 1);
  if (rate == 0 || channels == 0) {
    *error = "unknown sample rate";
    return false;
  }

  for (const auto& range : ranges) {
    // Media Foundation counts time in 100-nanosecond units.
    const LONGLONG start = static_cast<LONGLONG>(range.first * 1e7);
    const LONGLONG end = static_cast<LONGLONG>(range.second * 1e7);
    PROPVARIANT pos;
    PropVariantInit(&pos);
    pos.vt = VT_I8;
    pos.hVal.QuadPart = start;
    hr = reader->SetCurrentPosition(GUID_NULL, pos);
    PropVariantClear(&pos);
    if (FAILED(hr)) {
      *error = Hr("seek", hr);
      return false;
    }
    std::vector<float> mono;
    bool done = false;
    while (!done) {
      DWORD flags = 0;
      LONGLONG ts = 0;
      ComPtr<IMFSample> sample;
      hr = reader->ReadSample(kAudio, 0, nullptr, &flags, &ts, &sample);
      if (FAILED(hr)) {
        *error = Hr("ReadSample", hr);
        return false;
      }
      if (flags & MF_SOURCE_READERF_ENDOFSTREAM) break;
      if (!sample) continue;
      ComPtr<IMFMediaBuffer> buf;
      if (FAILED(sample->ConvertToContiguousBuffer(&buf))) continue;
      BYTE* data = nullptr;
      DWORD len = 0;
      if (FAILED(buf->Lock(&data, nullptr, &len))) continue;
      const float* f = reinterpret_cast<const float*>(data);
      const size_t frames = len / sizeof(float) / channels;
      for (size_t i = 0; i < frames; i++) {
        const LONGLONG t = ts + static_cast<LONGLONG>(i * 1e7 / rate);
        if (t < start) continue;
        if (t > end) {
          done = true;
          break;
        }
        float sum = 0;
        for (UINT32 c = 0; c < channels; c++) sum += f[i * channels + c];
        mono.push_back(sum / channels);
      }
      buf->Unlock();
    }
    AppendResampled(mono, rate, out);
  }
  return true;
}

}  // namespace

bool DecodeRanges(const std::string& utf8_path,
                  const std::vector<std::pair<double, double>>& ranges,
                  std::vector<uint8_t>* out, std::string* error) {
  const HRESULT com = ::CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  HRESULT hr = MFStartup(MF_VERSION, MFSTARTUP_LITE);
  if (FAILED(hr)) {
    *error = Hr("MFStartup", hr);
    if (SUCCEEDED(com)) ::CoUninitialize();
    return false;
  }
  bool ok = false;
  {
    ComPtr<IMFSourceReader> reader;
    hr = MFCreateSourceReaderFromURL(Widen(utf8_path).c_str(), nullptr,
                                     &reader);
    if (FAILED(hr)) {
      *error = Hr("open audio file", hr);
    } else {
      ok = DecodeWithReader(reader.Get(), ranges, out, error);
    }
  }
  MFShutdown();
  if (SUCCEEDED(com)) ::CoUninitialize();
  return ok;
}
