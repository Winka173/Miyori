#include "reel_media.h"

#include <mferror.h>
#include <propkey.h>
#include <propvarutil.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <wincodec.h>
#include <wincodecsdk.h>

#include <algorithm>
#include <cmath>

namespace reel {

using Microsoft::WRL::ComPtr;

std::string Hex(HRESULT hr) {
  char text[16];
  snprintf(text, sizeof(text), "0x%08lX", static_cast<unsigned long>(hr));
  return text;
}

void Check(HRESULT hr, const char* what, const char* code) {
  if (SUCCEEDED(hr)) return;
  bool full = hr == HRESULT_FROM_WIN32(ERROR_DISK_FULL) ||
              hr == HRESULT_FROM_WIN32(ERROR_HANDLE_DISK_FULL) ||
              hr == STG_E_MEDIUMFULL;
  throw ReelError{full ? "no_space" : code, std::string(what) + " " + Hex(hr)};
}

MediaThread::MediaThread() {
  com_ = SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED));
  HRESULT hr = MFStartup(MF_VERSION, MFSTARTUP_LITE);
  if (FAILED(hr)) {
    if (com_) CoUninitialize();
    com_ = false;
    // Windows N comes without its media parts.
    throw ReelError{"no_codec", "Media Foundation " + Hex(hr)};
  }
}

MediaThread::~MediaThread() {
  MFShutdown();
  if (com_) CoUninitialize();
}

ComPtr<IMFSourceReader> OpenReader(const std::string& source,
                                   IMFDXGIDeviceManager* gpu) {
  ComPtr<IMFAttributes> how;
  Check(MFCreateAttributes(&how, 4), "attributes");
  if (gpu) {
    how->SetUnknown(MF_SOURCE_READER_D3D_MANAGER, gpu);
    how->SetUINT32(MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS, TRUE);
  }
  ComPtr<IMFSourceReader> reader;
  HRESULT hr =
      MFCreateSourceReaderFromURL(PathOf(source).c_str(), how.Get(), &reader);
  if (FAILED(hr)) {
    throw ReelError{"source_unreadable", "cannot open " + source + " " + Hex(hr)};
  }
  return reader;
}

void Seek(IMFSourceReader* reader, int64_t time) {
  PROPVARIANT to;
  InitPropVariantFromInt64(time, &to);
  Check(reader->SetCurrentPosition(GUID_NULL, to), "seek", "source_unreadable");
}

namespace {

ComPtr<IWICImagingFactory2> Wic() {
  ComPtr<IWICImagingFactory2> wic;
  Check(CoCreateInstance(CLSID_WICImagingFactory2, nullptr,
                         CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&wic)),
        "imaging");
  return wic;
}

std::string CodecName(const GUID& sub) {
  if (sub == MFVideoFormat_H264 || sub == MFVideoFormat_H264_ES) {
    return "video/avc";
  }
  if (sub == MFVideoFormat_HEVC || sub == MFVideoFormat_HEVC_ES) {
    return "video/hevc";
  }
  if (sub == MFVideoFormat_VP90) return "video/x-vnd.on2.vp9";
  if (sub == MFVideoFormat_VP80) return "video/x-vnd.on2.vp8";
  if (sub == MFVideoFormat_AV1) return "video/av01";
  if (sub == MFVideoFormat_MP4V) return "video/mp4v-es";
  if (sub == MFVideoFormat_H263) return "video/3gpp";
  std::string four;
  for (int i = 0; i < 4; i++) {
    char c = static_cast<char>((sub.Data1 >> (8 * i)) & 0xFF);
    if (c > 32) four += c;
  }
  return "video/" + four;
}

