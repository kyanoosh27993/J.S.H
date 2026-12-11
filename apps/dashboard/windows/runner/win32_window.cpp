#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>

#include <cstdio>
#include <cwchar>

#include "resource.h"

namespace {

// v2.2 — لاگ تشخیص آیکن (گزارش کاربر، مورد ۳): کنار exe نوشته می‌شود تا
// پس از هر اجرا بتوان دید آیکن‌ها با موفقیت بارگذاری شده‌اند یا نه.
void LogIconDiagnostics(HWND hwnd, HICON iconBig, HICON iconSmall) {
  wchar_t exePath[MAX_PATH]{};
  if (GetModuleFileName(nullptr, exePath, MAX_PATH) == 0) return;
  std::wstring dir(exePath);
  const size_t slash = dir.find_last_of(L"\\/");
  if (slash != std::wstring::npos) {
    dir.resize(slash);
  }
  const std::wstring logPath = dir + L"\\icon_diag.txt";
  FILE* f = nullptr;
  if (_wfopen_s(&f, logPath.c_str(), L"a") != 0 || f == nullptr) {
    return;
  }
  SYSTEMTIME st{};
  GetLocalTime(&st);
  wchar_t buf[512]{};
  swprintf_s(buf,
             L"%04d-%02d-%02d %02d:%02d:%02d | hwnd=%p | icon big=%s small=%s"
             L" | WM_SETICON sent\r\n",
             st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond,
             static_cast<void*>(hwnd), iconBig ? L"OK" : L"NULL",
             iconSmall ? L"OK" : L"NULL");
  fwrite(buf, sizeof(wchar_t), wcslen(buf), f);
  fclose(f);
}


/// Window attribute that enables dark mode window decorations.
///
/// Redefined in case the developer's machine has a Windows SDK older than
/// version 10.0.22000.0.
/// See: https://docs.microsoft.com/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

constexpr const wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

/// Registry key for app theme preference.
///
/// A value of 0 indicates apps should use dark mode. A non-zero or missing
/// value indicates apps should use light mode.
constexpr const wchar_t kGetPreferredBrightnessRegKey[] =
  L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kGetPreferredBrightnessRegValue[] = L"AppsUseLightTheme";

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
  }
  FreeLibrary(user32_module);
}

}  // namespace

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registrar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;

  static WindowClassRegistrar* instance_;

  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    // v2.1 — WNDCLASSEX با hIconSm: تسک‌بار و نوار عنوان ویندوز آیکن «کوچک»
    // را مستقیم از کلاس می‌خوانند؛ کلاس ساده WNDCLASS آیکن کوچک ندارد و روی
    // برخی سیستم‌ها آیکن عمومی در تسک‌بار ظاهر می‌شد.
    WNDCLASSEX window_class{};
    window_class.cbSize = sizeof(WNDCLASSEX);
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kWindowClassName;
    window_class.style = CS_HREDRAW | CS_VREDRAW;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hIconSm = window_class.hIcon;
    window_class.hbrBackground = 0;
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    // PKG-P5 (3.8.1) — نتیجه ثبت کلاس بررسی می‌شود؛ شکست = nullptr برگردانده
    // می‌شود تا هیچ پنجره‌ای با کلاس ثبت‌نشده ساخته نشود + خطای واقعی لاگ
    const ATOM registered = RegisterClassEx(&window_class);
    if (registered == 0) {
      const DWORD err = GetLastError();
      OutputDebugStringW((std::wstring(L"JSH RegisterClassEx failed, GLE=") +
                          std::to_wstring(err))
                             .c_str());
      class_registered_ = false;
      return nullptr;
    }
    class_registered_ = true;
  }
  return kWindowClassName;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();
  // PKG-P5 (3.8.1) — کلاس ثبت‌نشده = ساخت پنجره هرگز ادامه نمی‌یابد
  if (window_class == nullptr) {
    return false;
  }

  const POINT target_point = {static_cast<LONG>(origin.x),
                              static_cast<LONG>(origin.y)};
  HMONITOR monitor = MonitorFromPoint(target_point, MONITOR_DEFAULTTONEAREST);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi / 96.0;

  HWND window = CreateWindow(
      window_class, title.c_str(), WS_OVERLAPPEDWINDOW,
      Scale(origin.x, scale_factor), Scale(origin.y, scale_factor),
      Scale(size.width, scale_factor), Scale(size.height, scale_factor),
      nullptr, nullptr, GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  UpdateTheme(window);

  // v2.1 — آیکن صریح پنجره با اندازه‌های واقعی سیستم: LoadImage با
  // SM_CXICON/SM_CXSMSICON؛ آیکن کوچک درست = آیکن درست تسک‌بار روی هر DPI.
  // (v0.15.1 فقط WM_SETICON با LoadIcon اندازه پیش‌فرض می‌فرستاد.)
  // SM_CXSMSICON/SM_CYSMSICON در برخی تنظیمات NTDDI تعریف نمی‌شوند — فالبک:
#ifndef SM_CXSMSICON
#define SM_CXSMSICON 49
#endif
#ifndef SM_CYSMSICON
#define SM_CYSMSICON 50
#endif
  const HINSTANCE hinst = GetModuleHandle(nullptr);
  // v3.8 (فاز ۵) — سه اصلاح ریشه‌ای:
  // ۱) اندازه‌های صفر یا منفی (SM_* در مقیاس DPI خاص صفر می‌دهند) به
  //    LR_DEFAULTSIZE واگذار می‌شوند؛ قبلاً LoadImage با cx=0 ردیف خام
  //    ۱۶px ICO را برمی‌گرداند و تسک‌بار آیکن ریز/نامفهوم می‌شد.
  // ۲) LR_CREATEDIBSECTION: رندر آلفا پرسیز (PNG/BMP 32bpp) بدون
  //    افت کیفیت در مسیر شتاب‌دار تسک‌بار.
  const int bigCx = GetSystemMetrics(SM_CXICON);
  const int bigCy = GetSystemMetrics(SM_CYICON);
  const int smallCx = GetSystemMetrics(SM_CXSMSICON);
  const int smallCy = GetSystemMetrics(SM_CYSMSICON);
  // PKG-P5 (3.8.1) — راهبرد مالکیت «واحد» آیکن: فقط Handleهای مشترک
  // (LR_SHARED) — هرگز DestroyIcon نمی‌شوند؛ بارگذاری مجدد همان Handle کش‌شده
  // را می‌دهد پس WM_ACTIVATE مکرر هیچ آیکن/Handle جدیدی نمی‌سازد (ریشه رشد
  // پیوسته GDI object). LR_CREATEDIBSECTION (رفع آلفای v3.8) حفظ شد؛ اندازه
  // صفر → LR_DEFAULTSIZE.
  const UINT lr = LR_CREATEDIBSECTION | LR_SHARED;
  const HICON hIconBig = static_cast<HICON>(LoadImage(
      hinst, MAKEINTRESOURCE(IDI_APP_ICON), IMAGE_ICON,
      bigCx > 0 ? bigCx : 0, bigCy > 0 ? bigCy : 0,
      (bigCx > 0 ? lr : lr | LR_DEFAULTSIZE)));
  const HICON hIconSmall = static_cast<HICON>(LoadImage(
      hinst, MAKEINTRESOURCE(IDI_APP_ICON), IMAGE_ICON,
      smallCx > 0 ? smallCx : 0, smallCy > 0 ? smallCy : 0,
      (smallCx > 0 ? lr : lr | LR_DEFAULTSIZE)));
  if (hIconBig) {
    SendMessage(window, WM_SETICON, ICON_BIG, (LPARAM)hIconBig);
  }
  if (hIconSmall) {
    SendMessage(window, WM_SETICON, ICON_SMALL, (LPARAM)hIconSmall);
  }
  // v3.8 (فاز ۵) — لاگ مسیر Create هم (قبلاً فقط WM_ACTIVATE لاگ داشت)
  LogIconDiagnostics(window, hIconBig, hIconSmall);

  return OnCreate();
}

