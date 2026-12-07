#include <winsock2.h>
#include <ws2tcpip.h>

#include "backend_launcher.h"

#include <windows.h>
#include <bcrypt.h>
#include <knownfolders.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <winhttp.h>

#include <algorithm>
#include <array>
#include <chrono>
#include <cstdint>
#include <cwchar>
#include <cwctype>
#include <filesystem>
#include <fstream>
#include <string>
#include <system_error>
#include <utility>
#include <vector>

namespace {

constexpr DWORD kStartupTimeoutMs = 60000;
constexpr DWORD kShutdownTimeoutMs = 5000;
constexpr DWORD kHealthTimeoutMs = 500;

struct ScopedEnvironmentValue {
  explicit ScopedEnvironmentValue(const wchar_t* name) : name(name) {
    const DWORD size = GetEnvironmentVariableW(name, nullptr, 0);
    if (size > 0) {
      std::vector<wchar_t> value(size);
      const DWORD copied = GetEnvironmentVariableW(name, value.data(), size);
      if (copied > 0 && copied < size) {
        previous = std::wstring(value.data(), copied);
        existed = true;
      }
    }
  }

  ~ScopedEnvironmentValue() {
    SetEnvironmentVariableW(name.c_str(),
                            existed ? previous.c_str() : nullptr);
  }

  bool Set(const std::wstring& value) {
    return SetEnvironmentVariableW(name.c_str(), value.c_str()) != FALSE;
  }

