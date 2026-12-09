extends RefCounted
## A character's idle fidgets (art/characters/<name>/fidgets.json and fidgets/<fidget>/<facing>_fN.png):
## which one plays and which of its frames shows, worked out from the clock alone like frames.gd, so a
## picture taken at a given time is always the same. Time runs in windows ("window" seconds); in each one
## a fidget starts at a point between "start" seconds in, picked by the window's hash from the fidgets
## the facing has. Tally's (9 Dec): a window of 30 s and a start 2-12 s in, so one every 20-40 s, and
## none at time 0, so test pictures show the standing picture. Frame 0 of an order is the standing picture.
## "offset" shifts the windows later by that many seconds, so two characters with the same window can be
## kept out of step (Vellum's 15 s against Tally's 0: Vellum starts 17-27 s into Tally's window).


## The fidget and frame showing at time t: [fidget name, frame number], or [] for none (the standing
## picture). `clips`: fidget name -> {"order": [...], "hold": {"<frame>": seconds}} for one facing.
static func pick(t: float, seed: int, clips: Dictionary, spec: Dictionary) -> Array:
	if clips.is_empty() or t < 0.0:
		return []
	var window := float(spec.get("window", 30.0))
	var start: Array = spec.get("start", [2, 12])
	var offset := float(spec.get("offset", 0.0))
	if t < offset:
		return []
	var k := floori((t - offset) / window)
	var h := absi(hash([seed, k]))
	var begins := offset + k * window + float(start[0]) + float(h % 1000) / 1000.0 * (float(start[1]) - float(start[0]))
	if t < begins:
		return []
	var names := clips.keys()
	names.sort()
	var name: String = names[(h / 1000) % names.size()]
	var clip: Dictionary = clips[name]
	var hold: Dictionary = clip.get("hold", {})
	var at := (t - begins) / (0.85 + float((h / 7919) % 1000) / 1000.0 * 0.3)  # each play 0.85x-1.15x as long
	for f in clip.get("order", []):
		at -= float(hold.get(str(int(f)), spec.get("frame", 0.15)))
		if at < 0.0:
			return [name, int(f)]
	return []


## How long a fidget lasts at its usual pace, in seconds (each play takes 0.85x to 1.15x this: a body's
## timing is never exact).
static func length(clip: Dictionary, spec: Dictionary) -> float:
	var hold: Dictionary = clip.get("hold", {})
	var total := 0.0
	for f in clip.get("order", []):
		total += float(hold.get(str(int(f)), spec.get("frame", 0.15)))
	return total
