extends "res://tests/test_case.gd"
## The reputation panel (ghost/reputation_panel.gd) and the bench's presets and dry runs.

const Bench := preload("res://ghost/ghost_bench.gd")
const RepPanel := preload("res://ghost/reputation_panel.gd")


func test_a_dry_run_changes_nothing() -> void:
	var b := Bench.new("res://content/ghost", "")
	var before := JSON.stringify([b.rep.to_dict(), b.quests.to_dict(), b.talks["mason"].to_dict()])
	var r := b.dry_say("any work?")
	check("four more bricks" in r["reply"], "it answers")
	eq(JSON.stringify([b.rep.to_dict(), b.quests.to_dict(), b.talks["mason"].to_dict()]), before, "and nothing moved")
	check("four more bricks" in b.say("any work?")["reply"], "the real offer is still the first")


func test_presets_set_everything_at_once() -> void:
	var b := Bench.new("res://content/ghost", "")
	check(Bench.preset_names().has("a feared reaver"))
	check(b.apply_preset("loyal customer of a hated guild"))
	eq(b.rep.ledger["mason"].size(), 10, "he knows you well")
	check(b.rep.view("mason") > 40.0, "so his own regard wins over his guild's dislike: %.1f" % b.rep.view("mason"))
	check(b.apply_preset("a stranger hero"))
	eq(b.rep.familiarity("mason"), 0.0)
	eq(b.rep.view("mason"), 30.0, "a stranger goes by the guild")
	check(not b.apply_preset("no such thing"))
	check("Preset 'a feared reaver'" in b.run("preset a feared reaver")[0])


## A slider dragged in the game: outside the scene tree a Range doesn't signal, so send its signal.
func slide(p, key: String, v: float) -> void:
	p._sliders[key].value = v
	p._sliders[key].value_changed.emit(v)


func test_the_panel_slides_numbers_and_previews_them() -> void:
	var b := Bench.new("res://content/ghost", "")
	var p := RepPanel.new(b)
	p.build()
	eq(p._sliders.size(), 11, "5 axes, 4 factions, regard and familiarity")
	slide(p, "faction:masons", 50.0)
	eq(b.rep.standing["masons"], 50.0, "a slider sets the standing")
	slide(p, "coord:good", 0.8)
	eq(b.rep.coord["good"], 0.8)
	slide(p, "familiar", 4.0)
	eq(b.rep.ledger["mason"].size(), 4)
	var text: String = p.preview_text()
	check("You are a" in text and "sees you at" in text and "> hello" in text, text)
	b.apply_preset("a feared reaver")
	p.refresh()
	eq(p._sliders["faction:city"].value, -70.0, "the sliders follow a preset")
	check("What do you want." in p.preview_text() or "You again." in p.preview_text(), "and the preview turns cold")
	p.free()
