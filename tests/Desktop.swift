// Native UI, lifecycle and sandbox tests. All host processes have test-only IDs.
import Foundation

private let files = FileManager.default
private let root = URL(fileURLWithPath: files.currentDirectoryPath)
private let check = root.appendingPathComponent("target/check/release/portcat")
private let app = root.appendingPathComponent("dist/PortCat.app")
private let binary = "Contents/MacOS/PortCat"
private let environment = ProcessInfo.processInfo.environment

enum Failure: Error {
  case timeout(String)
  case command(String, Int32)
  case missingPort
  case invalidEntitlements
  case earlyExit
}

// Only terminate direct children that this test launched. A timeout also
// unwinds the surrounding host, server and temporary bundle scopes.
private final class Child {
  let process = Process()
  private let done = DispatchGroup()

  init(
    _ executable: URL, _ args: [String] = [], cwd: URL = root,
    env: [String: String] = [:], output: Pipe? = nil
  ) throws {
    process.executableURL = executable
    process.arguments = args
    process.environment = environment.merging(env) { _, value in value }
    process.currentDirectoryURL = cwd
    if let output { process.standardOutput = output }
    done.enter()
    process.terminationHandler = { [done] _ in done.leave() }
    try process.run()
  }

  func wait(_ seconds: Double) throws {
    guard done.wait(timeout: .now() + seconds) == .success else {
      throw Failure.timeout(process.executableURL!.lastPathComponent)
    }
    guard process.terminationStatus == 0 else {
      throw Failure.command(process.executableURL!.lastPathComponent, process.terminationStatus)
    }
  }

  func stop() {
    guard process.isRunning else { return }
    process.terminate()
    if done.wait(timeout: .now() + 5) == .timedOut && process.isRunning {
      // The test timed out and our own child ignored SIGTERM.
      kill(process.processIdentifier, SIGKILL)
      process.waitUntilExit()
    }
  }
}

private func run(
  _ file: URL, _ args: [String], timeout: Double = 30,
  env: [String: String] = [:], output: Pipe? = nil
) throws {
  let child = try Child(file, args, env: env, output: output)
  defer { child.stop() }
  try child.wait(timeout)
}

private func plist(_ url: URL) throws -> [String: Any] {
  try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
    as! [String: Any]
}

private func writePlist(_ values: [String: Any], to url: URL) throws {
  try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0)
    .write(to: url)
}

private func bundle(
  _ directory: URL, _ name: String, _ id: String, _ executable: URL,
  resources: Bool = false, entitlement: Bool? = nil
) throws -> URL {
  let path = directory.appendingPathComponent(name + ".app")
  let exe = path.appendingPathComponent(binary)
  try files.createDirectory(at: exe.deletingLastPathComponent(), withIntermediateDirectories: true)
  try files.copyItem(at: executable, to: exe)
  if resources {
    try files.copyItem(
      at: app.appendingPathComponent("Contents/Resources"),
      to: path.appendingPathComponent("Contents/Resources"))
  }
  var info = try plist(app.appendingPathComponent("Contents/Info.plist"))
  info["CFBundleIdentifier"] = id
  info["CFBundleDisplayName"] = name
  info["CFBundleName"] = name
  info.removeValue(forKey: "CFBundleURLTypes")
  try writePlist(info, to: path.appendingPathComponent("Contents/Info.plist"))
  var args = ["--force", "--sign", "-", "--timestamp=none"]
  if let entitlement {
    var values = try plist(root.appendingPathComponent("widget/Widget.entitlements"))
    let key = "com.apple.security.temporary-exception.shared-preference.read-only"
    guard values[key] as? [String] == ["dev.portcat.macos.widget-feed"] else {
      throw Failure.invalidEntitlements
    }
    values[key] = entitlement ? ["dev.portcat.widget-test.widget-feed"] : nil
    let url = directory.appendingPathComponent(name + ".entitlements")
    try writePlist(values, to: url)
    args += ["--entitlements", url.path]
  }
  try run(URL(fileURLWithPath: "/usr/bin/codesign"), args + [path.path])
  return exe
}

private func clearSample(_ id: String) {
  let suite = UserDefaults(suiteName: id + ".widget-feed")
  suite?.removeObject(forKey: "sample")
  suite?.synchronize()
}

private func checkWidget(_ directory: URL, port: String) throws {
  let id = "dev.portcat.widget-test"
  let reader = root.appendingPathComponent("target/widget-reader")
  let host = try bundle(directory, "Host", id, app.appendingPathComponent(binary))
  let allowed = try bundle(directory, "Reader", id + ".reader", reader, entitlement: true)
  let denied = try bundle(directory, "Control", id + ".control", reader, entitlement: false)
  clearSample(id)
  defer { clearSample(id) }
  try run(allowed, ["0", "empty"], timeout: 8)
  do {
    let menu = try Child(host, ["--menu"])
    defer { menu.stop() }
    Thread.sleep(forTimeInterval: 1)
    guard menu.process.isRunning else { throw Failure.earlyExit }
    try run(allowed, [port, "fresh"], timeout: 8)
    try run(denied, [port, "unentitled"], timeout: 8)
  }
  try run(allowed, [port, "cached"], timeout: 8)
}

