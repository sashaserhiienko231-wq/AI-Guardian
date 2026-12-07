#include <winsock2.h>
#include <ws2tcpip.h>

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <atomic>
#include <cstring>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include "backend_launcher.h"
#include "flutter_window.h"
#include "startup_splash.h"
#include "utils.h"

namespace {

class FakeBackendServer {
 public:
  explicit FakeBackendServer(unsigned short port) : port_(port) {}
  ~FakeBackendServer() { Stop(); }

  bool Start() {
    if (WSAStartup(MAKEWORD(2, 2), &winsock_data_) != 0) {
      return false;
    }
    winsock_started_ = true;
    listener_ = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (listener_ == INVALID_SOCKET) {
      Stop();
      return false;
    }
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_port = htons(port_);
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(listener_, reinterpret_cast<sockaddr*>(&address),
             sizeof(address)) != 0 ||
        listen(listener_, SOMAXCONN) != 0) {
      Stop();
      return false;
    }
    running_ = true;
    thread_ = std::thread([this]() { Serve(); });
    return true;
  }

  void Stop() {
    running_ = false;
    if (listener_ != INVALID_SOCKET) {
      shutdown(listener_, SD_BOTH);
      closesocket(listener_);
      listener_ = INVALID_SOCKET;
    }
    if (thread_.joinable()) {
      thread_.join();
    }
    if (winsock_started_) {
      WSACleanup();
      winsock_started_ = false;
    }
  }

  unsigned int RequestCount() const { return request_count_.load(); }
  unsigned int ReadinessRequestCount() const {
    return readiness_request_count_.load();
  }
  unsigned int ChallengeRequestCount() const {
    return challenge_request_count_.load();
  }

 private:
  void Serve() {
    while (running_) {
      fd_set read_set;
      FD_ZERO(&read_set);
      FD_SET(listener_, &read_set);
      timeval timeout{};
      timeout.tv_usec = 100000;
      const int ready = select(0, &read_set, nullptr, nullptr, &timeout);
      if (ready <= 0) {
        continue;
      }
      SOCKET client = accept(listener_, nullptr, nullptr);
      if (client == INVALID_SOCKET) {
        continue;
      }
      char request_buffer[4096]{};
      const int received =
          recv(client, request_buffer, sizeof(request_buffer) - 1, 0);
      const std::string request =
          received > 0 ? std::string(request_buffer, received) : std::string();
      ++request_count_;
      if (request.find("GET /api/v1/ready") != std::string::npos) {
        ++readiness_request_count_;
      }
      if (request.find("X-AI-Guardian-Challenge: ") != std::string::npos) {
        ++challenge_request_count_;
      }
      const std::string body =
          request.find("GET /api/v1/health") != std::string::npos
              ? R"({"status":"ok","service":"AI Guardian"})"
              : R"({"database":"ready"})";
      const std::string response =
          "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n"
          "Connection: close\r\nContent-Length: " +
          std::to_string(body.size()) + "\r\n\r\n" + body;
      size_t sent = 0;
      while (sent < response.size()) {
        const int count =
            send(client, response.data() + sent,
                 static_cast<int>(response.size() - sent), 0);
        if (count <= 0) {
          break;
        }
        sent += static_cast<size_t>(count);
      }
      shutdown(client, SD_BOTH);
      closesocket(client);
    }
  }

  unsigned short port_;
  WSADATA winsock_data_{};
  SOCKET listener_ = INVALID_SOCKET;
  std::atomic<bool> running_{false};
  std::atomic<unsigned int> request_count_{0};
  std::atomic<unsigned int> readiness_request_count_{0};
  std::atomic<unsigned int> challenge_request_count_{0};
  std::thread thread_;
  bool winsock_started_ = false;
};

std::vector<char> ReadFileBytes(const std::filesystem::path& path) {
  std::ifstream file(path, std::ios::binary);
  if (!file) {
    return {};
  }
  return std::vector<char>(std::istreambuf_iterator<char>(file),
                           std::istreambuf_iterator<char>());
}