  std::wstring name;
  std::wstring previous;
  bool existed = false;
};

bool GetExecutablePath(std::wstring* path) {
  std::vector<wchar_t> buffer(32768);
  const DWORD length =
      GetModuleFileNameW(nullptr, buffer.data(),
                         static_cast<DWORD>(buffer.size()));
  if (length == 0 || length >= buffer.size()) {
    return false;
  }
  path->assign(buffer.data(), length);
  return true;
}

bool CreateDirectoryTree(const std::wstring& path) {
  std::error_code error;
  std::filesystem::create_directories(path, error);
  return !error && std::filesystem::is_directory(path, error) && !error;
}

std::wstring FindLegacyDatabase(const std::wstring& executable_directory) {
  std::filesystem::path current(executable_directory);
  while (current.has_parent_path()) {
    const auto candidate = current / L"backend" / L"ai_guardian.db";
    std::error_code error;
    if (std::filesystem::is_regular_file(candidate, error) && !error) {
      return candidate.wstring();
    }
    const auto parent = current.parent_path();
    if (parent == current) {
      break;
    }
    current = parent;
  }
  return {};
}

std::wstring FindLegacyEnvironmentFile(
    const std::wstring& executable_directory) {
  std::filesystem::path current(executable_directory);
  while (current.has_parent_path()) {
    std::error_code database_error;
    const bool has_legacy_database = std::filesystem::is_regular_file(
        current / L"backend" / L"ai_guardian.db", database_error);
    std::error_code project_error;
    const bool has_backend_source = std::filesystem::is_regular_file(
        current / L"backend" / L"launcher.py", project_error);
    const auto candidate = current / L".env";
    std::error_code error;
    if (((has_legacy_database && !database_error) ||
         (has_backend_source && !project_error)) &&
        std::filesystem::is_regular_file(candidate, error) && !error) {
      return candidate.wstring();
    }
    const auto parent = current.parent_path();
    if (parent == current) {
      break;
    }
    current = parent;
  }
  return {};
}

std::wstring Lowercase(std::wstring value) {
  std::transform(value.begin(), value.end(), value.begin(),
                 [](wchar_t character) { return towlower(character); });
  return value;
}

bool HttpGet(const wchar_t* path, unsigned short backend_port,
             std::string* body,
             const wchar_t* additional_headers = nullptr) {
  HINTERNET session = WinHttpOpen(L"AI Guardian Launcher",
                                  WINHTTP_ACCESS_TYPE_NO_PROXY,
                                  WINHTTP_NO_PROXY_NAME,
                                  WINHTTP_NO_PROXY_BYPASS, 0);
  if (session == nullptr) {
    return false;
  }
  WinHttpSetTimeouts(session, kHealthTimeoutMs, kHealthTimeoutMs,
                     kHealthTimeoutMs, kHealthTimeoutMs);
  HINTERNET connection =
      WinHttpConnect(session, L"127.0.0.1", backend_port, 0);
  if (connection == nullptr) {
    WinHttpCloseHandle(session);
    return false;
  }
  HINTERNET request =
      WinHttpOpenRequest(connection, L"GET", path, nullptr,
                         WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES,
                         0);
  if (request == nullptr) {
    WinHttpCloseHandle(connection);
    WinHttpCloseHandle(session);
    return false;
  }

  bool success = false;
  const DWORD header_length = additional_headers == nullptr
                                  ? 0
                                  : static_cast<DWORD>(
                                        wcslen(additional_headers));
  if (WinHttpSendRequest(
          request,
          additional_headers == nullptr ? WINHTTP_NO_ADDITIONAL_HEADERS
                                        : additional_headers,
          header_length, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
      WinHttpReceiveResponse(request, nullptr)) {
    DWORD status = 0;
    DWORD status_size = sizeof(status);
    if (WinHttpQueryHeaders(request, WINHTTP_QUERY_STATUS_CODE |
                                        WINHTTP_QUERY_FLAG_NUMBER,
                            WINHTTP_HEADER_NAME_BY_INDEX, &status,
                            &status_size, WINHTTP_NO_HEADER_INDEX) &&
        status == HTTP_STATUS_OK) {
      success = true;
      for (;;) {
        DWORD available = 0;
        if (!WinHttpQueryDataAvailable(request, &available)) {
          success = false;
          break;
        }
        if (available == 0) {
          break;
        }
        if (body->size() + available > 65536) {
          success = false;
          break;
        }
        std::vector<char> chunk(available);
        DWORD received = 0;
        if (!WinHttpReadData(request, chunk.data(), available, &received)) {
          success = false;
          break;
        }
        body->append(chunk.data(), received);
      }
    }
  }

  WinHttpCloseHandle(request);
  WinHttpCloseHandle(connection);
  WinHttpCloseHandle(session);
  return success;
}

bool RandomBytes(unsigned char* output, ULONG length) {
  return BCryptGenRandom(nullptr, output, length,
                         BCRYPT_USE_SYSTEM_PREFERRED_RNG) >= 0;
}

bool HmacSha256(const unsigned char* key, ULONG key_length,
                const unsigned char* message, ULONG message_length,
                std::array<unsigned char, 32>* digest) {
  BCRYPT_ALG_HANDLE algorithm = nullptr;
  BCRYPT_HASH_HANDLE hash = nullptr;
  DWORD object_length = 0;
  DWORD result_length = 0;
  std::vector<unsigned char> hash_object;
  bool success = false;
  if (BCryptOpenAlgorithmProvider(&algorithm, BCRYPT_SHA256_ALGORITHM, nullptr,
                                  BCRYPT_ALG_HANDLE_HMAC_FLAG) < 0 ||
      BCryptGetProperty(algorithm, BCRYPT_OBJECT_LENGTH,
                        reinterpret_cast<PUCHAR>(&object_length),
                        sizeof(object_length), &result_length, 0) < 0) {
    goto cleanup;
  }
  hash_object.resize(object_length);
  if (BCryptCreateHash(algorithm, &hash, hash_object.data(), object_length,
                       const_cast<PUCHAR>(key), key_length, 0) < 0 ||
      BCryptHashData(hash, const_cast<PUCHAR>(message), message_length, 0) < 0 ||
      BCryptFinishHash(hash, digest->data(),
                       static_cast<ULONG>(digest->size()), 0) < 0) {
    goto cleanup;
  }
  success = true;

cleanup:
  if (hash != nullptr) {
    BCryptDestroyHash(hash);
  }
  if (algorithm != nullptr) {
    BCryptCloseAlgorithmProvider(algorithm, 0);
  }
  if (!hash_object.empty()) {
    SecureZeroMemory(hash_object.data(), hash_object.size());
  }
  return success;
}

std::wstring HexBytes(const unsigned char* bytes, size_t length) {
  constexpr wchar_t digits[] = L"0123456789abcdef";
  std::wstring result;
  result.reserve(length * 2);
  for (size_t index = 0; index < length; ++index) {
    result.push_back(digits[bytes[index] >> 4]);
    result.push_back(digits[bytes[index] & 0x0F]);
  }
  return result;
}

bool ConstantTimeEquals(const std::wstring& left, const std::wstring& right) {
  if (left.size() != right.size()) {
    return false;
  }
  unsigned int difference = 0;
  for (size_t index = 0; index < left.size(); ++index) {
    difference |= static_cast<unsigned int>(left[index] ^ right[index]);
  }
  return difference == 0;
}

std::wstring JsonField(const std::string& json, const std::string& key) {
  const std::string marker = "\"" + key + "\":";
  const size_t marker_position = json.find(marker);
  if (marker_position == std::string::npos) {
    return {};
  }
  const size_t value_start = json.find('"', marker_position + marker.size());
  if (value_start == std::string::npos) {
    return {};
  }
  const size_t value_end = json.find('"', value_start + 1);
  if (value_end == std::string::npos) {
    return {};
  }
  const std::string value =
      json.substr(value_start + 1, value_end - value_start - 1);
  return std::wstring(value.begin(), value.end());
}

std::wstring GetLocalAppData() {
  PWSTR raw_path = nullptr;
  if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, KF_FLAG_CREATE,
                                  nullptr, &raw_path))) {
    return {};
  }
  std::wstring path(raw_path);
  CoTaskMemFree(raw_path);
  return path;
}

