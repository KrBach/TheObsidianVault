extends "res://tests/test_case.gd"
## The errand imp in world/residents.gd (denizens.js): out with a brief, back with a report, fetching Brass.

const Residents := preload("res://world/residents.gd")
const CLOCK := 1_800_000_000_000.0

var said := []


func make() -> RefCounted:
	var w: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))["body"]
	var r = Residents.new(w, {"player": {"x": 26, "y": 13}, "tally": {"x": 26, "y": 3}}, 0.0, CLOCK, 3)
	said = []
	r.on_log = func(t: String): said.append(t)
	return r


## Step the imp until it hides again (or a minute goes by); returns the time.
func run_imp(r: RefCounted, t: float) -> float:
	for i in 400:
		t += 150.0
		r.imp_step(t)
		if r.imp["hidden"]:
			break
	return t


func test_an_errand_sends_it_out_of_the_door() -> void:
	var r := make()
	r.errand_out({"id": "e1", "title": "Compare two lamps", "kind": "research"})
	r.imp_step(0.0)
	check(not r.imp["hidden"], "it comes out")
	eq(Vector2i(r.imp["x"], r.imp["y"]), r.desk_side(), "from Tally's desk")
	check(said[-1].contains("Compare two lamps") and said[-1].contains("runs for the door"), str(said))
	run_imp(r, 0.0)
	check(r.imp["hidden"], "gone out")
	check(r.imp_text() == "", "nothing to tell once gone")


func test_a_report_comes_in_and_goes_on_the_board() -> void:
	var r := make()
	r.errand_back({"id": "e1", "title": "Compare two lamps", "status": "done"})
	r.imp_step(0.0)
	eq(Vector2i(r.imp["x"], r.imp["y"]), r.exit_in(), "in by the door")
	check(r.imp["carrying"], "with the report")
	check(r.imp_text().contains("notice board"), r.imp_text())
	run_imp(r, 0.0)
	check(said.any(func(s): return s.contains("slaps the report onto the notice board")), str(said))
	check(r.imp["hidden"], "and away")


func test_a_code_errand_fetches_brass() -> void:
	var r := make()
	var told := []
	r.on_brass_fetched = func(e: String): told.append(e)
	r.brass_live = true
	r.brass_step(0.0)  # he appears somewhere to potter
	r.errand_out({"id": "c1", "title": "Fix the clock", "kind": "code"})
	r.imp_step(0.0)
	check(r.imp["hidden"], "a code errand is not run out: Brass's")
	r.brass_set({"present": true, "errand": "c1", "title": "Fix the clock", "stage": "fetching", "goes": "wait"})
	r.brass_step(150.0)
	eq(told, [], "not told before the imp reaches him")
	r.imp_step(150.0)
	check(said.any(func(s): return s.contains("fetch Brass")), str(said))
	run_imp(r, 150.0)
	eq(told, ["c1"], "told once the imp reached him")
