#ifndef RUNNER_BACKEND_LAUNCHER_H_
#define RUNNER_BACKEND_LAUNCHER_H_

#include <windows.h>

#include <array>
#include <functional>
#include <string>

struct StartupStatus {
  std::wstring step = L"Preparing AI Guardian";
  std::wstring backend = L"Waiting";
  std::wstring database = L"Waiting";
  std::wstring api = L"Waiting";
  std::wstring ai_provider = L"Checking";
  std::wstring error;
  int progress = 8;
};

class BackendLauncher {
 public:
  explicit BackendLauncher(std::wstring data_directory_override = {},
                           unsigned short backend_port = 8000,
                           bool import_legacy_data = true);
  ~BackendLauncher();

  bool Start(const std::function<void(const StartupStatus&)>& update,
             const std::function<bool()>& pump_messages,
             std::wstring* error);
  void Stop();
  bool CheckHealth(StartupStatus* status = nullptr) const;
  bool IsPortAvailable() const;
  HANDLE ProcessHandle() const;
  bool OwnsProcess() const;
  const std::wstring& DataDirectory() const;
  const std::wstring& ExecutablePath() const;

 private:
  bool StartOwnedBackend(
      const std::function<void(const StartupStatus&)>& update,
      const std::function<bool()>& pump_messages,
      std::wstring* error);
  void Log(const std::wstring& message) const;

  std::wstring executable_path_;
  std::wstring executable_directory_;
  std::wstring data_directory_override_;
  std::wstring data_directory_;
  std::wstring stop_event_name_;
  unsigned short backend_port_ = 8000;
  bool import_legacy_data_ = true;
  HANDLE process_handle_ = nullptr;
  HANDLE thread_handle_ = nullptr;
  HANDLE job_handle_ = nullptr;
  HANDLE stop_event_ = nullptr;
  std::array<unsigned char, 32> launcher_token_{};
  bool owns_process_ = false;
  bool has_launcher_token_ = false;
};

bool CreateDesktopShortcut(const std::wstring& executable_path);

namespace launcher_detail {
bool VerifyBackendIdentity(
    unsigned short backend_port,
    const std::array<unsigned char, 32>& launcher_token,
    std::string& readiness);
}

#endif  // RUNNER_BACKEND_LAUNCHER_H_