bool SaveDesktopShortcut(const std::wstring& executable_path) {
  PWSTR desktop_path = nullptr;
  if (FAILED(SHGetKnownFolderPath(FOLDERID_Desktop, KF_FLAG_CREATE, nullptr,
                                  &desktop_path))) {
    return false;
  }
  const std::filesystem::path shortcut_path =
      std::filesystem::path(desktop_path) / L"AI Guardian.lnk";
  CoTaskMemFree(desktop_path);
  if (std::filesystem::exists(shortcut_path)) {
    return true;
  }

  IShellLinkW* shell_link = nullptr;
  if (FAILED(CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                              IID_IShellLinkW,
                              reinterpret_cast<void**>(&shell_link)))) {
    return false;
  }
  const std::filesystem::path executable(executable_path);
  const std::wstring directory = executable.parent_path().wstring();
  bool success =
      SUCCEEDED(shell_link->SetPath(executable_path.c_str())) &&
      SUCCEEDED(shell_link->SetWorkingDirectory(directory.c_str())) &&
      SUCCEEDED(shell_link->SetDescription(L"Launch AI Guardian"));
  if (success) {
    IPersistFile* persist_file = nullptr;
    success = SUCCEEDED(shell_link->QueryInterface(
        IID_IPersistFile, reinterpret_cast<void**>(&persist_file)));
    if (success) {
      success = SUCCEEDED(persist_file->Save(shortcut_path.c_str(), TRUE));
      persist_file->Release();
    }
  }
  shell_link->Release();
  return success;
}

}  // namespace

namespace launcher_detail {

bool VerifyBackendIdentity(
    unsigned short backend_port,
    const std::array<unsigned char, 32>& launcher_token,
    std::string& readiness) {
  std::array<unsigned char, 32> challenge{};
  std::array<unsigned char, 32> expected_proof{};
  if (!RandomBytes(challenge.data(),
                   static_cast<ULONG>(challenge.size())) ||
      !HmacSha256(launcher_token.data(),
                  static_cast<ULONG>(launcher_token.size()), challenge.data(),
                  static_cast<ULONG>(challenge.size()), &expected_proof)) {
    SecureZeroMemory(challenge.data(), challenge.size());
    SecureZeroMemory(expected_proof.data(), expected_proof.size());
    return false;
  }
  const std::wstring challenge_hex =
      HexBytes(challenge.data(), challenge.size());
  const std::wstring challenge_header =
      L"X-AI-Guardian-Challenge: " + challenge_hex + L"\r\n";
  const bool readiness_http =
      HttpGet(L"/api/v1/ready", backend_port, &readiness,
              challenge_header.c_str());
  const std::wstring received_proof =
      JsonField(readiness, "launcher_proof");
  const std::wstring expected_proof_hex =
      HexBytes(expected_proof.data(), expected_proof.size());
  const bool identity_verified =
      readiness_http &&
      ConstantTimeEquals(received_proof, expected_proof_hex);
  SecureZeroMemory(challenge.data(), challenge.size());
  SecureZeroMemory(expected_proof.data(), expected_proof.size());
  return identity_verified;
}

}  // namespace launcher_detail

