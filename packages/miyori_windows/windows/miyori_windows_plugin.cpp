// What Miyori needs from Windows itself. Channels: miyori/media,
// miyori/player, miyori/store, miyori/privacy.
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <shlobj.h>
#include <windows.h>
#include <wrl/client.h>

#include <deque>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>

#include "include/miyori_windows/miyori_windows_plugin_c_api.h"
#include "reel_media.h"
#include "reel_player.h"
#include "store.h"
#include "video_files.h"

namespace {

using flutter::EncodableMap;
using flutter::EncodableValue;
using Result = flutter::MethodResult<EncodableValue>;
using reel::ReelError;

// Runs things on Flutter's own thread, the only one that may answer.
class MainThread {
 public:
  MainThread() {
    WNDCLASSW c{};
    c.lpfnWndProc = Heard;
    c.hInstance = GetModuleHandleW(nullptr);
    c.lpszClassName = L"MiyoriWindowsMain";
    RegisterClassW(&c);
    window_ = CreateWindowExW(0, c.lpszClassName, L"", 0, 0, 0, 0, 0,
                              HWND_MESSAGE, nullptr, c.hInstance, nullptr);
    SetWindowLongPtrW(window_, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(this));
  }
  ~MainThread() { DestroyWindow(window_); }
  MainThread(const MainThread&) = delete;
  MainThread& operator=(const MainThread&) = delete;

  void Post(std::function<void()> work) {
    {
      std::lock_guard<std::mutex> hold(lock_);
      work_.push_back(std::move(work));
    }
    PostMessageW(window_, WM_APP, 0, 0);
  }

 private:
  static LRESULT CALLBACK Heard(HWND window, UINT message, WPARAM w, LPARAM l) {
    if (message == WM_APP) {
      auto* me =
          reinterpret_cast<MainThread*>(GetWindowLongPtrW(window, GWLP_USERDATA));
      std::deque<std::function<void()>> work;
      if (me) {
        std::lock_guard<std::mutex> hold(me->lock_);
        work.swap(me->work_);
      }
      for (auto& f : work) f();
      return 0;
    }
    return DefWindowProcW(window, message, w, l);
  }

  HWND window_;
  std::mutex lock_;
  std::deque<std::function<void()>> work_;
};

const EncodableValue* Arg(const EncodableValue* args, const char* name) {
  const auto* map = args ? std::get_if<EncodableMap>(args) : nullptr;
  if (!map) return nullptr;
  auto found = map->find(EncodableValue(name));
  return found == map->end() || found->second.IsNull() ? nullptr
                                                       : &found->second;
}

std::string Text(const EncodableValue* args, const char* name) {
  const auto* v = Arg(args, name);
  const auto* s = v ? std::get_if<std::string>(v) : nullptr;
  return s ? *s : "";
}

int64_t Whole(const EncodableValue* args, const char* name, int64_t usual) {
  const auto* v = Arg(args, name);
  if (!v) return usual;
  if (std::holds_alternative<int32_t>(*v) || std::holds_alternative<int64_t>(*v)) {
    return v->LongValue();
  }
  return usual;
}

double Real(const EncodableValue* args, const char* name, double usual) {
  const auto* v = Arg(args, name);
  const auto* d = v ? std::get_if<double>(v) : nullptr;
  return d ? *d : static_cast<double>(Whole(args, name, 0));
}

// A photo Flutter cannot read (HEIC), upright and in sRGB, as a JPEG of its
// own size. False when Windows has no reader for it either.
bool PhotoJpeg(const std::string& source, const std::wstring& target) {
  try {
    reel::MediaThread media;
    std::vector<uint8_t> jpeg =
        reel::Jpeg(reel::LoadPicture(source, false), .97f);
    HANDLE file = CreateFileW(target.c_str(), GENERIC_WRITE, 0, nullptr,
                              CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file == INVALID_HANDLE_VALUE) return false;
    DWORD wrote = 0;
    BOOL ok = WriteFile(file, jpeg.data(), static_cast<DWORD>(jpeg.size()),
                        &wrote, nullptr);
    CloseHandle(file);
    return ok && wrote == jpeg.size();
  } catch (const ReelError&) {
    return false;
  }
}

class Plugin : public flutter::Plugin {
 public:
  explicit Plugin(flutter::PluginRegistrarWindows* registrar)
      : main_(std::make_shared<MainThread>()),
        media_(registrar->messenger(), "miyori/media",
               &flutter::StandardMethodCodec::GetInstance()),
        player_channel_(registrar->messenger(), "miyori/player",
                        &flutter::StandardMethodCodec::GetInstance()),
        store_(registrar->messenger(), "miyori/store",
               &flutter::StandardMethodCodec::GetInstance()),
        privacy_(registrar->messenger(), "miyori/privacy",
                 &flutter::StandardMethodCodec::GetInstance()),
        textures_(registrar->texture_registrar()) {
    if (auto* view = registrar->GetView()) {
      view_ = view->GetNativeWindow();
      adapter_ = view->GetGraphicsAdapter();
    }
    media_.SetMethodCallHandler([this](const auto& call, auto result) {
      Media(call, std::move(result));
    });
    player_channel_.SetMethodCallHandler([this](const auto& call, auto result) {
      Player(call, std::move(result));
    });
    store_.SetMethodCallHandler([this](const auto& call, auto result) {
      const std::string& name = call.method_name();
      if (name == "key") {
        miyori::MakeKey(GetAncestor(view_, GA_ROOT),
                        Text(call.arguments(), "ticket"),
                        Text(call.arguments(), "account"),
                        std::shared_ptr<Result>(std::move(result)));
        return;
      }
      if (name == "review") {
        miyori::AskReview(GetAncestor(view_, GA_ROOT),
                          std::shared_ptr<Result>(std::move(result)));
        return;
      }
      if (name != "read" && name != "buy" && name != "restore") {
        result->NotImplemented();
        return;
      }
      miyori::AskStore(GetAncestor(view_, GA_ROOT), name,
                       Text(call.arguments(), "product"),
                       std::shared_ptr<Result>(std::move(result)));
    });
    privacy_.SetMethodCallHandler([this](const auto& call, auto result) {
      const auto* on = std::get_if<bool>(call.arguments());
      if (call.method_name() != "protect" || !on) {
        result->NotImplemented();
        return;
      }
      // Screenshots and screen sharing see the window as if it were not there.
      result->Success(EncodableValue(
          SetWindowDisplayAffinity(GetAncestor(view_, GA_ROOT),
                                   *on ? WDA_EXCLUDEFROMCAPTURE : WDA_NONE) !=
          FALSE));
    });
  }

