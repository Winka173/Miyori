#include "reel_player.h"

#include <d3d11_4.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfmediaengine.h>
#include <wrl/client.h>
#include <wrl/implements.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>

#include "reel_media.h"
#include "reel_plan.h"

namespace reel {

using Microsoft::WRL::ComPtr;
using Clock = std::chrono::steady_clock;

namespace {
// Longer than any preview is wide: the file keeps the clip's own size.
constexpr int kMostSide = 1920;

int64_t NowMs() {
  return std::chrono::duration_cast<std::chrono::milliseconds>(
             Clock::now().time_since_epoch())
      .count();
}

// Hears the engine on a thread of Media Foundation's.
class Ear : public Microsoft::WRL::RuntimeClass<
                Microsoft::WRL::RuntimeClassFlags<Microsoft::WRL::ClassicCom>,
                IMFMediaEngineNotify> {
 public:
  explicit Ear(std::function<void(DWORD, DWORD_PTR, DWORD)> hear)
      : hear_(std::move(hear)) {}
  STDMETHODIMP EventNotify(DWORD event, DWORD_PTR p1, DWORD p2) override {
    std::lock_guard<std::mutex> hold(lock_);
    if (hear_) hear_(event, p1, p2);
    return S_OK;
  }
  void Deaf() {
    std::lock_guard<std::mutex> hold(lock_);
    hear_ = nullptr;
  }

 private:
  std::mutex lock_;
  std::function<void(DWORD, DWORD_PTR, DWORD)> hear_;
};
}  // namespace

struct Players::Card {
  ComPtr<ID3D11Device> device;
  ComPtr<ID3D11DeviceContext> context;
  ComPtr<IMFDXGIDeviceManager> manager;
  ComPtr<IMFMediaEngineClassFactory> factory;

  void Make(IDXGIAdapter* adapter) {
    if (factory) return;
    constexpr UINT kFlags =
        D3D11_CREATE_DEVICE_BGRA_SUPPORT | D3D11_CREATE_DEVICE_VIDEO_SUPPORT;
    HRESULT hr = D3D11CreateDevice(
        adapter,
        adapter ? D3D_DRIVER_TYPE_UNKNOWN : D3D_DRIVER_TYPE_HARDWARE, nullptr,
        kFlags, nullptr, 0, D3D11_SDK_VERSION, &device, nullptr, &context);
    if (FAILED(hr)) {
      hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr,
                             D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0,
                             D3D11_SDK_VERSION, &device, nullptr, &context);
    }
    Check(hr, "graphics", "unsupported");
    ComPtr<ID3D11Multithread> threads;
    if (SUCCEEDED(context.As(&threads))) threads->SetMultithreadProtected(TRUE);
    UINT token = 0;
    Check(MFCreateDXGIDeviceManager(&token, &manager), "graphics");
    Check(manager->ResetDevice(device.Get(), token), "graphics");
    Check(CoCreateInstance(CLSID_MFMediaEngineClassFactory, nullptr,
                           CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory)),
          "player", "no_codec");
  }
};

class Players::Player : public std::enable_shared_from_this<Players::Player> {
 public:
  explicit Player(Players& all) : all_(all) {
    texture_ = std::make_unique<flutter::TextureVariant>(
        flutter::GpuSurfaceTexture(
            kFlutterDesktopGpuSurfaceTypeDxgiSharedHandle,
            [this](size_t, size_t) { return Surface(); }));
    id = all.textures_->RegisterTexture(texture_.get());
  }

  int64_t id = 0;

