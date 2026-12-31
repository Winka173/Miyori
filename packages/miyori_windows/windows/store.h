// Miyori Plus in the Microsoft Store: one Durable add-on.
#ifndef MIYORI_STORE_H_
#define MIYORI_STORE_H_

#include <flutter/encodable_value.h>
#include <flutter/method_result.h>
#include <windows.h>

#include <memory>
#include <string>

namespace miyori {

// [method] is read, buy or restore. Answers a map: status (ready, owned,
// canceled, unavailable, error), owned, price, title.
void AskStore(
    HWND window, const std::string& method, const std::string& product,
    std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> reply);

// A key with which the server can ask Microsoft what this person bought here.
// [ticket] comes from the server; [account] is written into the key.
void MakeKey(
    HWND window, const std::string& ticket, const std::string& account,
    std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> reply);

// The Store's own rating dialog over the app's window (Windows 10 1809 and
// later). Answers "done", "canceled", "offline" or "unavailable".
void AskReview(
    HWND window,
    std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> reply);

}  // namespace miyori

#endif  // MIYORI_STORE_H_
