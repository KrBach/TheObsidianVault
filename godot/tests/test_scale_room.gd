extends "res://tests/test_case.gd"
## ui/scale_room.gd and ui/scale_guide.json: the grey-box room for the scale guide.

const ScaleRoom := preload("res://ui/scale_room.gd")


func test_the_guide_has_now_and_proposed_with_the_same_numbers() -> void:
	var r := ScaleRoom.new()
	check(r.sets.has("now") and r.sets.has("proposed"), "both sets")
	var a: Array = r.sets["now"].keys()
	var b: Array = r.sets["proposed"].keys()
	a.sort()
	b.sort()
	eq(a, b, "the same keys in both")
	var p: Dictionary = r.sets["proposed"]
	check(p["door"] > p["figure"] and p["wall"] >= p["door"], "a figure clears the door, the door fits the wall")
	r.free()


## A seat per cell (Kristian, 8 Dec): the chair, two on the small couch, three on the long one, two on the bench.
func test_proposed_couches_and_benches_seat_one_per_cell() -> void:
	var r := ScaleRoom.new()
	eq(r.seats().size(), 8, "proposed: 1 + 2 + 3 + 2 seats")
	r.use("now")
	eq(r.seats().size(), 4, "now: one seat each")
	r.free()


func test_walking_stops_at_furniture_and_walls_but_not_seats() -> void:
	var r := ScaleRoom.new()
	check(not r.walkable(Vector2i(2, 0)), "the desk")
	check(not r.walkable(Vector2i(-1, 3)), "past the wall")
	check(not r.walkable(r.tally_seat()), "Tally's seat is taken")
	check(r.walkable(Vector2i(6, 3)), "a free seat on the long couch")
	r.free()
