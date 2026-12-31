// The clips and songs of the preview: each one an IMFMediaEngine whose
// frames Flutter shows as a texture. All of them live on one thread.
#ifndef HANDY_REEL_PLAYER_H_
#define HANDY_REEL_PLAYER_H_

#include <dxgi.h>
#include <flutter/texture_registrar.h>

#include <condition_variable>
#include <deque>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <thread>

namespace reel {

struct PlayerEvent {
  int64_t player = 0;
  // ready, failed, ended, playing, paused.
  std::string name, message;
  int width = 0, height = 0;
  int64_t duration_ms = 0;
};

class Players {
 public:
  using Say = std::function<void(PlayerEvent)>;
  // [say] is called on the players' own thread.
  Players(flutter::TextureRegistrar* textures, IDXGIAdapter* adapter, Say say);
  ~Players();
  Players(const Players&) = delete;
  Players& operator=(const Players&) = delete;

  // Opens a file; what comes back names the player and its texture.
  int64_t Open(const std::string& source);
  void Close(int64_t id);
  void Play(int64_t id);
  void Pause(int64_t id);
  void Loop(int64_t id, bool on);
  void Volume(int64_t id, double volume);
  void Speed(int64_t id, double speed);
  void SeekTo(int64_t id, int64_t ms);
  int64_t PositionMs(int64_t id);

 private:
  class Player;
  struct Card;
  void Do(int64_t id, std::function<void(Player&)> what);
  void Post(std::function<void()> work);
  void Run();

  flutter::TextureRegistrar* textures_;
  Say say_;
  std::unique_ptr<Card> card_;
  std::mutex lock_;
  std::condition_variable wake_;
  std::deque<std::function<void()>> work_;
  bool over_ = false;
  // Only on the players' thread, but for the shared places read by anyone.
  std::map<int64_t, std::shared_ptr<Player>> players_;
  std::mutex places_lock_;
  std::map<int64_t, std::shared_ptr<Player>> places_;
  std::thread thread_;
};

}  // namespace reel

#endif  // HANDY_REEL_PLAYER_H_
