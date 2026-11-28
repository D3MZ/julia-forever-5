"""Losslessly compress selected native Tachikoma PNG exports for review."""

import hashlib
import json
import sys
from pathlib import Path

from PIL import Image, __version__ as pillow_version


PREVIEWS = {
    "cpu": "terminal-wide-cpu-live.png",
    "narrow": "terminal-narrow-selection.png",
    "presentation": "terminal-wide-presentation-replaced.png",
    "provider": "terminal-wide-new-provider-response.png",
}


def compact(directory):
    previews = []
    for name, filename in PREVIEWS.items():
        source = directory / filename
        destination = directory / f"preview-{name}.png"
        with Image.open(source) as original:
            original.save(destination, format="PNG", optimize=True, compress_level=9)
            with Image.open(destination) as preview:
                assert (preview.mode, preview.size, preview.tobytes()) == (
                    original.mode,
                    original.size,
                    original.tobytes(),
                ), f"Pixel data changed in {destination}"
        previews.append(
            {
                "source": source.name,
                "preview": destination.name,
                "source_bytes": source.stat().st_size,
                "preview_bytes": destination.stat().st_size,
                "source_sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
                "preview_sha256": hashlib.sha256(destination.read_bytes()).hexdigest(),
                "pixels_identical": True,
            }
        )
    report = {"pillow": pillow_version, "previews": previews}
    (directory / "previews.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    compact(Path(sys.argv[1] if len(sys.argv) > 1 else "evidence/terminal"))
