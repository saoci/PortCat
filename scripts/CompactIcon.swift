// Recompress only the PNG scanlines in iconutil's ICNS. Preserve filters,
// color profiles, resolution metadata and the small non-PNG renditions.
import Foundation
import zlib

func length(_ data: Data, _ offset: Int) -> Int {
  data.withUnsafeBytes {
    Int(UInt32(bigEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
  }
}

func bigEndian(_ value: Int) -> Data {
  withUnsafeBytes(of: UInt32(value).bigEndian) { Data($0) }
}

enum IconError: Error {
  case invalidContainer, invalidPNG, compressionFailed
}

func compactPNG(_ png: Data) throws -> Data {
  let idat = Data("IDAT".utf8)
  var start = 8
  var compressed = [UInt8]()
  var offset = start
  while offset + 12 <= png.count {
    let end = offset + 12 + length(png, offset)
    guard end <= png.count else { throw IconError.invalidPNG }
    if png[offset + 4..<offset + 8] == idat {
      if compressed.isEmpty { start = offset }
      compressed.append(contentsOf: png[offset + 8..<end - 4])
    } else if !compressed.isEmpty {
      break
    }
    offset = end
  }
  guard !compressed.isEmpty, png.count >= 26 else { throw IconError.invalidPNG }
  // The generator emits at most 1024 x 1024 RGBA8 + a filter byte per row.
  let width = length(png, 16)
  let height = length(png, 20)
  guard (1...1024).contains(width), (1...1024).contains(height) else {
    throw IconError.invalidPNG
  }
  var size = uLong(height * (width * 4 + 1))
  var raw = [UInt8](repeating: 0, count: Int(size))
  guard uncompress(&raw, &size, compressed, uLong(compressed.count)) == Z_OK else {
    throw IconError.invalidPNG
  }
  var count = compressBound(size)
  var encoded = [UInt8](repeating: 0, count: Int(count))
  guard compress2(&encoded, &count, raw, size, Z_BEST_COMPRESSION) == Z_OK else {
    throw IconError.compressionFailed
  }
  guard Int(count) + 12 < offset - start else { return png }
  let chunk = idat + Data(encoded.prefix(Int(count)))
  let crc = chunk.withUnsafeBytes {
    crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(chunk.count))
  }
  return png[..<start] + bigEndian(Int(count)) + chunk + bigEndian(Int(crc)) + png[offset...]
}

guard CommandLine.arguments.count == 3 else {
  fputs("Usage: CompactIcon.swift INPUT.icns OUTPUT.icns\n", stderr)
  exit(2)
}
let file = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let magic = Data("icns".utf8)
guard file.count >= 8, file.starts(with: magic), length(file, 4) == file.count else {
  throw IconError.invalidContainer
}
var offset = 8
var body = Data()
while offset < file.count {
  guard offset + 8 <= file.count else { throw IconError.invalidContainer }
  let size = length(file, offset + 4)
  guard size >= 8, offset + size <= file.count else { throw IconError.invalidContainer }
  var image = file.subdata(in: offset + 8..<offset + size)
  if image.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) {
    image = try compactPNG(image)
  }
  body += file[offset..<offset + 4] + bigEndian(image.count + 8) + image
  offset += size
}
try (magic + bigEndian(body.count + 8) + body).write(
  to: URL(fileURLWithPath: CommandLine.arguments[2]))
