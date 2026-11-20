class_name TutorialState
extends RefCounted
## Pure first-match hint sequence (M10). Each hint clears only when the matching
## action happens, so it never blocks play and needs no timers.

const STEP_MOVE := "move"
const STEP_FIRE := "fire"
const STEP_AIM := "aim"
const STEP_GRENADE := "grenade"
const STEPS := [STEP_MOVE, STEP_FIRE, STEP_AIM, STEP_GRENADE]
const MOVE_GOAL_M := 10.0

var index := 0
var moved_m := 0.0


func current() -> String:
	if index >= STEPS.size():
		return ""
	return str(STEPS[index])


func is_done() -> bool:
	return index >= STEPS.size()


func remaining() -> int:
	return maxi(STEPS.size() - index, 0)


func hint_text() -> String:
	match current():
		STEP_MOVE:
			return "Drag the left stick to move  (%d m)" % int(maxf(MOVE_GOAL_M - moved_m, 0.0))
		STEP_FIRE:
			return "Hold FIRE to shoot"
		STEP_AIM:
			return "Tap ADS to aim down sights"
		STEP_GRENADE:
			return "Hold GRENADE to cook, release to throw"
		_:
			return ""


func note_moved(distance: float) -> bool:
	if current() != STEP_MOVE or distance <= 0.0:
		return false
	moved_m += distance
	if moved_m + 0.001 < MOVE_GOAL_M:
		return false
	return _complete()


func note_fired() -> bool:
	if current() != STEP_FIRE:
		return false
	return _complete()


func note_ads(active: bool) -> bool:
	if current() != STEP_AIM or not active:
		return false
	return _complete()


func note_grenade() -> bool:
	if current() != STEP_GRENADE:
		return false
	return _complete()


func skip() -> void:
	index = STEPS.size()


func _complete() -> bool:
	index += 1
	return true
