extends "res://tests/test_case.gd"
## The vault's floors (world/floors.gd) and everyone on the stairs: the owner, Tally and Vellum, on the
## recorded world (the ground floor, and the cellar under the Hearth: stairs at (55,25) <-> (1,1)).

const Floors := preload("res://world/floors.gd")
const WorldView := preload("res://world/world_view.gd")
const TallyMind := preload("res://world/tally_mind.gd")
const Residents := preload("res://world/residents.gd")
const Main := preload("res://main.gd")
const CLOCK := 1_800_000_000_000.0


func world() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))["body"]


## Three floors in a column: an attic over the ground floor, a cellar under it.
func tower() -> Dictionary:
	return {"level": 0, "map": ["#####", "#<.>#", "#####"], "legend": {"#": "wall", ".": "floor", "<": "stairs_up", ">": "stairs_down"},
		"tiles": {"wall": {"solid": true}, "floor": {}, "stairs_up": {}, "stairs_down": {}},
		"levels": [{"level": 1, "name": "The Attic", "map": ["####", "#.>#", "####"], "rooms": []},
			{"level": -1, "name": "The Cellar", "map": ["####", "#<.#", "####"], "rooms": []}],
		"stairs": [{"at": [1, 1], "level": 0, "to": [1, 1], "to_level": 1}, {"at": [2, 1], "level": 1, "to": [2, 1], "to_level": 0},
			{"at": [3, 1], "level": 0, "to": [2, 1], "to_level": -1}, {"at": [1, 1], "level": -1, "to": [2, 1], "to_level": 0}]}


func test_every_level_is_a_floor_of_its_own() -> void:
	var f := Floors.all(world())
	eq(f.keys().size(), 3, "the ground floor, the cellar and the Atelier")
	eq(f[-1]["level"], -1)
	eq(String(f[-1]["map"][1])[1], "<", "the cellar's own map, with the stairs up")
	check(not f[-1].has("tally_posts"), "the ground floor's own cells stay on the ground floor")
	eq(Floors.name_of(world(), -1), "The Cellar")
	eq(Floors.name_of(world(), 0), "the ground floor")


func test_the_way_between_floors_goes_through_the_middle() -> void:
	var w := tower()
	eq(Floors.flights_toward(w, 0, 1).map(func(s): return s["at"]), [[1, 1]], "up")
	eq(Floors.flights_toward(w, -1, 1).map(func(s): return s["at"]), [[1, 1]], "from the cellar to the attic: up to the ground floor first")
	eq(Floors.flights_toward(w, 1, 1), [], "already there")
	eq(Floors.apart_word(0, 1), "upstairs")
	eq(Floors.apart_word(1, -1), "2 floors down")


func test_the_owner_steps_onto_the_stairs_and_the_view_goes_down() -> void:
	var v = WorldView.new()
	v.set_world(world(), repo().path_join("art"))
	v.place_player(Vector2i(54, 25))
	var said := []
	v.on_log = func(t: String): said.append(t)
	check(v.step(1, 0), "onto the stairs")
	eq(v.player["level"], -1)
	eq(Vector2i(v.player["x"], v.player["y"]), Vector2i(2, 1), "on the landing")
	eq(v.shown, -1, "the cellar is drawn")
	eq(v.room_at(2, 1).get("id", ""), "cellar")
	eq(said, ["You go down the stairs."])
	check(v.tally not in v.figures(), "Tally is upstairs: not drawn here")
	v.free()


func test_a_click_across_the_room_does_not_take_the_stairs_by_the_way() -> void:
	var v = WorldView.new()
	v.set_world(world(), repo().path_join("art"))
	v.place_player(Vector2i(54, 25))
	check(v.walk_to(Vector2i(55, 24)), "a way round")
	check(Vector2i(55, 25) not in v.player["path"], "not over the stairs: %s" % [v.player["path"]])
	v.free()


func test_tally_walks_down_to_a_place_in_the_cellar_and_back() -> void:
	var t := {"x": 44, "y": 4, "rx": 44.0, "ry": 4.0, "level": 0}
	var p := {"x": 44, "y": 34, "level": 0}
	var m = TallyMind.new(world(), t, p, 7)
	var said := []
	m.on_log = func(s: String): said.append(s)
	check(m.send(Vector2i(6, 2), "by the cellar table", "cellar", "to look at the scrap", 0, 1000, false, -1), "a way down")
	check(m.via_stairs, "the path ends on the stairs")
	var now := 1000.0
	for i in 200:
		now += TallyMind.STEP_MS
		m.tick(now)
		if m.path.is_empty():
			break
	eq(m.level(), -1, "in the cellar")
	eq(m.cell(), Vector2i(6, 2), "at the place")
	eq(m.arrival_due.get("level"), -1, "the arrival check-in says which floor")
	eq(m.tick_request(now, "", "")["tally"]["level"], -1)
	eq(m.snapshot(now, 0)["level"], -1)
	check(said.is_empty(), "the owner was not there to see it: %s" % [said])
	check(m.send(Vector2i(44, 4), "at the desk", "hearth", "back to work", 0, now, false, 0), "a way back up")
	for i in 200:
		now += TallyMind.STEP_MS
		m.tick(now)
		if m.path.is_empty():
			break
	eq([m.level(), m.cell()], [0, Vector2i(44, 4)], "back at the desk")


