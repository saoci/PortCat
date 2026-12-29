"""Repack iconutil's zlib streams losslessly, retaining every icon rendition."""
from pathlib import Path
from struct import pack, unpack_from
import sys
import zlib


def recompress(png):
    # Keep PNG scanlines (including the filter byte), metadata and color
    # profile identical. Only replace the consecutive compressed data chunks.
    start = end = 8
    blocks = []
    while end < len(png):
        length, kind = unpack_from(">I4s", png, end)
        if kind == b"IDAT":
            if not blocks:
                start = end
            blocks.append(png[end + 8:end + 8 + length])
        elif blocks:
            break
        end += length + 12
    if not blocks:
        return png
    raw = zlib.decompress(b"".join(blocks))
    compressed = zlib.compress(raw, 9)
    if len(compressed) + 12 >= end - start:
        return png
    chunk = b"IDAT" + compressed
    return png[:start] + pack(">I", len(compressed)) + chunk + pack(">I", zlib.crc32(chunk)) + png[end:]


def compact(contents):
    if unpack_from(">4sI", contents) != (b"icns", len(contents)):
        raise ValueError("Expected an iconutil ICNS file")
    pos = 8
    result = bytearray()
    while pos < len(contents):
        kind, size = unpack_from(">4sI", contents, pos)
        if size < 8 or pos + size > len(contents):
            raise ValueError("Invalid icon entry")
        data = contents[pos + 8:pos + size]
        if data.startswith(b"\x89PNG\r\n\x1a\n"):
            data = recompress(data)
        result += pack(">4sI", kind, len(data) + 8) + data
        pos += size
    return pack(">4sI", b"icns", len(result) + 8) + result


if __name__ == "__main__":
    Path(sys.argv[2]).write_bytes(compact(Path(sys.argv[1]).read_bytes()))
