extends RefCounted
## Markdown to BBCode for RichTextLabel, the subset the old browser client's markdown.js renders: headings, **bold**,
## *italics*, `code`, [links](url), "- " and "1. " lists, > quotes, --- rules and ``` code blocks.
## Square brackets in the text stay text. Links become [url] tags; the board opens only http(s) ones.

const HEAD := "#f0b43a"
const DIM := "#a89a78"
const CODE := "#c9b8e8"


static func to_bbcode(md: String) -> String:
	var out := []
	var in_code := false
	for raw in md.replace("\r\n", "\n").split("\n"):
		var line: String = raw
		if line.strip_edges().begins_with("```"):
			in_code = not in_code
			continue
		if in_code:
			out.append("[color=%s][code]%s[/code][/color]" % [CODE, line.replace("[", "[lb]")])
			continue
		var s := line.strip_edges()
		if s.begins_with("#"):
			var level := 0
			while level < s.length() and s[level] == "#":
				level += 1
			if level < s.length() and s[level] == " ":
				out.append("[b][color=%s]%s[/color][/b]" % [HEAD, inline(s.substr(level + 1))])
				continue
		if s == "---" or s == "***":
			out.append("[color=%s]────────────[/color]" % DIM)
			continue
		if s.begins_with("> "):
			out.append("[indent][color=%s]%s[/color][/indent]" % [DIM, inline(s.substr(2))])
			continue
		if s.begins_with("- ") or s.begins_with("* "):
			var depth := (line.length() - line.lstrip(" ").length()) / 2
			out.append("  ".repeat(depth) + "• " + inline(s.substr(2)))
			continue
		var dot := s.find(". ")
		if dot > 0 and dot <= 3 and s.substr(0, dot).is_valid_int():
			out.append(s.substr(0, dot + 2) + inline(s.substr(dot + 2)))
			continue
		out.append(inline(line))
	return "\n".join(out)


## One line's inline marks. Brackets are escaped first; links, code, bold and italics are then
## found on the escaped text.
static func inline(text: String) -> String:
	var t := text.replace("[", "[lb]")
	var re_code := RegEx.create_from_string("`([^`]+)`")
	t = re_code.sub(t, "[color=%s][code]$1[/code][/color]" % CODE, true)
	var re_link := RegEx.create_from_string("\\[lb\\]([^\\]]+)\\]\\((https?://[^)\\s]+)\\)")
	t = re_link.sub(t, "[url=$2]$1[/url]", true)
	var re_bold := RegEx.create_from_string("\\*\\*(.+?)\\*\\*")
	t = re_bold.sub(t, "[b]$1[/b]", true)
	var re_it := RegEx.create_from_string("(?<![\\*\\w])[\\*_]([^\\*_]+)[\\*_](?![\\*\\w])")
	t = re_it.sub(t, "[i]$1[/i]", true)
	return t
