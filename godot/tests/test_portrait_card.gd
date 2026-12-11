extends "res://tests/test_case.gd"
## portrait_card.gd's mouth shapes: OWNER's portrait says each sent line, a shape per sound.

const PortraitCard := preload("res://ui/portrait_card.gd")


func test_letters_become_mouth_shapes() -> void:
	var C := PortraitCard
	eq(C.mouth_shapes("mama"), [[C.CLOSED, 90.0], [C.WIDE, 90.0], [C.CLOSED, 90.0], [C.WIDE, 90.0], [C.REST, 90.0]], "lips close for m, open wide for a")
	eq(C.mouth_shapes("Hi."), [[C.SMALL, 90.0], [C.REST, 180.0]], "the same shape twice is held once; a full stop rests longer")
	eq(C.mouth_shapes("a b"), [[C.WIDE, 90.0], [C.REST, 90.0], [C.CLOSED, 90.0], [C.REST, 90.0]], "a short rest between words, and at rest at the end")
	eq(C.mouth_shapes("the"), [[C.TEETH, 90.0], [C.MEDIUM, 90.0], [C.REST, 90.0]], "th is one sound")
	eq(C.mouth_shapes("på"), [[C.CLOSED, 90.0], [C.ROUND, 90.0], [C.REST, 90.0]], "Norwegian vowels")
	eq(C.mouth_shapes(""), [[C.REST, 90.0]], "nothing to say: at rest")


func test_a_line_plays_once_then_the_picture_is_still() -> void:
	var card = PortraitCard.new()
	var art := repo().path_join("art/characters/mage/")
	card.set_mouths(PortraitCard.load_mouths(art + "portrait_mouths.png", art + "portrait_mouths.json"))
	card.speak("Hello Tally")
	check(card.speaking(), "saying the line")
	card._process(0.05)
	check(card.speaking(), "still saying it a moment later")
	card._process(10.0)
	check(not card.speaking(), "done, the picture is still again")
	card.set_mouths({})
	card.speak("Hello")
	check(not card.speaking(), "no mouth shapes: the picture stays still")
	card.free()


func test_the_mage_has_a_portrait_with_seven_mouth_shapes_and_rest_is_the_portrait() -> void:
	var art := repo().path_join("art/characters/mage/")
	var still := Image.load_from_file(art + "portrait.png")
	check(still != null, "the portrait")
	var m := PortraitCard.load_mouths(art + "portrait_mouths.png", art + "portrait_mouths.json")
	check(not m.is_empty(), "the mouth shapes")
	eq(m["cols"], 7, "seven shapes, PixelLab's order")
	eq(m["frame"], Vector2(still.get_width(), still.get_height()), "each shape the portrait's size")
	var sheet: Image = m["texture"].get_image()
	eq(sheet.get_width(), 7 * still.get_width(), "one row of seven")
	var rest := sheet.get_region(Rect2i(0, 0, still.get_width(), still.get_height()))
	rest.convert(still.get_format())
	eq(rest.get_data(), still.get_data(), "at rest the mouth is the portrait's own, so nothing jumps when it stops")


func test_a_streamed_reply_adds_to_what_is_being_said_and_hush_cuts_it_short() -> void:
	var C := PortraitCard
	var card = PortraitCard.new()
	var art := repo().path_join("art/characters/tally/")
	card.set_mouths(PortraitCard.load_mouths(art + "portrait_mouths.png", art + "portrait_mouths.json"))
	card.speak_more("Hello")
	var one: float = card.speaking_for()
	card.speak_more(" there, Builder. The ledger is in order and the cat is fed.")
	check(card.speaking_for() > one * 3.0, "the rest of the reply joins the end")
	eq(card._mouth_seq.filter(func(s): return s[0] == C.REST and s[1] > 90.0).size() >= 1, true, "punctuation still rests")
	card.hush(1.0)
	check(card.speaking_for() <= 1.1, "done talking: at most a second more")
	eq(card._mouth_seq[-1][0], C.REST, "and it ends at rest")
	card._process(5.0)
	check(not card.speaking(), "then still")
	card.free()


