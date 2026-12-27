#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <shlobj.h>
#include <windows.h>

#include <algorithm>

#include "flutter_window.h"
#include "utils.h"

// Two running copies would overwrite each other's history and settings. Returns
// false when another copy is running, after bringing its window to the front.
static bool ClaimSingleInstance() {
  // Never closed: Windows releases it with the process, also after a crash.
  static HANDLE mutex = nullptr;
  for (int attempt = 0; attempt < 100; ++attempt) {
    if (!mutex) {
      mutex = ::CreateMutexW(nullptr, FALSE,
                             L"Local\\AI Guardian contributors.AI Guardian");
    }
    const DWORD state =
        mutex ? ::WaitForSingleObject(mutex, 100) : WAIT_FAILED;
    if (state == WAIT_OBJECT_0 || state == WAIT_ABANDONED) {
      return true;
    }
    HWND window =
        ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"AI Guardian");
    if (window && ::IsWindowVisible(window)) {
      if (::IsIconic(window)) {
        ::ShowWindow(window, SW_RESTORE);
      }
      ::SetForegroundWindow(window);
      return false;
    }
    // The other copy has no window yet, or no longer. It may still be saving.
    if (state == WAIT_FAILED) {
      ::Sleep(100);
    }
  }
  ::MessageBoxW(nullptr,
                L"AI Guardian вже працює, але не відповідає. Завершіть його в "
                L"Диспетчері завдань.\n\nAI Guardian is already running but does "
                L"not respond. End it in Task Manager.",
                L"AI Guardian", MB_OK | MB_ICONWARNING);
  return false;
}

// The place of the window, next to the other data of this person.
static std::wstring PlacementFile() {
  PWSTR folder = nullptr;
  std::wstring file;
  if (SUCCEEDED(::SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr,
                                       &folder))) {
    file = std::wstring(folder) +
           L"\\AI Guardian contributors\\AI Guardian\\window.ini";
  }
  ::CoTaskMemFree(folder);
  return file;
}

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  if (!ClaimSingleInstance()) {
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  const std::wstring file = PlacementFile();
  WINDOWPLACEMENT last{};
  const bool restore = ::GetPrivateProfileStructW(
      L"window", L"placement", &last, sizeof(last), file.c_str());
  // The first time it is centered on the primary screen and never larger than its
  // free area. Later it is created where it was: moving it to a screen with another
  // scale would change its size.
  RECT frame = last.rcNormalPosition;
  if (!restore) {
    RECT area{};
    SystemParametersInfo(SPI_GETWORKAREA, 0, &area, 0);
    const int dpi = GetDpiForSystem();
    const int width =
        std::min<int>(MulDiv(1360, dpi, 96), area.right - area.left);
    const int height =
        std::min<int>(MulDiv(860, dpi, 96), area.bottom - area.top);
    frame.left = (area.left + area.right - width) / 2;
    frame.top = (area.top + area.bottom - height) / 2;
    frame.right = frame.left + width;
    frame.bottom = frame.top + height;
  }
  if (!window.Create(L"AI Guardian", frame)) {
    return EXIT_FAILURE;
  }
  if (restore) {
    window.Restore(last);
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  last = window.placement();
  if (last.length != 0) {
    ::WritePrivateProfileStructW(L"window", L"placement", &last, sizeof(last),
                                 file.c_str());
  }
  ::CoUninitialize();
  return EXIT_SUCCESS;
}
