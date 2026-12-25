#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>
#include <thread>

#include "audio_decoder.h"
#include "flutter/generated_plugin_registrant.h"

namespace {

using AudioResult = flutter::MethodResult<flutter::EncodableValue>;

// Sent from the decoding thread back to the window, because a channel
// answer must be given on the thread the window runs on.
constexpr UINT kDecodeDone = WM_APP + 1;

struct DecodeJob {
  std::unique_ptr<AudioResult> result;
  bool ok = false;
  std::vector<uint8_t> pcm;
  std::string error;
};

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  RegisterAudioChannel();
  RegisterSystemAudioChannel();
  RegisterWindowChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::RegisterAudioChannel() {
  audio_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "meetnote/audio",
          &flutter::StandardMethodCodec::GetInstance());
  HWND hwnd = GetHandle();
  audio_channel_->SetMethodCallHandler(
      [hwnd](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<AudioResult> result) {
        if (call.method_name() != "decodeRanges") {
          result->NotImplemented();
          return;
        }
        const auto* args =
            std::get_if<flutter::EncodableMap>(call.arguments());
        if (!args) {
          result->Error("decode", "missing arguments");
          return;
        }
        std::string path;
        std::vector<std::pair<double, double>> ranges;
        auto p = args->find(flutter::EncodableValue("path"));
        if (p != args->end()) {
          if (const auto* s = std::get_if<std::string>(&p->second)) path = *s;
        }
        auto r = args->find(flutter::EncodableValue("ranges"));
        if (r != args->end()) {
          if (const auto* list =
                  std::get_if<flutter::EncodableList>(&r->second)) {
            for (const auto& item : *list) {
              const auto* pair = std::get_if<flutter::EncodableList>(&item);
              if (!pair || pair->size() < 2) continue;
              const auto* a = std::get_if<double>(&(*pair)[0]);
              const auto* b = std::get_if<double>(&(*pair)[1]);
              if (a && b) ranges.emplace_back(*a, *b);
            }
          }
        }
        auto* job = new DecodeJob();
        job->result = std::move(result);
        std::thread([hwnd, job, path, ranges]() {
          job->ok = DecodeRanges(path, ranges, &job->pcm, &job->error);
          if (!::PostMessage(hwnd, kDecodeDone, 0,
                             reinterpret_cast<LPARAM>(job))) {
            delete job;  // The window is gone.
          }
        }).detach();
      });
}

void FlutterWindow::RegisterSystemAudioChannel() {
  system_audio_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "meetnote/system_audio",
          &flutter::StandardMethodCodec::GetInstance());
  system_audio_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<AudioResult> result) {
        const std::string& m = call.method_name();
        if (m == "supported") {
          result->Success(flutter::EncodableValue(true));
        } else if (m == "start") {
          std::string error;
          if (system_audio_.Start(&error)) {
            result->Success(flutter::EncodableValue(true));
          } else {
            result->Error("system_audio", error);
          }
        } else if (m == "read") {
          result->Success(flutter::EncodableValue(system_audio_.Drain()));
        } else if (m == "stop") {
          system_audio_.Stop();
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::RegisterWindowChannel() {
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "meetnote/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<AudioResult> result) {
        const auto* on = std::get_if<bool>(call.arguments());
        if (call.method_name() != "float" || !on) {
          result->NotImplemented();
          return;
        }
        SetFloating(*on);
        result->Success();
      });
}

void FlutterWindow::OnDestroy() {
  system_audio_.Stop();
  system_audio_channel_ = nullptr;
  window_channel_ = nullptr;
  audio_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case kDecodeDone: {
      std::unique_ptr<DecodeJob> job(reinterpret_cast<DecodeJob*>(lparam));
      if (job->ok) {
        job->result->Success(flutter::EncodableValue(std::move(job->pcm)));
      } else {
        job->result->Error("decode", job->error);
      }
      return 0;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