func test_tally_follows_the_owner_downstairs() -> void:
	var t := {"x": 52, "y": 24, "rx": 52.0, "ry": 24.0, "level": 0}
	var p := {"x": 5, "y": 3, "level": -1}
	var m = TallyMind.new(world(), t, p, 7)
	m.set_doing("follow", "keeping OWNER company", 1000, {"firm_until": 1_000_000.0})
	var now := 1000.0
	for i in 60:
		now += TallyMind.STEP_MS
		m.tick(now)
	eq(m.level(), -1, "down the stairs after them")
	check(maxi(absi(m.cell().x - 5), absi(m.cell().y - 3)) <= 2, "beside the owner: %s" % m.cell())


func test_vellum_goes_down_after_someone_it_likes() -> void:
	var w := world()
	var ppl := {"player": {"x": 5, "y": 3, "level": -1}, "tally": {"x": 44, "y": 4, "level": 0}}
	var r = Residents.new(w, ppl, 0.0, CLOCK, 3)
	r.cat["affinity"] = {"player": 0.9, "tally": 0.1}
	r.cat.merge({"x": 53, "y": 24, "rx": 53.0, "ry": 24.0}, true)
	check(r.go({"at": Vector2i(5, 3), "level": -1, "perch": true, "near_only": true, "watch": "player", "fav": true}, 0.0), "a way down")
	var t := 0.0
	for i in 400:
		t += 150.0
		r.cat_step(t, CLOCK + t, false)
		if r.cat_level() == -1 and r.cat["path"].is_empty():
			break
	eq(r.cat_level(), -1, "in the cellar")
	check(Residents.dist(r.cat_cell(), Vector2i(5, 3)) <= 1, "by the owner: %s" % r.cat_cell())
	eq(r.snapshot()["level"], -1)
	check("The Cellar" in r.cat_text(Vector2i(44, 4), CLOCK, 0) and "downstairs from you" in r.cat_text(Vector2i(44, 4), CLOCK, 0),
			r.cat_text(Vector2i(44, 4), CLOCK, 0))


func test_tallys_line_names_the_floor_and_which_way() -> void:
	eq(Main.tile_text({"x": 3, "y": 4, "level": -1}, "The Cellar"), "at (3,4), level -1 (The Cellar)")
	eq(Main.apart_text({"x": 3, "y": 4, "level": -1}, {"x": 44, "y": 4, "level": 0}), "downstairs from you")


func test_the_atelier_is_up_the_stairs_in_the_hearth() -> void:
	var v = WorldView.new()
	v.set_world(world(), repo().path_join("art"))
	v.place_player(Vector2i(34, 25))
	check(v.step(-1, 0), "onto the stairs up")
	eq([v.shown, v.room_at(v.player["x"], v.player["y"]).get("id", "")], [1, "atelier"])
	check(v._lights.filter(func(l): return l["kind"] == "daylight").size() >= 5, "the windows and the skylight give daylight")
	v.free()


func test_upstairs_walls_are_a_thin_shell() -> void:
	var legend := {"#": "wall", "Q": "window", ".": "floor"}
	var m := Floors.shell(["#####", "##Q##", "##.##", "#####", "#####"], legend)
	eq(m, ["     ", " #Q# ", " #.# ", " ### ", "     "], "only the walls around the floor stay")
	var at: Array = Floors.all(world())[1]["map"]
	eq(String(at[0])[0], " ", "the Atelier's corner is open dark")
	eq(String(at[1])[9], "Q", "its windows stay")
	eq(String(at[2])[5], "#", "a wall that touches floor diagonally stays")


func test_the_bell_calls_tally_up_from_the_cellar() -> void:
	var t := {"x": 6, "y": 2, "rx": 6.0, "ry": 2.0, "level": -1}
	var p := {"x": 43, "y": 34, "level": 0}  # beside the bell in the Entrance Hall
	var m = TallyMind.new(world(), t, p, 7)
	eq(m.answer_bell(1000, false), "Somewhere in the vault, Tally looks up and starts walking.")
	eq(m.doing["kind"], "go")
	check(m.doing["firm_until"] > 1000 + 60000, "a check-in does not send Tally off again at once")
	var now := 1000.0
	for i in 300:
		now += TallyMind.STEP_MS
		m.tick(now)
		if m.path.is_empty() and m.level() == 0:
			break
	eq(m.level(), 0, "up the stairs")
	check(maxi(absi(m.cell().x - 43), absi(m.cell().y - 34)) <= 1, "beside the owner: %s" % m.cell())
	eq(m.answer_bell(now, true), "Tally is right beside you.")


func test_each_floor_is_drawn_once_and_kept_for_the_stairs() -> void:
	var v = WorldView.new()
	v.set_world(world(), repo().path_join("web"))
	var chunks := func(): return v.get_children().filter(func(n): return n is WorldView.FloorChunk)
	var ground: int = chunks.call().size()
	check(ground > 1, "the ground floor in bands: %d" % ground)
	check(chunks.call().all(func(n): return n.show_behind_parent), "drawn under the rest")
	v.show_level(-1)
	var both: int = chunks.call().size()
	check(both > ground, "the cellar built on its first visit")
	v.show_level(0)
	eq(chunks.call().size(), both, "back upstairs: nothing built again")
	eq(chunks.call().filter(func(n): return n.visible).size(), ground, "only the floor shown is visible")
	check(v._special.all(func(c): return v.id_at(c.x, c.y) != "" and str(v.iso_of(v.id_at(c.x, c.y)).get("shape", "")) not in ["floor", "inlay", "glint"]), "the script lights only what is not plain floor")
	v.free()