// When it was filmed, from the file itself; cameras without a clock write
// 1904 or 1970: then there is no time.
std::optional<int64_t> TakenAt(const std::wstring& path, REFPROPERTYKEY key) {
  ComPtr<IPropertyStore> store;
  if (FAILED(SHGetPropertyStoreFromParsingName(
          path.c_str(), nullptr, GPS_BESTEFFORT, IID_PPV_ARGS(&store)))) {
    return {};
  }
  PROPVARIANT value;
  PropVariantInit(&value);
  std::optional<int64_t> at;
  FILETIME time;
  if (SUCCEEDED(store->GetValue(key, &value)) &&
      SUCCEEDED(PropVariantToFileTime(value, PSTF_UTC, &time))) {
    int64_t ticks =
        (static_cast<int64_t>(time.dwHighDateTime) << 32) | time.dwLowDateTime;
    int64_t ms = ticks / 10000 - 11644473600000LL;
    if (ms > 946684800000LL) at = ms;
  }
  PropVariantClear(&value);
  return at;
}

// EXIF orientation, 1..8.
int Orientation(IWICBitmapFrameDecode* frame) {
  ComPtr<IWICMetadataQueryReader> meta;
  if (FAILED(frame->GetMetadataQueryReader(&meta))) return 1;
  for (const wchar_t* path :
       {L"/app1/ifd/{ushort=274}", L"/ifd/{ushort=274}",
        L"/heifProps/Orientation"}) {
    PROPVARIANT v;
    PropVariantInit(&v);
    if (SUCCEEDED(meta->GetMetadataByName(path, &v))) {
      ULONG n = 0;
      HRESULT hr = PropVariantToUInt32(v, &n);
      PropVariantClear(&v);
      if (SUCCEEDED(hr) && n >= 1 && n <= 8) return static_cast<int>(n);
    }
  }
  return 1;
}

ComPtr<IWICBitmapFrameDecode> Frame(IWICImagingFactory2* wic,
                                    const std::string& source,
                                    std::string* mime) {
  ComPtr<IWICBitmapDecoder> decoder;
  HRESULT hr = wic->CreateDecoderFromFilename(
      PathOf(source).c_str(), nullptr, GENERIC_READ,
      WICDecodeMetadataCacheOnDemand, &decoder);
  ComPtr<IWICBitmapFrameDecode> frame;
  if (SUCCEEDED(hr)) hr = decoder->GetFrame(0, &frame);
  if (FAILED(hr)) {
    throw ReelError{hr == WINCODEC_ERR_COMPONENTNOTFOUND ? "no_codec"
                                                         : "source_unreadable",
                    "cannot open picture " + source + " " + Hex(hr)};
  }
  if (mime) {
    GUID format{};
    decoder->GetContainerFormat(&format);
    *mime = format == GUID_ContainerFormatJpeg   ? "image/jpeg"
            : format == GUID_ContainerFormatPng  ? "image/png"
            : format == GUID_ContainerFormatWebp ? "image/webp"
            : format == GUID_ContainerFormatHeif ? "image/heic"
            : format == GUID_ContainerFormatGif  ? "image/gif"
            : format == GUID_ContainerFormatBmp  ? "image/bmp"
                                                 : "image/*";
  }
  return frame;
}

Picture CopyOut(IWICBitmapSource* from, bool premultiplied) {
  UINT w = 0, h = 0;
  Check(from->GetSize(&w, &h), "picture size", "source_unreadable");
  Picture p;
  p.width = static_cast<int>(w);
  p.height = static_cast<int>(h);
  p.premultiplied = premultiplied;
  p.bgra.resize(static_cast<size_t>(w) * h * 4);
  Check(from->CopyPixels(nullptr, w * 4, static_cast<UINT>(p.bgra.size()),
                         p.bgra.data()),
        "picture pixels", "source_unreadable");
  return p;
}

ComPtr<IWICBitmap> Wrap(IWICImagingFactory2* wic, const Picture& p) {
  ComPtr<IWICBitmap> bitmap;
  Check(wic->CreateBitmapFromMemory(
            p.width, p.height,
            p.premultiplied ? GUID_WICPixelFormat32bppPBGRA
                            : GUID_WICPixelFormat32bppBGRA,
            p.width * 4, static_cast<UINT>(p.bgra.size()),
            const_cast<BYTE*>(p.bgra.data()), &bitmap),
        "picture");
  return bitmap;
}

}  // namespace

