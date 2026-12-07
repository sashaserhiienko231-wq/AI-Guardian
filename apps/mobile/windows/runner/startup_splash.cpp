#include "startup_splash.h"

#include <algorithm>
#include <string>

namespace {

constexpr wchar_t kWindowClass[] = L"AIGuardianStartupWindow";
constexpr COLORREF kBackground = RGB(8, 11, 20);
constexpr COLORREF kSurface = RGB(18, 26, 42);
constexpr COLORREF kViolet = RGB(139, 92, 246);
constexpr COLORREF kCyan = RGB(34, 199, 242);
constexpr COLORREF kPrimary = RGB(248, 250, 252);
constexpr COLORREF kMuted = RGB(148, 163, 184);
constexpr COLORREF kGreen = RGB(34, 197, 94);

void DrawLabel(HDC dc, const wchar_t* label, const std::wstring& value,
               int y) {
  SetTextColor(dc, kMuted);
  RECT label_rect{64, y, 250, y + 24};
  DrawTextW(dc, label, -1, &label_rect, DT_LEFT | DT_VCENTER | DT_SINGLELINE);
  SetTextColor(dc, value.find(L"Ready") != std::wstring::npos ||
                           value.find(L"Configured") != std::wstring::npos
                       ? kGreen
                       : kPrimary);
  RECT value_rect{280, y, 560, y + 24};
  DrawTextW(dc, value.c_str(), -1, &value_rect,
            DT_RIGHT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
}

}  // namespace

bool StartupSplash::Create(HINSTANCE instance) {
  WNDCLASSW window_class{};
  window_class.lpfnWndProc = WindowProc;
  window_class.hInstance = instance;
  window_class.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  window_class.hbrBackground =
      static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
  window_class.lpszClassName = kWindowClass;
  if (!RegisterClassW(&window_class) &&
      GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
    return false;
  }

  const int width = 640;
  const int height = 400;
  const int x = (GetSystemMetrics(SM_CXSCREEN) - width) / 2;
  const int y = (GetSystemMetrics(SM_CYSCREEN) - height) / 2;
  window_ = CreateWindowExW(
      WS_EX_APPWINDOW, kWindowClass, L"AI Guardian — Starting",
      WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU, x, y, width, height, nullptr,
      nullptr, instance, this);
  if (window_ == nullptr) {
    return false;
  }
  ShowWindow(window_, SW_SHOWNORMAL);
  UpdateWindow(window_);
  return true;
}

void StartupSplash::Update(const StartupStatus& status) {
  status_ = status;
  if (window_ != nullptr) {
    InvalidateRect(window_, nullptr, TRUE);
    UpdateWindow(window_);
  }
}

bool StartupSplash::PumpMessages() {
  MSG message{};
  while (PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) {
    if (message.message == WM_QUIT) {
      cancelled_ = true;
      return false;
    }
    TranslateMessage(&message);
    DispatchMessageW(&message);
  }
  return !cancelled_;
}

void StartupSplash::Close() {
  if (window_ != nullptr && IsWindow(window_)) {
    DestroyWindow(window_);
  }
  window_ = nullptr;
}

HWND StartupSplash::GetHandle() const { return window_; }

LRESULT CALLBACK StartupSplash::WindowProc(HWND window, UINT message,
                                           WPARAM wparam, LPARAM lparam) {
  StartupSplash* self = reinterpret_cast<StartupSplash*>(
      GetWindowLongPtrW(window, GWLP_USERDATA));
  if (message == WM_NCCREATE) {
    const auto create = reinterpret_cast<CREATESTRUCTW*>(lparam);
    self = static_cast<StartupSplash*>(create->lpCreateParams);
    SetWindowLongPtrW(window, GWLP_USERDATA,
                      reinterpret_cast<LONG_PTR>(self));
    self->window_ = window;
  }
  if (self == nullptr) {
    return DefWindowProcW(window, message, wparam, lparam);
  }

  switch (message) {
    case WM_CLOSE:
      self->cancelled_ = true;
      DestroyWindow(window);
      self->window_ = nullptr;
      return 0;
    case WM_PAINT: {
      PAINTSTRUCT paint{};
      HDC dc = BeginPaint(window, &paint);
      RECT bounds{};
      GetClientRect(window, &bounds);
      self->Paint(dc, bounds);
      EndPaint(window, &paint);
      return 0;
    }
    case WM_ERASEBKGND:
      return 1;
    case WM_DESTROY:
      self->window_ = nullptr;
      return 0;
  }
  return DefWindowProcW(window, message, wparam, lparam);
}

void StartupSplash::Paint(HDC dc, const RECT& bounds) const {
  HBRUSH background = CreateSolidBrush(kBackground);
  FillRect(dc, &bounds, background);
  DeleteObject(background);
  SetBkMode(dc, TRANSPARENT);

  HBRUSH surface = CreateSolidBrush(kSurface);
  HPEN border = CreatePen(PS_SOLID, 1, RGB(38, 52, 73));
  HGDIOBJ previous_brush = SelectObject(dc, surface);
  HGDIOBJ previous_pen = SelectObject(dc, border);
  RoundRect(dc, 28, 24, bounds.right - 28, bounds.bottom - 24, 22, 22);
  SelectObject(dc, previous_brush);
  SelectObject(dc, previous_pen);
  DeleteObject(surface);
  DeleteObject(border);

  HBRUSH logo_brush = CreateSolidBrush(kViolet);
  HPEN logo_pen = CreatePen(PS_SOLID, 1, kViolet);
  previous_brush = SelectObject(dc, logo_brush);
  previous_pen = SelectObject(dc, logo_pen);
  RoundRect(dc, 62, 54, 108, 100, 12, 12);
  SelectObject(dc, previous_brush);
  SelectObject(dc, previous_pen);
  DeleteObject(logo_brush);
  DeleteObject(logo_pen);

  HFONT title_font = CreateFontW(26, 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE,
                                 DEFAULT_CHARSET, OUT_DEFAULT_PRECIS,
                                 CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
                                 DEFAULT_PITCH | FF_DONTCARE, L"Segoe UI");
  HFONT body_font = CreateFontW(14, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE,
                                DEFAULT_CHARSET, OUT_DEFAULT_PRECIS,
                                CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
                                DEFAULT_PITCH | FF_DONTCARE, L"Segoe UI");
  previous_brush = SelectObject(dc, GetStockObject(NULL_BRUSH));
  HGDIOBJ old_font = SelectObject(dc, title_font);
  SetTextColor(dc, kPrimary);
  RECT title{124, 54, 540, 96};
  DrawTextW(dc, L"AI Guardian", -1, &title,
            DT_LEFT | DT_VCENTER | DT_SINGLELINE);

  SelectObject(dc, body_font);
  SetTextColor(dc, kMuted);
  RECT step{62, 122, 570, 148};
  DrawTextW(dc, status_.step.c_str(), -1, &step,
            DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);

  HBRUSH track = CreateSolidBrush(RGB(31, 42, 60));
  RECT track_rect{62, 160, 570, 168};
  FillRect(dc, &track_rect, track);
  DeleteObject(track);
  HBRUSH progress = CreateSolidBrush(kCyan);
  RECT progress_rect{62, 160,
                     62 + ((570 - 62) * std::clamp(status_.progress, 0, 100)) /
                              100,
                     168};
  FillRect(dc, &progress_rect, progress);
  DeleteObject(progress);

  DrawLabel(dc, L"Backend", status_.backend, 192);
  DrawLabel(dc, L"Database", status_.database, 224);
  DrawLabel(dc, L"API", status_.api, 256);
  DrawLabel(dc, L"AI Provider", status_.ai_provider, 288);

  SetTextColor(dc, status_.error.empty() ? kMuted : RGB(248, 113, 113));
  RECT footer{62, 326, 570, 352};
  const std::wstring text = status_.error.empty()
                                ? L"Your data stays in your Windows user profile."
                                : status_.error;
  DrawTextW(dc, text.c_str(), -1, &footer,
            DT_LEFT | DT_VCENTER | DT_WORDBREAK | DT_END_ELLIPSIS);

  SelectObject(dc, old_font);
  SelectObject(dc, previous_brush);
  DeleteObject(title_font);
  DeleteObject(body_font);
}
