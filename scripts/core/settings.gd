extends RefCounted
## Player options, persisted to user://settings.cfg.
## Rows are grouped into tabs. Row formats:
##   [key, label, min, max, step]     slider
##   [key, label, null]               on/off toggle
##   [key, label, [option labels]]    choice (value = option index)

const PATH := "user://settings.cfg"

const TABS := ["GAME", "VIDEO", "AUDIO", "CONTROLS"]
const Controls = preload("res://scripts/core/controls.gd")
## SAFE: lightest load on the GPU (also forces V-sync and a 60 FPS cap) for PCs
## that freeze or power off under load.
const PRESETS := ["SAFE", "LOW", "HIGH", "ULTRA", "CUSTOM"]
const CUSTOM := 4
const SAFE := 0
const AA := ["OFF", "FXAA", "MSAA 2X", "MSAA 4X", "TAA", "MSAA 2X + FXAA"]
const SHADOWS := ["OFF", "LOW", "HIGH", "ULTRA"]
const WINDOW := ["WINDOWED", "FULLSCREEN", "BORDERLESS"]
## "UNLIMITED" still has a ceiling: thousands of FPS in menus / loading screens
## cause GPU power spikes that can hard-reset PCs with a marginal PSU.
const FPS_CAPS := [30, 60, 120, 144, 240, 300]
## Crosshair styles (hud.gd draw_crosshair) and colours.
const CROSSHAIRS := ["CLASSIC", "DOT", "CROSS", "CROSS + DOT", "CIRCLE", "CIRCLE + DOT", "T-SHAPE", "CHEVRON", "NONE"]
const CROSSHAIR_COLORS := ["WHITE", "GREEN", "CYAN", "YELLOW", "RED", "MAGENTA", "ORANGE", "BLACK"]
const CROSSHAIR_RGB := [Color(1, 1, 1), Color(0.3, 1.0, 0.35), Color(0.2, 0.95, 1.0), Color(1.0, 0.92, 0.2),
		Color(1.0, 0.22, 0.2), Color(1.0, 0.3, 0.95), Color(1.0, 0.6, 0.15), Color(0.03, 0.03, 0.03)]
const BACKGROUND_FPS := 30
## Bump when a saved setting must be migrated (2: unlimited FPS default -> 144,
## 3: PC freezes on ULTRA -> force V-sync, 60 FPS cap, HIGH preset once,
## 4: SAFE preset inserted at index 0 -> saved preset index shifts up by one).
const SETTINGS_VERSION := 5

