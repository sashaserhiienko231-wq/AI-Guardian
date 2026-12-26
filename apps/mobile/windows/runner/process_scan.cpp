#include "process_scan.h"

#include <windows.h>

#include <shlobj.h>
#include <tlhelp32.h>

#include <algorithm>
#include <memory>
#include <string>
#include <utility>
#include <vector>

#include "utils.h"

namespace {

struct HandleCloser {
  void operator()(HANDLE handle) const { CloseHandle(handle); }
};
using UniqueHandle = std::unique_ptr<void, HandleCloser>;

// Lower case, long names and no trailing separator, so that two spellings of
// one path compare equal. TEMP is often stored as an 8.3 name.
std::wstring Normalize(const std::wstring& path) {
  std::wstring result = path;
  const DWORD length = GetLongPathNameW(path.c_str(), nullptr, 0);
  if (length > 0) {
    std::wstring expanded(length, L'\0');
    const DWORD copied = GetLongPathNameW(path.c_str(), expanded.data(), length);
    if (copied > 0 && copied < length) {
      expanded.resize(copied);
      result = std::move(expanded);
    }
  }
  CharLowerBuffW(result.data(), static_cast<DWORD>(result.size()));
  while (result.size() > 3 && result.back() == L'\\') {
    result.pop_back();
  }
  return result;
}

std::wstring KnownFolder(REFKNOWNFOLDERID id) {
  PWSTR path = nullptr;
  std::wstring result;
  if (SUCCEEDED(SHGetKnownFolderPath(id, KF_FLAG_DONT_VERIFY, nullptr, &path))) {
    result = Normalize(path);
  }
  CoTaskMemFree(path);
  return result;
}

std::wstring TemporaryFolder() {
  wchar_t path[MAX_PATH + 1] = {};
  const DWORD length = GetTempPathW(MAX_PATH + 1, path);
  return length > 0 && length <= MAX_PATH ? Normalize(path) : std::wstring();
}

bool IsInside(const std::wstring& path, const std::wstring& folder) {
  return !folder.empty() && path.size() > folder.size() &&
         path.compare(0, folder.size(), folder) == 0 &&
         path[folder.size()] == L'\\';
}

// Windows programs whose names malware borrows most often. They run only from
// the Windows folder.
bool IsSystemName(const std::wstring& name) {
  static const wchar_t* const kNames[] = {
      L"conhost.exe",  L"csrss.exe",       L"ctfmon.exe",
      L"dllhost.exe",  L"dwm.exe",         L"explorer.exe",
      L"lsass.exe",    L"lsm.exe",         L"rundll32.exe",
      L"services.exe", L"sihost.exe",      L"smss.exe",
      L"spoolsv.exe",  L"svchost.exe",     L"taskhostw.exe",
      L"wininit.exe",  L"winlogon.exe",    L"runtimebroker.exe",
  };
  return std::any_of(std::begin(kNames), std::end(kNames),
                     [&name](const wchar_t* item) { return name == item; });
}

// "invoice.pdf.exe" pretends to be a document.
bool HasDoubleExtension(const std::wstring& name) {
  static const wchar_t* const kDocuments[] = {
      L".doc", L".docx", L".gif", L".jpeg", L".jpg", L".mp3", L".mp4",
      L".pdf", L".png",  L".ppt", L".pptx", L".rar", L".rtf", L".txt",
      L".xls", L".xlsx", L".zip",
  };
  const size_t last = name.rfind(L'.');
  if (last == std::wstring::npos || last == 0) {
    return false;
  }
  const size_t previous = name.rfind(L'.', last - 1);
  if (previous == std::wstring::npos) {
    return false;
  }
  std::wstring extension = name.substr(previous, last - previous);
  while (!extension.empty() && extension.back() == L' ') {
    extension.pop_back();
  }
  return std::any_of(
      std::begin(kDocuments), std::end(kDocuments),
      [&extension](const wchar_t* item) { return extension == item; });
}

}  // namespace

std::optional<flutter::EncodableValue> ScanProcesses() {
  const HANDLE created = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (created == INVALID_HANDLE_VALUE) {
    return std::nullopt;
  }
  const UniqueHandle snapshot(created);

  const std::wstring writable_folders[] = {
      TemporaryFolder(),
      KnownFolder(FOLDERID_Downloads),
  };
  const std::wstring windows_folder = KnownFolder(FOLDERID_Windows);

  flutter::EncodableList findings;
  int checked = 0;
  int unreadable = 0;
  PROCESSENTRY32W entry{};
  entry.dwSize = sizeof(entry);
  std::vector<wchar_t> buffer(32768);
  for (BOOL found = Process32FirstW(snapshot.get(), &entry); found;
       found = Process32NextW(snapshot.get(), &entry)) {
    // The idle process and this application are not of interest.
    if (entry.th32ProcessID == 0 ||
        entry.th32ProcessID == GetCurrentProcessId()) {
      continue;
    }
    const UniqueHandle process(OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,
                                           FALSE, entry.th32ProcessID));
    DWORD length = static_cast<DWORD>(buffer.size());
    if (!process || !QueryFullProcessImageNameW(process.get(), 0,
                                                buffer.data(), &length)) {
      ++unreadable;
      continue;
    }
    ++checked;

    const std::wstring path(buffer.data(), length);
    const std::wstring normalized = Normalize(path);
    const std::wstring name = normalized.substr(normalized.rfind(L'\\') + 1);
    flutter::EncodableList reasons;
    if (std::any_of(std::begin(writable_folders), std::end(writable_folders),
                    [&normalized](const std::wstring& folder) {
                      return IsInside(normalized, folder);
                    })) {
      reasons.push_back(flutter::EncodableValue("writableLocation"));
    }
    if (!windows_folder.empty() && IsSystemName(name) &&
        !IsInside(normalized, windows_folder)) {
      reasons.push_back(flutter::EncodableValue("systemNameElsewhere"));
    }
    if (HasDoubleExtension(name)) {
      reasons.push_back(flutter::EncodableValue("doubleExtension"));
    }
    if (reasons.empty()) {
      continue;
    }
    findings.push_back(flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue("pid"),
         flutter::EncodableValue(static_cast<int32_t>(entry.th32ProcessID))},
        {flutter::EncodableValue("name"),
         flutter::EncodableValue(Utf8FromUtf16(entry.szExeFile))},
        {flutter::EncodableValue("path"),
         flutter::EncodableValue(Utf8FromUtf16(path.c_str()))},
        {flutter::EncodableValue("reasons"),
         flutter::EncodableValue(std::move(reasons))},
    }));
  }
  // Anything else means that the list is incomplete, which must not look like
  // a clean result.
  if (GetLastError() != ERROR_NO_MORE_FILES) {
    return std::nullopt;
  }

  return flutter::EncodableValue(flutter::EncodableMap{
      {flutter::EncodableValue("findings"),
       flutter::EncodableValue(std::move(findings))},
      {flutter::EncodableValue("checked"), flutter::EncodableValue(checked)},
      {flutter::EncodableValue("unreadable"),
       flutter::EncodableValue(unreadable)},
  });
}
