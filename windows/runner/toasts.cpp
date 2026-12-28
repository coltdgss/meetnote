#include "toasts.h"

#include <windows.h>

#include <winrt/Windows.Data.Xml.Dom.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.UI.Notifications.h>

#include <chrono>

namespace {

using winrt::Windows::Data::Xml::Dom::XmlDocument;
using winrt::Windows::Foundation::DateTime;
using winrt::Windows::Foundation::TimeSpan;
using winrt::Windows::UI::Notifications::NotificationSetting;
using winrt::Windows::UI::Notifications::ScheduledToastNotification;
using winrt::Windows::UI::Notifications::ToastNotification;
using winrt::Windows::UI::Notifications::ToastNotificationManager;
using winrt::Windows::UI::Notifications::ToastNotifier;

constexpr wchar_t kAppId[] = L"GSS.MeetNote";

void SetValue(const std::wstring& key, const wchar_t* name,
              const std::wstring& value) {
  ::RegSetKeyValueW(HKEY_CURRENT_USER, key.c_str(), name, REG_SZ,
                    value.c_str(),
                    static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t)));
}

std::wstring Escaped(const std::string& text) {
  std::wstring out;
  for (wchar_t c : winrt::to_hstring(text)) {
    switch (c) {
      case L'&':
        out += L"&amp;";
        break;
      case L'<':
        out += L"&lt;";
        break;
      case L'>':
        out += L"&gt;";
        break;
      case L'"':
        out += L"&quot;";
        break;
      default:
        // Control characters are not allowed in XML.
        if (c >= 0x20 || c == L'\n' || c == L'\t') out += c;
    }
  }
  return out;
}

XmlDocument Document(const ToastText& toast, bool reminder) {
  std::wstring xml = L"<toast activationType=\"protocol\" launch=\"" +
                     Escaped(toast.link) + L"\"";
  // A reminder stays on the screen until it is answered.
  if (reminder) xml += L" scenario=\"reminder\"";
  xml += L"><visual><binding template=\"ToastGeneric\"><text>" +
         Escaped(toast.title) + L"</text><text>" + Escaped(toast.text) +
         L"</text></binding></visual><actions>";
  for (const auto& b : toast.buttons) {
    xml += L"<action activationType=\"protocol\" content=\"" +
           Escaped(b.label) + L"\" arguments=\"" + Escaped(b.link) + L"\"/>";
  }
  if (reminder) {
    // Windows words this button itself.
    xml += L"<action activationType=\"system\" arguments=\"dismiss\" "
           L"content=\"\"/>";
  }
  xml += L"</actions></toast>";
  XmlDocument doc;
  doc.LoadXml(xml);
  return doc;
}

DateTime Time(int64_t ms) {
  // Windows counts from 1601, in tenths of a microsecond.
  return DateTime{TimeSpan{ms * 10000 + 116444736000000000LL}};
}

ToastNotifier Notifier() {
  return ToastNotificationManager::CreateToastNotifier(kAppId);
}

std::string Reason(const winrt::hresult_error& e) {
  char code[16];
  ::sprintf_s(code, "0x%08X", static_cast<unsigned>(e.code().value));
  return std::string(code) + " " + winrt::to_string(e.message());
}

}  // namespace

void RegisterToasts() {
  wchar_t path[MAX_PATH];
  const DWORD n = ::GetModuleFileNameW(nullptr, path, MAX_PATH);
  if (n == 0 || n == MAX_PATH) return;
  const std::wstring exe(path, n);
  const std::wstring dir = exe.substr(0, exe.find_last_of(L'\\'));

  const std::wstring app =
      std::wstring(L"Software\\Classes\\AppUserModelId\\") + kAppId;
  SetValue(app, L"DisplayName", L"MeetNote");
  SetValue(app, L"IconUri", dir + L"\\data\\icon.png");

  const std::wstring link = L"Software\\Classes\\meetnote";
  SetValue(link, nullptr, L"URL:MeetNote");
  SetValue(link, L"URL Protocol", L"");
  SetValue(link + L"\\shell\\open\\command", nullptr,
           L"\"" + exe + L"\" \"%1\"");
}

bool ToastsAllowed() {
  try {
    return Notifier().Setting() == NotificationSetting::Enabled;
  } catch (...) {
    return true;  // Not known: no reason to alarm anyone.
  }
}

bool ShowToast(const ToastText& toast, std::string* error) {
  try {
    Notifier().Show(ToastNotification(Document(toast, false)));
    return true;
  } catch (const winrt::hresult_error& e) {
    *error = Reason(e);
  } catch (...) {
    *error = "unknown";
  }
  return false;
}

bool PlanToasts(const std::vector<ToastLater>& later, std::string* error) {
  try {
    const auto notifier = Notifier();
    for (const auto& old : notifier.GetScheduledToastNotifications()) {
      notifier.RemoveFromSchedule(old);
    }
    const auto now = std::chrono::duration_cast<std::chrono::milliseconds>(
                         std::chrono::system_clock::now().time_since_epoch())
                         .count();
    for (const auto& l : later) {
      // Windows refuses times that have passed.
      if (l.at_ms <= now + 1000) continue;
      ScheduledToastNotification toast(Document(l.toast, true),
                                       Time(l.at_ms));
      if (l.until_ms > l.at_ms) toast.ExpirationTime(Time(l.until_ms));
      notifier.AddToSchedule(toast);
    }
    return true;
  } catch (const winrt::hresult_error& e) {
    *error = Reason(e);
  } catch (...) {
    *error = "unknown";
  }
  return false;
}

int PlannedToasts() {
  try {
    return static_cast<int>(
        Notifier().GetScheduledToastNotifications().Size());
  } catch (...) {
    return -1;
  }
}
