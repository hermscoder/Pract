class_name Weapon
extends RefCounted
## Weapon data. Presets below; values are placeholders until balancing.

enum Kind { SWORD, GUN }

var id: StringName
var display_name := ""
var kind := Kind.SWORD
## Tumble speed with this weapon out (ref: sword 10 m/s, gun 9 m/s, a roll).
var dash_speed := 10.0

# Sword
var slash_damage: Array[int] = [10, 10, 12, 15]
var slash_range := 2.2
var massive_damage := 20
var massive_radius := 3.0
var uppercut_damage := 8
var uppercut_launch := 9.0

# Gun
var damage := 0
var pellets := 1
var spread_deg := 0.0
var range := 100.0
## Time between shots of THIS weapon (ref: per-weapon timer, so switching skips it).
var shot_delay := 0.3
var magazine := 0
var ammo := 0
var reload_time := 1.5


static func sword() -> Weapon:
	var w := Weapon.new()
	w.id = &"sword"
	w.display_name = "Sword"
	w.kind = Kind.SWORD
	w.dash_speed = 10.0
	return w


static func shotgun() -> Weapon:
	var w := Weapon.new()
	w.id = &"shotgun"
	w.display_name = "Shotgun"
	w.kind = Kind.GUN
	w.dash_speed = 9.0
	w.damage = 7
	w.pellets = 8
	w.spread_deg = 6.0
	w.range = 30.0
	w.shot_delay = 1.0
	w.magazine = 6
	w.ammo = 6
	w.reload_time = 1.8
	return w


static func revolver() -> Weapon:
	var w := Weapon.new()
	w.id = &"revolver"
	w.display_name = "Revolver"
	w.kind = Kind.GUN
	w.dash_speed = 9.0
	w.damage = 25
	w.pellets = 1
	w.spread_deg = 0.5
	w.range = 100.0
	w.shot_delay = 0.45
	w.magazine = 6
	w.ammo = 6
	w.reload_time = 1.5
	return w
