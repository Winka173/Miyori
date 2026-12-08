import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
  private let status = UILabel()
  private let save = UIButton(type: .system)
  private let cancel = UIButton(type: .system)
  private var saved = false
  private let vietnamese = Locale.preferredLanguages.first?.hasPrefix("vi") == true

  private func words(_ english: String, _ vietnamese: String) -> String {
    self.vietnamese ? vietnamese : english
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    let title = UILabel()
    title.text = "Miyori"
    title.font = .preferredFont(forTextStyle: .largeTitle)
    title.adjustsFontForContentSizeCategory = true
    title.accessibilityTraits.insert(.header)
    status.text = words(
      "Save these items to this device. Open Miyori to review them.",
      "Lưu các mục này trên thiết bị. Mở Miyori để xem lại."
    )
    status.font = .preferredFont(forTextStyle: .body)
    status.adjustsFontForContentSizeCategory = true
    status.numberOfLines = 0
    save.configuration = .filled()
    save.setTitle(words("Save to Miyori", "Lưu vào Miyori"), for: .normal)
    save.addTarget(self, action: #selector(saveItems), for: .touchUpInside)
    cancel.setTitle(words("Cancel", "Hủy"), for: .normal)
    cancel.addTarget(self, action: #selector(close), for: .touchUpInside)

    let scroll = UIScrollView()
    scroll.translatesAutoresizingMaskIntoConstraints = false
    let stack = UIStackView(arrangedSubviews: [title, status, save, cancel])
    stack.axis = .vertical
    stack.spacing = 16
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(scroll)
    scroll.addSubview(stack)
    NSLayoutConstraint.activate([
      scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
      scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
      stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 24),
      stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -24),
      stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 28),
      stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
      stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48),
      save.heightAnchor.constraint(greaterThanOrEqualToConstant: 48),
      cancel.heightAnchor.constraint(greaterThanOrEqualToConstant: 48)
    ])
  }

  @objc private func close() {
    if saved {
      extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    } else {
      extensionContext?.cancelRequest(withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
    }
  }

  @objc private func saveItems() {
    if saved { close(); return }
    let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
      .flatMap { $0.attachments ?? [] }
    save.isEnabled = false
    cancel.isEnabled = false
    isModalInPresentation = true
    status.text = words("Saving on this device…", "Đang lưu trên thiết bị…")
    Task {
      do {
        try await Self.enqueue(providers)
        saved = true
        save.setTitle(words("Done", "Xong"), for: .normal)
        cancel.isHidden = true
        status.text = words(
          "Items saved. Open Miyori to review them.",
          "Đã lưu. Mở Miyori để xem lại các mục."
        )
      } catch {
        status.text = words(
          "Couldn’t save these items. Try a smaller selection, or open Miyori to review pending items.",
          "Không thể lưu. Hãy chọn ít mục hơn hoặc mở Miyori để xem các mục đang chờ."
        )
      }
      save.isEnabled = true
      cancel.isEnabled = true
      isModalInPresentation = false
      UIAccessibility.post(notification: .announcement, argument: status.text)
    }
  }

  nonisolated private static func enqueue(_ providers: [NSItemProvider]) async throws {
    guard !providers.isEmpty, providers.count <= 9 else { throw ShareInbox.Failure.limitExceeded }
    let package = providers.contains { $0.hasItemConformingToTypeIdentifier(ShareInbox.package) }
    guard !package || providers.count == 1 else { throw ShareInbox.Failure.unsupported }
    let staging = try ShareInbox.start()
    defer { ShareInbox.discard(staging) }
    var files: [ShareInbox.Attachment] = []
    var text = ""
    for provider in providers {
      let movie = provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
      let image = provider.hasItemConformingToTypeIdentifier(UTType.image.identifier)
      if package || movie || image {
        guard files.count < 8 else { throw ShareInbox.Failure.limitExceeded }
        let generic = movie ? UTType.movie : UTType.image
        let declared = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
          .first { $0.conforms(to: generic) && $0.preferredFilenameExtension != nil }
        let identifier = package ? ShareInbox.package : (declared ?? generic).identifier
        files.append(try await file(provider, identifier: identifier, staging: staging, backup: package))
      } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
        let item = try await item(provider, type: .url)
        guard let url = item as? URL, ["http", "https"].contains(url.scheme?.lowercased()) else {
          throw ShareInbox.Failure.unsupported
        }
        text += (text.isEmpty ? "" : "\n") + url.absoluteString
      } else if provider.hasItemConformingToTypeIdentifier(UTType.text.identifier) {
        let item = try await item(provider, type: .text)
        guard let string = item as? String else { throw ShareInbox.Failure.unsupported }
        text += (text.isEmpty ? "" : "\n") + string
      }
      if text.utf16.count > 8000 { throw ShareInbox.Failure.limitExceeded }
    }
    try ShareInbox.publish(.init(files: files, text: text), from: staging)
  }

  nonisolated private static func item(_ provider: NSItemProvider, type: UTType) async throws -> NSSecureCoding {
    try await withCheckedThrowingContinuation { continuation in
      provider.loadItem(forTypeIdentifier: type.identifier, options: nil) { value, error in
        if let value { continuation.resume(returning: value) }
        else { continuation.resume(throwing: error ?? ShareInbox.Failure.unsupported) }
      }
    }
  }

  nonisolated private static func file(
    _ provider: NSItemProvider, identifier: String, staging: URL, backup: Bool
  ) async throws -> ShareInbox.Attachment {
    try await withCheckedThrowingContinuation { continuation in
      provider.loadFileRepresentation(forTypeIdentifier: identifier) { url, error in
        do {
          guard let url else { throw error ?? ShareInbox.Failure.unsupported }
          let sourceExtension = url.pathExtension.lowercased()
          let suffix = backup ? "miyori" : ShareInbox.mediaExtensions.contains(sourceExtension)
            ? sourceExtension : (UTType(identifier)?.preferredFilenameExtension ?? "")
          let attachment = try ShareInbox.copy(
            url, to: staging, fileExtension: suffix, kind: backup ? "package" : "media"
          )
          continuation.resume(returning: attachment)
        } catch {
          continuation.resume(throwing: error)
        }
      }
    }
  }
}