func test_the_eyes_blink_now_and_then_and_only_briefly() -> void:
	var card = PortraitCard.new()
	card._process(30.0)
	check(not card.blinking(), "no closed eyes, no blinking")
	card.set_blink(Image.load_from_file(repo().path_join("art/characters/tally/portrait_blink.png")))
	check(not card.blinking(), "not straight away")
	var closed := 0
	for i in 600:  # ten seconds at 60 frames a second
		card._process(1.0 / 60.0)
		if card.blinking():
			closed += 1
	check(closed > 0, "at least once in ten seconds (every 3 to 7)")
	check(closed <= 3 * 8, "each blink a few frames only (0.12 s)")
	card.free()


func test_tallys_portrait_mouths_and_blink_fit_together() -> void:
	var art := repo().path_join("art/characters/tally/")
	var still := Image.load_from_file(art + "portrait.png")
	var m := PortraitCard.load_mouths(art + "portrait_mouths.png", art + "portrait_mouths.json")
	eq(m["cols"], 7, "seven shapes")
	eq(m["frame"], Vector2(still.get_width(), still.get_height()), "each the portrait's size")
	var sheet: Image = m["texture"].get_image()
	var rest := sheet.get_region(Rect2i(0, 0, still.get_width(), still.get_height()))
	rest.convert(still.get_format())
	eq(rest.get_data(), still.get_data(), "at rest the mouth is the portrait's own")
	var blink := Image.load_from_file(art + "portrait_blink.png")
	eq(blink.get_size(), still.get_size(), "the closed eyes are the portrait's size")
	var drawn := blink.get_used_rect()
	check(drawn.size.y <= 8 and drawn.position.y > 50 and drawn.end.y < 80, "only the eye band is drawn: %s" % drawn)


func test_vellum_blinks_at_its_own_pace_with_a_slow_blink_now_and_then() -> void:
	seed(20261211)  # the blinks are random: a fixed seed keeps this test from failing one run in ten
	var art := repo().path_join("art/characters/vellum/")
	var pace = JSON.parse_string(FileAccess.get_file_as_string(art + "portrait_blink.json"))
	check(pace is Dictionary, "the pace file")
	var card = PortraitCard.new()
	card.set_blink(Image.load_from_file(art + "portrait_blink.png"), Image.load_from_file(art + "portrait_blink_half.png"), pace)
	var blinks := 0
	var slow := 0
	var was := false
	var half_seen := false
	for i in 60 * 120:  # two minutes at 60 frames a second
		card._process(1.0 / 60.0)
		var now: bool = card.blinking()
		if now and not was:
			blinks += 1
			if card._blink_view.texture == card._blink_half_tex:
				slow += 1
		half_seen = half_seen or (now and card._blink_view.texture == card._blink_half_tex)
		was = now
	check(blinks >= 120 / 10 - 2 and blinks <= 120 / 5 + 2, "every 5 to 10 seconds: %d in two minutes" % blinks)
	check(slow >= 1, "a slow blink now and then (%d of %d)" % [slow, blinks])
	check(half_seen, "the slow blink goes through half-closed eyes")
	card.free()


func test_vellum_makes_the_sound_face_for_cat_sounds_only() -> void:
	var C := PortraitCard
	check(C.has_sound("Vellum purrs."), "purrs")
	check(C.has_sound("A short mrrrp from the cushion."), "mrrp, any length")
	check(C.has_sound("Vellum meows at the door"), "meows")
	check(not C.has_sound("Vellum looks for somewhere to sleep."), "not 'mew' inside 'somewhere'")
	check(not C.has_sound("Vellum ignores you."), "no sound, no face")
	var card = PortraitCard.new()
	card.set_sound(Image.load_from_file(repo().path_join("art/characters/vellum/portrait_mrrp.png")))
	card.sound()
	check(card.sounding(), "the sound face shows")
	card._process(0.5)
	check(not card.sounding(), "for a moment only")
	card.free()


