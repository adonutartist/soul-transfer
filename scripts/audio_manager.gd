extends Node
const MUSIC_BUS := "Music"
const SFX_BUS := "SFX"

var music_volume: float = 80.0
var sfx_volume: float = 80.0

func _ready() -> void:
	_ensure_audio_bus(MUSIC_BUS)
	_ensure_audio_bus(SFX_BUS)
	apply_music_volume()
	apply_sfx_volume()

func _ensure_audio_bus(bus_name: String) -> void:
	var bus_index := AudioServer.get_bus_index(bus_name)
	if bus_index == -1:
		bus_index = AudioServer.bus_count
		AudioServer.add_bus(bus_index)
		AudioServer.set_bus_name(bus_index, bus_name)
	AudioServer.set_bus_send(bus_index, "Master")

func set_music_volume(value: float) -> void:
	music_volume = clampf(value, 0.0, 100.0)
	apply_music_volume()

func set_sfx_volume(value: float) -> void:
	sfx_volume = clampf(value, 0.0, 100.0)
	apply_sfx_volume()

func apply_music_volume() -> void:
	_set_bus_volume(MUSIC_BUS, music_volume)

func apply_sfx_volume() -> void:
	_set_bus_volume(SFX_BUS, sfx_volume)

func _set_bus_volume(bus_name: String, value: float) -> void:
	var bus_index := AudioServer.get_bus_index(bus_name)
	if bus_index == -1:
		push_warning("Audiomanager audio bus missing: " + bus_name)
		return
	if value <= 0.0:
		AudioServer.set_bus_volume_db(bus_index, -80.0)
	else:
		AudioServer.set_bus_volume_db(bus_index, linear_to_db(value / 100.0))
