class_name NameRules
extends RefCounted
## Profile name validation, blueprints section 3.1:
## 3-16 characters, unique among the players currently visible on the LAN.

const MIN_LENGTH := 3
const MAX_LENGTH := 16
const FALLBACK_NAME := "Recruit"


static func sanitize(raw: String) -> String:
	var cleaned := ""
	for i in raw.length():
		var code := raw.unicode_at(i)
		if code < 32 or code == 127:
			continue
		cleaned += String.chr(code)
	var parts := cleaned.strip_edges().split(" ", false)
	return " ".join(parts)


static func is_valid(candidate: String) -> bool:
	var name := sanitize(candidate)
	return name.length() >= MIN_LENGTH and name.length() <= MAX_LENGTH


## Returns a valid name, auto-appending a number when it clashes (blueprint 3.1).
static func unique(candidate: String, taken: Array) -> String:
	var name := sanitize(candidate)
	if not is_valid(name):
		name = FALLBACK_NAME
	if not _is_taken(name, taken):
		return name
	var base := name.substr(0, MAX_LENGTH - 3)
	var suffix := 2
	while suffix < 1000:
		var attempt := "%s %d" % [base, suffix]
		if attempt.length() <= MAX_LENGTH and not _is_taken(attempt, taken):
			return attempt
		suffix += 1
	return name.substr(0, MAX_LENGTH)


static func _is_taken(candidate: String, taken: Array) -> bool:
	for existing in taken:
		if String(existing).to_lower() == candidate.to_lower():
			return true
	return false
