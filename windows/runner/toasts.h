#ifndef RUNNER_TOASTS_H_
#define RUNNER_TOASTS_H_

#include <cstdint>
#include <string>
#include <vector>

// Notifications of Windows, also at a later time when the app is closed.
// Tapping one opens a "meetnote:" link, which starts the app with it (or
// hands it to the one already running, see main.cpp). All text is UTF-8.
//
// Nothing here throws; what went wrong is written to |error|.

struct ToastButton {
  std::string label;
  std::string link;
};

struct ToastText {
  std::string title;
  std::string text;
  std::string link;
  std::vector<ToastButton> buttons;
};

struct ToastLater {
  ToastText toast;
  int64_t at_ms = 0;     // Since 1970, UTC.
  int64_t until_ms = 0;  // Not worth showing after this.
};

// Tells Windows the app's name and icon for notifications and that it opens
// "meetnote:" links. For this user only, no administrator rights.
void RegisterToasts();

// Whether the user lets this app show notifications.
bool ToastsAllowed();

bool ShowToast(const ToastText& toast, std::string* error);

// Replaces every reminder planned before with |later|.
bool PlanToasts(const std::vector<ToastLater>& later, std::string* error);

// How many reminders Windows holds, or -1.
int PlannedToasts();

#endif  // RUNNER_TOASTS_H_
