// Errors, words and paths for reel_media and reel_player, which come from
// Handy Reel's Windows plugin (packages/handy_reel_native/windows in
// Handy-Suite) and are kept the same as there.
#ifndef MIYORI_REEL_PLAN_H_
#define MIYORI_REEL_PLAN_H_

#include <string>

namespace reel {

struct ReelError {
  std::string code;
  std::string message;
  bool retry_lower = false;
};

std::wstring Wide(const std::string& utf8);
std::string Utf8(const std::wstring& wide);
// A file URI or a plain path, as a path Windows opens.
std::wstring PathOf(const std::string& source);

}  // namespace reel

#endif  // MIYORI_REEL_PLAN_H_