Probe ProbeFile(const std::string& source) {
  Probe p;
  ComPtr<IMFSourceReader> reader;
  try {
    reader = OpenReader(source, nullptr);
  } catch (const ReelError&) {
  }
  if (!reader) {
    ComPtr<IWICImagingFactory2> wic = Wic();
    auto frame = Frame(wic.Get(), source, &p.codec);
    UINT w = 0, h = 0;
    Check(frame->GetSize(&w, &h), "picture size", "source_unreadable");
    int turn = Orientation(frame.Get());
    p.kind = "image";
    p.rotation = turn == 3 || turn == 4   ? 180
                 : turn == 5 || turn == 6 ? 90
                 : turn >= 7              ? 270
                                          : 0;
    p.width = static_cast<int>(turn >= 5 ? h : w);
    p.height = static_cast<int>(turn >= 5 ? w : h);
    p.taken_at_ms = TakenAt(PathOf(source), PKEY_Photo_DateTaken);
    return p;
  }
  PROPVARIANT length;
  PropVariantInit(&length);
  if (SUCCEEDED(reader->GetPresentationAttribute(
          static_cast<DWORD>(MF_SOURCE_READER_MEDIASOURCE), MF_PD_DURATION,
          &length))) {
    p.duration_ms = static_cast<int64_t>(length.uhVal.QuadPart / 10000);
  }
  PropVariantClear(&length);
  ComPtr<IMFMediaType> video, audio;
  reader->GetNativeMediaType(
      static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), 0, &video);
  reader->GetNativeMediaType(
      static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM), 0, &audio);
  p.has_audio = audio != nullptr;
  if (!video) {
    if (!audio) {
      throw ReelError{"source_unreadable", "no tracks in " + source};
    }
    p.kind = "audio";
    p.codec = "audio/*";
    return p;
  }
  GUID sub{};
  video->GetGUID(MF_MT_SUBTYPE, &sub);
  p.codec = CodecName(sub);
  UINT32 w = 0, h = 0, a = 0, b = 0;
  MFGetAttributeSize(video.Get(), MF_MT_FRAME_SIZE, &w, &h);
  MFVideoArea area{};
  if (SUCCEEDED(video->GetBlob(MF_MT_MINIMUM_DISPLAY_APERTURE,
                               reinterpret_cast<UINT8*>(&area), sizeof(area),
                               nullptr)) &&
      area.Area.cx > 0 && area.Area.cy > 0) {
    // 1080 rows are coded as 1088; what is seen counts.
    w = std::min(w, static_cast<UINT32>(area.Area.cx));
    h = std::min(h, static_cast<UINT32>(area.Area.cy));
  }
  if (SUCCEEDED(MFGetAttributeRatio(video.Get(), MF_MT_PIXEL_ASPECT_RATIO, &a,
                                    &b)) &&
      a > 0 && b > 0 && a != b) {
    w = static_cast<UINT32>(std::lround(static_cast<double>(w) * a / b));
  }
  if (SUCCEEDED(
          MFGetAttributeRatio(video.Get(), MF_MT_FRAME_RATE, &a, &b)) &&
      b > 0) {
    p.fps = static_cast<double>(a) / b;
  }
  // With the clock, whatever its documentation says: a file written with 90
  // has the MP4 matrix players turn clockwise (reel_checks.cpp).
  UINT32 turn = MFGetAttributeUINT32(video.Get(), MF_MT_VIDEO_ROTATION, 0);
  p.rotation = static_cast<int>(turn % 360);
  p.width = static_cast<int>(p.rotation % 180 ? h : w);
  p.height = static_cast<int>(p.rotation % 180 ? w : h);
  p.taken_at_ms = TakenAt(PathOf(source), PKEY_Media_DateEncoded);
  return p;
}

