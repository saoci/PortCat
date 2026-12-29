import Foundation

struct PortReading: Sendable {
  let name: String
  let port: Int
  let cpu: Int
  let memory: Int

  init(name: String, port: Int, cpu: Int, memory: Int) {
    self.name = name
    self.port = port
    self.cpu = cpu
    self.memory = memory
  }

  init?(_ value: [String: Any]) {
    guard let name = value["name"] as? String, name.utf8.count <= 256,
      let port = value["port"] as? Int, (1...65535).contains(port),
      let cpu = value["cpu"] as? Int, cpu >= -1,
      let memory = value["memory"] as? Int, memory >= 0
    else { return nil }
    self.init(name: name, port: port, cpu: cpu, memory: memory)
  }
}

struct ServiceSample: Sendable {
  let date: Date
  let all: Bool
  let chinese: Bool
  let count: Int
  let cpu: Int
  let memory: Int
  let items: [PortReading]

  static func decode(_ value: [String: Any]) -> Self? {
    guard value["version"] as? Int == 1,
      let date = value["date"] as? Date, date.timeIntervalSinceNow < 60,
      let all = value["all"] as? Bool, let zh = value["zh"] as? Bool,
      let count = value["count"] as? Int, count >= 0,
      let cpu = value["cpu"] as? Int, cpu >= -1,
      let memory = value["memory"] as? Int, memory >= 0,
      let raw = value["items"] as? [[String: Any]], raw.count == min(count, 7)
    else { return nil }
    let items = raw.compactMap(PortReading.init)
    guard items.count == raw.count else { return nil }
    return Self(
      date: date, all: all, chinese: zh, count: count, cpu: cpu, memory: memory, items: items)
  }
}

// Only this isolated domain is readable from the sandbox. The notification
// contains no data, and a missing menu bar app never blocks WidgetKit.
struct WidgetFeed: Sendable {
  static let shared = WidgetFeed(domain: "dev.portcat.macos.widget-feed")
  let domain: String

  func read() -> ServiceSample? {
    guard let store = UserDefaults(suiteName: domain) else { return nil }
    store.synchronize()
    guard let value = store.dictionary(forKey: "sample") else { return nil }
    return ServiceSample.decode(value)
  }

  func request(_ completion: @escaping @Sendable (ServiceSample?) -> Void) {
    let previous = read()
    if let previous, previous.date.timeIntervalSinceNow > -30 {
      completion(previous)
      return
    }
    DistributedNotificationCenter.default().postNotificationName(
      Notification.Name(domain), object: nil, userInfo: nil, deliverImmediately: true)
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .seconds(1)) {
      completion(read() ?? previous)
    }
  }
}
