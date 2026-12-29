// Native image tests for the exact SwiftUI content archived by WidgetKit.
// This file never ships in the extension.
import AppKit
import SwiftUI
import WidgetKit

@main @MainActor
struct WidgetTests {
  static let now = Calendar.current.date(bySettingHour: 14, minute: 32, second: 0, of: .now)!
  static let sizes: [(WidgetFamily, CGFloat, CGFloat, String)] = [
    (.systemSmall, 164, 164, "small"), (.systemMedium, 344, 164, "medium"),
    (.systemLarge, 344, 344, "large"),
  ]

  static func render(
    _ name: String, entry: PortEntry, chinese: Bool, dark: Bool, compact: Bool = false
  ) throws {
    for (family, width, height, suffix) in sizes {
      let w = compact ? (family == .systemSmall ? 144 : 300) : width
      let h = compact ? (family == .systemLarge ? 308 : 144) : height
      let content = WidgetContent(entry: entry, family: family)
        .padding(compact ? 12 : 14)
        .frame(width: w, height: h)
        .background(dark ? Color(white: 0.145) : Color(white: 0.975))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.colorScheme, dark ? .dark : .light)
        .environment(\.locale, Locale(identifier: chinese ? "zh-Hans" : "en-US"))
        .environment(\.displayScale, 2)
      let renderer = ImageRenderer(content: content)
      renderer.scale = 2
      let image = renderer.cgImage!
      precondition(image.width == Int(2 * w) && image.height == Int(2 * h))
      let bytes = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
      precondition(bytes.count > 2000)
      try bytes.write(to: URL(fileURLWithPath: "target/widgets/\(name)-\(suffix).png"))
    }
  }

  static func main() throws {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    let cat = Bundle.main.url(forResource: "PortCatMark", withExtension: "png")!
    precondition(NSImage(contentsOf: cat) != nil)
    let sample = ServiceSample.example
    var long = sample.items
    long.append(
      PortReading(
        name: "very-long-project-name-with-text-仓库测试", port: 65535, cpu: 1, memory: 32_800_000))
    long.append(
      PortReading(name: "长长的本地开发项目名和数字 2026", port: 9123, cpu: 12821, memory: 101_200_100_000))
    for zh in [false, true] {
      let language = zh ? "zh" : "en"
      func make(_ items: [PortReading], many: Bool = false, age: TimeInterval = 0) -> PortEntry {
        let data = ServiceSample(
          date: now.addingTimeInterval(-age), all: many || items.isEmpty, chinese: zh,
          count: many ? 18 : items.count, cpu: items.isEmpty ? -1 : (many ? 12846 : sample.cpu),
          memory: items.isEmpty ? 0 : (many ? 101_580_900_000 : sample.memory),
          items: items)
        return PortEntry(date: now, sample: data)
      }
      let normal = make(sample.items)
      let old = make(long, many: true, age: 100_000)
      for dark in [false, true] {
        let name = language + (dark ? "-dark" : "-light")
        try render(name, entry: normal, chinese: zh, dark: dark)
        try render(name + "-empty", entry: make([]), chinese: zh, dark: dark)
        try render(name + "-compact", entry: old, chinese: zh, dark: dark, compact: true)
      }
      let timeline = Provider.timeline(sample: normal.sample, now: now)
      precondition(
        timeline.entries.count == 2 && !timeline.entries[0].stale && timeline.entries[1].stale)
      precondition(Provider.timeline(sample: old.sample, now: now).entries.count == 1 && old.stale)
      precondition(Provider.timeline(sample: nil, now: now).entries[0].sample == nil)
    }
    try render("missing", entry: PortEntry(date: now, sample: nil), chinese: false, dark: false)
    precondition(ServiceSample.decode([:]) == nil)
    precondition(PortReading(["name": "test", "port": 0, "cpu": -1, "memory": 0]) == nil)
    print(
      "Widget views passed in three sizes, two languages, light/dark, narrow, empty and stale states."
    )
  }
}
