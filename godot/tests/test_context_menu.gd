extends "res://tests/test_case.gd"
## world/context_menu.gd on the recorded world.

const WorldView := preload("res://world/world_view.gd")
const Menu := preload("res://world/context_menu.gd")


func view() -> Node2D:
	var ex = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))
	var v = WorldView.new()
	v.set_world(ex["body"], repo().path_join("art"))
	v.place_player(Vector2i(v.spawn_cell()))
	return v


func labels(m: Dictionary) -> Array:
	return m["opts"].map(func(o): return o[0])


func find(v: Node2D, id: String) -> Vector2i:
	for y in v.world["map"].size():
		for x in String(v.world["map"][y]).length():
			if v.id_at(x, y) == id:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func test_tally_can_be_talked_to_and_looked_at() -> void:
	var v := view()
	var m := Menu.options(v, Vector2i(v.tally["x"], v.tally["y"]))
	eq(m["head"], "Tally")
	check("Talk to Tally" in labels(m) and "Look at Tally" in labels(m), str(labels(m)))
	check(not labels(m).any(func(l): return l.begins_with("Walk here")), "not onto Tally")
	v.free()


func test_the_bell_rings_and_the_floor_walks() -> void:
	var v := view()
	var bell := find(v, "bell")
	check(bell.x >= 0, "a bell on the map")
	var m := Menu.options(v, bell)
	check("Ring the bell" in labels(m), str(labels(m)))
	check("Inspect the front desk bell" in labels(m), "inspect it: %s" % [labels(m)])
	check(not "Walk here" in labels(m), "solid: no walking onto it")
	var floor := Vector2i(v.player["x"], v.player["y"] - 2)
	check("Walk here" in labels(Menu.options(v, floor)), "the floor")
	check(labels(Menu.options(v, floor))[-1].begins_with("Look around"), "look around comes last")
	v.free()


func test_descriptions() -> void:
	var v := view()
	check(Menu.describe(v, find(v, "bell")).begins_with("The front desk bell. A small brass bell"), Menu.describe(v, find(v, "bell")))
	check(Menu.look_around(v, Vector2i(44, 8)).begins_with("The Hearth."), Menu.look_around(v, Vector2i(44, 8)))
	eq(Menu.options(v, Vector2i(-5, -5)), {}, "off the map")
	v.free()


## Tally's request (8 Dec): the word parser does the work. Vellum's menu is Look and Interact, with no
## separate pet, feed, play or call items.
func test_vellum_has_interact_and_no_separate_tends() -> void:
	const Residents := preload("res://world/residents.gd")
	var v := view()
	var r = Residents.new(v.world, {"player": v.player, "tally": v.tally}, 0.0, 1.8e12, 3)
	v.residents = r
	var m := Menu.options(v, Vector2i(r.cat["x"], r.cat["y"]))
	var n: String = r.cat_name
	eq(labels(m), ["Look at %s" % n, "Interact with %s…" % n])
	eq(m["opts"][1][1], "interact:cat")
	check(not m["opts"].any(func(o): return str(o[1]).begins_with("cat:")), "no pet, feed, play or call items")
	v.free()


## Tally's request (8 Dec): the desk moves. With it one step south, the desk still offers talking to
## Tally at their place behind it, and Vellum still finds it when the ledger is busy.
func test_a_moved_desk_still_works() -> void:
	const Residents := preload("res://world/residents.gd")
	var ex = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))
	var w: Dictionary = ex["body"]
	var map: Array = w["map"]
	var mid := Vector2i(-1, -1)
	for y in map.size():
		var x := String(map[y]).find("d")
		if x >= 0 and w["legend"].get("d") == "desk":
			mid = Vector2i(x, y)
			break
	check(mid.x >= 0, "the desk on the map")
	var row: String = map[mid.y]
	map[mid.y] = row.substr(0, mid.x - 1) + "..." + row.substr(mid.x + 2)
	var below: String = map[mid.y + 1]
	map[mid.y + 1] = below.substr(0, mid.x - 1) + "edD" + below.substr(mid.x + 2)
	w["tally"] = [mid.x, mid.y]  # the place behind it, one step south too
	var v = WorldView.new()
	v.set_world(w, repo().path_join("art"))
	v.place_player(Vector2i(mid.x, mid.y + 2))
	v.tally.merge({"x": mid.x, "y": mid.y}, true)
	var m := Menu.options(v, Vector2i(mid.x, mid.y + 1))
	check("Talk to Tally across the desk" in labels(m), str(labels(m)))
	var r = Residents.new(v.world, {"player": v.player, "tally": v.tally}, 0.0, 1.8e12, 3)
	var desks: Array = r.cells_where(func(c): return r.id_at(c) == "desk")
	eq(desks, [Vector2i(mid.x, mid.y + 1)], "Vellum finds the desk where it is now")
	v.free()


## The ghost test bench: the ghost can be looked at and talked to, on its own floor only.
func test_the_ghost_offers_look_and_interact_on_its_floor() -> void:
	var v := view()
	v.ghost = {"kind": "ghost", "x": 15, "y": 5, "rx": 15.0, "ry": 5.0, "level": -1, "moving": false}
	v.show_level(-1)
	var m := Menu.options(v, Vector2i(15, 5))
	eq(m.get("head", ""), "a ghost")
	eq(labels(m), ["Look at the ghost", "Interact with the ghost…", "Reputation…"])
	eq(m["opts"][1][1], "interact:ghost")
	v.show_level(0)
	check(Menu.options(v, Vector2i(15, 5)).get("head", "") != "a ghost", "not on the ground floor")
	v.free()