func test_vellums_portrait_and_overlays_match_tallys_rules() -> void:
	var art := repo().path_join("art/characters/vellum/")
	var still := Image.load_from_file(art + "portrait.png")
	for f in ["portrait_blink.png", "portrait_blink_half.png", "portrait_mrrp.png"]:
		var ov := Image.load_from_file(art + f)
		eq(ov.get_size(), still.get_size(), f + " is the portrait's size")
		check(ov.get_used_rect().size.y <= 10, f + " changes one band only: %s" % ov.get_used_rect())
	var white_right := 0
	var white_left := 0
	var tip_black := 0
	for y in range(110, 160):
		for x in still.get_width():
			var c := still.get_pixel(x, y)
			if c.a > 0.5 and minf(c.r, minf(c.g, c.b)) > 0.85:
				if x < 64: white_left += 1
				else: white_right += 1
			if c.a > 0.5 and maxf(c.r, maxf(c.g, c.b)) < 0.08 and y >= 149:
				tip_black += 1
	check(white_right > 150 and white_left == 0, "one white forepaw, on the viewer's right (%d / %d)" % [white_right, white_left])
	check(tip_black >= 30, "a black tail tip that shows (%d px)" % tip_black)


func test_asleep_vellums_card_keeps_its_eyes_shut() -> void:
	var art := repo().path_join("art/characters/vellum/")
	var card = PortraitCard.new()
	card.set_blink(Image.load_from_file(art + "portrait_blink.png"), Image.load_from_file(art + "portrait_blink_half.png"), {"every": [5, 10]})
	card.set_eyes_closed(true)
	for i in 60 * 30:
		card._process(1.0 / 60.0)
		check(card.blinking(), "eyes shut the whole time")
		if not card.blinking():
			break
	card.set_eyes_closed(false)
	check(not card.blinking(), "awake: eyes open again")
	card.free()



func test_owners_portrait_blinks_and_draws_the_lips_in() -> void:
	var art := repo().path_join("art/characters/mage/")
	var still := Image.load_from_file(art + "portrait.png")
	for f in ["portrait_blink.png", "portrait_blink_half.png", "portrait_lips_in.png", "portrait_lips_in_half.png"]:
		var img := Image.load_from_file(art + f)
		eq(img.get_size(), still.get_size(), "%s is the portrait's size" % f)
		var drawn := img.get_used_rect()
		if f.begins_with("portrait_blink"):
			check(drawn.position.y >= 64 and drawn.end.y <= 72, "%s: only the eyes, behind the lenses: %s" % [f, drawn])
		else:
			check(drawn.position.y >= 90 and drawn.end.y <= 98, "%s: only the lips and the moustache's lower edge: %s" % [f, drawn])
	var idles := PortraitCard.load_idles(art + "portrait_idle.json")
	eq(idles.size(), 1, "one idle face")
	eq(idles[0]["name"], "lips_in", "the lips drawn in")
	eq(idles[0]["steps"].size(), 3, "half, in, half")
	eq(idles[0]["steps"][1][1], [2.0, 4.0], "held 2 to 4 seconds")
	var holds := {}
	for i in 50:
		var v := PortraitCard.vary(idles[0]["steps"][1][1])
		check(v >= 2.0 and v <= 4.0, "in range: %s" % v)
		holds[snappedf(v, 0.1)] = true
		var b := PortraitCard.vary(0.12)
		check(b >= 0.096 and b <= 0.144, "a plain hold varies by a fifth either way: %s" % b)
	check(holds.size() > 5, "never the same twice in a row for long: %d different" % holds.size())


func test_an_idle_face_plays_now_and_then_but_not_while_talking() -> void:
	var art := repo().path_join("art/characters/mage/")
	var card = PortraitCard.new()
	card.set_mouths(PortraitCard.load_mouths(art + "portrait_mouths.png", art + "portrait_mouths.json"))
	card.set_idles(PortraitCard.load_idles(art + "portrait_idle.json"))
	var times := 0
	var was := false
	for i in 60 * 240:  # four minutes at 60 frames a second
		card._process(1.0 / 60.0)
		var now: bool = card.idling()
		if now and not was:
			times += 1
		was = now
	check(times >= 240 / 41 and times <= 240 / 15 + 1, "every 15 to 40 seconds: %d in four minutes" % times)
	card._idle_in = 0.0
	card.speak("a long line, said slowly, with many words in it to keep the mouth busy for a while")
	var seen := false
	for i in 60 * 3:
		card._process(1.0 / 60.0)
		seen = seen or card.idling()
	check(not seen, "never while talking")
	card.free()