BackendLauncher::BackendLauncher(std::wstring data_directory_override,
                                 unsigned short backend_port,
                                 bool import_legacy_data)
    : data_directory_override_(std::move(data_directory_override)),
      backend_port_(backend_port),
      import_legacy_data_(import_legacy_data) {
  if (GetExecutablePath(&executable_path_)) {
    executable_directory_ =
        std::filesystem::path(executable_path_).parent_path().wstring();
  }
}

BackendLauncher::~BackendLauncher() { Stop(); }

bool BackendLauncher::Start(
    const std::function<void(const StartupStatus&)>& update,
    const std::function<bool()>& pump_messages, std::wstring* error) {
  StartupStatus status;
  status.step = L"Preparing secure application data";
  status.progress = 12;
  update(status);

  const std::wstring local_app_data =
      data_directory_override_.empty() ? GetLocalAppData()
                                       : data_directory_override_;
  if (local_app_data.empty()) {
    *error = L"Windows could not locate the current user's LocalAppData folder.";
    return false;
  }
  data_directory_ = data_directory_override_.empty()
                        ? (std::filesystem::path(local_app_data) /
                           L"AI Guardian")
                              .wstring()
                        : data_directory_override_;
  if (!CreateDirectoryTree(data_directory_) ||
      !CreateDirectoryTree(
          (std::filesystem::path(data_directory_) / L"data").wstring()) ||
      !CreateDirectoryTree(
          (std::filesystem::path(data_directory_) / L"logs").wstring())) {
    *error = L"AI Guardian could not create its private data folder.";
    return false;
  }
  status.database = L"User data folder ready";
  status.progress = 25;
  update(status);

  if (!IsPortAvailable()) {
    status.step = L"Checking the local API port";
    status.backend = L"Port is occupied";
    status.progress = 35;
    update(status);
    *error =
        L"The required local API port is already in use. AI Guardian will not "
        L"trust or connect to a Backend it did not start. Close the other "
        L"service and try again.";
    Log(L"Startup blocked because the requested API port is occupied.");
    return false;
  }

  return StartOwnedBackend(update, pump_messages, error);
}

