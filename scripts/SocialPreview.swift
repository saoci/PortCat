// Render a GitHub social card from the public demo screenshot and the app icon.
// This build tool never opens the installed app or inspects local services.
import AppKit
import SwiftUI

struct SocialPreview: View {
  let icon: NSImage
  let panel: NSImage

  var body: some View {
    ZStack {
      Color(red: 0.072, green: 0.073, blue: 0.116)
      RadialGradient(
        colors: [
          Color(red: 1, green: 0.57, blue: 0.18),
          Color(red: 0.90, green: 0.30, blue: 0.10),
          Color(red: 0.35, green: 0.15, blue: 0.16),
          .clear,
        ], center: UnitPoint(x: 0.94, y: 0.94), startRadius: 60, endRadius: 740)
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: 12) {
            Image(nsImage: icon).resizable().frame(width: 88, height: 88)
            Text("PortCat")
              .font(.system(size: 47, weight: .bold, design: .rounded))
          }
          .padding(.leading, -7)
          Spacer()
          VStack(alignment: .leading, spacing: -9) {
            Text("What’s on")
            HStack(spacing: 0) {
              Text("port ")
              Text("3000").foregroundStyle(Color(red: 1, green: 0.57, blue: 0.19))
              Text("?")
            }
          }
          .font(.system(size: 101, weight: .bold))
          .tracking(-3)
          Spacer()
          Text("Find local servers in your Mac menu bar.")
            .font(.system(size: 29, weight: .medium))
            .foregroundStyle(.white.opacity(0.84))
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(height: 456)
        Spacer()
        Image(nsImage: panel).resizable().interpolation(.high)
          .aspectRatio(contentMode: .fit).frame(height: 536)
          .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
          .shadow(color: .black.opacity(0.35), radius: 28, y: 16)
      }
      .foregroundStyle(.white)
      .padding(.horizontal, 88)
    }
    .frame(width: 1280, height: 640)
  }
}

@main @MainActor
struct ExportCard {
  static func main() throws {
    guard CommandLine.arguments.count == 2,
      let icon = NSImage(contentsOfFile: "docs/images/portcat.png"),
      let panel = NSImage(contentsOfFile: "docs/images/light.png")
    else { fatalError("Missing output path or demo art") }
    let renderer = ImageRenderer(content: SocialPreview(icon: icon, panel: panel))
    renderer.scale = 1
    renderer.isOpaque = true
    guard let image = renderer.cgImage, image.width == 1280, image.height == 640,
      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
      png.count < 1_000_000
    else { fatalError("Invalid social preview") }
    try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
  }
}
