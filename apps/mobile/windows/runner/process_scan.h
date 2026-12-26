#ifndef RUNNER_PROCESS_SCAN_H_
#define RUNNER_PROCESS_SCAN_H_

#include <flutter/encodable_value.h>

#include <optional>

// Lists running programs whose location or name deserves a look. Reads only
// the names and paths of the processes. Returns nothing when Windows refuses
// to enumerate them.
std::optional<flutter::EncodableValue> ScanProcesses();

#endif  // RUNNER_PROCESS_SCAN_H_