  void Open(const std::string& source) {
    Card& card = *all_.card_;
    ComPtr<IMFAttributes> how;
    Check(MFCreateAttributes(&how, 3), "attributes");
    std::weak_ptr<Player> me = weak_from_this();
    Players* all = &all_;
    ear_ = Microsoft::WRL::Make<Ear>([all, me](DWORD event, DWORD_PTR p1,
                                               DWORD p2) {
      all->Post([me, event, p1, p2] {
        if (auto player = me.lock()) player->Heard(event, p1, p2);
      });
    });
    how->SetUnknown(MF_MEDIA_ENGINE_CALLBACK, ear_.Get());
    how->SetUnknown(MF_MEDIA_ENGINE_DXGI_MANAGER, card.manager.Get());
    how->SetUINT32(MF_MEDIA_ENGINE_VIDEO_OUTPUT_FORMAT,
                   DXGI_FORMAT_B8G8R8A8_UNORM);
    ComPtr<IMFMediaEngine> engine;
    Check(card.factory->CreateInstance(0, how.Get(), &engine), "player");
    Check(engine.As(&engine_), "player");
    engine_->SetAutoPlay(FALSE);
    engine_->SetPreload(MF_MEDIA_ENGINE_PRELOAD_AUTOMATIC);
    // Read as bytes, so no letter of the name is taken for part of an address.
    // It loads by itself: Load() would look for the made-up name.
    std::wstring path = PathOf(source);
    ComPtr<IMFByteStream> bytes;
    Check(MFCreateFile(MF_ACCESSMODE_READ, MF_OPENMODE_FAIL_IF_NOT_EXIST,
                       MF_FILEFLAGS_NONE, path.c_str(), &bytes),
          "open", "source_unreadable");
    size_t dot = path.find_last_of(L'.');
    std::wstring name =
        L"clip" + (dot == std::wstring::npos ? L"" : path.substr(dot));
    BSTR url = SysAllocString(name.c_str());
    HRESULT hr = engine_->SetSourceFromByteStream(bytes.Get(), url);
    SysFreeString(url);
    Check(hr, "open", "source_unreadable");
  }

  void Close() {
    if (ear_) ear_->Deaf();
    if (engine_) engine_->Shutdown();
    engine_.Reset();
    // Flutter may be drawing it: it goes when Flutter says so.
    auto keep = shared_from_this();
    all_.textures_->UnregisterTexture(id, [keep] {});
  }

  void Play() {
    wants_play_ = true;
    if (engine_) engine_->Play();
    Stir();
  }
  void Pause() {
    wants_play_ = false;
    if (engine_) engine_->Pause();
    Stir();
  }
  void Loop(bool on) {
    if (engine_) engine_->SetLoop(on);
  }
  void Volume(double v) {
    if (engine_) engine_->SetVolume(std::clamp(v, 0., 1.));
  }
  void Speed(double v) {
    if (!engine_) return;
    // Kept for the next start too: opening sets it back to the default.
    engine_->SetDefaultPlaybackRate(v);
    engine_->SetPlaybackRate(v);
  }
  void Seek(int64_t ms) {
    asked_ = std::max<int64_t>(0, ms);
    place_ = asked_;
    place_at_ = NowMs();
    // One at a time: the newest of those asked meanwhile comes next.
    if (ready_ && !seeking_) SeekNow();
    Stir();
  }

  int64_t PositionMs() const {
    // Between two looks the clock goes on by itself.
    int64_t at = place_;
    if (running_ && !seeking_) {
      at += static_cast<int64_t>(static_cast<double>(std::min<int64_t>(
                                     NowMs() - place_at_, 250)) *
                                 rate_);
    }
    return at;
  }

  // Looks for a new frame; true while more may come soon.
  bool Tick() {
    if (!engine_ || !ready_) return false;
    if (!seeking_) {
      place_ = static_cast<int64_t>(engine_->GetCurrentTime() * 1000);
      place_at_ = NowMs();
      rate_ = engine_->GetPlaybackRate();
    }
    if (width_ > 0) {
      LONGLONG time = 0;
      if (engine_->OnVideoStreamTick(&time) == S_OK) Show();
    }
    return running_ || seeking_ || NowMs() < stirred_until_;
  }

 private:
  void Stir() { stirred_until_ = NowMs() + 1000; }

  void SeekNow() {
    double to = static_cast<double>(asked_) / 1000;
    asked_ = -1;
    seeking_ = true;
    seeking_since_ = NowMs();
    if (FAILED(engine_->SetCurrentTimeEx(to, MF_MEDIA_ENGINE_SEEK_MODE_NORMAL))) {
      seeking_ = false;
    }
  }