  ~Plugin() override {
    if (photo_.joinable()) photo_.join();
    players_ = nullptr;
  }

 private:
  void Media(const flutter::MethodCall<EncodableValue>& call,
             std::unique_ptr<Result> result) {
    std::string source = Text(call.arguments(), "source");
    std::wstring target = reel::PathOf(Text(call.arguments(), "target"));
    std::shared_ptr<Result> reply = std::move(result);
    if (call.method_name() == "compressVideo") {
      miyori::CompressVideo(reel::PathOf(source), target, reply);
    } else if (call.method_name() == "videoThumbnail") {
      miyori::VideoThumbnail(reel::PathOf(source), target, reply);
    } else if (call.method_name() == "photoJpeg") {
      if (photo_.joinable()) photo_.join();
      std::weak_ptr<MainThread> main = main_;
      photo_ = std::thread([source, target, reply, main] {
        bool ok = PhotoJpeg(source, target);
        if (auto on = main.lock()) {
          on->Post([reply, ok] { reply->Success(EncodableValue(ok)); });
        }
      });
    } else if (call.method_name() == "picturesFolder") {
      PWSTR path = nullptr;
      HRESULT hr = SHGetKnownFolderPath(FOLDERID_Pictures, KF_FLAG_CREATE,
                                        nullptr, &path);
      if (SUCCEEDED(hr)) {
        reply->Success(EncodableValue(reel::Utf8(path)));
      } else {
        reply->Success();
      }
      CoTaskMemFree(path);
    } else {
      reply->NotImplemented();
    }
  }

  void Player(const flutter::MethodCall<EncodableValue>& call,
              std::unique_ptr<Result> result) {
    const std::string& name = call.method_name();
    const EncodableValue* args = call.arguments();
    if (!players_) {
      std::weak_ptr<MainThread> main = main_;
      players_ = std::make_unique<reel::Players>(
          textures_, adapter_.Get(), [this, main](reel::PlayerEvent e) {
            if (auto on = main.lock()) {
              on->Post([this, e] { Told(e); });
            }
          });
    }
    int64_t id = Whole(args, "id", 0);
    if (name == "open") {
      result->Success(EncodableValue(players_->Open(Text(args, "source"))));
      return;
    }
    if (name == "position") {
      result->Success(EncodableValue(players_->PositionMs(id)));
      return;
    }
    if (name == "close") {
      players_->Close(id);
    } else if (name == "play") {
      players_->Play(id);
    } else if (name == "pause") {
      players_->Pause(id);
    } else if (name == "loop") {
      players_->Loop(id, Whole(args, "on", 0) != 0);
    } else if (name == "volume") {
      players_->Volume(id, Real(args, "value", 1));
    } else if (name == "speed") {
      players_->Speed(id, Real(args, "value", 1));
    } else if (name == "seek") {
      players_->SeekTo(id, Whole(args, "ms", 0));
    } else {
      result->NotImplemented();
      return;
    }
    result->Success();
  }

  void Told(const reel::PlayerEvent& e) {
    player_channel_.InvokeMethod(
        "event",
        std::make_unique<EncodableValue>(EncodableMap{
            {EncodableValue("id"), EncodableValue(e.player)},
            {EncodableValue("name"), EncodableValue(e.name)},
            {EncodableValue("message"), EncodableValue(e.message)},
            {EncodableValue("width"), EncodableValue(e.width)},
            {EncodableValue("height"), EncodableValue(e.height)},
            {EncodableValue("durationMs"), EncodableValue(e.duration_ms)},
        }));
  }

  std::shared_ptr<MainThread> main_;
  flutter::MethodChannel<EncodableValue> media_, player_channel_, store_,
      privacy_;
  flutter::TextureRegistrar* textures_;
  HWND view_ = nullptr;
  Microsoft::WRL::ComPtr<IDXGIAdapter> adapter_;
  std::unique_ptr<reel::Players> players_;
  std::thread photo_;
};

}  // namespace

void MiyoriWindowsPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  auto* windows = flutter::PluginRegistrarManager::GetInstance()
                      ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar);
  windows->AddPlugin(std::make_unique<Plugin>(windows));
}
