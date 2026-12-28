#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>

#include <memory>
#include <string>

#include "system_audio.h"
#include "win32_window.h"

// Marks a WM_COPYDATA that brings a "meetnote:" link from a second start.
constexpr ULONG_PTR kOpenLinkMessage = 0x4D4E4C4B;

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  // |link| is the "meetnote:" link the app was started with, if any.
  FlutterWindow(const flutter::DartProject& project, std::string link);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // "meetnote/audio": decodes meeting audio for voice prints.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      audio_channel_;
  void RegisterAudioChannel();

  // "meetnote/notify": notifications of Windows, now and at a set time.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      notify_channel_;
  std::string link_;
  void RegisterNotifyChannel();

  // "meetnote/system_audio": records what the computer plays, for online
  // meetings and classes (Zoom, Teams, Slack, browsers...).
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      system_audio_channel_;
  SystemAudioCapture system_audio_;
  void RegisterSystemAudioChannel();
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