  void Heard(DWORD event, DWORD_PTR p1, DWORD p2) {
    if (!engine_) return;
    PlayerEvent say;
    say.player = id;
    switch (event) {
      case MF_MEDIA_ENGINE_EVENT_LOADEDMETADATA: {
        DWORD w = 0, h = 0;
        if (engine_->HasVideo()) engine_->GetNativeVideoSize(&w, &h);
        double k = std::min(
            1., static_cast<double>(kMostSide) / std::max<DWORD>({w, h, 1}));
        width_ = static_cast<int>(std::lround(w * k));
        height_ = static_cast<int>(std::lround(h * k));
        double length = engine_->GetDuration();
        say.name = "ready";
        say.width = static_cast<int>(w);
        say.height = static_cast<int>(h);
        say.duration_ms = std::isfinite(length)
                              ? static_cast<int64_t>(std::llround(length * 1000))
                              : 0;
        ready_ = true;
        Stir();
        all_.say_(say);
        if (asked_ >= 0 && !seeking_) SeekNow();
        return;
      }
      case MF_MEDIA_ENGINE_EVENT_ERROR:
        say.name = "failed";
        say.message = std::to_string(p1) + " " + Hex(static_cast<HRESULT>(p2));
        all_.say_(say);
        return;
      case MF_MEDIA_ENGINE_EVENT_SEEKED:
        seeking_ = false;
        Stir();
        if (asked_ >= 0) SeekNow();
        return;
      case MF_MEDIA_ENGINE_EVENT_PLAYING:
        running_ = true;
        if (!wants_play_) return;
        say.name = "playing";
        all_.say_(say);
        return;
      case MF_MEDIA_ENGINE_EVENT_PAUSE:
        running_ = false;
        Stir();
        say.name = "paused";
        all_.say_(say);
        return;
      case MF_MEDIA_ENGINE_EVENT_ENDED:
        running_ = false;
        Stir();
        say.name = "ended";
        all_.say_(say);
        return;
      default:
        return;
    }
  }

  void Show() {
    Card& card = *all_.card_;
    Page& page = pages_[next_];
    if (!page.texture) {
      D3D11_TEXTURE2D_DESC d{};
      d.Width = width_;
      d.Height = height_;
      d.MipLevels = d.ArraySize = 1;
      d.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
      d.SampleDesc.Count = 1;
      d.BindFlags = D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE;
      d.MiscFlags = D3D11_RESOURCE_MISC_SHARED;
      ComPtr<IDXGIResource> shared;
      if (FAILED(card.device->CreateTexture2D(&d, nullptr, &page.texture)) ||
          FAILED(page.texture.As(&shared)) ||
          FAILED(shared->GetSharedHandle(&page.handle))) {
        page = {};
        return;
      }
      D3D11_QUERY_DESC q{D3D11_QUERY_EVENT, 0};
      card.device->CreateQuery(&q, &page.done);
    }
    MFVideoNormalizedRect whole{0, 0, 1, 1};
    RECT to{0, 0, width_, height_};
    MFARGB black{0, 0, 0, 255};
    if (FAILED(engine_->TransferVideoFrame(page.texture.Get(), &whole, &to,
                                           &black))) {
      return;
    }
    // Flutter reads it on a device of its own: only once it is whole.
    card.context->End(page.done.Get());
    card.context->Flush();
    auto patience = Clock::now() + std::chrono::milliseconds(30);
    while (card.context->GetData(page.done.Get(), nullptr, 0, 0) == S_FALSE &&
           Clock::now() < patience) {
      std::this_thread::yield();
    }
    {
      std::lock_guard<std::mutex> hold(shown_lock_);
      shown_ = next_;
    }
    next_ = (next_ + 1) % kPages;
    all_.textures_->MarkTextureFrameAvailable(id);
  }

  // On Flutter's drawing thread.
  const FlutterDesktopGpuSurfaceDescriptor* Surface() {
    std::lock_guard<std::mutex> hold(shown_lock_);
    if (shown_ < 0) return nullptr;
    surface_ = {};
    surface_.struct_size = sizeof(surface_);
    surface_.handle = pages_[shown_].handle;
    surface_.width = surface_.visible_width = width_;
    surface_.height = surface_.visible_height = height_;
    surface_.format = kFlutterDesktopPixelFormatBGRA8888;
    return &surface_;
  }

  struct Page {
    ComPtr<ID3D11Texture2D> texture;
    ComPtr<ID3D11Query> done;
    HANDLE handle = nullptr;
  };
  static constexpr int kPages = 3;

  Players& all_;
  std::unique_ptr<flutter::TextureVariant> texture_;
  ComPtr<Ear> ear_;
  ComPtr<IMFMediaEngineEx> engine_;
  Page pages_[kPages];
  int next_ = 0, shown_ = -1;
  int width_ = 0, height_ = 0;
  std::mutex shown_lock_;
  FlutterDesktopGpuSurfaceDescriptor surface_{};
  bool ready_ = false, wants_play_ = false;
  int64_t asked_ = -1, stirred_until_ = 0, seeking_since_ = 0;
  std::atomic<bool> running_{false}, seeking_{false};
  std::atomic<int64_t> place_{0}, place_at_{0};
  std::atomic<double> rate_{1};
};