bool BackendLauncher::StartOwnedBackend(
    const std::function<void(const StartupStatus&)>& update,
    const std::function<bool()>& pump_messages, std::wstring* error) {
  const auto backend_executable =
      std::filesystem::path(executable_directory_) / L"backend" /
      L"ai_guardian_backend.exe";
  if (!std::filesystem::is_regular_file(backend_executable)) {
    *error =
        L"The bundled AI Guardian Backend is missing. Reinstall or rebuild "
        L"the complete Release folder.";
    return false;
  }

  stop_event_name_ = L"Local\\AI_Guardian_Backend_Stop_" +
                     std::to_wstring(GetCurrentProcessId());
  stop_event_ = CreateEventW(nullptr, TRUE, FALSE, stop_event_name_.c_str());
  if (stop_event_ == nullptr) {
    *error = L"Windows could not create the Backend shutdown signal.";
    return false;
  }

  const std::wstring config_path =
      (std::filesystem::path(data_directory_) / L"config.env").wstring();
  const std::wstring legacy_database =
      import_legacy_data_ ? FindLegacyDatabase(executable_directory_) : L"";
  const std::wstring legacy_environment =
      import_legacy_data_
          ? FindLegacyEnvironmentFile(executable_directory_)
          : L"";
  ScopedEnvironmentValue data_value(L"AI_GUARDIAN_DATA_DIR");
  ScopedEnvironmentValue event_value(L"AI_GUARDIAN_STOP_EVENT");
  ScopedEnvironmentValue config_value(L"AI_GUARDIAN_CONFIG_FILE");
  ScopedEnvironmentValue legacy_environment_value(
      L"AI_GUARDIAN_LEGACY_ENV_FILE");
  ScopedEnvironmentValue legacy_value(L"AI_GUARDIAN_LEGACY_DATABASE");
  ScopedEnvironmentValue port_value(L"AI_GUARDIAN_PORT");
  if (!data_value.Set(data_directory_) ||
      !event_value.Set(stop_event_name_) ||
      !config_value.Set(config_path) ||
      !legacy_environment_value.Set(legacy_environment) ||
      !legacy_value.Set(legacy_database) ||
      !port_value.Set(std::to_wstring(backend_port_))) {
    *error = L"Windows could not prepare Backend startup configuration.";
    return false;
  }

  job_handle_ = CreateJobObjectW(nullptr, nullptr);
  if (job_handle_ == nullptr) {
    *error = L"Windows could not create a safe Backend process container.";
    return false;
  }
  JOBOBJECT_EXTENDED_LIMIT_INFORMATION job_limits{};
  job_limits.BasicLimitInformation.LimitFlags =
      JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
  if (!SetInformationJobObject(job_handle_, JobObjectExtendedLimitInformation,
                               &job_limits, sizeof(job_limits))) {
    *error = L"Windows could not configure Backend process ownership.";
    return false;
  }

  std::array<unsigned char, 32> launch_token{};
  if (!RandomBytes(launch_token.data(),
                  static_cast<ULONG>(launch_token.size()))) {
    *error = L"Windows could not create the Backend identity token.";
    return false;
  }

  SECURITY_ATTRIBUTES pipe_security{};
  pipe_security.nLength = sizeof(pipe_security);
  pipe_security.bInheritHandle = TRUE;
  HANDLE token_read = nullptr;
  HANDLE token_write = nullptr;
  if (!CreatePipe(&token_read, &token_write, &pipe_security,
                  static_cast<DWORD>(launch_token.size())) ||
      !SetHandleInformation(token_write, HANDLE_FLAG_INHERIT, 0)) {
    if (token_read != nullptr) {
      CloseHandle(token_read);
    }
    if (token_write != nullptr) {
      CloseHandle(token_write);
    }
    SecureZeroMemory(launch_token.data(), launch_token.size());
    *error = L"Windows could not create the secure Backend startup channel.";
    return false;
  }

  SIZE_T attribute_list_size = 0;
  InitializeProcThreadAttributeList(nullptr, 1, 0, &attribute_list_size);
  std::vector<unsigned char> attribute_list_buffer(attribute_list_size);
  auto* attribute_list =
      reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(
          attribute_list_buffer.data());
  if (attribute_list_size == 0 ||
      !InitializeProcThreadAttributeList(attribute_list, 1, 0,
                                         &attribute_list_size)) {
    CloseHandle(token_read);
    CloseHandle(token_write);
    SecureZeroMemory(launch_token.data(), launch_token.size());
    *error = L"Windows could not restrict Backend handle inheritance.";
    return false;
  }
  HANDLE inherited_handles[] = {token_read};
  if (!UpdateProcThreadAttribute(
          attribute_list, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST,
          inherited_handles, sizeof(inherited_handles), nullptr, nullptr)) {
    DeleteProcThreadAttributeList(attribute_list);
    CloseHandle(token_read);
    CloseHandle(token_write);
    SecureZeroMemory(launch_token.data(), launch_token.size());
    *error = L"Windows could not restrict Backend handle inheritance.";
    return false;
  }

  STARTUPINFOEXW startup_info{};
  startup_info.StartupInfo.cb = sizeof(startup_info);
  startup_info.StartupInfo.dwFlags = STARTF_USESHOWWINDOW;
  startup_info.StartupInfo.wShowWindow = SW_HIDE;
  startup_info.lpAttributeList = attribute_list;
  PROCESS_INFORMATION process_info{};
  std::wstring command_line =
      L"\"" + backend_executable.wstring() +
      L"\" --launcher-token-handle=" +
      std::to_wstring(reinterpret_cast<std::uintptr_t>(token_read));
  std::vector<wchar_t> mutable_command(command_line.begin(),
                                       command_line.end());
  mutable_command.push_back(L'\0');
  const DWORD flags =
      CREATE_NO_WINDOW | CREATE_SUSPENDED | CREATE_UNICODE_ENVIRONMENT |
      EXTENDED_STARTUPINFO_PRESENT;
  if (!CreateProcessW(backend_executable.c_str(), mutable_command.data(),
                      nullptr, nullptr, TRUE, flags, nullptr,
                      backend_executable.parent_path().c_str(),
                      &startup_info.StartupInfo, &process_info)) {
    DeleteProcThreadAttributeList(attribute_list);
    CloseHandle(token_read);
    CloseHandle(token_write);
    SecureZeroMemory(launch_token.data(), launch_token.size());
    *error = L"Windows could not start the bundled Backend.";
    Log(L"CreateProcess failed while starting the bundled Backend.");
    return false;
  }
  DeleteProcThreadAttributeList(attribute_list);
  CloseHandle(token_read);

  process_handle_ = process_info.hProcess;
  thread_handle_ = process_info.hThread;
  owns_process_ = true;
  if (!AssignProcessToJobObject(job_handle_, process_handle_)) {
    CloseHandle(token_write);
    SecureZeroMemory(launch_token.data(), launch_token.size());
    TerminateProcess(process_handle_, ERROR_ACCESS_DENIED);
    *error = L"Windows could not safely supervise the Backend process.";
    Stop();
    return false;
  }
  DWORD token_bytes_written = 0;
  const bool token_written =
      WriteFile(token_write, launch_token.data(),
                static_cast<DWORD>(launch_token.size()), &token_bytes_written,
                nullptr) &&
      token_bytes_written == launch_token.size();
  CloseHandle(token_write);
  if (!token_written) {
    SecureZeroMemory(launch_token.data(), launch_token.size());
    TerminateProcess(process_handle_, ERROR_WRITE_FAULT);
    *error = L"Windows could not provide the secure Backend startup token.";
    Stop();
    return false;
  }
  launcher_token_ = launch_token;
  has_launcher_token_ = true;
  SecureZeroMemory(launch_token.data(), launch_token.size());
  if (ResumeThread(thread_handle_) == static_cast<DWORD>(-1)) {
    TerminateProcess(process_handle_, GetLastError());
    *error = L"Windows could not resume the Backend process.";
    Stop();
    return false;
  }

  Log(L"Started the bundled Backend.");
  const auto deadline =
      std::chrono::steady_clock::now() +
      std::chrono::milliseconds(kStartupTimeoutMs);
  StartupStatus status;
  status.step = L"Starting the local Backend and checking its database";
  status.backend = L"Starting";
  status.database = L"Checking";
  status.api = L"Waiting";
  status.ai_provider = L"Checking configuration";
  status.progress = 42;
  update(status);

  while (std::chrono::steady_clock::now() < deadline) {
    if (!pump_messages()) {
      *error = L"Startup was cancelled.";
      Stop();
      return false;
    }
    if (CheckHealth(&status)) {
      status.step = L"AI Guardian is ready";
      status.backend = L"Ready";
      status.database = L"Ready";
      status.api = L"Ready";
      status.progress = 100;
      update(status);
      Log(L"Backend health and database readiness checks passed.");
      return true;
    }
    if (WaitForSingleObject(process_handle_, 0) == WAIT_OBJECT_0) {
      *error =
          L"The Backend exited during startup. Check backend.log in "
          L"%LOCALAPPDATA%\\AI Guardian\\logs.";
      Log(L"The Backend exited before becoming ready.");
      Stop();
      return false;
    }
    status.step = L"Waiting for API and database readiness";
    status.backend = L"Running";
    status.api = L"Waiting for health endpoint";
    status.database = L"Waiting for database";
    status.progress = std::min(90, status.progress + 1);
    update(status);
    Sleep(200);
  }

  *error =
      L"The Backend did not become ready within 60 seconds. Check backend.log "
      L"in %LOCALAPPDATA%\\AI Guardian\\logs. Your database was not deleted.";
  Log(L"Backend startup timed out.");
  Stop();
  return false;
}