const ROWS := {
	"GAME": [
		["sensitivity", "LOOK SENSITIVITY", 0.2, 3.0, 0.1],
		["invert_y", "INVERT LOOK UP / DOWN", null],
		["pad_deadzone", "STICK DEADZONE", 0.05, 0.4, 0.01],
		["aim_toggle", "AIM: PRESS TO TOGGLE", null],
		["sprint_toggle", "SPRINT: PRESS TO TOGGLE", null],
		["walk_toggle", "SLOW WALK: PRESS TO TOGGLE", null],
		["shake", "CAMERA SHAKE", 0.0, 1.5, 0.1],
		["flash_strength", "FLASHBANG WHITE-OUT", 0.2, 1.0, 0.05],
		["show_fps", "SHOW FPS", null],
		["damage_numbers", "DAMAGE NUMBERS", null],
		["killcam", "KILL CAM", null],
		["cutscenes", "STORY CUTSCENES", null],
		["auto_vault", "AUTO VAULT WHEN SPRINTING", null],
		["crosshair", "CROSSHAIR STYLE", CROSSHAIRS],
		["crosshair_color", "CROSSHAIR COLOR", CROSSHAIR_COLORS],
		["crosshair_size", "CROSSHAIR SIZE", 0.5, 2.0, 0.1],
		["crosshair_alpha", "CROSSHAIR OPACITY", 0.2, 1.0, 0.05],
		["crosshair_outline", "CROSSHAIR OUTLINE", null],
		["crosshair_spread", "CROSSHAIR SHOWS SPREAD", null],
	],
	"VIDEO": [
		["preset", "QUALITY PRESET", PRESETS],
		["fov", "FIRST-PERSON FOV", 60.0, 120.0, 2.0],
		["tactical_fov", "TOP-DOWN FOV", 28.0, 75.0, 2.0],
		["render_scale", "RENDER SCALE", 0.5, 1.0, 0.05],
		["aa", "ANTI-ALIASING", AA],
		["shadows", "SHADOWS", SHADOWS],
		["ssao", "AMBIENT OCCLUSION", null],
		["ssr", "REFLECTIONS", null],
		["ssil", "INDIRECT LIGHT (SSIL)", null],
		["gi", "GLOBAL ILLUMINATION", null],
		["fog", "VOLUMETRIC FOG", null],
		["bloom", "BLOOM", null],
		["brightness", "BRIGHTNESS", 0.6, 1.6, 0.05],
		["retro_crt", "RETRO CRT FILTER", null],
		["film_grain", "FILM GRAIN & LENS FX", null],
		["window_mode", "DISPLAY MODE", WINDOW],
		["ui_scale", "UI SCALE", 0.7, 1.6, 0.05],
		["max_fps", "FRAME RATE LIMIT", ["30", "60", "120", "144", "240", "300 (MAX)"]],
		["vsync", "V-SYNC", null],
	],
	"AUDIO": [
		["master_volume", "MASTER VOLUME", 0.0, 1.0, 0.05],
		["music_volume", "MUSIC VOLUME", 0.0, 1.0, 0.05],
		["sfx_volume", "EFFECTS VOLUME", 0.0, 1.0, 0.05],
		["ambience_volume", "AMBIENCE", 0.0, 1.0, 0.05],
		["ui_volume", "INTERFACE", 0.0, 1.0, 0.05],
		["voice_volume", "VOICE & CREATURES", 0.0, 1.0, 0.05],
	],
}

## Settings each preset controls (SAFE, LOW, HIGH, ULTRA).
const PRESET_VALUES := {
	"aa": [1, 1, 2, 3],
	"shadows": [1, 1, 2, 3],
	"ssao": [false, false, true, true],
	"ssr": [false, false, true, true],
	"ssil": [false, false, false, true],
	"gi": [false, false, false, true],
	"fog": [false, false, true, true],
	"bloom": [false, true, true, true],
	"render_scale": [0.75, 0.85, 1.0, 1.0],
}

static var v := {
	"sensitivity": 1.0, "fov": 86.0, "master_volume": 0.9, "music_volume": 0.7, "sfx_volume": 0.9,
	"ambience_volume": 0.8, "ui_volume": 0.9, "voice_volume": 0.9,
	"shake": 1.0, "show_fps": false, "damage_numbers": true, "killcam": true, "cutscenes": true, "auto_vault": true,
	"crosshair": 0, "crosshair_color": 0, "crosshair_size": 1.0, "crosshair_alpha": 0.92,
	"crosshair_outline": true, "crosshair_spread": true, "film_grain": true, "vsync": true,
	"preset": 2, "tactical_fov": 44.0, "render_scale": 1.0, "aa": 2, "shadows": 2,
	"ssao": true, "ssr": true, "ssil": false, "gi": false, "fog": true, "bloom": true,
	"brightness": 1.0, "retro_crt": false, "window_mode": 1, "max_fps": 1, "ui_scale": 1.0,
	"mp_name": "", "mp_ip": "127.0.0.1", "mp_port": 7777,
	"invert_y": false, "pad_deadzone": 0.15, "aim_toggle": false, "sprint_toggle": false, "walk_toggle": false,
	"flash_strength": 1.0,
}
static var _loaded := false
static var _background := false
## Exists while the game runs; removed on a clean quit. Still there at launch
## means the last session ended with a power-off / freeze, so drop to SAFE.
const LOCK := "user://running.lock"
## True when this launch found the lock and switched to SAFE (HUD tells the player once).
static var crash_recovered := false


