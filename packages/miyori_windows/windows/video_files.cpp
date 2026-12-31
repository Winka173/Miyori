#include "video_files.h"

#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Graphics.Imaging.h>
#include <winrt/Windows.Media.Editing.h>
#include <winrt/Windows.Media.MediaProperties.h>
#include <winrt/Windows.Media.Transcoding.h>
#include <winrt/Windows.Storage.FileProperties.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/Windows.Storage.h>

#include <algorithm>
#include <cmath>

#include "reel_media.h"

namespace miyori {

using flutter::EncodableValue;
using namespace winrt::Windows::Media;
using namespace winrt::Windows::Storage;

namespace {

winrt::Windows::Foundation::IAsyncOperation<StorageFile> Create(
    std::wstring path) {
  size_t cut = path.find_last_of(L'\\');
  auto folder = co_await StorageFolder::GetFolderFromPathAsync(
      winrt::hstring(path.substr(0, cut)));
  co_return co_await folder.CreateFileAsync(
      winrt::hstring(path.substr(cut + 1)),
      CreationCollisionOption::ReplaceExisting);
}

winrt::fire_and_forget Compress(std::wstring from, std::wstring to,
                                Reply reply) {
  try {
    // As shown, turned upright.
    reel::Probe seen;
    try {
      reel::MediaThread media;
      seen = reel::ProbeFile(reel::Utf8(from));
    } catch (const reel::ReelError&) {
      reply->Error("export_failed", "Windows cannot read this video.");
      co_return;
    }
    if (seen.kind != "video" || seen.width <= 0 || seen.height <= 0) {
      reply->Error("export_failed", "This is not a video.");
      co_return;
    }
    double k = std::min(1.0, 720.0 / std::min(seen.width, seen.height));
    auto even = [k](int side) {
      return static_cast<uint32_t>(std::max(2L, std::lround(side * k / 2) * 2));
    };
    // 48 MB is the most an attachment may be, and the copy the person asked
    // to be smaller has to be: well under what the video itself uses.
    double seconds = std::max(1.0, seen.duration_ms / 1000.0);
    WIN32_FILE_ATTRIBUTE_DATA about{};
    GetFileAttributesExW(from.c_str(), GetFileExInfoStandard, &about);
    double now = (static_cast<uint64_t>(about.nFileSizeHigh) << 32 |
                  about.nFileSizeLow) * 8.0 / seconds;
    double room = 44.0 * 1024 * 1024 * 8 / seconds - 160000;
    auto bitrate = static_cast<uint32_t>(
        std::max(800000.0, std::min({3500000.0, room, now * .7})));

    auto profile = MediaProperties::MediaEncodingProfile::CreateMp4(
        MediaProperties::VideoEncodingQuality::HD720p);
    auto video = profile.Video();
    video.Width(even(seen.width));
    video.Height(even(seen.height));
    video.Bitrate(bitrate);
    if (seen.fps > 1) {
      video.FrameRate().Numerator(
          static_cast<uint32_t>(std::lround(std::min(seen.fps, 60.0) * 1000)));
      video.FrameRate().Denominator(1000);
    }
    if (!seen.has_audio) profile.Audio(nullptr);

    auto source =
        co_await StorageFile::GetFileFromPathAsync(winrt::hstring(from));
    auto target = co_await Create(to);
    Transcoding::MediaTranscoder transcoder;
    transcoder.VideoProcessingAlgorithm(
        Transcoding::MediaVideoProcessingAlgorithm::MrfCrf444);
    auto ready =
        co_await transcoder.PrepareFileTranscodeAsync(source, target, profile);
    if (!ready.CanTranscode()) {
      reply->Error("export_failed", "Windows cannot make this video smaller.");
      co_return;
    }
    co_await ready.TranscodeAsync();
    reply->Success(EncodableValue(true));
  } catch (...) {
    reply->Error("export_failed",
                 "This video could not be optimized on the device.");
  }
}

winrt::fire_and_forget Thumbnail(std::wstring from, std::wstring to,
                                 Reply reply) {
  using namespace winrt::Windows::Graphics::Imaging;
  try {
    auto file = co_await StorageFile::GetFileFromPathAsync(winrt::hstring(from));
    auto clip = co_await Editing::MediaClip::CreateFromFileAsync(file);
    auto size = clip.GetVideoEncodingProperties();
    double k = std::min(
        1.0, 480.0 / std::max({size.Width(), size.Height(), uint32_t{1}}));
    Editing::MediaComposition one;
    one.Clips().Append(clip);
    auto picture = co_await one.GetThumbnailAsync(
        std::chrono::milliseconds(0),
        std::max(1, static_cast<int>(std::lround(size.Width() * k))),
        std::max(1, static_cast<int>(std::lround(size.Height() * k))),
        Editing::VideoFramePrecision::NearestFrame);
    auto decoder = co_await BitmapDecoder::CreateAsync(picture);
    auto bitmap = co_await decoder.GetSoftwareBitmapAsync(
        BitmapPixelFormat::Bgra8, BitmapAlphaMode::Ignore);
    auto target = co_await Create(to);
    auto out = co_await target.OpenAsync(FileAccessMode::ReadWrite);
    auto encoder =
        co_await BitmapEncoder::CreateAsync(BitmapEncoder::JpegEncoderId(), out);
    encoder.SetSoftwareBitmap(bitmap);
    co_await encoder.FlushAsync();
    out.Close();
    reply->Success(EncodableValue(true));
  } catch (...) {
    reply->Success(EncodableValue(false));
  }
}

}  // namespace

void CompressVideo(std::wstring source, std::wstring target, Reply reply) {
  Compress(std::move(source), std::move(target), std::move(reply));
}

void VideoThumbnail(std::wstring source, std::wstring target, Reply reply) {
  Thumbnail(std::move(source), std::move(target), std::move(reply));
}

}  // namespace miyori
