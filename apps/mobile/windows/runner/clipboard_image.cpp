#include "clipboard_image.h"

#include <cstring>

namespace {

std::vector<uint8_t> CopyClipboardData(UINT format) {
  std::vector<uint8_t> result;
  const HANDLE data = GetClipboardData(format);
  if (data == nullptr) {
    return result;
  }
  const auto* bytes = static_cast<const uint8_t*>(GlobalLock(data));
  if (bytes != nullptr) {
    result.assign(bytes, bytes + GlobalSize(data));
    GlobalUnlock(data);
  }
  return result;
}

// A device independent bitmap is a BMP file without its first 14 bytes.
std::vector<uint8_t> AddFileHeader(const std::vector<uint8_t>& bitmap) {
  BITMAPINFOHEADER info{};
  if (bitmap.size() < sizeof(info)) {
    return {};
  }
  std::memcpy(&info, bitmap.data(), sizeof(info));
  size_t colors = info.biClrUsed;
  if (colors == 0 && info.biBitCount <= 8) {
    colors = size_t{1} << info.biBitCount;
  }
  size_t offset = info.biSize + colors * sizeof(RGBQUAD);
  if (info.biSize == sizeof(BITMAPINFOHEADER) &&
      info.biCompression == BI_BITFIELDS) {
    offset += 3 * sizeof(DWORD);
  }
  if (offset >= bitmap.size()) {
    return {};
  }

  BITMAPFILEHEADER header{};
  header.bfType = 0x4D42;
  header.bfSize = static_cast<DWORD>(sizeof(header) + bitmap.size());
  header.bfOffBits = static_cast<DWORD>(sizeof(header) + offset);
  std::vector<uint8_t> file(sizeof(header) + bitmap.size());
  std::memcpy(file.data(), &header, sizeof(header));
  std::memcpy(file.data() + sizeof(header), bitmap.data(), bitmap.size());
  return file;
}

}  // namespace

std::optional<std::vector<uint8_t>> ReadClipboardImage(HWND window) {
  if (!OpenClipboard(window)) {
    return std::nullopt;
  }
  // Browsers and the snipping tool offer a PNG file, which is always exact.
  std::vector<uint8_t> image =
      CopyClipboardData(RegisterClipboardFormatW(L"PNG"));
  if (image.empty()) {
    image = AddFileHeader(CopyClipboardData(CF_DIB));
  }
  CloseClipboard();
  if (image.empty()) {
    return std::nullopt;
  }
  return image;
}
