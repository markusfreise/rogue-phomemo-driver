"""
Phomemo BLE daemon.

Listens on TCP 127.0.0.1:9100.  CUPS (socket backend, passthrough filter)
sends raw PDF here.  The daemon converts PDF → ESC/POS and prints via BLE.
Runs as the logged-in user so CoreBluetooth and /opt/homebrew/ are accessible.
"""
import asyncio
import logging
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from bleak import BleakClient, BleakScanner
from PIL import Image

from phomemo.image import image_to_escpos

DEVICE_NAME = "M02 Pro"
WRITE_CHAR   = "0000ff02-0000-1000-8000-00805f9b34fb"
HOST         = "127.0.0.1"
PORT         = 9100
CHUNK_SIZE   = 182

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [phomemo] %(levelname)s %(message)s",
    stream=sys.stderr,
)
log = logging.getLogger("phomemo")


# ── PDF rendering ─────────────────────────────────────────────────────────────

def _find_pdftoppm() -> str | None:
    for candidate in ("pdftoppm",
                      "/opt/homebrew/bin/pdftoppm",
                      "/usr/local/bin/pdftoppm"):
        if shutil.which(candidate):
            return candidate
    return None


def _pdf_to_images(pdf_bytes: bytes) -> list[Image.Image]:
    pdftoppm = _find_pdftoppm()
    if not pdftoppm:
        raise RuntimeError(
            "pdftoppm not found — install poppler: brew install poppler"
        )
    with tempfile.TemporaryDirectory() as tmp:
        pdf_path = os.path.join(tmp, "job.pdf")
        with open(pdf_path, "wb") as f:
            f.write(pdf_bytes)

        prefix = os.path.join(tmp, "pg")
        r = subprocess.run(
            [pdftoppm, "-r", "300", "-gray", "-png", pdf_path, prefix],
            capture_output=True,
        )
        if r.returncode != 0:
            raise RuntimeError(f"pdftoppm failed: {r.stderr.decode()}")

        pages = sorted(Path(tmp).glob("pg*.png"), key=lambda p: p.name)
        if not pages:
            raise RuntimeError("pdftoppm produced no pages")

        return [Image.open(str(p)).copy() for p in pages]


def _to_escpos(data: bytes) -> bytes:
    if not data.startswith(b"%PDF"):
        raise ValueError("Received data is not a PDF")
    images = _pdf_to_images(data)
    log.info("Rendered %d page(s)", len(images))
    parts = [image_to_escpos(img) for img in images]
    return b"".join(parts)


# ── BLE printer ───────────────────────────────────────────────────────────────

class Printer:
    def __init__(self):
        self._client: BleakClient | None = None
        self._address: str | None = None
        self._lock = asyncio.Lock()

    async def _connect(self):
        log.info("Scanning for '%s'…", DEVICE_NAME)
        device = await BleakScanner.find_device_by_name(DEVICE_NAME, timeout=15.0)
        if device is None:
            raise RuntimeError(f"'{DEVICE_NAME}' not found — is the printer on?")
        self._address = device.address
        self._client = BleakClient(self._address)
        await self._client.connect()
        log.info("BLE connected to %s", self._address)

    async def _ensure(self):
        if self._client is None or not self._client.is_connected:
            await self._connect()

    async def send(self, escpos: bytes):
        async with self._lock:
            await self._ensure()
            log.info("Sending %d bytes via BLE…", len(escpos))
            for i in range(0, len(escpos), CHUNK_SIZE):
                await self._client.write_gatt_char(
                    WRITE_CHAR, escpos[i : i + CHUNK_SIZE], response=False
                )
                await asyncio.sleep(0.005)
            log.info("Print complete")


printer = Printer()


# ── TCP server ────────────────────────────────────────────────────────────────

async def _handle(reader: asyncio.StreamReader, writer: asyncio.StreamWriter):
    peer = writer.get_extra_info("peername")
    log.info("Connection from %s", peer)
    try:
        chunks = []
        while True:
            chunk = await reader.read(65536)
            if not chunk:
                break
            chunks.append(chunk)
        data = b"".join(chunks)
        log.info("Received %d bytes", len(data))

        escpos = await asyncio.get_event_loop().run_in_executor(
            None, _to_escpos, data
        )
        await printer.send(escpos)

    except Exception as exc:
        log.error("Job failed: %s", exc)
    finally:
        writer.close()
        try:
            await writer.wait_closed()
        except Exception:
            pass


async def main():
    server = await asyncio.start_server(_handle, HOST, PORT)
    addrs = ", ".join(str(s.getsockname()) for s in server.sockets)
    log.info("Phomemo daemon listening on %s", addrs)
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
