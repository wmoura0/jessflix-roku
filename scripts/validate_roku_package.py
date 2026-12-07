#!/usr/bin/env python3
"""Validate Roku ZIP membership, CRC, exact source bytes, XML refs and PNG chunks."""
import argparse
import hashlib
import struct
import zlib
import zipfile
from pathlib import Path
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]


def validate(package):
    expected = {"manifest"} | {
        str(file.relative_to(ROOT)).replace("\\", "/")
        for directory in ("source", "components", "images")
        for file in (ROOT / directory).rglob("*") if file.is_file()
    }
    xml_count = png_count = 0
    with zipfile.ZipFile(package) as archive:
        names = archive.namelist()
        assert len(names) == len(expected) and set(names) == expected, "Unexpected/missing/duplicate ZIP entries"
        assert archive.testzip() is None, "ZIP CRC failure"
        assert all("\\" not in name and not name.startswith("/") for name in names), "Non-POSIX ZIP paths"
        for name in names:
            data = archive.read(name)
            assert data == (ROOT / name).read_bytes(), f"Stale packaged source: {name}"
            if name.endswith(".xml"):
                xml_count += 1
                for node in ET.fromstring(data).iter():
                    for value in node.attrib.values():
                        if value.startswith("pkg:/"):
                            assert value[5:] in expected, f"Missing pkg reference: {name}: {value}"
            if name.endswith(".png"):
                png_count += 1
                assert data[:8] == b"\x89PNG\r\n\x1a\n", f"Invalid PNG: {name}"
                offset, compressed, ended = 8, [], False
                while offset < len(data):
                    length = struct.unpack(">I", data[offset:offset + 4])[0]
                    kind = data[offset + 4:offset + 8]
                    body = data[offset + 8:offset + 8 + length]
                    checksum = struct.unpack(">I", data[offset + 8 + length:offset + 12 + length])[0]
                    assert checksum == zlib.crc32(kind + body), f"PNG chunk CRC failure: {name}"
                    if kind == b"IDAT":
                        compressed.append(body)
                    if kind == b"IEND":
                        ended = True
                    offset += 12 + length
                assert ended and offset == len(data), f"Incomplete PNG: {name}"
                assert zlib.decompress(b"".join(compressed)), f"Invalid PNG compressed pixels: {name}"
        manifest = archive.read("manifest").decode()
        assert "major_version=" in manifest and "minor_version=" in manifest and "build_version=" in manifest
        assert manifest == (ROOT / "manifest").read_bytes().decode("utf-8"), "Manifest differs from workspace"
    digest = hashlib.sha256(package.read_bytes()).hexdigest()
    print(f"PASS: {len(expected)} ZIP entries; {xml_count} XML; {png_count} PNG; source bytes, references, CRC and image chunks valid")
    print(f"ZIP: {package.resolve()} ({package.stat().st_size} bytes)")
    print(f"SHA-256: {digest}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", nargs="?", type=Path, default=ROOT / "out/jessflix_roku_v3.0.2.zip")
    validate(parser.parse_args().package)
