extends "res://tests/test_case.gd"
## The talk stream reader (Backend.SseReader): whole events out, partial ones kept, split anywhere.

const Backend := preload("res://backend.gd")


func feed_all(parts: Array) -> Array:
	var r = Backend.SseReader.new()
	var out := []
	for p in parts:
		out.append_array(r.feed(String(p).to_utf8_buffer()))
	return out


func test_events_split_across_chunks_come_out_whole() -> void:
	var stream := 'data: {"type": "delta", "text": "Hel"}\n\ndata: {"type": "delta", "text": "lo"}\n\ndata: {"type": "done"}\n\n'
	var whole := feed_all([stream])
	eq(whole.map(func(e): return e["type"]), ["delta", "delta", "done"])
	# the same bytes cut at every possible point give the same events
	for cut in range(1, stream.length()):
		eq(feed_all([stream.substr(0, cut), stream.substr(cut)]), whole, "cut at %d" % cut)


func test_a_partial_event_waits_for_the_rest() -> void:
	var r = Backend.SseReader.new()
	eq(r.feed('data: {"type": "del'.to_utf8_buffer()), [])
	eq(r.feed('ta", "text": "x"}\n\n'.to_utf8_buffer()), [{"type": "delta", "text": "x"}])


func test_text_with_newlines_and_accents_survives() -> void:
	var ev := {"type": "delta", "text": "Line one\nline two: café, naïve"}
	eq(feed_all(["data: " + JSON.stringify(ev) + "\n\n"]), [ev])


func test_a_chunk_ending_inside_a_character_is_fine() -> void:
	var ev := {"type": "delta", "text": "café ☕"}
	var bytes := ("data: " + JSON.stringify(ev) + "\n\n").to_utf8_buffer()
	for cut in range(1, bytes.size()):  # every byte boundary, inside é and ☕ too
		var r = Backend.SseReader.new()
		var out: Array = r.feed(bytes.slice(0, cut))
		out.append_array(r.feed(bytes.slice(cut)))
		eq(out, [ev], "cut at byte %d" % cut)
