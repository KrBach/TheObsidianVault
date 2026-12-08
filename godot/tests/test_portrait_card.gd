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
