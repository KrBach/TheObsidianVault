extends "res://tests/test_case.gd"
## world/shelves.gd: what a shelf says it holds (main.js labelShelves, describe).

const Shelves := preload("res://world/shelves.gd")


func world() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(repo().path_join("tests/api_examples/world_owner.json")))["body"]


func test_the_servers_shelves_come_first() -> void:
	var w := world()
	var at := Shelves.label(w)
	eq(at["18,2"]["label"], w["vault_shelves"]["shelves"][0]["label"])
	eq(Shelves.describe(w, at, 18, 2), "shelf: an empty shelf")


func test_without_them_rows_take_the_theme_folders_in_order() -> void:
	var w := world()
	w.erase("vault_shelves")
	w["shelves"] = [{"name": "games", "notes": 12}, {"name": "archive", "notes": 3}, {"name": "Claude outputs", "notes": 2}]
	var at := Shelves.label(w)
	var first := ""
	for key in at:
		if at[key]["label"] == "games":
			first = key
			break
	check(first != "", "a row of shelves is games: %s" % str(at.values().map(func(i): return i["label"])))
	var xy: Array = first.split(",")
	check(Shelves.describe(w, at, int(xy[0]), int(xy[1])).ends_with(": games (12 notes)"), Shelves.describe(w, at, int(xy[0]), int(xy[1])))


func test_a_long_list_is_cut() -> void:
	var xs := range(30)
	check(Shelves.list_text(xs).ends_with("and 5 more"), Shelves.list_text(xs))
	eq(Shelves.list_text(["a", "b"]), "a, b")


func test_a_shelf_with_files_lists_them() -> void:
	var w := world()
	var at := {"18,2": {"label": "games", "notes": 2, "list": ["chess", "go"]}}
	eq(Shelves.describe(w, at, 18, 2), "shelf: games (2 notes). On it: chess, go.")
