extends RefCounted
## Gemeinsame Werte: Waffen, Farben, Modi.

const WEAPONS := [
	{"name": "Blaster", "dmg": 14.0, "rate": 9.0, "mag": 30, "reload": 1.5, "spread": 0.012,
		"move_spread": 0.022, "pellets": 1, "range": 150.0, "auto": true, "zoom": false,
		"kick": 0.006, "snd": "blaster", "color": Color(0.3, 0.9, 1.0)},
	{"name": "Schrotflinte", "dmg": 11.0, "rate": 1.25, "mag": 6, "reload": 1.9, "spread": 0.06,
		"move_spread": 0.015, "pellets": 9, "range": 45.0, "auto": false, "zoom": false,
		"kick": 0.045, "snd": "shotgun", "color": Color(1.0, 0.75, 0.3)},
	{"name": "Railgun", "dmg": 80.0, "rate": 0.8, "mag": 4, "reload": 2.2, "spread": 0.02,
		"move_spread": 0.05, "pellets": 1, "range": 250.0, "auto": false, "zoom": true,
		"kick": 0.05, "snd": "rail", "color": Color(1.0, 0.35, 0.9)},
]

const COLORS := [
	Color(0.95, 0.78, 0.2), Color(0.3, 0.85, 0.45), Color(0.95, 0.45, 0.2), Color(0.6, 0.45, 1.0),
	Color(0.2, 0.85, 0.9), Color(1.0, 0.45, 0.7), Color(0.85, 0.9, 0.95), Color(0.55, 0.8, 0.25),
]
const TEAM_COLORS := [Color(1.0, 0.32, 0.3), Color(0.32, 0.56, 1.0)]
const TEAM_NAMES := ["Rot", "Blau"]
const ENEMY_COLOR := Color(0.55, 0.2, 0.2)

const MODE_FFA := 0
const MODE_TEAMS := 1
const MODE_COOP := 2
const MODE_NAMES := ["Jeder gegen jeden", "Teams (Rot gegen Blau)", "Koop gegen Roboter"]

const MAX_PLAYERS := 6
const KILL_LIMIT := 20
const TEAM_LIMIT := 40
const TIME_LIMIT := 600.0
const COOP_WAVES := 10

const BOT_NAMES := ["Blitz", "Funke", "Kobalt", "Nova", "Raster", "Pixel", "Turbo", "Zacke"]
