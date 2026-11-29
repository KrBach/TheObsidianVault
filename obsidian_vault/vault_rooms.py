"""Rooms that show the real vault: the Library's shelves, the Archive's shelves and the Graph Room.

Read-only. Everything here lists folders, counts and reads .md files in the vault folder from the
local settings (cfg.core_dir); nothing is ever written to the vault. Only the owner's game gets
this; a guest keeps the closed shelves of persona.guest_shelves.

- Library: one shelf per theme folder, a folder that holds `<folder>-index.md`. Largest first. When
  there are more themes than shelves, the last shelf is "more" and lists the rest.
- Archive: the files in archive/, one stretch of shelf each, in name order.
- Graph Room: INDEX.md and the theme indexes hang on the room's note nodes, and the links between
  them (Markdown links and [[wikilinks]]) are drawn as edges. Only that top layer, to stay small.
"""

from __future__ import annotations

import hashlib
import re
from pathlib import Path
from urllib.parse import unquote

SHELF_COLOURS = ["#c98a5a", "#7fb07a", "#c0a050", "#6a9ad0", "#b07ac0", "#d07070", "#70c0c0", "#a0a0a0"]
ARCHIVE_COLOURS = ["#8a7a5a", "#6a7a8a"]  # alternate, so neighbouring files read as separate stretches
EDGE_CHARS = "-|\\/"
FLOOR_CHARS = ".,"
MD_LINK = re.compile(r"\[[^\]]*\]\(<?([^)>#]+?\.md)>?(?:#[^)]*)?\)")
WIKI_LINK = re.compile(r"\[\[([^\]|#]+)")


def _hidden(p: Path, root: Path) -> bool:
    return any(part.startswith((".", "_")) for part in p.relative_to(root).parts)


def themes(root: Path) -> list[dict]:
    """Theme folders (those with a <name>-index.md), largest first, with their notes' names."""
    out = []
    for d in sorted(root.iterdir()):
        if not d.is_dir() or d.name.startswith((".", "_")) or not (d / f"{d.name}-index.md").is_file():
            continue
        notes = sorted(str(p.relative_to(d).with_suffix("")) for p in d.rglob("*.md") if not _hidden(p, root))
        out.append({"name": d.name, "notes": len(notes), "list": notes})
    out.sort(key=lambda t: (-t["notes"], t["name"]))
    return out


def library(root: Path, slots: int) -> list[dict]:
    """What goes on `slots` shelves: the largest themes, and a 'more' shelf when they do not fit."""
    ts = themes(root)
    if slots <= 0:
        return []
    if len(ts) <= slots:
        return ts
    keep, rest = ts[: slots - 1], ts[slots - 1:]
    more = {"name": "more", "more": True, "notes": sum(t["notes"] for t in rest),
            "list": [f"{t['name']} ({t['notes']} notes)" for t in rest]}
    return keep + [more]


def archive_files(root: Path) -> list[dict]:
    """The files in archive/ (top level), in name order, each with its title if the note has one."""
    d = root / "archive"
    if not d.is_dir():
        return []
    out = []
    for p in sorted(d.glob("*.md")):
        out.append({"name": p.stem, "title": _title(p) or p.stem, "kb": round(p.stat().st_size / 1024, 1)})
    return out


def _title(p: Path) -> str:
    try:
        head = p.read_text(encoding="utf-8", errors="replace")[:2000]
    except OSError:
        return ""
    m = re.search(r"^title:\s*(.+)$", head, re.M) if head.startswith("---") else None
    if m:
        return m.group(1).strip().strip("\"'")
    m = re.search(r"^#\s+(.+)$", head, re.M)
    return m.group(1).strip() if m else ""


# ---------- placing them on the map ----------

