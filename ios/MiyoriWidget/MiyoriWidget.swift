import SwiftUI
import UIKit
import WidgetKit

enum Surface: String, CaseIterable {
  case counter, checkin, calendar, ping, memories, goals, tree, avatar

  var title: String {
    (vietnamese ? vietnameseTitle : englishTitle)
  }

  private var englishTitle: String {
    switch self {
    case .counter: return "Love Counter"
    case .checkin: return "Daily check-in"
    case .calendar: return "Calendar"
    case .ping: return "Love Ping"
    case .memories: return "Memories"
    case .goals: return "Bucket list"
    case .tree: return "Relationship Tree"
    case .avatar: return "Couple avatars"
    }
  }

  private var vietnameseTitle: String {
    switch self {
    case .counter: return "Ngày bên nhau"
    case .checkin: return "Check-in hôm nay"
    case .calendar: return "Lịch của hai đứa"
    case .ping: return "Lời yêu thương"
    case .memories: return "Kỷ niệm"
    case .goals: return "Điều muốn làm cùng nhau"
    case .tree: return "Cây tình yêu"
    case .avatar: return "Avatar cặp đôi"
    }
  }

  var icon: String {
    switch self {
    case .counter: return "moon.stars"
    case .checkin: return "sun.max"
    case .calendar: return "calendar"
    case .ping: return "sparkle"
    case .memories: return "photo.on.rectangle"
    case .goals: return "flag"
    case .tree: return "leaf"
    case .avatar: return "person.2"
    }
  }

  var route: String { "miyori://open/v1/" + rawValue }
  var kind: String { self == .counter ? "MiyoriTogether" : "Miyori-" + rawValue }
  var supportsLockScreen: Bool { self == .counter || self == .calendar }
}

private var vietnamese: Bool {
  Locale.preferredLanguages.first?.hasPrefix("vi") == true
}

struct MiyoriEntry: TimelineEntry {
  var date: Date
  var surface: Surface
  var text: String
  var safeText: String
  var route: URL?
  var detail: Bool
  var extras: [MiyoriWidgetLine] = []
  var picture: Data? = nil
}

struct MiyoriWidgetLine {
  var text: String
  var route: URL?
  var privateDetail: Bool = false
}

struct MiyoriProvider: TimelineProvider {
  let surface: Surface

  func placeholder(in context: Context) -> MiyoriEntry {
    fallback(date: .now)
  }

