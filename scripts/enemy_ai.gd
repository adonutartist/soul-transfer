extends CharacterBody2D
class_name EnemyAI

signal died(body: EnemyAI)
signal became_corpse(body: EnemyAI)
signal possessed(body: EnemyAI)

const PX: float = 32.0
const ACTIVE_Z_INDEX := 0
const CORPSE_Z_INDEX := -1
const POISON_TICK_INTERVAL := 1.0
const ICE_SLOW_DOT_INTERVAL := 1.0
const ICE_SLOW_DOT_DAMAGE := 0.5
const ENEMY_WALK_SFX := preload("res://assets/Audio/sfx_skeleton_walk.ogg")
const PLAYER_WALK_SFX := preload("res://assets/Audio/sfx_player_steps.ogg")

@export_group("Lifecycle")

@export var max_health: float = 5.0
@export var dead_on_start: bool = false
@export var speed: float = 2.0
@export var alert_radius: float = 6.0
@export var time_to_lose_detection: float = 2.0
@export var stopping_distance: float = 0.2
@export var visual: Node2D
@export var patrol_points: Array[Node2D] = []
@export var patrol_waits: Array[float] = []
@export var abilities: Array[Node] = []
@export var primary_unlocked: bool = true
@export var secondary_unlocked: bool = true

@export_group("Possession Movement")
@export var possessed_move_speed: float = 165.0
@export var possessed_dash_distance: float = 165.0

@export_group("Dash Invincibility")
@export var dash_invincibility_duration: float = 0.25

var invincibility_timer: float = 0.0
var alerted: bool = false
var is_dead: bool = false
var health: float = 5.0
var corpse_ready: bool = false
var casting: bool = false
var is_possessed: bool = false
var movement_dir: Vector2 = Vector2.ZERO
var _alert_timer: float = 0.0
var _was_alerted: bool = false
var _cooldowns: Array[float] = [0.0, 0.0]
var _patrol_started: bool = false
var _patrol_idx: int = 0
var _patrol_wait_timer: float = 0.0
var _patrol_waiting: bool = false
var _patrol_stopped: bool = false
var health_bar: ProgressBar
var health_bar_fill: StyleBoxFlat
var _ice_slow_timer: float = 0.0
var _ice_slow_multiplier: float = 1.0
var _ice_slow_active: bool = false
var _ice_slow_dot_timer: float = 0.0
var _status_original_modulates: Dictionary = {}
var _poison_active := false
var _poison_timer := 0.0
var _poison_tick_timer := 0.0
var _poison_damage_per_tick := 0.5
var delete_after_death_animation := false
var footsteps_player: AudioStreamPlayer2D

@onready var agent: NavigationAgent2D = $NavigationAgent2D
@onready var detector: Area2D = $PlayerDetector
@onready var shadow: Sprite2D = $Shadow

func _ready() -> void:
	var shape_node := detector.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape_node == null:
		push_error(name + ": PlayerDetector needs a CollisionShape2D.")
		return
	var circle := CircleShape2D.new()
	circle.radius = alert_radius * PX
	shape_node.shape = circle
	agent.target_desired_distance = stopping_distance * PX
	add_to_group("enemies")
	if self is MageAI or self is TankAI or self is RogueAI:
		footsteps_player = AudioStreamPlayer2D.new()
		footsteps_player.stream = PLAYER_WALK_SFX if self is RogueAI else ENEMY_WALK_SFX
		footsteps_player.stream.loop = true
		footsteps_player.bus = "SFX"
		add_child(footsteps_player)
	z_index = CORPSE_Z_INDEX if dead_on_start else ACTIVE_Z_INDEX
	health = max_health
	_setup_health_bar()
	shadow.visible = not dead_on_start
	if dead_on_start:
		start_as_corpse.call_deferred()