def _runs(world: dict, ch: str, room_id: str) -> list[list[tuple[int, int]]]:
    """Horizontal runs of `ch` inside a room, top to bottom, left to right (the browser's order)."""
    room = next((r for r in world["rooms"] if r["id"] == room_id), None)
    if not room:
        return []
    rx, ry, w, h = room["rect"]
    runs = []
    for y in range(ry, min(ry + h, len(world["map"]))):
        row, x = world["map"][y], rx
        while x < min(rx + w, len(row)):
            if row[x] == ch:
                run = []
                while x < min(rx + w, len(row)) and row[x] == ch:
                    run.append((x, y))
                    x += 1
                runs.append(run)
            else:
                x += 1
    return runs


def shelves(world: dict, root: Path) -> dict:
    """Shelf infos and which cell shows which: {"shelves": [...], "at": {"x,y": index}}."""
    infos, at = [], {}
    lib_runs = _runs(world, "S", "library")
    for i, (run, t) in enumerate(zip(lib_runs, library(root, len(lib_runs)))):
        infos.append({"label": t["name"], "notes": t["notes"], "list": t["list"],
                      "colour": "#a0a0a0" if t.get("more") else SHELF_COLOURS[i % len(SHELF_COLOURS)], "room": "library"})
        for x, y in run:
            at[f"{x},{y}"] = len(infos) - 1
    for run in lib_runs[len(infos):]:  # fewer themes than shelves
        infos.append({"label": "an empty shelf", "notes": 0, "list": [], "colour": "#4a3a3a", "room": "library"})
        for x, y in run:
            at[f"{x},{y}"] = len(infos) - 1
    # Archive: the files spread over the runs, a stretch each; any that do not fit share a last 'more'.
    cells = [c for run in _runs(world, "A", "archive") for c in run]
    files = archive_files(root)
    if cells and files:
        if len(files) > len(cells):
            files = files[: len(cells) - 1] + [{"name": "more", "title": f"{len(files) - len(cells) + 1} more files",
                                                "list": [f["title"] for f in files[len(cells) - 1:]]}]
        per, extra = divmod(len(cells), len(files))
        i = 0
        for n, f in enumerate(files):
            size = per + (1 if n < extra else 0)
            infos.append({"label": f["title"], "file": f["name"], "kb": f.get("kb"), "list": f.get("list", []),
                          "colour": ARCHIVE_COLOURS[n % 2], "room": "archive"})
            for x, y in cells[i:i + size]:
                at[f"{x},{y}"] = len(infos) - 1
            i += size
    return {"shelves": infos, "at": at}


def _links(p: Path, root: Path) -> set[str]:
    """The vault-relative paths (without .md) and bare names a note links to."""
    try:
        text = p.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return set()
    out = set()
    for target in MD_LINK.findall(text):
        q = (p.parent / unquote(target.strip())).resolve()
        try:
            out.add(str(q.relative_to(root.resolve()).with_suffix("")))
        except ValueError:
            continue  # outside the vault (another vault, say)
    for name in WIKI_LINK.findall(text):
        if "::" not in name:  # work::Note points into another vault
            out.add(name.strip().removesuffix(".md"))
    return out


def graph_notes(root: Path, slots: int) -> tuple[list[str], list[tuple[str, str]]]:
    """INDEX.md plus the largest theme indexes (slots in all), and the links among them."""
    if slots <= 0 or not (root / "INDEX.md").is_file():
        return [], []
    notes = ["INDEX"] + [f"{t['name']}/{t['name']}-index" for t in themes(root)][: slots - 1]
    edges = set()
    for a in notes:
        targets = _links(root / f"{a}.md", root)
        for b in notes:
            if b != a and (b in targets or b.rsplit("/", 1)[-1] in targets):
                edges.add(tuple(sorted((a, b))))
    return notes, sorted(edges)