  func getSnapshot(in context: Context, completion: @escaping (MiyoriEntry) -> Void) {
    completion(context.isPreview ? fallback(date: .now) : entry(on: .now, snapshot: snapshot()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<MiyoriEntry>) -> Void) {
    let now = Date.now
    let calendar = Calendar.autoupdatingCurrent
    let start = calendar.startOfDay(for: now)
    let data = snapshot()
    let dates = [now] + (1...5).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    completion(Timeline(entries: dates.map { entry(on: $0, snapshot: data) }, policy: .atEnd))
  }

  private func fallback(date: Date) -> MiyoriEntry {
    let text = vietnamese ? "Mở Miyori" : "Open Miyori"
    return MiyoriEntry(date: date, surface: surface, text: text, safeText: text,
                       route: URL(string: surface.route), detail: false)
  }

  private func snapshot() -> [String: Any] {
    guard let raw = UserDefaults(suiteName: "group.com.apps.winka.miyori")?.string(forKey: "widgetSnapshot"),
          let bytes = raw.data(using: .utf8),
          let data = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
          data["version"] as? Int == 1 else { return [:] }
    return data
  }

  private func entry(on date: Date, snapshot: [String: Any]) -> MiyoriEntry {
    guard let row = snapshot[surface.rawValue] as? [String: Any] else {
      return fallback(date: date)
    }
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.calendar = Calendar(identifier: .gregorian)
    format.timeZone = .autoupdatingCurrent
    format.dateFormat = "yyyy-MM-dd"
    let calendar = Calendar.autoupdatingCurrent
    let dayKey = format.string(from: date)
    let calendarEvents: [[String: Any]]
    if surface == .calendar {
      let upcoming = row["upcoming"] as? [[String: Any]] ?? [row]
      calendarEvents = upcoming.prefix(4).filter { ($0["date"] as? String ?? "") >= dayKey }
    } else {
      calendarEvents = []
    }
    let contentRow = surface == .calendar ? (calendarEvents.first ?? [:]) : row
    var extras: [MiyoriWidgetLine] = []
    let safe: String
    let count = (row["count"] as? Int ?? 0).formatted()
    switch surface {
    case .counter:
      guard let start = (row["start"] as? String).flatMap(format.date(from:)) else {
        return fallback(date: date)
      }
      let age = max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: start),
                                               to: calendar.startOfDay(for: date)).day ?? 0)
      safe = vietnamese ? "\(age.formatted()) ngày bên nhau"
        : "\(age.formatted()) \(age == 1 ? "day" : "days") together"
      if let anniversary = row["anniversary"] as? String,
         anniversary >= dayKey, let next = format.date(from: anniversary) {
        let label = next.formatted(.dateTime.month(.abbreviated).day())
        extras.append(MiyoriWidgetLine(
          text: vietnamese ? "Kỷ niệm sắp tới · \(label)" : "Next anniversary · \(label)"
        ))
      }
    case .checkin:
      let isToday = snapshot["day"] as? String == dayKey
      let done = isToday && row["checked"] as? Bool == true
      safe = done ? (vietnamese ? "Đã check-in" : "Checked in today")
                  : (vietnamese ? "Check-in hôm nay" : "Check in today")
      if isToday, let partner = row["partnerChecked"] as? Bool {
        extras.append(MiyoriWidgetLine(
          text: partner ? (vietnamese ? "Người ấy đã check-in" : "Your partner checked in")
            : (vietnamese ? "Chưa có check-in được người ấy chia sẻ" : "No shared check-in from your partner"),
          privateDetail: true
        ))
      }
    case .calendar:
      if let day = (contentRow["date"] as? String).flatMap(format.date(from:)),
         day >= calendar.startOfDay(for: date) {
        safe = day.formatted(.dateTime.month(.abbreviated).day())
      } else {
        safe = vietnamese ? "Chưa có sự kiện sắp tới" : "No upcoming events"
      }
      extras = calendarEvents.dropFirst().compactMap { event in
        guard let day = (event["date"] as? String).flatMap(format.date(from:)) else { return nil }
        let title = event["text"] as? String
        let label = [title, day.formatted(.dateTime.month(.abbreviated).day())]
          .compactMap { $0 }.joined(separator: " · ")
        return MiyoriWidgetLine(text: label, route: (event["link"] as? String).flatMap(URL.init(string:)),
                                privateDetail: title != nil)
      }
    case .ping: safe = vietnamese ? "Mở lời yêu thương" : "Open Love Ping"
    case .memories: safe = vietnamese ? "\(count) kỷ niệm chung" : "\(count) shared memories"
    case .goals: safe = vietnamese ? "\(count) mục tiêu đang làm" : "\(count) active goals"
    case .tree: safe = vietnamese ? "\(count) khoảnh khắc chung" : "\(count) shared moments"
    case .avatar: safe = vietnamese ? "Thế giới nhỏ của hai đứa" : "Our little world"
    }
    let detail = contentRow["text"] as? String
    let useDetail = detail != nil
    let route = contentRow["link"] as? String
    let picture = (contentRow["picture"] as? String).flatMap { encoded in
      encoded.utf8.count <= 140_000 ? Data(base64Encoded: encoded) : nil
    }
    let text = useDetail ? (detail ?? safe) : safe
    return MiyoriEntry(date: date, surface: surface, text: text, safeText: safe,
                       route: URL(string: route ?? surface.route), detail: useDetail, extras: extras, picture: picture)
  }
}

struct MiyoriTile: View {
  let entry: MiyoriEntry
  @Environment(\.widgetFamily) private var family