Picture LoadPicture(const std::string& source, bool premultiplied,
                    int max_side) {
  ComPtr<IWICImagingFactory2> wic = Wic();
  auto frame = Frame(wic.Get(), source, nullptr);
  ComPtr<IWICBitmapSource> now = frame;
  const WICPixelFormatGUID want = premultiplied ? GUID_WICPixelFormat32bppPBGRA
                                                : GUID_WICPixelFormat32bppBGRA;

  // A phone's wide colours become the ones every screen shows.
  UINT count = 0;
  ComPtr<IWICColorContext> own, srgb;
  if (SUCCEEDED(wic->CreateColorContext(&own)) &&
      SUCCEEDED(frame->GetColorContexts(1, own.GetAddressOf(), &count)) &&
      count > 0 && SUCCEEDED(wic->CreateColorContext(&srgb)) &&
      SUCCEEDED(srgb->InitializeFromExifColorSpace(1))) {
    WICColorContextType type = WICColorContextUninitialized;
    own->GetType(&type);
    UINT space = 0;
    bool plain = type == WICColorContextExifColorSpace &&
                 SUCCEEDED(own->GetExifColorSpace(&space)) && space != 2;
    ComPtr<IWICColorTransform> turn;
    if (type != WICColorContextUninitialized && !plain &&
        SUCCEEDED(wic->CreateColorTransformer(&turn)) &&
        SUCCEEDED(turn->Initialize(now.Get(), own.Get(), srgb.Get(),
                                   GUID_WICPixelFormat32bppBGRA))) {
      now = turn;
    }
  }
  ComPtr<IWICFormatConverter> convert;
  Check(wic->CreateFormatConverter(&convert), "converter");
  Check(convert->Initialize(now.Get(), want, WICBitmapDitherTypeNone, nullptr,
                            0, WICBitmapPaletteTypeCustom),
        "picture format", "source_unreadable");
  now = convert;

  UINT w = 0, h = 0;
  now->GetSize(&w, &h);
  double k = max_side > 0 ? std::min(1., static_cast<double>(max_side) /
                                             std::max(w, h))
                          : 1.;
  if (k < 1) {
    ComPtr<IWICBitmapScaler> scaler;
    Check(wic->CreateBitmapScaler(&scaler), "scaler");
    Check(scaler->Initialize(now.Get(),
                             std::max(1u, static_cast<UINT>(std::lround(w * k))),
                             std::max(1u, static_cast<UINT>(std::lround(h * k))),
                             WICBitmapInterpolationModeHighQualityCubic),
          "scale", "source_unreadable");
    now = scaler;
  }
  int turn = Orientation(frame.Get());
  if (turn > 1) {
    static constexpr int kTurns[9] = {
        0,
        WICBitmapTransformRotate0,
        WICBitmapTransformFlipHorizontal,
        WICBitmapTransformRotate180,
        WICBitmapTransformFlipVertical,
        WICBitmapTransformRotate90 | WICBitmapTransformFlipHorizontal,
        WICBitmapTransformRotate90,
        WICBitmapTransformRotate270 | WICBitmapTransformFlipHorizontal,
        WICBitmapTransformRotate270};
    // Turning reads pixels in any order: they are decoded first.
    ComPtr<IWICBitmap> whole;
    Check(wic->CreateBitmapFromSource(now.Get(), WICBitmapCacheOnLoad, &whole),
          "picture", "source_unreadable");
    ComPtr<IWICBitmapFlipRotator> rotator;
    Check(wic->CreateBitmapFlipRotator(&rotator), "turn");
    Check(rotator->Initialize(
              whole.Get(), static_cast<WICBitmapTransformOptions>(kTurns[turn])),
          "turn");
    return CopyOut(rotator.Get(), premultiplied);
  }
  return CopyOut(now.Get(), premultiplied);
}