private let probe = root.appendingPathComponent("target/memory")
private struct Reading: Decodable {
  let physical, rss, peak, cpuNs: Double

  static func read(_ pid: Int32) throws -> Self {
    let pipe = Pipe()
    try run(probe, [String(pid)], output: pipe)
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try decoder.decode(Self.self, from: pipe.fileHandleForReading.readDataToEndOfFile())
  }
}

private func measure(_ exe: URL, _ args: [String], env: [String: String]) throws -> [Double] {
  let child = try Child(exe, args, env: env)
  defer { child.stop() }
  let pid = child.process.processIdentifier
  Thread.sleep(forTimeInterval: 1)
  let initial = try Reading.read(pid)
  Thread.sleep(forTimeInterval: 4.5)
  let last = try Reading.read(pid)
  let mib = 1_048_576.0
  return [
    last.physical / mib, last.rss / mib, last.peak / mib,
    (last.cpuNs - initial.cpuNs) / 1e6,
  ]
}

private func report(_ label: String, _ row: [Double]) {
  print(
    label,
    String(
      format: "footprint %.2f MiB  RSS %.2f MiB  peak %.2f MiB  CPU %.1f ms over 4.5s",
      arguments: row))
  fflush(stdout)
}

private func profile(_ directory: URL) throws {
  try run(probe, [])
  let info = try plist(app.appendingPathComponent("Contents/Info.plist"))
  var env = info["LSEnvironment"] as? [String: String] ?? [:]
  let exe = try bundle(
    directory, "PortCatProfile", "dev.portcat.portcatprofile",
    app.appendingPathComponent(binary), resources: true)
  let runs = max(1, Int(environment["PC_RUNS"] ?? "") ?? 1)
  let modes = [("Menu only", ["--menu"]), ("Open on launch", [])]
  var samples = [String: [[Double]]]()
  for _ in 0..<runs {
    for (label, args) in modes {
      let row = try measure(exe, args, env: env)
      samples[label, default: []].append(row)
      report(label, row)
    }
  }
  if runs > 1 {
    for (label, _) in modes {
      let median = (0..<4).map { index -> Double in
        let values = samples[label]!.map { $0[index] }.sorted()
        return (values[(runs - 1) / 2] + values[runs / 2]) / 2
      }
      report("\(label) median of \(runs)", median)
    }
  }
  let id = "dev.portcat.portcatcheck"
  let test = try bundle(directory, "PortCatCheck", id, check, resources: true)
  defer { clearSample(id) }
  env["PC_CYCLES"] = environment["PC_CYCLES"] ?? "3"
  env["PC_SETTLE"] = environment["PC_SETTLE"] ?? "5"
  try run(test, ["--lifecycle"], timeout: 90, env: env)
  print("Checking widget link and quit on dismiss")
  env["PC_CYCLES"] = "1"
  env["PC_ONCE"] = "1"
  try run(test, ["--lifecycle"], timeout: 10, env: env)
}

private func test(_ mode: String) throws {
  let directory = root.appendingPathComponent("target/desktop-" + UUID().uuidString)
  let project = directory.appendingPathComponent(
    mode == "widgets" ? "portcat-widget-check" : "portcat-test")
  try files.createDirectory(at: project, withIntermediateDirectories: true)
  defer { try? files.removeItem(at: directory) }
  let pipe = Pipe()
  let server = try Child(
    root.appendingPathComponent("target/debug/examples/loopback"),
    ["http"], cwd: project, output: pipe)
  defer { server.stop() }
  let output = pipe.fileHandleForReading
  var descriptor = pollfd(fd: output.fileDescriptor, events: Int16(POLLIN), revents: 0)
  guard poll(&descriptor, 1, 5000) == 1,
    let text = String(data: output.availableData, encoding: .utf8),
    let port = UInt16(text.trimmingCharacters(in: .whitespacesAndNewlines)), port > 0
  else { throw Failure.missingPort }
  if mode == "widgets" {
    try checkWidget(directory, port: String(port))
  } else {
    try run(
      check, ["--check-ui"], timeout: 25,
      env: ["PORTCAT_TEST_PID": String(server.process.processIdentifier)])
    if mode == "profile" { try profile(directory) }
  }
  guard server.process.isRunning else { throw Failure.earlyExit }
}

guard CommandLine.arguments.count == 2,
  ["ui", "widgets", "profile"].contains(CommandLine.arguments[1])
else {
  fputs("Usage: Desktop.swift ui | widgets | profile\n", stderr)
  exit(2)
}
do {
  try test(CommandLine.arguments[1])
} catch Failure.command("memory", 2) {
  exit(2)
} catch {
  fputs("Desktop test failed: \(error)\n", stderr)
  exit(1)
}
