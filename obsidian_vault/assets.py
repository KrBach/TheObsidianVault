"""Drop-in sprites: the PNGs in web/assets/ that the browser may load (docs/tile-spec.md).

The browser only requests files on this list, so a tile with no file never causes a failed
request. Names follow the tile spec: a tile id from world/tiles.json plus ".png", lower case.
"""

from __future__ import annotations

import re
from pathlib import Path

ASSET_DIR = Path(__file__).resolve().parents[1] / "web" / "assets"
NAME = re.compile(r"^[a-z0-9_]+\.png$")


def list_assets(folder: Path = ASSET_DIR) -> list[str]:
    """File names in the folder that follow the naming convention, sorted. Never raises."""
    try:
        return sorted(p.name for p in folder.iterdir() if p.is_file() and NAME.match(p.name))
    except OSError:
        return []
