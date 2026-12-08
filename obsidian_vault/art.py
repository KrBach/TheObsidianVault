"""Art versions: candidate art kept side by side and swapped in live (docs/tile-spec.md, "Art versions").

A version is a folder art/assets/candidates/<piece>/<version>/ holding a version.json and its files,
named as the game loads them (fireplace.png, fireplace_f1.png, fireplace_side_glow.png…):

    {"title": "Joined, moving fire", "note": "…", "tiles": ["fireplace", "fireplace_side", ...],
     "preview": "preview.png", "light": {"fireplace": {"color": "#ff8a2a"}}}

`tiles` (default: [piece]) are the tile ids the version draws. Choosing it replaces every file those
tiles have in art/assets/ (and in any other version) with the version's own; choosing "drawn" leaves
them with no file (the game's drawn shape); no choice keeps art/assets/ as it is. The choice per
piece is saved in <state_dir>/art.json, so OWNER or Tally can swap and swap back at any time, and
nothing is ever thrown away. Walls and floor can also be chosen per room (Tally's request, 8 Dec):
<state_dir>/art-rooms.json, {room id: {piece: version}}; a room without its own choice shows the
vault-wide one. `light` (optional), per tile id, changes that tile's light (iso.light) while
the version is chosen, so a warm lantern on the lamp post lights warm, not green. Other files in candidates/ (loose tries, contact sheets) are not versions.
"""

from __future__ import annotations

import json
import re
from pathlib import Path

from .assets import ASSET_DIR, NAME, list_assets
from .atomic import write_text

CANDIDATES = ASSET_DIR / "candidates"
DRAWN = "drawn"  # the choice that shows no file at all
ROOM_PIECES = ("walls", "floor")  # the pieces a room can choose for itself
VERSION_ID = re.compile(r"^[a-z0-9][a-z0-9_-]{0,40}$")


class ArtError(Exception):
    pass


def _file_tile(name: str, tiles: list[str]) -> bool:
    """Whether a file name belongs to one of these tile ids: the sprite, its frames (_f1, _r2), its
    floor variants (_v1) and their masks (_glow)."""
    for t in tiles:
        if re.fullmatch(re.escape(t) + r"(_[frv]\d+)?(_glow)?\.png", name):
            return True
    return False


def versions(folder: Path = CANDIDATES) -> dict:
    """{piece: [{id, title, note, tiles, preview, files}]} for every version folder, sorted."""
    out: dict = {}
    try:
        pieces = sorted(p for p in folder.iterdir() if p.is_dir())
    except OSError:
        return out
    for piece in pieces:
        for v in sorted(p for p in piece.iterdir() if p.is_dir()):
            try:
                meta = json.loads((v / "version.json").read_text(encoding="utf-8"))
            except (OSError, ValueError):
                continue
            if not VERSION_ID.match(v.name):
                continue
            tiles = [str(t) for t in meta.get("tiles") or [piece.name]]
            files = sorted(f.name for f in v.iterdir() if f.is_file() and NAME.match(f.name) and _file_tile(f.name, tiles))
            preview = str(meta.get("preview", ""))
            light = meta.get("light") if isinstance(meta.get("light"), dict) else {}
            out.setdefault(piece.name, []).append({
                "id": v.name, "title": str(meta.get("title", v.name)), "note": str(meta.get("note", "")),
                "tiles": tiles, "files": files,
                "lights": {str(t): dict(l) for t, l in light.items() if t in tiles and isinstance(l, dict)},
                "preview": f"assets/candidates/{piece.name}/{v.name}/{preview}" if preview and (v / preview).is_file() else "",
            })
    return out


