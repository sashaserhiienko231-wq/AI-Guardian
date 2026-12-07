#ifndef RUNNER_STARTUP_SPLASH_H_
#define RUNNER_STARTUP_SPLASH_H_

#include <windows.h>

#include "backend_launcher.h"

class StartupSplash {
 public:
  bool Create(HINSTANCE instance);
  void Update(const StartupStatus& status);
  bool PumpMessages();
  void Close();
  HWND GetHandle() const;

 private:
  static LRESULT CALLBACK WindowProc(HWND window, UINT message,
                                     WPARAM wparam, LPARAM lparam);
  void Paint(HDC device_context, const RECT& bounds) const;

  HWND window_ = nullptr;
  bool cancelled_ = false;
  StartupStatus status_;
};

#endif  // RUNNER_STARTUP_SPLASH_H_