func _physics_process(delta: float) -> void:
	_tick_cooldowns(delta)
	_tick_ice_slow(delta)
	_tick_poison(delta)
	if footsteps_player != null:
		if is_dead or is_possessed or casting or bool(get("attacking")) or movement_dir.length_squared() <= 0.01:
			footsteps_player.stop()
		elif not footsteps_player.playing:
			footsteps_player.play()
	if invincibility_timer > 0.0:
		invincibility_timer = maxf(0.0, invincibility_timer - delta)
	if is_dead or is_possessed or is_in_group("player"):
		velocity = Vector2.ZERO
		return
	_tick_timers(delta)
	_update_detection(delta)
	if casting:
		movement_dir = Vector2.ZERO
		velocity = Vector2.ZERO
		_was_alerted = alerted
		return
	if alerted:
		if not _was_alerted:
			_on_alert_enter()
		_alerted_update(delta)
	else:
		if _was_alerted:
			_patrol_started = false
			_patrol_stopped = false
			_patrol_wait_timer = 0.0
			_patrol_waiting = false
		_patrol_update(delta)
	_was_alerted = alerted
	_update_facing()
	velocity = movement_dir.normalized() * speed * PX * get_ice_slow_multiplier()
	move_and_slide()

func _tick_cooldowns(delta: float) -> void:
	for i in range(_cooldowns.size()):
		_cooldowns[i] = maxf(0.0, _cooldowns[i] - delta)
func is_ability_ready(slot: int) -> bool:
	return slot >= 0 and slot < _cooldowns.size() and _cooldowns[slot] <= 0.0

func start_ability_cooldown(slot: int, duration: float) -> void:
	if slot < 0 or slot >= _cooldowns.size():
		return
	_cooldowns[slot] = maxf(0.0, duration)

func _update_detection(delta: float) -> void:
	var player_in_range: bool = false
	for body in detector.get_overlapping_bodies():
		if body.is_in_group("player"):
			player_in_range = true
			break
	if player_in_range:
		alerted = true
		_alert_timer = time_to_lose_detection
	else:
		_alert_timer = maxf(0.0, _alert_timer - delta)
		if _alert_timer <= 0.0:
			alerted = false

func go_to(pos: Vector2) -> void:
	agent.target_position = pos

func path_dir() -> Vector2:
	if agent.is_navigation_finished():
		return Vector2.ZERO
	return (agent.get_next_path_position() - global_position).normalized()

func has_arrived() -> bool:
	return (
		agent.is_navigation_finished()
		or global_position.distance_to(agent.target_position)
		<= stopping_distance * PX
	)

func get_player() -> Node2D:
	for body in get_tree().get_nodes_in_group("player"):
		if body is EnemyAI and (body as EnemyAI).is_possessed:
			return body as Node2D
	return get_tree().get_first_node_in_group("player") as Node2D

func dist_to(node: Node2D) -> float:
	return global_position.distance_to(node.global_position) / PX

func _patrol_update(delta: float) -> void:
	movement_dir = Vector2.ZERO
	if patrol_points.is_empty() or _patrol_stopped:
		return
	if not _patrol_started:
		_patrol_started = true
		_patrol_idx = 0
		go_to(patrol_points[_patrol_idx].global_position)
	if _patrol_waiting:
		_patrol_wait_timer = maxf(0.0, _patrol_wait_timer - delta)
		if _patrol_wait_timer > 0.0:
			return
		_patrol_waiting = false
		_advance_patrol_point()
		return
	if has_arrived():
		var wait_time: float = 0.0
		if _patrol_idx < patrol_waits.size():
			wait_time = patrol_waits[_patrol_idx]
		if wait_time < 0.0:
			_patrol_stopped = true
			return
		if wait_time > 0.0:
			_patrol_wait_timer = wait_time
			_patrol_waiting = true
			return
		_advance_patrol_point()
		return
	movement_dir = path_dir()

func _advance_patrol_point() -> void:
	_patrol_idx = (_patrol_idx + 1) % patrol_points.size()
	go_to(patrol_points[_patrol_idx].global_position)

