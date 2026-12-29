import SwiftUI
import WidgetKit

struct PortEntry: TimelineEntry {
  let date: Date
  let sample: ServiceSample?
  var stale: Bool {
    guard let sample else { return false }
    return date.timeIntervalSince(sample.date) >= 30 * 60
  }
}

struct Provider: TimelineProvider {
  // Used exclusively by WidgetKit for the gallery and placeholder.
  func placeholder(in context: Context) -> PortEntry {
    PortEntry(date: .now, sample: .example)
  }

  func getSnapshot(in context: Context, completion: @escaping @Sendable (PortEntry) -> Void) {
    completion(
      PortEntry(date: .now, sample: context.isPreview ? .example : WidgetFeed.shared.read()))
  }

  func getTimeline(
    in context: Context, completion: @escaping @Sendable (Timeline<PortEntry>) -> Void
  ) {
    WidgetFeed.shared.request { sample in
      completion(Self.timeline(sample: sample, now: .now))
    }
  }

  static func timeline(sample: ServiceSample?, now: Date) -> Timeline<PortEntry> {
    let current = PortEntry(date: now, sample: sample)
    var entries = [current]
    if let sample, !current.stale {
      // Even if the system postpones its next request, mark old data.
      entries.append(PortEntry(date: sample.date.addingTimeInterval(30 * 60), sample: sample))
    }
    let interval: TimeInterval = sample == nil ? 5 * 60 : 15 * 60
    return Timeline(entries: entries, policy: .after(now.addingTimeInterval(interval)))
  }
}

extension ServiceSample {
  static var systemChinese: Bool {
    Locale.preferredLanguages.first?.hasPrefix("zh") == true
  }

  static var example: Self {
    Self(
      date: .now, all: false, chinese: systemChinese, count: 5, cpu: 24, memory: 348_000_000,
      items: [
        PortReading(name: "studio-web", port: 5173, cpu: 8, memory: 68_000_000),
        PortReading(name: "storefront", port: 3000, cpu: 6, memory: 70_000_000),
        PortReading(name: "gateway", port: 8080, cpu: 4, memory: 70_000_000),
        PortReading(name: "PostgreSQL", port: 5432, cpu: 4, memory: 70_000_000),
        PortReading(name: "Redis", port: 6379, cpu: 2, memory: 70_000_000),
      ])
  }
}

#if !WIDGET_CHECK
  @main
  struct PortCatWidget: Widget {
    var body: some WidgetConfiguration {
      StaticConfiguration(kind: "dev.portcat.macos.services", provider: Provider()) { entry in
        WidgetRoot(entry: entry)
          .widgetURL(URL(string: "portcat://show"))
      }
      .configurationDisplayName("PortCat")
      .description(
        ServiceSample.systemChinese
          ? "查看本机服务、监听端口及 CPU 和内存占用。点按打开 PortCat。"
          : "Check local ports, CPU and memory usage. Click to open PortCat."
      )
      .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
  }
#endif

struct WidgetRoot: View {
  @Environment(\.widgetFamily) var family
  var entry: PortEntry

  var body: some View {
    let content = WidgetContent(entry: entry, family: family)
    if #available(macOS 14.0, *) {
      content.containerBackground(for: .widget) { Color(nsColor: .windowBackgroundColor) }
    } else {
      content.padding(14).background(Color(nsColor: .windowBackgroundColor))
    }
  }
}
