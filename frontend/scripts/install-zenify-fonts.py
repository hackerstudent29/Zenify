"""Install the eight supplied fonts locally, excluding Catamaran."""
from pathlib import Path
import sys, zipfile
NAMES = ["SF-Pro-Text-Regular.otf", "SF-Pro-Text-Medium.otf", "SF-Pro-Text-Semibold.otf", "SF-Pro-Text-Bold.otf", "SF-Pro-Display-Bold.otf", "TamilSangamMN.ttf", "TamilSangamMN-Bold.ttf", "SF-Arabic.ttf"]
if len(sys.argv) != 2:
    raise SystemExit("Usage: python scripts/install-zenify-fonts.py PATH_TO_FONT_PACK.zip")
with zipfile.ZipFile(sys.argv[1]) as z:
    entries = {n.replace("\\", "/").rsplit("/", 1)[-1]: n for n in z.namelist()}
    missing = [n for n in NAMES if n not in entries]
    if missing: raise SystemExit("Missing fonts: " + ", ".join(missing))
    data = {n: z.read(entries[n]) for n in NAMES}
    for n, b in data.items():
        if b[:4] not in (b"OTTO", b"\x00\x01\x00\x00", b"true"): raise SystemExit("Invalid font: " + n)
    dest = Path(__file__).resolve().parents[1] / "public" / "fonts"
    dest.mkdir(parents=True, exist_ok=True)
    for n, b in data.items(): (dest / n).write_bytes(b)
print("Installed 8 fonts. Catamaran was not installed.")
