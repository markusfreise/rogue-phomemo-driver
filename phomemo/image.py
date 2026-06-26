"""Convert a PIL image to Phomemo M02 Pro ESC/POS bytes."""
from PIL import Image

PRINT_WIDTH = 576   # dots at 300 DPI on 57 mm paper
BYTES_PER_LINE = 72  # 576 / 8
MAX_LINES_PER_BLOCK = 255

# M02 Pro init and footer (from reverse-engineering / vivier/phomemo-tools)
_INIT = b'\x1b\x40\x1f\x11\x02\x04'
_FOOTER = (
    b'\x1b\x64\x02'   # feed 2
    b'\x1b\x64\x02'   # feed 2
    b'\x1f\x11\x08'
    b'\x1f\x11\x0e'
    b'\x1f\x11\x07'
    b'\x1f\x11\x09'
)


def image_to_escpos(img: Image.Image, threshold: int = 128) -> bytes:
    """Return raw ESC/POS bytes for one image (one print job)."""
    # Resize to print width, maintain aspect ratio
    w, h = img.size
    new_h = max(1, round(h * PRINT_WIDTH / w))
    img = img.resize((PRINT_WIDTH, new_h), Image.Resampling.LANCZOS)

    # Grayscale → 1-bit with Floyd-Steinberg dithering
    img = img.convert('L')
    img = img.convert('1', dither=Image.Dither.FLOYDSTEINBERG)

    # PIL '1' tobytes(): bit=1 means white. ESC/POS: bit=1 means black dot. → invert.
    raw = bytes(b ^ 0xFF for b in img.tobytes())

    buf = bytearray(_INIT)

    offset = 0
    while offset < new_h:
        block_h = min(MAX_LINES_PER_BLOCK, new_h - offset)
        buf += b'\x1d\x76\x30\x00'                          # GS v 0, normal scale
        buf += bytes([BYTES_PER_LINE & 0xFF, BYTES_PER_LINE >> 8])  # xL, xH
        buf += bytes([block_h & 0xFF, block_h >> 8])         # yL, yH
        start = offset * BYTES_PER_LINE
        buf += raw[start: start + block_h * BYTES_PER_LINE]
        offset += block_h

    buf += _FOOTER
    return bytes(buf)