bool Win32Window::Show() {
  return ShowWindow(window_handle_, SW_SHOWNORMAL);
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));

    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    return that->MessageHandler(window, message, wparam, lparam);
  }

  return DefWindowProc(window, message, wparam, lparam);
}

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  switch (message) {
    case WM_DESTROY:
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }
    case WM_SIZE: {
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      return 0;
    }

    case WM_ACTIVATE:
      if (child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      // v2.2 — ارسال مجدد آیکن هنگام فعال شدن پنجره: برخی پوسته‌های ویندوز
      // کش تسک‌بار را در لحظه فعال‌سازی می‌سازند؛ این نقطه امن برای اطمینان
      // از آیکن درست است. وضعیت در icon_diag.txt لاگ می‌شود (مورد ۳).
      {
        const HINSTANCE hinst = GetModuleHandle(nullptr);
        // v3.8 (فاز ۵) — همان سه اصلاح مسیر Create (صفر → LR_DEFAULTSIZE،
        // LR_CREATEDIBSECTION برای آلفای پرسیز)
        const int bigCx = GetSystemMetrics(SM_CXICON);
        const int bigCy = GetSystemMetrics(SM_CYICON);
        const int smallCx = GetSystemMetrics(SM_CXSMSICON);
        const int smallCy = GetSystemMetrics(SM_CYSMSICON);
        // PKG-P5 (3.8.1) — همان راهبرد مشترک مسیر Create: بارگذاری مجدد فقط
        // Handle کش‌شده را برمی‌گرداند — نشت Handle با فعال‌سازی مکرر ریشه‌کن شد
        const UINT lr = LR_CREATEDIBSECTION | LR_SHARED;
        const HICON hIconBig = static_cast<HICON>(LoadImage(
            hinst, MAKEINTRESOURCE(IDI_APP_ICON), IMAGE_ICON,
            bigCx > 0 ? bigCx : 0, bigCy > 0 ? bigCy : 0,
            (bigCx > 0 ? lr : lr | LR_DEFAULTSIZE)));
        const HICON hIconSmall = static_cast<HICON>(LoadImage(
            hinst, MAKEINTRESOURCE(IDI_APP_ICON), IMAGE_ICON,
            smallCx > 0 ? smallCx : 0, smallCy > 0 ? smallCy : 0,
            (smallCx > 0 ? lr : lr | LR_DEFAULTSIZE)));
        if (hIconBig) {
          SendMessage(window_handle_, WM_SETICON, ICON_BIG, (LPARAM)hIconBig);
        }
        if (hIconSmall) {
          SendMessage(window_handle_, WM_SETICON, ICON_SMALL,
                      (LPARAM)hIconSmall);
        }
        LogIconDiagnostics(hwnd, hIconBig, hIconSmall);
      }
      return 0;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      UpdateTheme(hwnd);
      return 0;
  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

void Win32Window::Destroy() {
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}

void Win32Window::UpdateTheme(HWND const window) {
  DWORD light_mode;
  DWORD light_mode_size = sizeof(light_mode);
  LSTATUS result = RegGetValue(HKEY_CURRENT_USER, kGetPreferredBrightnessRegKey,
                               kGetPreferredBrightnessRegValue,
                               RRF_RT_REG_DWORD, nullptr, &light_mode,
                               &light_mode_size);

  if (result == ERROR_SUCCESS) {
    BOOL enable_dark_mode = light_mode == 0;
    DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,
                          &enable_dark_mode, sizeof(enable_dark_mode));
  }
}
