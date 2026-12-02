extends RefCounted
## The vault's colours: a copy of PALETTE in the old browser client's palette.js. Any colour in a
## tile's `iso` block may name an entry here instead of a hex value.

const PALETTE := {
	"void": "#030206", "obsidian": "#07050c", "glass": "#0d0916", "stone": "#181026", "soot": "#0a0507",
	"ember": "#ff6a12", "emberHot": "#ffa030", "emberCore": "#ffe27a", "emberGlow": "#ff7a24", "candleGlow": "#ffa850",
	"ink": "#2d7dff", "inkBright": "#6cb4ff", "inkDeep": "#06143c", "inkGlow": "#2a6cff",
	"brass": "#f0b43a", "brassDark": "#7a5216", "brassGlow": "#ffc24a",
	"violet": "#9a5cff", "tally": "#3ff5df", "wine": "#5c0f24", "velvet": "#4a0f38",
	"wood": "#3e2212", "woodDark": "#26140a", "iron": "#1c1820", "steel": "#5a6070",
	"parchment": "#efe4c6", "parchmentDim": "#a89a78", "writing": "#3a3040", "skin": "#d9b48a",
	"pin": "#ff3a4a",
}


## A hex value or a palette name to a Color; magenta for anything unknown, as the browser does.
static func col(c) -> Color:
	var s := str(c) if c != null else ""
	if s != "" and not s.begins_with("#"):
		s = PALETTE.get(s, "#ff00ff")
	return Color(s) if s.begins_with("#") else Color("#ff00ff")


## Stable per-cell noise in [0, 1]: the same numbers as hash() in the old browser client's iso.js, which does its
## arithmetic in JavaScript doubles and 32-bit integers; this follows it step by step.
static func cell_hash(x: int, y: int) -> float:
	var h := _int32(float(x) * 374761393.0 + float(y) * 668265263.0)
	h = _int32(float(h ^ (_uint32(h) >> 13)) * 1274126177.0)
	return float((h ^ (_uint32(h) >> 16)) & 0xFFFFFFFF) / 4294967295.0


## JavaScript's ToInt32 / ToUint32 of a number.
static func _uint32(d) -> int:
	var t: float = floorf(d) if d >= 0 else ceilf(d)
	return int(fposmod(t, 4294967296.0))


static func _int32(d) -> int:
	var u := _uint32(d)
	return u - 4294967296 if u >= 2147483648 else u
