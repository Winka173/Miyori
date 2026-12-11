import Foundation

enum ShareInbox {
  static let group = "group.com.apps.winka.miyori"
  static let package = "app.miyori.package"
  static let mediaExtensions: Set<String> = [
    "jpg", "jpeg", "png", "webp", "gif", "heic", "heif", "mp4", "mov", "m4v", "webm", "3gp"
  ]

  enum Failure: Error {
    case unavailable, unsupported, limitExceeded, empty
  }

  struct Attachment: Codable {
    let file: String
    let kind: String
  }

  struct Manifest: Codable {
    let files: [Attachment]
    let text: String
  }

  private static var manager: FileManager { .default }

  private static func directory() throws -> URL {
    guard let container = manager.containerURL(forSecurityApplicationGroupIdentifier: group) else {
      throw Failure.unavailable
    }
    var folder = container.appendingPathComponent("IncomingShare", isDirectory: true)
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    var flags = URLResourceValues()
    flags.isExcludedFromBackup = true
    try folder.setResourceValues(flags)
    return folder
  }

  static func start() throws -> URL {
    let root = try directory()
    if try batches(in: root).count >= 4 { throw Failure.limitExceeded }
    let staging = root.appendingPathComponent("Preparing-" + UUID().uuidString, isDirectory: true)
    try manager.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [
      .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication
    ])
    return staging
  }

  static func copy(_ source: URL, to staging: URL, fileExtension: String, kind: String) throws -> Attachment {
    let backup = kind == "package"
    guard backup ? fileExtension == "miyori" : mediaExtensions.contains(fileExtension) else {
      throw Failure.unsupported
    }
    let name = UUID().uuidString + "." + fileExtension
    let target = staging.appendingPathComponent(name)
    let input = try FileHandle(forReadingFrom: source)
    defer { try? input.close() }
    guard manager.createFile(atPath: target.path, contents: nil, attributes: [
      .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication
    ]) else { throw Failure.unavailable }
    let output = try FileHandle(forWritingTo: target)
    defer { try? output.close() }
    let limit = (backup ? 513 : 48) * 1024 * 1024
    var count = 0
    while let bytes = try input.read(upToCount: 64 * 1024), !bytes.isEmpty {
      count += bytes.count
      if count > limit { throw Failure.limitExceeded }
      try output.write(contentsOf: bytes)
    }
    if count == 0 { throw Failure.empty }
    return Attachment(file: name, kind: kind)
  }

  static func publish(_ manifest: Manifest, from staging: URL) throws {
    guard !manifest.files.isEmpty || !manifest.text.isEmpty else { throw Failure.empty }
    let root = staging.deletingLastPathComponent()
    if try batches(in: root).count >= 4 { throw Failure.limitExceeded }
    try JSONEncoder().encode(manifest).write(
      to: staging.appendingPathComponent("manifest.json"),
      options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
    )
    let key = String(staging.lastPathComponent.dropFirst("Preparing-".count))
    try manager.moveItem(at: staging, to: root.appendingPathComponent(key, isDirectory: true))
  }

  static func discard(_ staging: URL) {
    try? manager.removeItem(at: staging)
  }

  private static func batches(in root: URL) throws -> [URL] {
    try manager.contentsOfDirectory(
      at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
    ).filter { UUID(uuidString: $0.lastPathComponent) != nil }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
  }

  static func take() throws -> [String: Any]? {
    let root = try directory()
    for folder in try batches(in: root) {
      let bytes = try Data(contentsOf: folder.appendingPathComponent("manifest.json"))
      guard let manifest = try? JSONDecoder().decode(Manifest.self, from: bytes) else {
        try manager.removeItem(at: folder)
        continue
      }
      let files = manifest.files.compactMap { item -> [String: String]? in
        let name = item.file as NSString
        let allowed = item.kind == "package"
          ? name.pathExtension == "miyori" : mediaExtensions.contains(name.pathExtension)
        guard allowed, UUID(uuidString: name.deletingPathExtension) != nil else { return nil }
        let source = folder.appendingPathComponent(item.file)
        guard manager.fileExists(atPath: source.path) else { return nil }
        return ["path": source.path, "kind": item.kind]
      }
      if files.count == manifest.files.count {
        return ["batch": folder.lastPathComponent, "files": files, "text": manifest.text]
      }
      try manager.removeItem(at: folder)
    }
    return nil
  }

  static func finish(_ id: String) throws {
    guard UUID(uuidString: id) != nil else { throw Failure.unsupported }
    let folder = try directory().appendingPathComponent(id, isDirectory: true)
    if manager.fileExists(atPath: folder.path) { try manager.removeItem(at: folder) }
  }

  static func clear() throws {
    let root = try directory()
    try manager.removeItem(at: root)
  }
}
