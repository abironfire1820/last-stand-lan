class_name WeaponData
extends Resource
## Data-driven weapon definition, loaded from res://Data/weapons.json.

var id: String = ""
var display_name: String = ""
var slot: String = "primary"          # primary | sidearm | grenade
var fire_mode: String = "auto"        # auto | single | burst
var rpm: float = 600.0
var damage: float = 30.0
var pellets: int = 1
var spread_hip_deg: float = 2.4
var spread_ads_deg: float = 0.7
var mag_size: int = 30
var reserve_mags: int = 4
var reload_time: float = 2.2
var empty_reload_time: float = 2.8
var shell_reload: bool = false
var burst_count: int = 3
var burst_pause: float = 0.25
var ads_zoom: float = 1.25
var recoil_v: float = 0.9
var recoil_h: float = 0.25
var recoil_pattern: Array[Vector2] = []
var headshot_mult: float = 2.0
var limb_mult: float = 0.75
var range_m: float = 140.0
var falloff_start_m: float = 55.0
var falloff_min_mult: float = 0.7


static func from_dict(d: Dictionary) -> WeaponData:
	var w := WeaponData.new()
	w.id = str(d.get("id", "unknown"))
	w.display_name = str(d.get("display_name", w.id))
	w.slot = str(d.get("slot", "primary"))
	w.fire_mode = str(d.get("fire_mode", "auto"))
	w.rpm = float(d.get("rpm", 600.0))
	w.damage = float(d.get("damage", 30.0))
	w.pellets = int(d.get("pellets", 1))
	w.spread_hip_deg = float(d.get("spread_hip_deg", 2.4))
	w.spread_ads_deg = float(d.get("spread_ads_deg", 0.7))
	w.mag_size = int(d.get("mag_size", 30))
	w.reserve_mags = int(d.get("reserve_mags", 4))
	w.reload_time = float(d.get("reload_time", 2.2))
	w.empty_reload_time = float(d.get("empty_reload_time", 2.8))
	w.shell_reload = bool(d.get("shell_reload", false))
	w.burst_count = int(d.get("burst_count", 3))
	w.burst_pause = float(d.get("burst_pause", 0.25))
	w.ads_zoom = float(d.get("ads_zoom", 1.25))
	w.recoil_v = float(d.get("recoil_v", 0.9))
	w.recoil_h = float(d.get("recoil_h", 0.25))
	w.headshot_mult = float(d.get("headshot_mult", 2.0))
	w.limb_mult = float(d.get("limb_mult", 0.75))
	w.range_m = float(d.get("range_m", 140.0))
	w.falloff_start_m = float(d.get("falloff_start_m", 55.0))
	w.falloff_min_mult = float(d.get("falloff_min_mult", 0.7))
	w.recoil_pattern.clear()
	for point in d.get("recoil_pattern", []):
		if point is Array and point.size() >= 2:
			w.recoil_pattern.append(Vector2(float(point[0]), float(point[1])))
	return w


## Damage multiplier for travel distance (damage falloff beyond the falloff start).
func distance_multiplier(distance: float) -> float:
	if distance <= falloff_start_m:
		return 1.0
	if distance >= range_m:
		return falloff_min_mult
	var span := maxf(range_m - falloff_start_m, 0.001)
	return lerpf(1.0, falloff_min_mult, clampf((distance - falloff_start_m) / span, 0.0, 1.0))


func seconds_per_shot() -> float:
	return 60.0 / maxf(rpm, 1.0)


func reload_seconds(mag_is_empty: bool) -> float:
	return empty_reload_time if mag_is_empty else reload_time