class ArtChoice:
    """Which version each piece shows: <state_dir>/art.json, {piece: version id or "drawn"}."""

    def __init__(self, state_dir: Path):
        self.file = Path(state_dir) / "art.json"
        self.rooms_file = Path(state_dir) / "art-rooms.json"

    def get(self) -> dict:
        try:
            data = json.loads(self.file.read_text(encoding="utf-8"))
            return {str(k): str(v) for k, v in data.items()} if isinstance(data, dict) else {}
        except (OSError, ValueError):
            return {}

    def version(self) -> float:
        out = 0.0
        for f in (self.file, self.rooms_file):
            try:
                out = max(out, f.stat().st_mtime_ns / 1e9)
            except OSError:
                pass
        return out

    def rooms(self) -> dict:
        """{room id: {piece: version}}: the rooms that chose their own walls or floor."""
        try:
            data = json.loads(self.rooms_file.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return {}
        if not isinstance(data, dict):
            return {}
        return {str(r): {str(p): str(v) for p, v in c.items() if p in ROOM_PIECES} for r, c in data.items() if isinstance(c, dict)}

    def set_room(self, room: str, piece: str, version: str, room_ids, folder: Path = CANDIDATES) -> str:
        """Choose the walls or floor for one room ("" to follow the vault-wide choice again). Raises
        ArtError with the choices when the room, piece or version is not there."""
        rooms = sorted(set(room_ids))
        if room not in rooms:
            raise ArtError(f"no room '{room}'. Rooms: {', '.join(rooms)}.")
        if piece not in ROOM_PIECES:
            raise ArtError(f"a room can choose its own {' and '.join(ROOM_PIECES)} only, not '{piece}'. Leave out room to change '{piece}' everywhere.")
        have = versions(folder)
        ids = [v["id"] for v in have.get(piece, [])]
        if version and version not in ids:
            raise ArtError(f"'{piece}' has no version '{version}'. Its versions: {', '.join(ids) or 'none'}, or '' to follow the vault-wide choice.")
        data = self.rooms()
        if version:
            data.setdefault(room, {})[piece] = version
        else:
            data.get(room, {}).pop(piece, None)
            if not data.get(room):
                data.pop(room, None)
        self.rooms_file.parent.mkdir(parents=True, exist_ok=True)
        write_text(self.rooms_file, json.dumps(data, indent=1, sort_keys=True) + "\n")
        if not version:
            return f"The {room} follows the vault-wide {piece} again."
        title = next(v["title"] for v in have[piece] if v["id"] == version)
        return f"The {room} has its own {piece} now: '{title}' ({version}). Other rooms keep theirs."

    def resolve_rooms(self, base: list[str] | None = None, folder: Path = CANDIDATES) -> dict:
        """{room id: {file name: path}}: the whole set of files for each room with its own choice, the
        vault-wide set with that room's walls or floor swapped in."""
        out = {}
        for room, choice in self.rooms().items():
            if choice:
                out[room] = self.resolve(base, folder, {**self.get(), **choice})
        return out

    def set(self, piece: str, version: str, folder: Path = CANDIDATES) -> str:
        """Choose a version for a piece ("" for art/assets/ as it is, "drawn" for no file). Returns
        what changed, in words; raises ArtError with the choices when there is no such version."""
        have = versions(folder)
        if piece not in have:
            raise ArtError(f"no versions for '{piece}'. Pieces with versions: {', '.join(have) or 'none'}.")
        ids = [v["id"] for v in have[piece]]
        if version not in ("", DRAWN) and version not in ids:
            raise ArtError(f"'{piece}' has no version '{version}'. Its versions: {', '.join(ids)}, or 'drawn', or '' for the installed art.")
        data = self.get()
        if version:
            data[piece] = version
        else:
            data.pop(piece, None)
        self.file.parent.mkdir(parents=True, exist_ok=True)
        write_text(self.file, json.dumps(data, indent=1, sort_keys=True) + "\n")
        if version == DRAWN:
            return f"The {piece} is drawn without a file now."
        if not version:
            return f"The {piece} shows the installed art (art/assets/) again."
        title = next(v["title"] for v in have[piece] if v["id"] == version)
        return f"The {piece} is now '{title}' ({version})."

    def resolve(self, base: list[str] | None = None, folder: Path = CANDIDATES, choice: dict | None = None) -> dict:
        """The files the game draws with: {file name: path under art/}. art/assets/ first, then each
        chosen version replaces (or, for "drawn", removes) the files of its tiles."""
        names = list_assets() if base is None else list(base)
        paths = {n: "assets/" + n for n in names}
        have = versions(folder)
        for piece, chosen in (self.get() if choice is None else choice).items():
            vs = have.get(piece, [])
            tiles = sorted({t for v in vs for t in v["tiles"]} | {piece})
            if chosen != DRAWN and chosen not in [v["id"] for v in vs]:
                continue  # the version was deleted: back to art/assets/
            for n in [n for n in paths if _file_tile(n, tiles)]:
                del paths[n]
            if chosen == DRAWN:
                continue
            v = next(v for v in vs if v["id"] == chosen)
            for f in v["files"]:
                paths[f] = f"assets/candidates/{piece}/{chosen}/{f}"
        return dict(sorted(paths.items()))

    def lights(self, folder: Path = CANDIDATES) -> dict:
        """{tile id: light fields} from the chosen versions that change their tile's light."""
        out: dict = {}
        have = versions(folder)
        for piece, chosen in self.get().items():
            v = next((v for v in have.get(piece, []) if v["id"] == chosen), None)
            if v:
                out.update(v["lights"])
        return out

    def apply_lights(self, world: dict, folder: Path = CANDIDATES) -> None:
        """Change the lights of the tiles whose chosen version says so (only tiles that give light)."""
        tiles = world.get("tiles", {})
        for tile, fields in self.lights(folder).items():
            iso = tiles.get(tile, {}).get("iso", {})
            if isinstance(iso.get("light"), dict):
                tiles[tile] = {**tiles[tile], "iso": {**iso, "light": {**iso["light"], **fields}}}

    def summary(self, folder: Path = CANDIDATES) -> dict:
        """For /api/art: {piece: {chosen, versions}}."""
        chosen = self.get()
        rooms = self.rooms()
        return {p: {"chosen": chosen.get(p, ""), "versions": vs, "rooms": {r: c[p] for r, c in sorted(rooms.items()) if p in c}}
                for p, vs in versions(folder).items()}