static func ensure() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		for k in v.keys():
			var val = cfg.get_value("settings", k, v[k])
			if typeof(val) == typeof(v[k]) or (typeof(v[k]) == TYPE_FLOAT and typeof(val) == TYPE_INT):
				v[k] = val
		# these had no slider of their own before: start where the player had put the effects
		for k in ["ui_volume", "voice_volume", "ambience_volume"]:
			if not cfg.has_section_key("settings", k):
				v[k] = v.sfx_volume
		var ver := int(cfg.get_value("meta", "version", 1))
		if ver < 2 and int(v.max_fps) == 5:
			v.max_fps = 3   # old default was uncapped
		if ver < 3:
			# full-system freezes under heavy GPU load: reset to the safe profile once
			v.vsync = true
			v.max_fps = 1   # 60
			for k in PRESET_VALUES:
				v[k] = PRESET_VALUES[k][1]
			v.preset = 1    # HIGH (no SDFGI / SSIL) in the old numbering
		if ver < 4:
			v.preset = int(v.preset) + 1   # SAFE took slot 0
		if ver < 5:
			# wider default views; a FOV the player chose themselves is kept
			if is_equal_approx(float(v.fov), 78.0):
				v.fov = 86.0
			if is_equal_approx(float(v.tactical_fov), 38.0):
				v.tactical_fov = 44.0
	if DisplayServer.get_name() != "headless":
		if FileAccess.file_exists(LOCK):
			crash_recovered = true
			v.preset = SAFE
			for k in PRESET_VALUES:
				v[k] = PRESET_VALUES[k][SAFE]
			v.vsync = true
			v.max_fps = mini(int(v.max_fps), 1)   # 60 FPS or lower
		var f := FileAccess.open(LOCK, FileAccess.WRITE)
		if f:
			f.store_string(Time.get_datetime_string_from_system())
	save()
	apply()


## Clean quit: the next launch keeps the player's graphics settings.
static func mark_clean_exit() -> void:
	if FileAccess.file_exists(LOCK):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(LOCK))


static func save() -> void:
	var cfg := ConfigFile.new()
	for k in v.keys():
		cfg.set_value("settings", k, v[k])
	cfg.set_value("meta", "version", SETTINGS_VERSION)
	cfg.save(PATH)


static func rows(tab: int) -> Array:
	var name: String = TABS[clampi(tab, 0, TABS.size() - 1)]
	if name == "CONTROLS":
		return Controls.rows()
	return ROWS[name]


## CONTROLS tab rows: key binding ("bind") or the reset row ("reset").
static func is_bind(row: Array) -> bool:
	return row[2] is String


static func is_toggle(row: Array) -> bool:
	return row[2] == null


static func is_choice(row: Array) -> bool:
	return row[2] is Array


## Applies SAFE / LOW / HIGH / ULTRA to every setting the preset controls.
static func set_preset(p: int) -> void:
	p = clampi(p, 0, CUSTOM - 1)
	v.preset = p
	for k in PRESET_VALUES:
		v[k] = PRESET_VALUES[k][p]
	if p == SAFE:
		v.vsync = true
		v.max_fps = mini(int(v.max_fps), 1)   # 60 FPS or lower
	apply()


static func adjust(row: Array, dir: int) -> void:
	if is_bind(row):
		return   # the settings screen captures the next key instead
	var key: String = row[0]
	if key == "preset":
		set_preset(posmod(int(v.preset) + dir, CUSTOM) if int(v.preset) < CUSTOM else (0 if dir > 0 else CUSTOM - 1))
		return
	if is_toggle(row):
		v[key] = not bool(v[key])
	elif is_choice(row):
		v[key] = posmod(int(v[key]) + dir, (row[2] as Array).size())
	else:
		v[key] = clampf(snappedf(float(v[key]) + float(row[4]) * dir, float(row[4])), float(row[2]), float(row[3]))
	if PRESET_VALUES.has(key):
		v.preset = CUSTOM
	apply()