bool BackendLauncher::IsPortAvailable() const {
  WSADATA winsock_data{};
  if (WSAStartup(MAKEWORD(2, 2), &winsock_data) != 0) {
    return false;
  }
  SOCKET socket_handle = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  bool available = false;
  if (socket_handle != INVALID_SOCKET) {
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_port = htons(backend_port_);
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    available = bind(socket_handle, reinterpret_cast<sockaddr*>(&address),
                     sizeof(address)) == 0;
    closesocket(socket_handle);
  }
  WSACleanup();
  return available;
}

bool BackendLauncher::CheckHealth(StartupStatus* status) const {
  if (!owns_process_ || process_handle_ == nullptr || !has_launcher_token_ ||
      WaitForSingleObject(process_handle_, 0) != WAIT_TIMEOUT) {
    return false;
  }

  std::string health;
  std::string readiness;
  const bool health_ok =
      HttpGet(L"/api/v1/health", backend_port_, &health) &&
      health.find("\"status\":\"ok\"") != std::string::npos &&
      health.find("AI Guardian") != std::string::npos;
  if (!health_ok) {
    if (status != nullptr) {
      status->backend = L"Waiting";
      status->api = L"Health endpoint unavailable";
    }
    return false;
  }

  const bool identity_verified = launcher_detail::VerifyBackendIdentity(
      backend_port_, launcher_token_, readiness);
  if (!identity_verified) {
    if (status != nullptr) {
      status->backend = L"Backend identity could not be verified";
      status->api = L"Not connected";
    }
    return false;
  }

  const bool database_ready =
      readiness.find("\"database\":\"ready\"") != std::string::npos;
  if (status != nullptr) {
    status->backend = L"Ready";
    status->api = L"Ready";
    status->database = database_ready ? L"Ready" : L"Not ready";
    const std::wstring provider_state =
        JsonField(readiness, "ai_provider_state");
    if (provider_state == L"configured" || provider_state == L"ready") {
      status->ai_provider = L"Configured";
    } else if (provider_state == L"unavailable") {
      status->ai_provider = L"Unavailable (degraded)";
    } else if (provider_state == L"unsupported") {
      status->ai_provider = L"Unsupported (degraded)";
    } else {
      status->ai_provider = L"Not configured (degraded)";
    }
  }
  return database_ready;
}

