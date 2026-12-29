import SwiftUI
import WidgetKit

struct WidgetContent: View {
  let entry: PortEntry
  let family: WidgetFamily
  private var small: Bool { family == .systemSmall }
  private var large: Bool { family == .systemLarge }
  private var chinese: Bool { entry.sample?.chinese ?? ServiceSample.systemChinese }
  private func tr(_ en: String, _ zh: String) -> String { chinese ? zh : en }
  private var scope: String {
    entry.sample?.all == true ? tr("All ports", "全部端口") : tr("Dev ports", "开发端口")
  }

  // The build generates a small PNG from PortCat's native cat path. Load
  // the loose resource explicitly, without an Xcode asset catalog.
  private static let mark: Image = {
    guard let url = Bundle.main.url(forResource: "PortCatMark", withExtension: "png"),
      let image = NSImage(contentsOf: url)
    else { return Image(systemName: "terminal.fill") }
    return Image(nsImage: image)
  }()

  private func cpu(_ n: Int) -> String {
    n < 0 ? "—" : "\(n / 10).\(n % 10)%"
  }

  private func memory(_ bytes: Int) -> String {
    if bytes >= 1_000_000_000 { return String(format: "%.1f GB", Double(bytes) / 1e9) }
    if bytes > 0 && bytes < 1_000_000 { return "\(bytes / 1000) KB" }
    return "\(Int((Double(bytes) / 1e6).rounded())) MB"
  }

  private var heading: some View {
    HStack(spacing: 5) {
      Self.mark
        .resizable().scaledToFit().frame(width: 21, height: 19)
        .accessibilityHidden(true).widgetAccentable()
      Text("PortCat").font(.system(size: 14, weight: .bold, design: .rounded))
      if !small, let sample = entry.sample {
        Text(verbatim: "\(scope) · \(sample.count)")
          .font(.system(size: 11, weight: .medium))
          .foregroundStyle(.secondary).padding(.leading, 3)
        Spacer(minLength: 3)
        stamp(sample)
      }
    }.lineLimit(1).minimumScaleFactor(0.8)
  }

  private func stamp(_ sample: ServiceSample) -> some View {
    let time = sample.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    let priorDay = !Calendar.current.isDate(sample.date, inSameDayAs: entry.date)
    let day =
      priorDay ? sample.date.formatted(.dateTime.month(.twoDigits).day(.twoDigits)) + " " : ""
    let prefix = entry.stale ? tr("Last ", "上次 ") : ""
    return HStack(spacing: 3) {
      Image(systemName: entry.stale ? "clock.badge.exclamationmark" : "clock")
      Text(verbatim: prefix + day + time).monospacedDigit()
    }
    .font(.system(size: 10.5, weight: .medium))
    .foregroundStyle(entry.stale ? Color.orange : Color.secondary)
    .lineLimit(1).minimumScaleFactor(0.8)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(tr("Sampled at ", "采样时间 ") + day + time)
  }

  private func metric(_ icon: String, _ value: String) -> some View {
    HStack(spacing: 4) {
      Image(systemName: icon).foregroundStyle(.secondary)
      Text(verbatim: value).monospacedDigit()
    }.accessibilityElement(children: .combine)
  }

  private func totals(_ sample: ServiceSample) -> some View {
    let usage = cpu(sample.cpu)
    let bytes = memory(sample.memory)
    let stack = small && usage.count + bytes.count > 11
    let layout =
      stack
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
      : AnyLayout(HStackLayout(spacing: small ? 4 : 10))
    return layout {
      metric("cpu", usage + (small && !stack ? "" : " CPU"))
      if small {
        if !stack { Spacer(minLength: 0) }
      } else {
        Divider().frame(height: 12)
      }
      metric("memorychip", bytes)
      if !small {
        Spacer(minLength: 0)
        let rest = sample.count - (large ? 7 : 3)
        if rest > 0 {
          Text(verbatim: tr("+\(rest) more", "另有 \(rest) 项"))
            .font(.system(size: 11)).foregroundStyle(.secondary)
        }
      }
    }
    .font(.system(size: small ? 11 : 12, weight: .medium))
    .lineLimit(1).minimumScaleFactor(0.72)
  }

  private func row(_ item: PortReading) -> some View {
    HStack(spacing: 7) {
      Circle().fill(entry.stale ? Color.secondary : Color.green)
        .frame(width: 6, height: 6)
      Text(verbatim: item.name).font(.system(size: 12.5, weight: .semibold))
        .truncationMode(.tail)
      Spacer(minLength: 0)
      Text(verbatim: ":\(item.port)").font(.system(size: 12, weight: .medium, design: .monospaced))
        .fixedSize(horizontal: true, vertical: false)
      if large {
        Text(verbatim: cpu(item.cpu)).frame(width: 49, alignment: .trailing)
        Text(verbatim: memory(item.memory)).frame(width: 56, alignment: .trailing)
      }
    }
    .font(.system(size: 11.5).monospacedDigit())
    .lineLimit(1).minimumScaleFactor(0.78)
    .accessibilityElement(children: .combine)
    .privacySensitive()
  }

  private func columns() -> some View {
    HStack(spacing: 7) {
      Text(verbatim: tr("Service", "服务"))
      Spacer(minLength: 0)
      Text(verbatim: tr("Port", "端口"))
      Text("CPU").frame(width: 49, alignment: .trailing)
      Text(verbatim: tr("Memory", "内存")).frame(width: 56, alignment: .trailing)
    }.font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary)
  }

  private func list(_ sample: ServiceSample) -> some View {
    VStack(spacing: 0) {
      if large { columns().padding(.top, 13).padding(.bottom, 4) }
      ForEach(0..<min(large ? 7 : 3, sample.items.count), id: \.self) { index in
        row(sample.items[index])
          .frame(maxHeight: large ? 35 : 25)
      }
      if large { Spacer(minLength: 0) }
    }
    .frame(maxHeight: .infinity)
    .padding(.vertical, 4)
  }

  private func empty(_ missing: Bool) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(verbatim: missing ? tr("Open PortCat", "打开 PortCat") : tr("No listeners", "暂无监听端口"))
        .font(.system(size: small ? 14 : 16, weight: .semibold))
      Text(
        verbatim: missing
          ? tr("Click to load services.", "点按获取本机服务") : tr("Click to check ports.", "点按检查端口")
      )
      .font(.system(size: 12)).foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
    }.frame(maxHeight: .infinity, alignment: .leading)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      heading
      if let sample = entry.sample {
        if sample.count == 0 {
          empty(false)
        } else if small {
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: String(sample.count))
              .font(.system(size: 39, weight: .bold, design: .rounded))
            Text(verbatim: scope)
              .font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
          }
          .frame(maxHeight: .infinity)
          .lineLimit(1).minimumScaleFactor(0.68)
        } else {
          list(sample)
        }
        if !small { Divider().padding(.bottom, 7) }
        totals(sample)
        if small { stamp(sample).padding(.top, 8) }
      } else {
        empty(true)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}
