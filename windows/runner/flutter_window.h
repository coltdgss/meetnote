#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>

#include <memory>

#include "system_audio.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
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

  // "meetnote/system_audio": records what the computer plays, for online
  // meetings and classes (Zoom, Teams, Slack, browsers...).
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      system_audio_channel_;
  SystemAudioCapture system_audio_;
  void RegisterSystemAudioChannel();

  // "meetnote/window": the small window above other programs.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;
  void RegisterWindowChannel();
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
