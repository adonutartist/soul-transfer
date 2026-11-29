extends Node
const MUSIC_BUS := "Music"
const SFX_BUS := "SFX"
const THEME_MENU := preload("res://assets/Audio/Theme1.ogg")
const THEME_GAME := preload("res://assets/Audio/Theme2.ogg")

var music_volume: float = 80.0
var sfx_volume: float = 80.0
var music_player: AudioStreamPlayer
var current_theme: AudioStream

func _ready() -> void:
	_ensure_audio_bus(MUSIC_BUS)
	_ensure_audio_bus(SFX_BUS)
	music_player = AudioStreamPlayer.new()
	music_player.name = "MusicPlayer"
	music_player.process_mode = Node.PROCESS_MODE_ALWAYS
	music_player.bus = MUSIC_BUS
	add_child(music_player)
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

func play_menu_music() -> void:
	_play_music(THEME_MENU)

func play_game_music() -> void:
	_play_music(THEME_GAME)

func _play_music(theme: AudioStream) -> void:
	if current_theme == theme and music_player.playing:
		return
	current_theme = theme
	music_player.stream = theme
	music_player.play()

func stop_music() -> void:
	music_player.stop()
	current_theme = null

func play_sfx_2d(stream: AudioStream, world_position: Vector2) -> void:
	if stream == null:
		return
	var player := AudioStreamPlayer2D.new()
	player.stream = stream
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	player.bus = SFX_BUS
	player.volume_db = 8.0
	player.global_position = world_position
	var scene := get_tree().current_scene
	if scene == null:
		return
	scene.add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
