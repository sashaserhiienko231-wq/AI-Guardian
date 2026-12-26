#ifndef RUNNER_CLIPBOARD_IMAGE_H_
#define RUNNER_CLIPBOARD_IMAGE_H_

#include <windows.h>

#include <cstdint>
#include <optional>
#include <vector>

// The picture in the clipboard as a PNG or BMP file, for example a screenshot
// with a QR code. Returns nothing when the clipboard holds no picture.
std::optional<std::vector<uint8_t>> ReadClipboardImage(HWND window);

#endif  // RUNNER_CLIPBOARD_IMAGE_H_
