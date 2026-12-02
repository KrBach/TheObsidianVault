extends "res://tests/test_case.gd"
## The owner sits and lies down (world_view.gd rest_key, rest_at, settle_player; main.js restKey).

const WorldView := preload("res://world/world_view.gd")
const Menu := preload("res://world/context_menu.gd")
const Poses := preload("res://world/poses.gd")

var said := []


func view() -> Node2D:
	var ex = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))
	var v = WorldView.new()
	v.set_world(ex["body"], repo().path_join("art"))
	v.place_player(Vector2i(41, 12))
	said = []
	v.on_log = func(t: String): said.append(t)
	return v


func how(v: Node2D) -> String:
	return str(v.player["pose"].get("how", ""))


## Walk the path at once (the frames do it in the game).
func arrive(v: Node2D) -> void:
	if not v.player["path"].is_empty():
		var end: Vector2i = v.player["path"][-1]
		v.player.merge({"x": end.x, "y": end.y, "path": []}, true)
	v.settle_player()


func test_x_sits_on_the_floor_and_again_gets_up() -> void:
	var v := view()
	check(Poses.can_pose(v.world, 23, 5, "sit"), "the floor by the pool takes sitting")
	eq(v.rest_key("sit"), "")
	eq(how(v), "sit")
	check(said[-1].begins_with("You sit down on the floor"), str(said))
	v.rest_key("sit")
	eq(how(v), "")
	eq(said[-1], "You get up.")
	v.free()


func test_z_lies_down_and_a_step_gets_up() -> void:
	var v := view()
	v.rest_key("lie")
	eq(how(v), "lie")
	check(v.step(1, 0) or v.step(-1, 0) or v.step(0, 1) or v.step(0, -1), "a free step")
	eq(how(v), "", "a step gets up")
	v.free()


func test_stopping_on_a_seat_sits_unless_you_just_got_up() -> void:
	var v := view()
	v.place_player(Vector2i(49, 14))  # the chair by the still pool
	v.settle_player()
	eq(how(v), "sit")
	v.get_up()
	v.settle_player()
	eq(how(v), "", "getting up on a seat is not undone")
	v.free()


func test_the_menu_lies_you_down_on_the_couch() -> void:
	var v := view()
	var m := Menu.options(v, Vector2i(39, 14))
	var opt = m["opts"].filter(func(o): return o[0] == "Lie down on the couch")
	eq(opt.size(), 1, str(m["opts"].map(func(o): return o[0])))
	eq(v.rest_at(Vector2i(39, 14), "lie"), "")
	arrive(v)
	eq(how(v), "lie")
	check(said[-1].begins_with("You lie down"), str(said))
	var mine := Menu.options(v, Vector2i(39, 14))
	eq(mine["head"], "You, lying")
	check(mine["opts"].any(func(o): return o[0] == "Get up"), "Get up")
	check(not mine["opts"].any(func(o): return o[0] == "Lie down on the couch"), "not lying down again")
	v.free()


func test_tally_hears_the_owners_posture() -> void:
	var v := view()
	v.place_player(Vector2i(49, 14))
	v.settle_player()
	check(Poses.pose_text(v.world, v.player).begins_with("sitting "), Poses.pose_text(v.world, v.player))
	v.free()