void BackendLauncher::Stop() {
  if (owns_process_ && process_handle_ != nullptr) {
    if (stop_event_ != nullptr) {
      SetEvent(stop_event_);
    }
    if (WaitForSingleObject(process_handle_, kShutdownTimeoutMs) ==
        WAIT_TIMEOUT) {
      Log(L"Backend did not stop gracefully; terminating its owned process.");
      TerminateProcess(process_handle_, ERROR_TIMEOUT);
      WaitForSingleObject(process_handle_, 2000);
    } else {
      Log(L"Backend stopped gracefully.");
    }
  }

  if (thread_handle_ != nullptr) {
    CloseHandle(thread_handle_);
    thread_handle_ = nullptr;
  }
  if (process_handle_ != nullptr) {
    CloseHandle(process_handle_);
    process_handle_ = nullptr;
  }
  if (job_handle_ != nullptr) {
    CloseHandle(job_handle_);
    job_handle_ = nullptr;
  }
  if (stop_event_ != nullptr) {
    CloseHandle(stop_event_);
    stop_event_ = nullptr;
  }
  SecureZeroMemory(launcher_token_.data(), launcher_token_.size());
  has_launcher_token_ = false;
  owns_process_ = false;
}

HANDLE BackendLauncher::ProcessHandle() const { return process_handle_; }

bool BackendLauncher::OwnsProcess() const { return owns_process_; }

const std::wstring& BackendLauncher::DataDirectory() const {
  return data_directory_;
}

const std::wstring& BackendLauncher::ExecutablePath() const {
  return executable_path_;
}

void BackendLauncher::Log(const std::wstring& message) const {
  if (data_directory_.empty()) {
    return;
  }
  const std::filesystem::path log_path =
      std::filesystem::path(data_directory_) / L"logs" / L"launcher.log";
  std::wofstream log(log_path, std::ios::app);
  if (log.is_open()) {
    SYSTEMTIME now{};
    GetLocalTime(&now);
    log << now.wYear << L'-' << now.wMonth << L'-' << now.wDay << L' '
        << now.wHour << L':' << now.wMinute << L':' << now.wSecond << L' '
        << message << L'\n';
  }
}

bool CreateDesktopShortcut(const std::wstring& executable_path) {
  return SaveDesktopShortcut(executable_path);
}
