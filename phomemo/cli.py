"""
phomemo CLI — print directly over BLE, bypassing CUPS.

Usage:
  phomemo scan              # discover M02 Pro (also triggers Bluetooth permission)
  phomemo print <file>      # print an image or PDF page
  phomemo daemon            # start the CUPS bridge daemon (same as running daemon.py)
"""
import asyncio
import sys
from pathlib import Path


def _find_pdftoppm() -> str | None:
    import shutil
    for candidate in ("pdftoppm", "/opt/homebrew/bin/pdftoppm", "/usr/local/bin/pdftoppm"):
        if shutil.which(candidate):
            return candidate
    return None


def _render_pdf(pdf_path: Path) -> list:
    """Render all pages of a PDF to PIL Images using pdftoppm."""
    import subprocess, tempfile, os
    from PIL import Image

    pdftoppm = _find_pdftoppm()
    if pdftoppm is None:
        print("ERROR: pdftoppm not found. Install poppler: brew install poppler", file=sys.stderr)
        sys.exit(1)

    with tempfile.TemporaryDirectory() as tmp:
        prefix = os.path.join(tmp, "page")
        result = subprocess.run(
            [pdftoppm, "-r", "300", "-gray", "-png", str(pdf_path), prefix],
            capture_output=True,
        )
        if result.returncode != 0:
            print("ERROR: pdftoppm failed:", result.stderr.decode(), file=sys.stderr)
            sys.exit(1)

        pages = sorted(
            Path(tmp).glob("page*.png"),
            key=lambda p: p.name,
        )
        return [Image.open(p).copy() for p in pages]


async def cmd_scan():
    from bleak import BleakScanner
    print("Scanning for Phomemo devices (15 s)…")
    devices = await BleakScanner.discover(timeout=15.0)
    found = [d for d in devices if d.name and "M02" in d.name]
    if not found:
        print("No Phomemo device found. Make sure it is on and nearby.")
    for d in found:
        print(f"  {d.name}  {d.address}")


async def cmd_print(path: Path):
    from bleak import BleakScanner, BleakClient
    from .image import image_to_escpos
    from PIL import Image

    suffix = path.suffix.lower()

    if suffix == ".pdf":
        images = _render_pdf(path)
    elif suffix in {".png", ".jpg", ".jpeg", ".bmp", ".gif", ".webp"}:
        images = [Image.open(path)]
    else:
        print(f"Unsupported file type: {suffix}", file=sys.stderr)
        sys.exit(1)

    print(f"Rendering {len(images)} page(s)…")
    jobs = [image_to_escpos(img) for img in images]

    print("Scanning for M02 Pro…")
    device = await BleakScanner.find_device_by_name("M02 Pro", timeout=15.0)
    if device is None:
        print("M02 Pro not found. Is it on?", file=sys.stderr)
        sys.exit(1)

    WRITE_CHAR = "0000ff02-0000-1000-8000-00805f9b34fb"
    CHUNK = 182

    async with BleakClient(device.address) as client:
        for i, data in enumerate(jobs, 1):
            print(f"Printing page {i}/{len(jobs)} ({len(data)} bytes)…")
            for offset in range(0, len(data), CHUNK):
                await client.write_gatt_char(WRITE_CHAR, data[offset:offset+CHUNK], response=False)
                await asyncio.sleep(0.005)
    print("Done.")


def main():
    args = sys.argv[1:]
    if not args:
        print(__doc__)
        sys.exit(0)

    cmd = args[0]

    if cmd == "scan":
        asyncio.run(cmd_scan())

    elif cmd == "print":
        if len(args) < 2:
            print("Usage: phomemo print <file>", file=sys.stderr)
            sys.exit(1)
        asyncio.run(cmd_print(Path(args[1])))

    elif cmd == "daemon":
        from .daemon import main as daemon_main
        asyncio.run(daemon_main())

    else:
        print(f"Unknown command: {cmd}", file=sys.stderr)
        print(__doc__)
        sys.exit(1)


if __name__ == "__main__":
    main()
