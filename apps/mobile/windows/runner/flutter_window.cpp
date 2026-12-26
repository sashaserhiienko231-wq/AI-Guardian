#include "flutter_window.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>

#include <optional>
#include <utility>

#include "clipboard_image.h"
#include "flutter/generated_plugin_registrant.h"
#include "process_scan.h"

namespace {

// Attributes of the title bar. They are missing in older Windows SDKs, and
// Windows 10 ignores the three colors.
constexpr DWORD kDarkMode = 20;
constexpr DWORD kBorderColor = 34;
constexpr DWORD kCaptionColor = 35;
constexpr DWORD kTextColor = 36;

// A color of Dart (0xAARRGGBB) as Windows expects it.
std::optional<COLORREF> ReadColor(const flutter::EncodableMap& values,
                                  const char* name) {
  const auto found = values.find(flutter::EncodableValue(name));
  if (found == values.end()) {
    return std::nullopt;
  }
  const auto value = found->second.TryGetLongValue();
  if (!value) {
    return std::nullopt;
  }
  return RGB((*value >> 16) & 0xFF, (*value >> 8) & 0xFF, *value & 0xFF);
}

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
  flutter::BinaryMessenger* messenger =
      flutter_controller_->engine()->messenger();
  process_scanner_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "ai_guardian/process_scanner",
          &flutter::StandardMethodCodec::GetInstance());
  process_scanner_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() != "scanProcesses") {
          result->NotImplemented();
        } else if (auto scan = ScanProcesses()) {
          result->Success(*scan);
        } else {
          result->Error("process_scan_failed",
                        "Windows could not enumerate running processes.");
        }
      });
  clipboard_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "ai_guardian/clipboard",
          &flutter::StandardMethodCodec::GetInstance());
  clipboard_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "readImage") {
          result->NotImplemented();
          return;
        }
        auto image = ReadClipboardImage(GetHandle());
        result->Success(image ? flutter::EncodableValue(std::move(*image))
                              : flutter::EncodableValue());
      });
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "ai_guardian/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "paintTitleBar") {
          result->NotImplemented();
          return;
        }
        const auto* values =
            std::get_if<flutter::EncodableMap>(call.arguments());
        const auto background =
            values ? ReadColor(*values, "background") : std::nullopt;
        const auto text = values ? ReadColor(*values, "text") : std::nullopt;
        if (!background || !text) {
          result->Error("bad_arguments", "Two colors are expected.");
          return;
        }
        // Light text is only readable on a dark bar.
        title_bar_ = TitleBar{GetGValue(*text) > GetGValue(*background),
                              *background, *text};
        PaintTitleBar(GetHandle());
        result->Success();
      });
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

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::PaintTitleBar(HWND window) const {
  if (!title_bar_) {
    return;
  }
  const TitleBar& bar = *title_bar_;
  DwmSetWindowAttribute(window, kDarkMode, &bar.dark, sizeof(bar.dark));
  DwmSetWindowAttribute(window, kCaptionColor, &bar.background,
                        sizeof(bar.background));
  DwmSetWindowAttribute(window, kBorderColor, &bar.background,
                        sizeof(bar.background));
  DwmSetWindowAttribute(window, kTextColor, &bar.text, sizeof(bar.text));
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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_DWMCOLORIZATIONCOLORCHANGED: {
      // The window goes back to the theme of Windows here.
      const LRESULT result =
          Win32Window::MessageHandler(hwnd, message, wparam, lparam);
      PaintTitleBar(hwnd);
      return result;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
