import Dispatch
import WidgetKit

private let kind = "dev.portcat.macos.services"

// Launch Services may still be registering a newly installed extension
// when AppKit calls applicationDidFinishLaunching.
@_cdecl("pc_check_widget")
public func checkPortCatWidget(_ refresh: @escaping @convention(c) () -> Void) {
  DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
    WidgetCenter.shared.getCurrentConfigurations { result in
      guard case .success(let widgets) = result,
        widgets.contains(where: { $0.kind == kind })
      else { return }
      DispatchQueue.main.async { refresh() }
    }
  }
}

// The host only asks for a new timeline. SwiftUI stays in the extension.
@_cdecl("pc_reload_widget")
public func reloadPortCatWidget() {
  WidgetCenter.shared.reloadTimelines(ofKind: kind)
}
