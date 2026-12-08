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
