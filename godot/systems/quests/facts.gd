extends RefCounted
## The facts quests check (a portable module, ADR 0002): flags, the player's items, and what was handed
## to whom. A small store with no scene and no server; the game (or the console) changes it, and
## quests read it. A fuller game can swap in its own inventory as long as it answers the same calls.

var flags: Dictionary = {}  # name -> value (String, bool or number)
var items: Dictionary = {}  # item -> how many the player carries
var given: Dictionary = {}  # "person:item" -> how many were handed over


func set_flag(name: String, value = true) -> void:
	flags[name] = value


func clear_flag(name: String) -> void:
	flags.erase(name)


func flag(name: String):
	return flags.get(name, null)


func count(item: String) -> int:
	return int(items.get(item, 0))


func add_item(item: String, n: int = 1) -> void:
	items[item] = maxi(0, count(item) + n)
	if items[item] == 0:
		items.erase(item)


## Hands n of an item to a person; false (and nothing moves) if the player hasn't enough.
func hand_over(item: String, to: String, n: int = 1) -> bool:
	if n <= 0 or count(item) < n:
		return false
	add_item(item, -n)
	var key := to + ":" + item
	given[key] = int(given.get(key, 0)) + n
	return true


func given_count(item: String, to: String) -> int:
	return int(given.get(to + ":" + item, 0))


func to_dict() -> Dictionary:
	return {"flags": flags.duplicate(), "items": items.duplicate(), "given": given.duplicate()}


func from_dict(d: Dictionary) -> void:
	flags = d.get("flags", {}).duplicate()
	items = {}
	for k in d.get("items", {}):
		items[k] = int(d["items"][k])
	given = {}
	for k in d.get("given", {}):
		given[k] = int(d["given"][k])
