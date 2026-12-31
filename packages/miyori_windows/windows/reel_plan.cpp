#include "reel_plan.h"

#include <windows.h>

#include <algorithm>

namespace reel {

std::wstring Wide(const std::string& s) {
  if (s.empty()) return {};
  int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                              nullptr, 0);
  std::wstring w(n, 0);
  MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                      w.data(), n);
  return w;
}

std::string Utf8(const std::wstring& w) {
  if (w.empty()) return {};
  int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()),
                              nullptr, 0, nullptr, nullptr);
  std::string s(n, 0);
  WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()),
                      s.data(), n, nullptr, nullptr);
  return s;
}

std::wstring PathOf(const std::string& source) {
  std::string s = source;
  if (s.rfind("file://", 0) == 0) {
    s = s.substr(7);
    std::string out;
    auto hex = [](char c) {
      if (c >= '0' && c <= '9') return c - '0';
      if (c >= 'a' && c <= 'f') return c - 'a' + 10;
      if (c >= 'A' && c <= 'F') return c - 'A' + 10;
      return -1;
    };
    for (size_t i = 0; i < s.size(); i++) {
      if (s[i] == '%' && i + 2 < s.size() && hex(s[i + 1]) >= 0 &&
          hex(s[i + 2]) >= 0) {
        out += static_cast<char>(hex(s[i + 1]) * 16 + hex(s[i + 2]));
        i += 2;
      } else {
        out += s[i];
      }
    }
    // file:///C:/x is a drive, file://server/x a share.
    if (out.size() > 2 && out[0] == '/' && out[2] == ':') {
      s = out.substr(1);
    } else if (!out.empty() && out[0] != '/') {
      s = "//" + out;
    } else {
      s = out;
    }
  }
  std::wstring path = Wide(s);
  std::replace(path.begin(), path.end(), L'/', L'\\');
  return path;
}

}  // namespace reel
