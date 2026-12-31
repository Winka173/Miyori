#include "store.h"

#include <shobjidl_core.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Services.Store.h>

namespace miyori {

using flutter::EncodableMap;
using flutter::EncodableValue;
using Reply = std::shared_ptr<flutter::MethodResult<EncodableValue>>;
using namespace winrt::Windows::Services::Store;

namespace {

EncodableValue State(const char* status, bool owned,
                     const std::string& price = "",
                     const std::string& title = "") {
  return EncodableValue(EncodableMap{
      {EncodableValue("status"), EncodableValue(status)},
      {EncodableValue("owned"), EncodableValue(owned)},
      {EncodableValue("price"), EncodableValue(price)},
      {EncodableValue("title"), EncodableValue(title)},
  });
}

// Windows keeps the licence on the PC, so this is right offline too. An
// add-on's SkuStoreId is "<Store ID>/<SKU>".
bool Owns(StoreAppLicense const& license, const std::string& product) {
  if (!license) return false;
  for (auto const& entry : license.AddOnLicenses()) {
    auto addon = entry.Value();
    if (addon.IsActive() &&
        winrt::to_string(addon.SkuStoreId()).rfind(product + "/", 0) == 0) {
      return true;
    }
  }
  return false;
}

winrt::fire_and_forget Ask(HWND window, std::string method,
                           std::string product, Reply reply) {
  bool owned = false;
  try {
    auto store = StoreContext::GetDefault();
    winrt::check_hresult(store.as<IInitializeWithWindow>()->Initialize(window));
    owned = Owns(co_await store.GetAppLicenseAsync(), product);
    auto kinds = winrt::single_threaded_vector<winrt::hstring>({L"Durable"});
    auto query = co_await store.GetAssociatedStoreProductsAsync(kinds);
    StoreProduct found{nullptr};
    if (SUCCEEDED(query.ExtendedError())) {
      for (auto const& entry : query.Products()) {
        if (winrt::to_string(entry.Value().StoreId()) == product) {
          found = entry.Value();
        }
      }
    }
    if (!found) {
      reply->Success(State(owned ? "owned" : "unavailable", owned));
      co_return;
    }
    if (method == "buy" && !owned) {
      auto bought =
          co_await store.RequestPurchaseAsync(winrt::to_hstring(product));
      if (bought.Status() == StorePurchaseStatus::NotPurchased) {
        reply->Success(State("canceled", false));
        co_return;
      }
      if (bought.Status() != StorePurchaseStatus::Succeeded &&
          bought.Status() != StorePurchaseStatus::AlreadyPurchased) {
        reply->Success(State("error", false));
        co_return;
      }
      owned = Owns(co_await store.GetAppLicenseAsync(), product);
    }
    reply->Success(State(owned ? "owned" : "ready", owned,
                         winrt::to_string(found.Price().FormattedPrice()),
                         winrt::to_string(found.Title())));
  } catch (...) {
    // Not installed from the Store, or no connection.
    reply->Success(State(owned ? "owned" : "unavailable", owned));
  }
}

winrt::fire_and_forget Key(HWND window, std::string ticket, std::string account,
                           Reply reply) {
  try {
    auto store = StoreContext::GetDefault();
    winrt::check_hresult(store.as<IInitializeWithWindow>()->Initialize(window));
    auto key = co_await store.GetCustomerCollectionsIdAsync(
        winrt::to_hstring(ticket), winrt::to_hstring(account));
    reply->Success(EncodableValue(winrt::to_string(key)));
  } catch (...) {
    reply->Success();
  }
}

winrt::fire_and_forget Review(HWND window, Reply reply) {
  std::string answer = "unavailable";
  try {
    auto store = StoreContext::GetDefault();
    winrt::check_hresult(store.as<IInitializeWithWindow>()->Initialize(window));
    // A copy that did not come from the Store has no page to rate.
    auto license = co_await store.GetAppLicenseAsync();
    if (license && license.IsActive()) {
      auto rated = co_await store.RequestRateAndReviewAppAsync();
      switch (rated.Status()) {
        case StoreRateAndReviewStatus::Succeeded:
          answer = "done";
          break;
        case StoreRateAndReviewStatus::CanceledByUser:
          answer = "canceled";
          break;
        case StoreRateAndReviewStatus::NetworkError:
          answer = "offline";
          break;
        default:
          break;
      }
    }
  } catch (...) {
    answer = "unavailable";
  }
  reply->Success(EncodableValue(answer));
}

}  // namespace

void AskReview(HWND window, Reply reply) {
  if (!window) {
    reply->Success(EncodableValue("unavailable"));
    return;
  }
  Review(window, std::move(reply));
}

void MakeKey(HWND window, const std::string& ticket, const std::string& account,
             Reply reply) {
  if (!window || ticket.empty() || account.empty()) {
    reply->Success();
    return;
  }
  Key(window, ticket, account, std::move(reply));
}

void AskStore(HWND window, const std::string& method,
              const std::string& product, Reply reply) {
  constexpr char kLetters[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
  if (!window || product.size() != 12 ||
      product.find_first_not_of(kLetters) != std::string::npos) {
    reply->Success(State("unavailable", false));
    return;
  }
  Ask(window, method, product, std::move(reply));
}

}  // namespace miyori