  var body: some View {
    if #available(iOS 16.0, *), family == .accessoryRectangular {
      VStack(alignment: .leading) {
        Label(entry.surface.title, systemImage: entry.surface.icon).font(.caption)
        Text(entry.safeText).lineLimit(2).minimumScaleFactor(0.8)
      }
      .widgetURL(URL(string: entry.surface.route))
    } else if #available(iOS 17.0, *) {
      content.containerBackground(for: .widget) { background }
    } else {
      content.padding().background(background)
    }
  }

  private let background = Color(red: 0.22, green: 0.11, blue: 0.18)

  private var supportsRows: Bool {
    if family == .systemLarge { return true }
    if #available(iOS 17.0, *) { return family == .systemMedium }
    return false
  }

  private var mainText: some View {
    HStack(spacing: 10) {
      Text(entry.text)
        .font(.system(family == .systemSmall ? .headline : .title, design: .serif))
        .lineLimit(2)
        .minimumScaleFactor(0.7)
        .privacySensitive(entry.detail)
      if let bytes = entry.picture, let preview = UIImage(data: bytes) {
        Image(uiImage: preview)
          .resizable()
          .scaledToFit()
          .frame(width: family == .systemSmall ? 44 : 72, height: family == .systemSmall ? 44 : 68)
          .clipShape(RoundedRectangle(cornerRadius: 10))
          .accessibilityHidden(true)
          .privacySensitive()
      }
    }
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: 8) {
      Label(entry.surface.title, systemImage: entry.surface.icon)
        .font(.caption.weight(.semibold))
        .foregroundStyle(Color(red: 1, green: 0.8, blue: 0.66))
      if entry.surface == .calendar && supportsRows, let route = entry.route {
        Link(destination: route) { mainText }
      } else {
        mainText
      }
      // One tap on the heart sends a heartbeat: the app opens straight into
      // sending it. Links work in medium and large widgets.
      if entry.surface == .ping && family != .systemSmall,
         let beat = URL(string: "miyori://ping/heartbeat") {
        Link(destination: beat) {
          Text(vietnamese ? "♥ Gửi nhịp tim" : "♥ Send a heartbeat")
            .font(.caption.weight(.bold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color(red: 0.93, green: 0.36, blue: 0.5)))
        }
      }
      if family != .systemSmall && entry.detail && entry.surface == .calendar {
        Text(entry.safeText).font(.caption)
      }
      if family != .systemSmall {
        ForEach(Array(entry.extras.prefix(family == .systemLarge ? 3 : 1).enumerated()), id: \.offset) { row in
          if supportsRows, let route = row.element.route {
            Link(destination: route) {
              Text(row.element.text).font(.caption).lineLimit(2).privacySensitive(row.element.privateDetail)
            }
          } else {
            Text(row.element.text).font(.caption).lineLimit(2).privacySensitive(row.element.privateDetail)
          }
        }
      }
    }
    .foregroundStyle(.white)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .widgetURL(entry.surface == .calendar && supportsRows ? URL(string: entry.surface.route) : entry.route)
  }
}

struct MiyoriSurfaceWidget: Widget {
  let surface: Surface

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: surface.kind, provider: MiyoriProvider(surface: surface)) { entry in
      MiyoriTile(entry: entry)
    }
    .configurationDisplayName(surface.title)
    .description(vietnamese ? "Dữ liệu đã lưu trên thiết bị này." : "Uses the data stored on this device.")
    .supportedFamilies(families)
  }

  private var families: [WidgetFamily] {
    var result: [WidgetFamily] = [.systemSmall, .systemMedium]
    if surface == .calendar || surface == .counter || surface == .checkin {
      result.append(.systemLarge)
    }
    if #available(iOS 16.0, *), surface.supportsLockScreen {
      result.append(.accessoryRectangular)
    }
    return result
  }
}

@main
struct MiyoriWidgetBundle: WidgetBundle {
  var body: some Widget {
    MiyoriSurfaceWidget(surface: .counter)
    MiyoriSurfaceWidget(surface: .checkin)
    MiyoriSurfaceWidget(surface: .calendar)
    MiyoriSurfaceWidget(surface: .ping)
    MiyoriSurfaceWidget(surface: .memories)
    MiyoriSurfaceWidget(surface: .goals)
    MiyoriSurfaceWidget(surface: .tree)
    MiyoriSurfaceWidget(surface: .avatar)
  }
}

