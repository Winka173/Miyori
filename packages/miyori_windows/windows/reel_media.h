// Files in and out through Media Foundation and Windows Imaging: what a clip
// is, the pictures of photos and frames, JPEGs for the app.
#ifndef HANDY_REEL_MEDIA_H_
#define HANDY_REEL_MEDIA_H_

#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <windows.h>
#include <wrl/client.h>

#include <cstdint>
#include <memory>
#include <optional>
#include <string>
#include <vector>

#include "reel_plan.h"

namespace reel {

std::string Hex(HRESULT hr);
// Throws ReelError; a full disk says so, everything else is [code].
void Check(HRESULT hr, const char* what, const char* code = "export_failed");

// COM and Media Foundation on this thread, for as long as it lives.
class MediaThread {
 public:
  MediaThread();
  ~MediaThread();
  MediaThread(const MediaThread&) = delete;
  MediaThread& operator=(const MediaThread&) = delete;

 private:
  bool com_;
};

Microsoft::WRL::ComPtr<IMFSourceReader> OpenReader(const std::string& source,
                                                   IMFDXGIDeviceManager* gpu);
void Seek(IMFSourceReader* reader, int64_t time_100ns);

struct Probe {
  std::string kind = "video", codec;
  int64_t duration_ms = 0;
  // As shown, rotation applied.
  int width = 0, height = 0, rotation = 0;
  double fps = 0;
  bool has_audio = false;
  std::optional<int64_t> taken_at_ms;
};
// Throws source_unreadable.
Probe ProbeFile(const std::string& source);

// Pixels, 8 bits each.
struct Picture {
  int width = 0, height = 0;
  bool premultiplied = false;
  std::vector<uint8_t> bgra;
};
// A photo upright and in sRGB. [max_side] 0 keeps its size.
Picture LoadPicture(const std::string& source, bool premultiplied,
                    int max_side = 0);
std::vector<uint8_t> Jpeg(const Picture& picture, float quality);
Picture Shrunk(const Picture& picture, int max_side);
void SavePng(const Picture& picture, const std::wstring& path);

}  // namespace reel

#endif  // HANDY_REEL_MEDIA_H_
