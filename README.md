# Rogue Phomemo Printer Driver for macOS

Print to your **Phomemo M02 Pro 300 DPI** thermal printer from any macOS app or any iPhone/iPad on the same network — no vendor app required.

- **macOS:** File → Print → Phomemo M02 Pro (standard system print dialog)
- **iOS / iPadOS:** AirPrint — appears automatically in any app's print sheet
- **Direct CLI:** `phomemo print photo.jpg` (images and PDFs)

Tested on macOS 15 (Sequoia) / macOS 16 (Tahoe beta). Should work on macOS 12+.

---

## How it works

```
Any app (macOS or iPhone)
  → File → Print → Phomemo M02 Pro
    → CUPS (passthrough — raw PDF)
      → TCP socket → phomemo-daemon (runs as you, no sandbox)
        → pdftoppm renders pages at 300 DPI
          → Floyd-Steinberg dithered to 1-bit / 576 dots wide
            → ESC/POS raster (GS v 0) over BLE → M02 Pro
```

The printer connects via Bluetooth Low Energy. A small Python daemon runs in the background (as a launchd agent on macOS, or a systemd user service on Linux), holds the BLE connection, and converts incoming print jobs from PDF to the printer's native ESC/POS raster format.

AirPrint works because CUPS advertises the printer over Bonjour automatically. iPhones on the same Wi-Fi network see it as a standard AirPrint printer — no app, no account, no cloud.

---

## Requirements

### macOS
- macOS 12 or later
- Python 3.11 or later (`brew install python`)
- poppler (`brew install poppler`) — for PDF rendering
- Bluetooth (built-in or USB dongle)

### Linux (for a dedicated print server, e.g. a mini PC)
- Python 3.11+
- BlueZ (Bluetooth stack, usually pre-installed)
- `apt install poppler-utils cups avahi-daemon python3-venv`

---

## Installation

### macOS

```bash
git clone https://github.com/your-username/rogue-phomemo-driver
cd rogue-phomemo-driver
bash install.sh
```

The installer will:
1. Create a Python virtualenv and install `bleak` and `Pillow`
2. Install `poppler` via Homebrew if missing
3. Install the CUPS PPD and register the printer
4. Start the BLE daemon as a launchd agent (auto-starts on login)

**After installation — one-time Bluetooth permission:**

Turn on your M02 Pro, then run:

```bash
.venv/bin/python3 -m phomemo.cli scan
```

macOS will ask "Terminal wants to use Bluetooth" — click **OK**. Once approved, all future prints work silently in the background.

**Verify it works:**

```bash
.venv/bin/python3 -m phomemo.cli print yourphoto.jpg
```

Then open any app, File → Print, and select **Phomemo-M02-Pro**.

### Linux (dedicated print server / mini PC)

```bash
git clone https://github.com/your-username/rogue-phomemo-driver
cd rogue-phomemo-driver
bash install-linux.sh
```

The installer handles `apt install`, CUPS setup, Avahi (Bonjour), and a systemd user service. Any device on the same network will see the printer as AirPrint.

```bash
# Watch the daemon log
journalctl --user -u phomemo-daemon -f
```

---

## CLI usage

```bash
# Scan for the printer (also triggers Bluetooth permission on first run)
.venv/bin/python3 -m phomemo.cli scan

# Print an image or PDF directly over BLE (bypasses CUPS)
.venv/bin/python3 -m phomemo.cli print photo.jpg
.venv/bin/python3 -m phomemo.cli print document.pdf

# Start the daemon manually (normally handled by launchd/systemd)
.venv/bin/python3 -m phomemo.cli daemon
```

---

## Uninstall

```bash
# macOS
bash uninstall.sh

# Linux
bash uninstall-linux.sh
```

---

## Project structure

```
phomemo/
  image.py       — image → ESC/POS byte conversion (resize, dither, raster)
  daemon.py      — TCP server + BLE client; converts PDF and sends to printer
  cli.py         — command-line tool
cups/
  phomemo-m02pro.ppd    — CUPS PPD (300 DPI, 57 mm paper, passthrough filter)
  rastertopm02pro       — CUPS filter stub (passthrough; kept for compatibility)
launchd/
  com.phomemo.daemon.plist.template   — macOS launchd agent template
systemd/
  phomemo-daemon.service              — Linux systemd user service template
install.sh         — macOS installer
install-linux.sh   — Linux installer
uninstall.sh
uninstall-linux.sh
```

---

## Protocol notes (Phomemo M02 Pro 300 DPI)

The M02 Pro uses a modified ESC/POS protocol over BLE UART. Text commands do not work — all printing is done via raster image blocks.

| Parameter | Value |
|---|---|
| BLE device name | `M02 Pro` |
| Write characteristic | `0000ff02-0000-1000-8000-00805f9b34fb` |
| Read characteristic | `0000ff01-0000-1000-8000-00805f9b34fb` |
| Print width | 576 dots (300 DPI on ~48 mm printable area) |
| Bytes per line | 72 |
| Max lines per block | 255 |
| BLE chunk size | 182 bytes |

**Init sequence:** `1B 40 1F 11 02 04`

**Raster block:** `1D 76 30 00 <xL> <xH> <yL> <yH>` + pixel data (bit 1 = black dot, MSB first)

**Footer:** `1B 64 02  1B 64 02  1F 11 08  1F 11 0E  1F 11 07  1F 11 09`

---

## Acknowledgements

This project would not exist without the reverse-engineering work of these people:

- **[vivier/phomemo-tools](https://github.com/vivier/phomemo-tools)** — the canonical protocol reverse-engineering effort; PPD structure and ESC/POS command set
- **[ryo-endo/phomemo-printer](https://github.com/ryo-endo/phomemo-printer)** — M02 Pro 300 DPI specifics (576 dots, 72 bytes/line, BLE UUIDs)
- **[theacodes/phomemo_m02s](https://github.com/theacodes/phomemo_m02s)** — M02S protocol reference
- **[hkeward/phomemo_printer](https://github.com/hkeward/phomemo_printer)** — ESC/POS constants and BLE approach

Protocol was reverse-engineered from Android Bluetooth HCI sniffing. Phomemo does not publish documentation.

---

## License

MIT — do whatever you want with it. See [LICENSE](LICENSE).