static func label_value(row: Array) -> String:
	if is_bind(row):
		return Controls.label(String(row[0])) if row[2] == "bind" else "ENTER"
	var key: String = row[0]
	var val = v[key]
	if is_toggle(row):
		return "ON" if bool(val) else "OFF"
	if is_choice(row):
		return String(row[2][int(val)])
	if key.ends_with("volume") or key == "render_scale" or key == "brightness" or key == "ui_scale" or key.begins_with("crosshair_"):
		return "%d%%" % int(round(float(val) * 100.0))
	if key.ends_with("fov"):
		return "%d°" % int(val)
	return "%.1f" % float(val)


## 0..1 position of a slider row (for the bar), -1 for non-sliders.
static func slider_frac(row: Array) -> float:
	if is_bind(row) or is_toggle(row) or is_choice(row):
		return -1.0
	return (float(v[row[0]]) - float(row[2])) / (float(row[3]) - float(row[2]))


static func apply() -> void:
	_set_bus("Master", float(v.master_volume))
	_set_bus("Music", float(v.music_volume))
	_set_bus("SFX", float(v.sfx_volume))
	_set_bus("Foley", float(v.sfx_volume))   # footsteps follow the effects slider
	_set_bus("UI", float(v.ui_volume))
	_set_bus("Voice", float(v.voice_volume))
	_set_bus("Ambience", float(v.ambience_volume))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(v.vsync) else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = BACKGROUND_FPS if _background else FPS_CAPS[clampi(int(v.max_fps), 0, FPS_CAPS.size() - 1)]
	if DisplayServer.get_name() != "headless" and not OS.has_feature("web"):
		# browsers only allow fullscreen from a tap or click (touch_controls asks then)
		var want: int = [DisplayServer.WINDOW_MODE_WINDOWED, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN,
				DisplayServer.WINDOW_MODE_FULLSCREEN][clampi(int(v.window_mode), 0, 2)]
		if DisplayServer.window_get_mode() != want:
			DisplayServer.window_set_mode(want)
	# scene-side graphics (environment, lights, cameras) live in main.gd
	var tree := Engine.get_main_loop() as SceneTree
	if tree:
		apply_ui_scale()
		if not tree.root.size_changed.is_connected(apply_ui_scale):
			tree.root.size_changed.connect(apply_ui_scale)
		tree.call_group("graphics_listener", "apply_graphics")


## The menus and HUD are laid out for a 1600x900 canvas (the default window).
## 100% fits that layout to the window (1080p -> 1.2x, 1440p -> 1.6x, 4K -> 2.4x,
## a smaller window shrinks it); the UI SCALE slider goes 70-130% from there.
## Phones keep their own fixed layout sizes (platform.gd).
const UI_DESIGN_SIZE := Vector2(1600, 900)


static func ui_scale_factor(window_size: Vector2) -> float:
	var fit := minf(window_size.x / UI_DESIGN_SIZE.x, window_size.y / UI_DESIGN_SIZE.y)
	return clampf(snappedf(fit * float(v.ui_scale), 0.05), 0.5, 4.0)


static func apply_ui_scale() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	# load(), not preload(): platform.gd preloads this script
	if tree == null or load("res://scripts/core/platform.gd").touch_mode():
		return
	var root := tree.root
	var f := ui_scale_factor(Vector2(root.size))
	if not is_equal_approx(root.content_scale_factor, f):
		root.content_scale_factor = f


static func _set_bus(bus_name: String, vol: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(vol, 0.0001)))
		AudioServer.set_bus_mute(idx, vol <= 0.001)


## Window lost / regained focus: cap the frame rate while the game is in the background.
static func set_background(on: bool) -> void:
	_background = on
	Engine.max_fps = BACKGROUND_FPS if on else FPS_CAPS[clampi(int(v.max_fps), 0, FPS_CAPS.size() - 1)]