Players::Players(flutter::TextureRegistrar* textures, IDXGIAdapter* adapter,
                 Say say)
    : textures_(textures),
      say_(std::move(say)),
      card_(std::make_unique<Card>()) {
  ComPtr<IDXGIAdapter> same = adapter;
  thread_ = std::thread([this, same] {
    std::unique_ptr<MediaThread> media;
    std::string why;
    try {
      media = std::make_unique<MediaThread>();
      card_->Make(same.Get());
    } catch (const ReelError& e) {
      why = e.message;
    }
    if (why.empty()) {
      Run();
    } else {
      // Every player says it cannot; the app shows the clips' pictures.
      std::unique_lock<std::mutex> hold(lock_);
      while (!over_) {
        wake_.wait(hold, [this] { return over_ || !work_.empty(); });
        auto work = std::move(work_);
        work_.clear();
        hold.unlock();
        for (auto& w : work) w();
        hold.lock();
      }
    }
    for (auto& [id, player] : players_) player->Close();
    players_.clear();
    card_ = std::make_unique<Card>();
  });
}

Players::~Players() {
  {
    std::lock_guard<std::mutex> hold(lock_);
    over_ = true;
  }
  wake_.notify_all();
  thread_.join();
}

void Players::Post(std::function<void()> work) {
  {
    std::lock_guard<std::mutex> hold(lock_);
    work_.push_back(std::move(work));
  }
  wake_.notify_all();
}

void Players::Run() {
  timeBeginPeriod(1);
  bool busy = false;
  while (true) {
    std::deque<std::function<void()>> work;
    {
      std::unique_lock<std::mutex> hold(lock_);
      auto until = std::chrono::milliseconds(busy ? 6 : 500);
      wake_.wait_for(hold, until, [this] { return over_ || !work_.empty(); });
      if (over_) break;
      work.swap(work_);
    }
    for (auto& w : work) w();
    busy = false;
    for (auto& [id, player] : players_) busy = player->Tick() || busy;
  }
  timeEndPeriod(1);
}

int64_t Players::Open(const std::string& source) {
  auto player = std::make_shared<Player>(*this);
  {
    std::lock_guard<std::mutex> hold(places_lock_);
    places_[player->id] = player;
  }
  Post([this, player, source] {
    players_[player->id] = player;
    try {
      if (!card_->factory) throw ReelError{"no_codec", "no player"};
      player->Open(source);
    } catch (const ReelError& e) {
      PlayerEvent say;
      say.player = player->id;
      say.name = "failed";
      say.message = e.message;
      say_(say);
    }
  });
  return player->id;
}

void Players::Do(int64_t id, std::function<void(Player&)> what) {
  Post([this, id, what = std::move(what)] {
    auto found = players_.find(id);
    if (found != players_.end()) what(*found->second);
  });
}

void Players::Close(int64_t id) {
  {
    std::lock_guard<std::mutex> hold(places_lock_);
    places_.erase(id);
  }
  Post([this, id] {
    auto found = players_.find(id);
    if (found == players_.end()) return;
    found->second->Close();
    players_.erase(found);
  });
}

void Players::Play(int64_t id) {
  Do(id, [](Player& p) { p.Play(); });
}
void Players::Pause(int64_t id) {
  Do(id, [](Player& p) { p.Pause(); });
}
void Players::Loop(int64_t id, bool on) {
  Do(id, [on](Player& p) { p.Loop(on); });
}
void Players::Volume(int64_t id, double volume) {
  Do(id, [volume](Player& p) { p.Volume(volume); });
}
void Players::Speed(int64_t id, double speed) {
  Do(id, [speed](Player& p) { p.Speed(speed); });
}
void Players::SeekTo(int64_t id, int64_t ms) {
  Do(id, [ms](Player& p) { p.Seek(ms); });
}

int64_t Players::PositionMs(int64_t id) {
  std::lock_guard<std::mutex> hold(places_lock_);
  auto found = places_.find(id);
  return found == places_.end() ? 0 : found->second->PositionMs();
}

}  // namespace reel
