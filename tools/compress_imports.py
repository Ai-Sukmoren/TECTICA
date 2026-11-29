"""Enforces the texture import settings for the third-party asset packs.

assets/thirdparty/ is git-ignored (the packs may not be redistributed), so their .import files, and with them
the VRAM-compression fix that halved Backrooms' VRAM (2217 -> 1141 MB), exist only on the PC that made them.
Run this after copying the packs onto a new machine, then let Godot reimport (open the editor, or
`godot --headless --path . --import`):

    python -I tools/compress_imports.py            # change the files
    python -I tools/compress_imports.py --check    # only report, exit 1 when something would change

Every texture under assets/thirdparty/ larger than 512 px gets VRAM compression and mipmaps; one larger than
2048 px on a side is capped at 2048 (no pack texture is seen closer than that needs). Small textures stay
as they are: the low-poly packs paint with 256 px colour palettes, which block compression would smear.
"""
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PACKS = ROOT / "assets" / "thirdparty"
WANT = {"compress/mode": "2", "mipmaps/generate": "true"}
MAX_SIZE = 2048
MIN_SIZE = 512   # palettes and other small textures are left lossless


def image_size(path: Path):
    """(width, height) of a PNG or JPEG, or None."""
    try:
        data = path.read_bytes()
    except OSError:
        return None
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return struct.unpack(">II", data[16:24])
    if data[:2] == b"\xff\xd8":
        i = 2
        while i + 9 < len(data):
            if data[i] != 0xFF:
                i += 1
                continue
            marker = data[i + 1]
            length = struct.unpack(">H", data[i + 2:i + 4])[0]
            if marker in (0xC0, 0xC1, 0xC2):
                h, w = struct.unpack(">HH", data[i + 5:i + 9])
                return w, h
            i += 2 + length
    return None


def fix(import_file: Path) -> bool:
    text = import_file.read_text(encoding="utf-8")
    if 'importer="texture"' not in text:
        return False
    size = image_size(import_file.with_suffix(""))
    if not size or max(size) <= MIN_SIZE:
        return False
    want = dict(WANT)
    if max(size) > MAX_SIZE:
        want["process/size_limit"] = str(MAX_SIZE)
    lines = text.splitlines()
    changed = False
    for n, line in enumerate(lines):
        key, sep, value = line.partition("=")
        if sep and key in want and value != want[key]:
            lines[n] = key + "=" + want[key]
            changed = True
    if changed and "--check" not in sys.argv:
        import_file.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    return changed


def main() -> int:
    if not PACKS.is_dir():
        print("no assets/thirdparty folder: nothing to do")
        return 0
    changed = [p for p in sorted(PACKS.rglob("*.import")) if fix(p)]
    verb = "would change" if "--check" in sys.argv else "changed"
    print(f"{verb} {len(changed)} texture import file(s)")
    for p in changed[:40]:
        print("  " + str(p.relative_to(ROOT)))
    return 1 if changed and "--check" in sys.argv else 0


if __name__ == "__main__":
    sys.exit(main())