bool StopAndConfirm(BackendLauncher* backend) {
  HANDLE process_copy = nullptr;
  if (!backend->OwnsProcess() || backend->ProcessHandle() == nullptr ||
      !DuplicateHandle(GetCurrentProcess(), backend->ProcessHandle(),
                       GetCurrentProcess(), &process_copy, 0, FALSE,
                       DUPLICATE_SAME_ACCESS)) {
    backend->Stop();
    return false;
  }

  backend->Stop();
  const bool stopped =
      WaitForSingleObject(process_copy, 0) == WAIT_OBJECT_0;
  CloseHandle(process_copy);
  return stopped;
}

bool RunLauncherSmokeTest(StartupSplash* splash, std::wstring* error) {
  std::vector<wchar_t> temp_path(32768);
  const DWORD temp_length =
      GetTempPathW(static_cast<DWORD>(temp_path.size()), temp_path.data());
  if (temp_length == 0 || temp_length >= temp_path.size()) {
    *error = L"Windows could not create an isolated launcher test directory.";
    return false;
  }

  const std::filesystem::path smoke_root =
      std::filesystem::path(temp_path.data()) / L"AI Guardian Launcher Smoke" /
      (std::to_wstring(GetCurrentProcessId()) + L"_" +
       std::to_wstring(GetTickCount64()));
  std::error_code filesystem_error;
  std::filesystem::create_directories(smoke_root.parent_path(),
                                      filesystem_error);
  if (filesystem_error ||
      !CreateDirectoryW(smoke_root.c_str(), nullptr)) {
    *error = L"Windows could not create an isolated launcher test directory.";
    return false;
  }

  unsigned short selected_port = 0;
  const unsigned short first_port = static_cast<unsigned short>(
      20000 + (GetCurrentProcessId() % 40000));
  const std::filesystem::path data_directory =
      smoke_root / L"AI Guardian";
  for (unsigned short offset = 0; offset < 100; ++offset) {
    const unsigned short port =
        static_cast<unsigned short>(20000 + ((first_port - 20000 + offset) %
                                             40000));
    BackendLauncher probe(data_directory.wstring(), port, false);
    if (probe.IsPortAvailable()) {
      selected_port = port;
      break;
    }
  }
  if (selected_port == 0) {
    *error = L"No free local port was available for the launcher smoke test.";
    return false;
  }

  const auto update = [splash](const StartupStatus& status) {
    splash->Update(status);
  };
  const auto pump_messages = [splash]() { return splash->PumpMessages(); };
  FakeBackendServer occupied_backend(selected_port);
  if (!occupied_backend.Start()) {
    *error = L"The launcher spoofing regression test could not start its fake API.";
    return false;
  }
  BackendLauncher port_conflict(data_directory.wstring(), selected_port,
                                false);
  std::wstring port_error;
  const bool conflict_accepted =
      port_conflict.Start(update, pump_messages, &port_error);
  const bool conflict_owned = port_conflict.OwnsProcess();
  const unsigned int conflict_requests = occupied_backend.RequestCount();
  port_conflict.Stop();
  occupied_backend.Stop();
  if (conflict_accepted || conflict_owned || conflict_requests != 0) {
    *error = L"The launcher trusted or contacted an API on an occupied port.";
    return false;
  }

  FakeBackendServer spoofed_api(selected_port);
  if (!spoofed_api.Start()) {
    *error = L"The launcher spoofing test could not start its fake API.";
    return false;
  }
  std::array<unsigned char, 32> test_token{};
  for (size_t index = 0; index < test_token.size(); ++index) {
    test_token[index] = static_cast<unsigned char>(index + 1);
  }
  std::string spoofed_readiness;
  const bool spoof_proof_accepted =
      launcher_detail::VerifyBackendIdentity(selected_port, test_token,
                                              spoofed_readiness);
  const unsigned int readiness_requests =
      spoofed_api.ReadinessRequestCount();
  const unsigned int challenge_requests =
      spoofed_api.ChallengeRequestCount();
  spoofed_api.Stop();
  SecureZeroMemory(test_token.data(), test_token.size());
  if (spoof_proof_accepted || readiness_requests != 1 ||
      challenge_requests != 1) {
    *error =
        L"The launcher did not reject a fake Backend during the identity challenge.";
    return false;
  }

  const std::filesystem::path signing_key_path =
      data_directory / L"auth-signing-key.dpapi";
  const std::filesystem::path database_path =
      data_directory / L"data" / L"ai_guardian.db";

  BackendLauncher first(data_directory.wstring(), selected_port, false);
  if (!first.Start(update, pump_messages, error) || !first.OwnsProcess()) {
    first.Stop();
    return false;
  }
  const std::vector<char> first_key = ReadFileBytes(signing_key_path);
  const bool database_created =
      std::filesystem::is_regular_file(database_path);
  const bool first_stopped = StopAndConfirm(&first);
  if (first_key.empty() || !database_created || !first_stopped) {
    *error = L"The Backend smoke test failed to persist data or shut down.";
    return false;
  }

  BackendLauncher second(data_directory.wstring(), selected_port, false);
  if (!second.Start(update, pump_messages, error) || !second.OwnsProcess()) {
    second.Stop();
    return false;
  }
  const bool key_persisted = ReadFileBytes(signing_key_path) == first_key;
  const bool database_persisted =
      std::filesystem::is_regular_file(database_path);
  const bool second_stopped = StopAndConfirm(&second);
  if (!key_persisted || !database_persisted || !second_stopped) {
    *error = L"The Backend restart smoke test failed to preserve data.";
    return false;
  }

  std::filesystem::remove_all(smoke_root, filesystem_error);
  if (filesystem_error) {
    *error = L"The launcher test passed, but its temporary data could not be removed.";
    return false;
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

  HANDLE instance_mutex =
      CreateMutexW(nullptr, TRUE, L"Local\\AI_Guardian_Application");
  if (instance_mutex == nullptr) {
    MessageBoxW(nullptr, L"Windows could not start AI Guardian.",
                L"AI Guardian", MB_OK | MB_ICONERROR);
    return EXIT_FAILURE;
  }
  if (GetLastError() == ERROR_ALREADY_EXISTS) {
    CloseHandle(instance_mutex);
    HWND existing_window = FindWindowW(nullptr, L"AI Guardian");
    if (existing_window != nullptr) {
      ShowWindow(existing_window, SW_RESTORE);
      SetForegroundWindow(existing_window);
    }
    return EXIT_SUCCESS;
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  wchar_t executable_path[32768]{};
  const DWORD executable_length = GetModuleFileNameW(
      nullptr, executable_path,
      static_cast<DWORD>(sizeof(executable_path) / sizeof(executable_path[0])));
  if (executable_length == 0 ||
      executable_length >= sizeof(executable_path) / sizeof(executable_path[0])) {
    MessageBoxW(nullptr, L"Windows could not locate the AI Guardian files.",
                L"AI Guardian", MB_OK | MB_ICONERROR);
    CloseHandle(instance_mutex);
    CoUninitialize();
    return EXIT_FAILURE;
  }
  const std::wstring executable(executable_path, executable_length);
  const size_t separator = executable.find_last_of(L"\\/");
  if (separator == std::wstring::npos ||
      !SetCurrentDirectoryW(executable.substr(0, separator).c_str())) {
    MessageBoxW(nullptr,
                L"Windows could not set the AI Guardian application folder.",
                L"AI Guardian", MB_OK | MB_ICONERROR);
    CloseHandle(instance_mutex);
    CoUninitialize();
    return EXIT_FAILURE;
  }

  StartupSplash splash;
  if (!splash.Create(instance)) {
    MessageBoxW(nullptr, L"AI Guardian could not display its startup screen.",
                L"AI Guardian", MB_OK | MB_ICONERROR);
    CloseHandle(instance_mutex);
    CoUninitialize();
    return EXIT_FAILURE;
  }

  const bool smoke_test =
      command_line != nullptr &&
      std::wstring(command_line).find(L"--launcher-smoke-test") !=
          std::wstring::npos;
  if (smoke_test) {
    std::wstring smoke_error;
    const bool passed = RunLauncherSmokeTest(&splash, &smoke_error);
    if (!passed) {
      OutputDebugStringW(smoke_error.c_str());
    }
    splash.Close();
    CloseHandle(instance_mutex);
    CoUninitialize();
    return passed ? EXIT_SUCCESS : EXIT_FAILURE;
  }

  BackendLauncher backend;
  std::wstring startup_error;
  const bool backend_ready = backend.Start(
      [&splash](const StartupStatus& status) { splash.Update(status); },
      [&splash]() { return splash.PumpMessages(); }, &startup_error);
  if (!backend_ready) {
    splash.Close();
    if (startup_error != L"Startup was cancelled.") {
      const std::wstring message =
          startup_error + L"\n\nYour existing database and signing key were "
                          L"not deleted.";
      MessageBoxW(nullptr, message.c_str(), L"AI Guardian could not start",
                  MB_OK | MB_ICONERROR);
    }
    backend.Stop();
    CloseHandle(instance_mutex);
    CoUninitialize();
    return startup_error == L"Startup was cancelled." ? EXIT_SUCCESS
                                                       : EXIT_FAILURE;
  }
  splash.Close();

  if (!CreateDesktopShortcut(executable)) {
    MessageBoxW(nullptr,
                L"AI Guardian started, but Windows could not create the "
                L"desktop shortcut.",
                L"AI Guardian", MB_OK | MB_ICONWARNING);
  }

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"AI Guardian", origin, size)) {
    MessageBoxW(nullptr, L"AI Guardian could not open its main window.",
                L"AI Guardian", MB_OK | MB_ICONERROR);
    backend.Stop();
    CloseHandle(instance_mutex);
    CoUninitialize();
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  bool running = true;
  bool health_warning_shown = false;
  while (running) {
    HANDLE process_handle =
        backend.OwnsProcess() ? backend.ProcessHandle() : nullptr;
    const DWORD handle_count = process_handle == nullptr ? 0 : 1;
    const DWORD wait_result = MsgWaitForMultipleObjects(
        handle_count, handle_count == 0 ? nullptr : &process_handle, FALSE,
        5000, QS_ALLINPUT);
    if (handle_count != 0 && wait_result == WAIT_OBJECT_0) {
      MessageBoxW(window.GetHandle(),
                  L"The AI Guardian Backend stopped unexpectedly. The "
                  L"application will close.",
                  L"AI Guardian", MB_OK | MB_ICONERROR);
      break;
    }
    if (wait_result == WAIT_TIMEOUT) {
      const bool healthy = backend.CheckHealth();
      if (!healthy && !health_warning_shown) {
        MessageBoxW(window.GetHandle(),
                    L"The AI Guardian API is currently unavailable. Some "
                    L"features may not work until the Backend recovers.",
                    L"AI Guardian", MB_OK | MB_ICONWARNING);
        health_warning_shown = true;
      } else if (healthy) {
        health_warning_shown = false;
      }
      continue;
    }
    if (wait_result != WAIT_OBJECT_0 + handle_count) {
      if (wait_result == WAIT_FAILED) {
        MessageBoxW(window.GetHandle(),
                    L"Windows could not monitor the AI Guardian Backend.",
                    L"AI Guardian", MB_OK | MB_ICONERROR);
      }
      break;
    }

    MSG message{};
    while (PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) {
      if (message.message == WM_QUIT) {
        running = false;
        break;
      }
      TranslateMessage(&message);
      DispatchMessageW(&message);
    }
  }

  backend.Stop();
  CloseHandle(instance_mutex);
  ::CoUninitialize();
  return EXIT_SUCCESS;
}