func try_enqueue(slot: int, target: Vector2) -> Dictionary:
	if slot < 0 or slot >= mini(abilities.size(), _cooldowns.size()):
		return {"did_cast": false}
	var ability: Node = abilities[slot]
	if not is_instance_valid(ability):
		return {"did_cast": false}
	if slot == 0 and not primary_unlocked:
		return {"did_cast": false}
	if slot == 1 and not secondary_unlocked:
		return {"did_cast": false}
	if _cooldowns[slot] > 0.0 or not ability.has_method("cast"):
		return {"did_cast": false}
	var cooldown: float = float(ability.get("cooldown"))
	var duration: float = float(ability.get("duration"))
	_cooldowns[slot] = cooldown
	ability.call("cast", self, target)
	return {
		"did_cast": true,
		"cooldown": cooldown,
		"duration": duration
	}

func take_damage(amount: float, _source: Node = null) -> void:
	if is_dead or amount <= 0.0 or invincibility_timer > 0.0:
		return
	amount *= 1.0 - _get_damage_reduction()
	health = maxf(0.0, health - amount)
	_update_health_bar()
	if health <= 0.0:
		die()

func _get_damage_reduction() -> float:
	return 0.0

func die() -> void:
	if is_dead:
		return
	is_dead = true
	z_index = CORPSE_Z_INDEX
	_update_health_bar()
	corpse_ready = false
	alerted = false
	casting = false
	shadow.visible = false
	movement_dir = Vector2.ZERO
	velocity = Vector2.ZERO
	_abort_actions()
	if abilities.size() > 2 and is_instance_valid(abilities[2]):
		abilities[2].call("cast", self, global_position)
	died.emit(self)
	_play_death()

func start_as_corpse() -> void:
	if is_dead:
		return
	is_dead = true
	z_index = CORPSE_Z_INDEX
	$CollisionShape2D.set_deferred("disabled", true)
	corpse_ready = false
	alerted = false
	casting = false
	shadow.visible = false
	movement_dir = Vector2.ZERO
	velocity = Vector2.ZERO
	_show_corpse_pose()
	_finish_corpse()

func _finish_corpse() -> void:
	if corpse_ready:
		return
	corpse_ready = true
	$CollisionShape2D.set_deferred("disabled", true)
	became_corpse.emit(self)
	if delete_after_death_animation:
		queue_free()

func on_possessed() -> void:
	is_dead = false
	z_index = ACTIVE_Z_INDEX
	$CollisionShape2D.set_deferred("disabled", false)
	corpse_ready = false
	health = max_health
	is_possessed = true
	_update_health_bar()
	alerted = false
	casting = false
	shadow.visible = true
	movement_dir = Vector2.ZERO
	velocity = Vector2.ZERO
	add_to_group("player")
	_play_revive()
	possessed.emit(self)

func on_released() -> void:
	is_possessed = false
	remove_from_group("player")
	_update_health_bar()

func _play_death() -> void:
	_finish_corpse()

func _show_corpse_pose() -> void:
	pass

func _play_revive() -> void:
	pass

func _abort_actions() -> void:
	pass

func _on_damaged() -> void:
	pass

func _update_facing() -> void:
	if visual == null:
		return
	if movement_dir.x > 0.001:
		visual.scale.x = 1.0
	elif movement_dir.x < -0.001:
		visual.scale.x = -1.0

func _tick_timers(_delta: float) -> void:
	pass

func _on_alert_enter() -> void:
	pass

func _alerted_update(_delta: float) -> void:
	pass

func _setup_health_bar() -> void:
	health_bar = ProgressBar.new()
	health_bar.name = "HealthBar"
	health_bar.min_value = 0
	health_bar.max_value = max_health
	health_bar.value = health
	health_bar.show_percentage = false
	health_bar.visible = false
	health_bar.size = Vector2(48, 6)
	health_bar.position = Vector2(-24, -48)
	health_bar.z_index = 100
	health_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.12, 0.12, 0.12, 0.9)
	background.set_corner_radius_all(2)
	health_bar_fill = StyleBoxFlat.new()
	health_bar_fill.bg_color = Color("#EF4444")
	health_bar_fill.set_corner_radius_all(2)
	health_bar.add_theme_stylebox_override("background", background)
	health_bar.add_theme_stylebox_override("fill", health_bar_fill)
	add_child(health_bar)

