import Foundation

// Runs as a separately signed sandboxed process against the actual Rust host.
@main
struct CheckFeed {
  static func main() {
    let feed = WidgetFeed(domain: "dev.portcat.widget-test.widget-feed")
    guard CommandLine.arguments.count == 3, let port = Int(CommandLine.arguments[1]) else {
      exit(2)
    }
    let mode = CommandLine.arguments[2]
    let previous = feed.read()
    feed.request { result in
      if mode == "empty" || mode == "unentitled" {
        precondition(result == nil)
      } else {
        guard let sample = result else { fatalError("Widget has no sample") }
        let payload = UserDefaults(suiteName: feed.domain)!.dictionary(forKey: "sample")!
        precondition(
          Set(payload.keys) == ["version", "date", "count", "all", "zh", "cpu", "memory", "items"])
        for item in payload["items"] as! [[String: Any]] {
          precondition(Set(item.keys) == ["name", "port", "memory", "cpu"])
        }
        // A real Python development server must select the automatic dev scope.
        precondition(!sample.all && sample.memory > 0 && sample.cpu >= 0)
        if sample.count <= 7 {
          let target = sample.items.first { $0.port == port }
          precondition(target?.name == "portcat-widget-check")
          precondition(target!.memory > 0 && target!.cpu >= 0)
        }
        if mode == "cached" {
          precondition(sample.date == previous?.date)
        } else {
          precondition(sample.date != previous?.date)
        }
      }
      print("Widget feed check passed", mode)
      exit(0)
    }
    dispatchMain()
  }
}
