#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <string>
#include <vector>

#include "flutter_window.h"
#include "toasts.h"
#include "utils.h"

namespace {

// The "meetnote:" link this start was asked to open, from a notification.
std::string LinkOf(const std::vector<std::string>& arguments) {
  for (const auto& a : arguments) {
    if (a.rfind("meetnote:", 0) == 0 && a.size() < 512) return a;
  }
  return "";
}

// Brings the MeetNote that is already running to the front and hands it
// |link|. Two at once would write over each other's meetings.
bool HandOver(const std::string& link) {
  HWND window = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"MeetNote");
  if (!window) return false;
  if (::IsIconic(window)) ::ShowWindow(window, SW_RESTORE);
  ::SetForegroundWindow(window);
  if (!link.empty()) {
    COPYDATASTRUCT data{};
    data.dwData = kOpenLinkMessage;
    data.cbData = static_cast<DWORD>(link.size());
    data.lpData = const_cast<char*>(link.data());
    DWORD_PTR ignored = 0;
    ::SendMessageTimeoutW(window, WM_COPYDATA, 0,
                          reinterpret_cast<LPARAM>(&data), SMTO_ABORTIFHUNG,
                          5000, &ignored);
  }
  return true;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  const std::string link = LinkOf(command_line_arguments);

  // Held until the app ends.
  ::CreateMutexW(nullptr, FALSE, L"Local\\MeetNote.running");
  if (::GetLastError() == ERROR_ALREADY_EXISTS && HandOver(link)) {
    ::CoUninitialize();
    return EXIT_SUCCESS;
  }
  RegisterToasts();

  flutter::DartProject project(L"data");

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, link);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 800);
  if (!window.Create(L"MeetNote", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