func _update_health_bar() -> void:
	if health_bar == null:
		return
	health_bar.max_value = max_health
	health_bar.value = health
	health_bar.visible = health < max_health and not is_dead
	health_bar_fill.bg_color = (Color("#39D353") if is_possessed else Color("#EF4444"))

func _capture_status_modulates() -> void:
	_status_original_modulates.clear()
	var sprites := find_children("*", "AnimatedSprite2D", true, false)
	for node in sprites:
		_status_original_modulates[node] = node.modulate

func _restore_status_modulates() -> void:
	for node in _status_original_modulates:
		if is_instance_valid(node):
			node.modulate = _status_original_modulates[node]
	_status_original_modulates.clear()

func _update_status_tint() -> void:
	for node in _status_original_modulates:
		if not is_instance_valid(node):
			continue
		var original: Color = _status_original_modulates[node]
		var tinted := original
		if _ice_slow_active:
			tinted = tinted.lerp(Color(0.35, 0.7, 1.0), 0.65)
		if _poison_active:
			tinted = tinted.lerp(Color(0.25, 1.0, 0.3), 0.65)
		node.modulate = tinted

func apply_ice_slow(multiplier: float, duration: float) -> void:
	if not _ice_slow_active and not _poison_active:
		_capture_status_modulates()
	if not _ice_slow_active:
		_ice_slow_dot_timer = ICE_SLOW_DOT_INTERVAL
	_ice_slow_active = true
	_ice_slow_multiplier = minf(_ice_slow_multiplier, clampf(multiplier, 0.0, 1.0))
	_ice_slow_timer = maxf(_ice_slow_timer, duration)
	_update_status_tint()

func get_ice_slow_multiplier() -> float:
	return _ice_slow_multiplier

func _tick_ice_slow(delta: float) -> void:
	if not _ice_slow_active:
		return
	_ice_slow_timer -= delta
	if SoulManager.has_upgrade("axe_slow"):
		_ice_slow_dot_timer -= delta
		if _ice_slow_dot_timer <= 0.0:
			_ice_slow_dot_timer = ICE_SLOW_DOT_INTERVAL
			take_damage(ICE_SLOW_DOT_DAMAGE)
			if is_dead:
				return
	if _ice_slow_timer <= 0.0:
		_ice_slow_timer = 0.0
		_ice_slow_multiplier = 1.0
		_ice_slow_active = false
		_ice_slow_dot_timer = 0.0
		if _poison_active:
			_update_status_tint()
		else :
			_restore_status_modulates()

func apply_poison(damage_per_tick: float = _poison_damage_per_tick, duration: float = 5.0) -> void:
	if is_dead:
		return
	if not _ice_slow_active and not _poison_active:
		_capture_status_modulates()
	if not _poison_active:
		_poison_tick_timer = POISON_TICK_INTERVAL
	_poison_active = true
	_poison_timer = maxf(_poison_timer, duration)
	_poison_damage_per_tick = maxf(_poison_damage_per_tick, damage_per_tick)
	_update_status_tint()

func _tick_poison(delta: float) -> void:
	if not _poison_active:
		return
	if is_dead:
		_end_poison()
		return
	_poison_timer -= delta
	_poison_tick_timer -= delta
	if _poison_tick_timer <= 0.0:
		_poison_tick_timer = POISON_TICK_INTERVAL
		take_damage(_poison_damage_per_tick)
		if is_dead:
			_end_poison()
			return
	if _poison_timer <= 0.0:
		_end_poison()
		return
	_update_status_tint()

func _end_poison() -> void:
	_poison_active = false
	_poison_timer = 0.0
	_poison_tick_timer = 0.0
	_poison_damage_per_tick = 0.5
	if _ice_slow_active:
		_update_status_tint()
	else:
		_restore_status_modulates()

func grant_dash_invincibility(duration: float = -1.0) -> void:
	var actual_duration := dash_invincibility_duration if duration < 0.0 else duration
	invincibility_timer = maxf(invincibility_timer, actual_duration)