def _line(a: tuple[int, int], b: tuple[int, int]) -> list[tuple[int, int, str]]:
    """Cells strictly between a and b (Bresenham), each with the edge glyph for the step into it."""
    (x0, y0), (x1, y1) = a, b
    dx, dy = abs(x1 - x0), -abs(y1 - y0)
    sx, sy = (1 if x1 > x0 else -1), (1 if y1 > y0 else -1)
    err, x, y, out = dx + dy, x0, y0, []
    while (x, y) != (x1, y1):
        px, py = x, y
        e2 = 2 * err
        if e2 >= dy:
            err += dy
            x += sx
        if e2 <= dx:
            err += dx
            y += sy
        mx, my = x - px, y - py
        ch = "-" if my == 0 else "|" if mx == 0 else "\\" if mx == my else "/"
        out.append((x, y, ch))
    return out[:-1]


def graph(world: dict, root: Path) -> dict:
    """Hang the real notes on the Graph Room's nodes and redraw its edges from their links.

    Changes world["map"] in place (the copy sent to the browser, never a file). Returns
    {"nodes": {"x,y": {"name", "links"}}, "edges": [[a, b], ...]}."""
    room = next((r for r in world["rooms"] if r["id"] == "graph"), None)
    if not room:
        return {"nodes": {}, "edges": []}
    rx, ry, w, h = room["rect"]
    legend, rows = world["legend"], [list(r) for r in world["map"]]
    node_ch = next((c for c, v in legend.items() if v == "graph_node"), "o")
    cells = [(x, y) for y in range(ry, min(ry + h, len(rows))) for x in range(rx, min(rx + w, len(rows[y])))
             if rows[y][x] == node_ch]
    notes, edges = graph_notes(root, len(cells))
    if not notes:
        return {"nodes": {}, "edges": []}
    # INDEX in the middle of the room, the larger themes nearest it
    cx, cy = rx + w / 2, ry + h / 2
    cells.sort(key=lambda c: ((c[0] - cx) ** 2 + (c[1] - cy) ** 2, c[1], c[0]))
    hub = cells[0]
    cells = [hub] + sorted(cells[1:], key=lambda c: ((c[0] - hub[0]) ** 2 + (c[1] - hub[1]) ** 2, c[1], c[0]))
    where = dict(zip(notes, cells))
    for y in range(ry, min(ry + h, len(rows))):  # the built edges go; the real ones are drawn below
        for x in range(rx, min(rx + w, len(rows[y]))):
            if legend.get(rows[y][x]) == "graph_edge":
                rows[y][x] = "."
    for a, b in edges:
        for x, y, ch in _line(where[a], where[b]):
            if rows[y][x] in FLOOR_CHARS or legend.get(rows[y][x]) == "graph_edge":
                rows[y][x] = ch if ch in legend else rows[y][x]
    world["map"] = ["".join(r) for r in rows]
    links = {n: sorted({b for a, b in edges if a == n} | {a for a, b in edges if b == n}) for n in notes}
    nodes = {f"{x},{y}": {"name": n, "links": links[n]} for n, (x, y) in where.items()}
    return {"nodes": nodes, "edges": [list(e) for e in edges]}


def stamp(root: Path | None) -> str:
    """A short fingerprint of what these rooms show, so the browser can tell when the vault changed."""
    if not root or not root.is_dir():
        return ""
    h = hashlib.sha1()
    for d in sorted(root.iterdir()):
        if d.name.startswith((".", "_")):
            continue
        paths = [d] if d.is_file() else sorted(p for p in d.rglob("*.md") if not _hidden(p, root))
        for p in paths:
            if p.suffix == ".md":
                try:
                    h.update(f"{p.relative_to(root)}:{p.stat().st_mtime_ns}\n".encode())
                except OSError:
                    pass
    return h.hexdigest()[:16]


def apply(world: dict, root: Path | None) -> None:
    """Add the vault's rooms to the owner's world (shelves, graph, stamp). A missing vault adds nothing."""
    if not root or not root.is_dir():
        return
    world["vault_shelves"] = shelves(world, root)
    world["graph"] = graph(world, root)
    world["vault_stamp"] = stamp(root)