Picture Shrunk(const Picture& p, int max_side) {
  int longest = std::max(p.width, p.height);
  if (max_side <= 0 || longest <= max_side) return p;
  ComPtr<IWICImagingFactory2> wic = Wic();
  auto bitmap = Wrap(wic.Get(), p);
  double k = static_cast<double>(max_side) / longest;
  ComPtr<IWICBitmapScaler> scaler;
  Check(wic->CreateBitmapScaler(&scaler), "scaler");
  Check(scaler->Initialize(
            bitmap.Get(),
            std::max(1u, static_cast<UINT>(std::lround(p.width * k))),
            std::max(1u, static_cast<UINT>(std::lround(p.height * k))),
            WICBitmapInterpolationModeHighQualityCubic),
        "scale");
  return CopyOut(scaler.Get(), p.premultiplied);
}

namespace {
void Encode(IWICImagingFactory2* wic, IWICStream* to, REFGUID container,
            const Picture& p, float quality) {
  ComPtr<IWICBitmapEncoder> encoder;
  Check(wic->CreateEncoder(container, nullptr, &encoder), "encoder");
  Check(encoder->Initialize(to, WICBitmapEncoderNoCache), "encoder");
  ComPtr<IWICBitmapFrameEncode> frame;
  ComPtr<IPropertyBag2> options;
  Check(encoder->CreateNewFrame(&frame, &options), "encoder");
  bool jpeg = container == GUID_ContainerFormatJpeg;
  if (jpeg) {
    PROPBAG2 name{};
    name.pstrName = const_cast<LPOLESTR>(L"ImageQuality");
    VARIANT value;
    VariantInit(&value);
    value.vt = VT_R4;
    value.fltVal = quality;
    options->Write(1, &name, &value);
  }
  Check(frame->Initialize(options.Get()), "encoder");
  Check(frame->SetSize(p.width, p.height), "encoder");
  WICPixelFormatGUID format =
      jpeg ? GUID_WICPixelFormat24bppBGR : GUID_WICPixelFormat32bppBGRA;
  Check(frame->SetPixelFormat(&format), "encoder");
  auto bitmap = Wrap(wic, p);
  Check(frame->WriteSource(bitmap.Get(), nullptr), "encoder");
  Check(frame->Commit(), "encoder");
  Check(encoder->Commit(), "encoder");
}
}  // namespace

std::vector<uint8_t> Jpeg(const Picture& p, float quality) {
  ComPtr<IWICImagingFactory2> wic = Wic();
  ComPtr<IStream> memory;
  Check(CreateStreamOnHGlobal(nullptr, TRUE, &memory), "stream");
  ComPtr<IWICStream> stream;
  Check(wic->CreateStream(&stream), "stream");
  Check(stream->InitializeFromIStream(memory.Get()), "stream");
  Encode(wic.Get(), stream.Get(), GUID_ContainerFormatJpeg, p, quality);
  STATSTG stat{};
  Check(memory->Stat(&stat, STATFLAG_NONAME), "stream");
  std::vector<uint8_t> out(static_cast<size_t>(stat.cbSize.QuadPart));
  LARGE_INTEGER zero{};
  memory->Seek(zero, STREAM_SEEK_SET, nullptr);
  ULONG got = 0;
  Check(memory->Read(out.data(), static_cast<ULONG>(out.size()), &got),
        "stream");
  out.resize(got);
  return out;
}

void SavePng(const Picture& p, const std::wstring& path) {
  ComPtr<IWICImagingFactory2> wic = Wic();
  ComPtr<IWICStream> stream;
  Check(wic->CreateStream(&stream), "stream");
  Check(stream->InitializeFromFilename(path.c_str(), GENERIC_WRITE), "stream");
  Encode(wic.Get(), stream.Get(), GUID_ContainerFormatPng, p, 1);
}

}  // namespace reel
