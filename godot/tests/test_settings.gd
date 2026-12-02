extends "res://tests/test_case.gd"
## ui/settings.gd: what Save sends and what it says after (the old browser client's settings.js).

const Settings := preload("res://ui/settings.gd")


func test_what_save_sends() -> void:
	eq(Settings.request_body(" ~/Vault ", "", "safari", "", "15", ""),
		{"core_dir": "~/Vault", "work_dir": "", "browser": "safari", "idle_minutes": 30, "block_budget": 15.0})
	eq(Settings.request_body("~/V", "", "off", "0", "", "2.5")["idle_minutes"], 0)
	eq(Settings.request_body("~/V", "", "off", "lots", "", ""), {"error": "Idle minutes: not a number."})


func test_a_folder_is_found_or_not() -> void:
	eq(Settings.mark({"path": "", "exists": false}), "not set")
	eq(Settings.mark({"path": "~/V", "exists": true}), "✓ found")
	eq(Settings.mark({"path": "~/V", "exists": false}), "✗ not found on this computer")


func test_what_saving_says() -> void:
	eq(Settings.saved_text({"changed": [], "notes": []}), "Nothing changed.")
	eq(Settings.saved_text({"changed": ["browser"], "notes": ["Chrome must be running."]}), "Saved. Chrome must be running.")
	check(Settings.saved_text({"changed": ["core_dir"]}).contains("new vault"), "a new vault")
