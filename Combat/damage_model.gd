class_name DamageModel
extends RefCounted
## Hit-zone and distance damage resolution shared by host and (M6) clients.

const ZONE_HEAD := "head"
const ZONE_BODY := "body"
const ZONE_LIMB := "limb"

const HEAD_MIN_LOCAL_Y := 1.35
const LIMB_MAX_LOCAL_Y := 0.55


static func zone_for_local_y(local_y: float) -> String:
	if local_y >= HEAD_MIN_LOCAL_Y:
		return ZONE_HEAD
	if local_y <= LIMB_MAX_LOCAL_Y:
		return ZONE_LIMB
	return ZONE_BODY


static func multiplier(zone: String, weapon: WeaponData) -> float:
	match zone:
		ZONE_HEAD:
			return weapon.headshot_mult
		ZONE_LIMB:
			return weapon.limb_mult
		_:
			return 1.0


static func resolve(weapon: WeaponData, zone: String, distance: float) -> Dictionary:
	var mult := multiplier(zone, weapon) * weapon.distance_multiplier(distance)
	var raw := weapon.damage * mult
	return {
		"damage": int(round(raw)),
		"damage_raw": raw,
		"zone": zone,
		"multiplier": mult,
		"headshot": zone == ZONE_HEAD,
	}
