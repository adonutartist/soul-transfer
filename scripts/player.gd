extends CharacterBody2D
@export var speed := 200.0
@export var dash_distance := 200.0
@export var dash_duration := 0.25
@export var afterimage_count := 3
@export var afterimage_spacing := 0.08
@export var dash_cooldown: float = 1.5
@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var warp_area = $WarpArea
@onready var camera: Camera2D = $Camera2D
@onready var possession_light: PointLight2D = $PointLight2D
@onready var possession_hud: Node = get_node_or_null("../PossessionHUD")
var current_move_speed: float = 200.0
var current_dash_distance: float = 200.0
var dash_cooldown_timer: float = 0.0
var facing_right := false
var is_dashing := false
var dash_timer := 0.0
var dash_direction := Vector2.LEFT
var afterimage_timer := 0.0
var afterimages_created := 0
var normal_zoom := Vector2(1.45, 1.45)
var warp_zoom := Vector2(1.01, 1.01)
var controlled_body: CharacterBody2D = null
var possessing := false
var last_move_direction := Vector2.LEFT
var transfer_active := false
var transitioning: bool = false
var forced_warp_excluded_body: EnemyAI = null
var base_player_dead := false
var footsteps_player: AudioStreamPlayer2D
var waiting_body_player: AudioStreamPlayer
var waiting_body_tween: Tween
var waiting_body_audio_active := false

const PLAYER_STEPS := preload("res://assets/Audio/sfx_player_steps.ogg")
const PLAYER_DASH_SFX := preload("res://assets/Audio/sfx_player_dash.ogg")
const SKELETON_STEPS := preload("res://assets/Audio/sfx_skeleton_walk.ogg")
const WAITING_BODY_SFX := preload("res://assets/Audio/sfx_waiting_body_loop.ogg")
const EXIT_BODY_SFX := preload("res://assets/Audio/sfx_exit_body.ogg")
const ENTER_BODY_SFX := preload("res://assets/Audio/sfx_enter_body.ogg")

func _ready():
	add_to_group("player")
	add_to_group("base_player")
	sprite.play("idle")
	footsteps_player = AudioStreamPlayer2D.new()
	footsteps_player.stream = PLAYER_STEPS
	footsteps_player.stream.loop = true
	footsteps_player.bus = "SFX"
	footsteps_player.volume_db = 8.0
	add_child(footsteps_player)
	waiting_body_player = AudioStreamPlayer.new()
	waiting_body_player.stream = WAITING_BODY_SFX
	waiting_body_player.stream.loop = true
	waiting_body_player.bus = "SFX"
	waiting_body_player.volume_db = -20.0
	add_child(waiting_body_player)
	camera.zoom = normal_zoom
	setup_possession_light()
	current_move_speed = speed
	current_dash_distance = dash_distance
	warp_area.warp_expired.connect(_on_warp_expired)
	if is_instance_valid(possession_hud):
		possession_hud.hide_hud()
	for body in get_tree().get_nodes_in_group("possessable_bodies"):
		if body.has_signal("selected"):
			body.selected.connect(_on_body_selected)

func _physics_process(delta):
	dash_cooldown_timer = maxf(0.0, dash_cooldown_timer - delta)
	if transitioning:
		velocity = Vector2.ZERO
		footsteps_player.stop()
		if not possessing and not base_player_dead:
			sprite.play("idle")
		if possessing and is_instance_valid(controlled_body):
			controlled_body.velocity = Vector2.ZERO
		return
	if Input.is_action_just_pressed("warp_area") and not transfer_active:
		transfer_active = true
		warp_area.show_warp()
		var tween := create_tween().set_ignore_time_scale(true)
		tween.tween_property(camera, "zoom", warp_zoom, 0.35)
	if transfer_active and warp_area.warp_active:
		_update_warp_targets()
		if is_instance_valid(possession_hud):
			possession_hud.set_warp_progress(warp_area.warp_timer, warp_area.warp_duration)
	if transfer_active and warp_area.warp_active:
		if not waiting_body_player.playing:
			waiting_body_player.play()
		if waiting_body_audio_active == false:
			waiting_body_audio_active = true
			if waiting_body_tween and waiting_body_tween.is_valid():
				waiting_body_tween.kill()
			waiting_body_tween = create_tween()
			waiting_body_tween.tween_property(waiting_body_player, "volume_db", 8.0, 0.7)
	else:
		if waiting_body_audio_active:
			waiting_body_audio_active = false
			if waiting_body_tween and waiting_body_tween.is_valid():
				waiting_body_tween.kill()
			waiting_body_tween = create_tween()
			waiting_body_tween.tween_property(waiting_body_player, "volume_db", -40.0, 0.45)
			waiting_body_tween.tween_callback(waiting_body_player.stop)
	if base_player_dead:
		velocity = Vector2.ZERO
		return
	if possessing and is_instance_valid(controlled_body):
		if controlled_body.reversing_death or controlled_body.attacking:
			controlled_body.velocity = Vector2.ZERO
			velocity = Vector2.ZERO
			return
	if Input.is_action_just_pressed("dash") and not is_dashing and dash_cooldown_timer <= 0.0:
		start_dash()
	if is_dashing:
		dash_timer -= delta
		afterimage_timer -= delta
		if possessing and controlled_body != null:
			var dash_slow_multiplier := 1.0
			if controlled_body is EnemyAI:
				dash_slow_multiplier = controlled_body.get_ice_slow_multiplier()
			controlled_body.velocity = dash_direction * (current_dash_distance / dash_duration) * dash_slow_multiplier
			controlled_body.move_and_slide()
			global_position = controlled_body.global_position
		else:
			velocity = dash_direction * (current_dash_distance / dash_duration)
			move_and_slide()
		if afterimages_created < afterimage_count and afterimage_timer <= 0:
			create_afterimage()
			afterimages_created += 1
			afterimage_timer = afterimage_spacing
		if dash_timer <= 0:
			is_dashing = false
		return
	var direction := Vector2(
		Input.get_axis("move_left", "move_right"),
		Input.get_axis("move_up", "move_down")
	)
	if direction.length() > 1.0:
		direction = direction.normalized()
	if possessing and controlled_body != null:
		var move_slow_multiplier := 1.0
		if controlled_body is EnemyAI:
			move_slow_multiplier = controlled_body.get_ice_slow_multiplier()
		controlled_body.velocity = direction * current_move_speed * move_slow_multiplier
		controlled_body.move_and_slide()
		global_position = controlled_body.global_position
	else:
		velocity = direction * current_move_speed
		move_and_slide()
	if direction != Vector2.ZERO:
		last_move_direction = direction.normalized()
	if not is_dashing and not base_player_dead:
		if direction != Vector2.ZERO:
			if not footsteps_player.playing:
				footsteps_player.play()
		else:
			footsteps_player.stop()
	else:
		footsteps_player.stop()
	if possessing and controlled_body != null:
		var body_sprite: AnimatedSprite2D = controlled_body.get_node("AnimatedSprite2D")
		if not controlled_body.reversing_death:
			if direction != Vector2.ZERO:
				body_sprite.play("walk")
				if direction.x < 0:
					body_sprite.flip_h = true
				elif direction.x > 0:
					body_sprite.flip_h = false
			else:
				body_sprite.play("idle")
	else:
		if direction != Vector2.ZERO:
			sprite.play("run")
			if direction.x < 0:
				facing_right = false
			elif direction.x > 0:
				facing_right = true
			sprite.flip_h = facing_right
		else:
			sprite.play("idle")

func start_dash():
	is_dashing = true
	dash_cooldown_timer = dash_cooldown
	dash_timer = dash_duration
	afterimages_created = 0
	afterimage_timer = 0.0
	dash_direction = last_move_direction
	footsteps_player.stop()
	AudioManager.play_sfx_2d(PLAYER_DASH_SFX, global_position)
	if possessing and is_instance_valid(controlled_body) and controlled_body is EnemyAI:
		controlled_body.grant_dash_invincibility(dash_duration)
	if possessing and controlled_body != null:
		var body_sprite: AnimatedSprite2D = controlled_body.get_node("AnimatedSprite2D")
		body_sprite.play("walk")
	else:
		sprite.play("run")

func create_afterimage():
	var ghost := AnimatedSprite2D.new()
	if possessing and controlled_body != null:
		var source_sprite: AnimatedSprite2D = controlled_body.get_node("AnimatedSprite2D")
		ghost.sprite_frames = source_sprite.sprite_frames
		ghost.animation = "walk"
		var frame_count := source_sprite.sprite_frames.get_frame_count("walk")
		ghost.frame = min(afterimages_created, frame_count - 1)
		ghost.flip_h = source_sprite.flip_h
		ghost.flip_v = source_sprite.flip_v
		ghost.global_position = source_sprite.global_position
		ghost.global_scale = source_sprite.global_scale.abs()
	else:
		ghost.sprite_frames = sprite.sprite_frames
		ghost.animation = "run"
		var ghost_frames = [2, 5, 8]
		ghost.frame = ghost_frames[afterimages_created]
		ghost.flip_h = sprite.flip_h
		ghost.global_position = sprite.global_position
		ghost.global_scale = sprite.global_scale
	ghost.modulate = Color(0.75, 1.0, 0.8, 0.5)
	get_parent().add_child(ghost)
	var tween := create_tween()
	tween.tween_property(ghost, "modulate:a", 0.0, 0.18)
	tween.tween_callback(ghost.queue_free)

func possess_mage(mage):
	if not is_instance_valid(mage) or controlled_body == mage:
		return
	if not mage.is_dead or not mage.corpse_ready:
		return
	transfer_active = false
	warp_area.hide_warp()
	for body in get_tree().get_nodes_in_group("possessable_bodies"):
		body.can_be_selected = false
		body.target_particles.emitting = false
		body.target_particles.visible = false
		body.soul_line_particles.emitting = false
		body.soul_line_particles.visible = false
	var previous_body := controlled_body
	if is_instance_valid(previous_body):
		AudioManager.play_sfx_2d(EXIT_BODY_SFX, previous_body.global_position)
		previous_body.on_released()
		previous_body.attacking = false
		previous_body.queue_free()
	base_player_dead = false
	possessing = true
	footsteps_player.stream = PLAYER_STEPS if mage.name.to_lower().contains("rogue") else SKELETON_STEPS
	controlled_body = mage
	if mage is EnemyAI:
		current_move_speed = mage.possessed_move_speed
		current_dash_distance = mage.possessed_dash_distance
	if mage is EnemyAI:
		mage.died.connect(_on_controlled_body_died)
	sprite.visible = false
	$Shadow.visible = false
	$CollisionShape2D.set_deferred("disabled", true)
	AudioManager.play_sfx_2d(ENTER_BODY_SFX, mage.global_position)
	mage.on_possessed()
	set_possessed_collision(mage, true)
	mage.can_be_selected = false
	mage.just_possessed = true
	mage.target_particles.emitting = false
	mage.target_particles.visible = false
	mage.soul_line_particles.emitting = false
	mage.soul_line_particles.visible = false
	global_position = mage.global_position
	warp_area.global_position = global_position
	var mage_sprite: AnimatedSprite2D = mage.get_node("AnimatedSprite2D")
	mage_sprite.scale = mage_sprite.scale.abs()
	mage_sprite.flip_h = false
	mage_sprite.flip_v = false
	if is_instance_valid(possession_hud):
		possession_hud.hide_warp_timer()
		possession_hud.show_for_body(mage)

func _on_body_selected():
	pass

func _on_controlled_body_died(body: EnemyAI) -> void:
	if controlled_body != body:
		return
	base_player_dead = false
	forced_warp_excluded_body = body
	body.delete_after_death_animation = true
	var death_position := body.global_position
	possessing = false
	footsteps_player.stop()
	footsteps_player.stream = PLAYER_STEPS
	controlled_body = null
	current_move_speed = speed
	current_dash_distance = dash_distance
	is_dashing = false
	velocity = Vector2.ZERO
	global_position = death_position
	sprite.visible = true
	$Shadow.visible = true
	$CollisionShape2D.set_deferred("disabled", false)
	set_possessed_collision(body, false)
	body.on_released()
	sprite.play("idle")
	if is_instance_valid(possession_hud):
		possession_hud.hide_hud()
	transfer_active = true
	warp_area.global_position = global_position
	warp_area.show_warp()
	var tween := create_tween().set_ignore_time_scale(true)
	tween.tween_property(camera, "zoom", warp_zoom, 0.35)
	print("possessed body ded find another corpse to leach on lol ;-;")

func setup_possession_light() -> void:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 0.8))
	gradient.set_color(1, Color(1, 1, 1, 0.0))
	var light_texture := GradientTexture2D.new()
	light_texture.gradient = gradient
	light_texture.fill = GradientTexture2D.FILL_RADIAL
	light_texture.fill_from = Vector2(0.5, 0.5)
	light_texture.fill_to = Vector2(0.5, 0.0)
	light_texture.width = 256
	light_texture.height = 256
	possession_light.texture = light_texture
	possession_light.texture_scale = 0.6
	possession_light.energy = 3.5
	possession_light.color = Color.WHITE
	possession_light.blend_mode = PointLight2D.BLEND_MODE_ADD
	possession_light.enabled = true

func _update_warp_targets() -> void:
	for body in get_tree().get_nodes_in_group("possessable_bodies"):
		if not is_instance_valid(body):
			continue
		var in_range : bool = (body != forced_warp_excluded_body and body.is_dead and body.corpse_ready and global_position.distance_to(body.global_position) <= warp_area.warp_radius)
		body.can_be_selected = in_range
		body.target_particles.visible = in_range
		body.target_particles.emitting = in_range
		body.soul_line_particles.visible = in_range
		body.soul_line_particles.emitting = in_range

func end_possession_for_level_transition() -> void:
	transfer_active = false
	base_player_dead = false
	is_dashing = false
	dash_timer = 0.0
	velocity = Vector2.ZERO
	warp_area.hide_warp()
	if possessing and is_instance_valid(controlled_body):
		controlled_body.on_released()
		controlled_body.queue_free()
	possessing = false
	footsteps_player.stop()
	waiting_body_player.stop()
	footsteps_player.stream = PLAYER_STEPS
	controlled_body = null
	current_move_speed = speed
	current_dash_distance = dash_distance
	base_player_dead = false
	sprite.visible = true
	sprite.stop()
	sprite.animation = "idle"
	sprite.frame = 0
	sprite.play("idle")
	$Shadow.visible = true
	$CollisionShape2D.set_deferred("disabled", false)
	camera.zoom = normal_zoom
	if is_instance_valid(possession_hud):
		possession_hud.hide_hud()

func _on_warp_expired() -> void:
	if not transfer_active:
		return
	print("warp failed respawning...")
	var world := get_parent()
	if world.has_method("reset_current_level"):
		world.reset_current_level()
	else:
		push_error("world is missing reset_current_level()")

func set_possessed_collision(body: EnemyAI, enabled: bool) -> void:
	if enabled:
		body.collision_layer = 4
		for enemy in get_tree().get_nodes_in_group("enemies"):
			var detector := enemy.get_node_or_null("PlayerDetector") as Area2D
			if detector:
				detector.set_collision_mask_value(3, true)
	else:
		body.collision_layer = 1
		for enemy in get_tree().get_nodes_in_group("enemies"):
			var detector := enemy.get_node_or_null("PlayerDetector") as Area2D
			if detector:
				detector.set_collision_mask_value(3, false)

func take_damage(_amount: float = 1.0, _source: Node = null) -> void:
	if possessing or base_player_dead:
		return
	base_player_dead = true
	_die_as_base_player()

func _die_as_base_player() -> void:
	velocity = Vector2.ZERO
	footsteps_player.stop()
	waiting_body_player.stop()
	is_dashing = false
	dash_timer = 0.0
	transfer_active = false
	warp_area.hide_warp()
	$CollisionShape2D.set_deferred("disabled", true)
	sprite.visible = true
	$Shadow.visible = false
	var death_facing := sprite.flip_h
	sprite.play("death")
	sprite.flip_h = death_facing
	await sprite.animation_finished
	if not is_inside_tree():
		return
	transfer_active = true
	warp_area.global_position = global_position
	warp_area.show_warp()
	var tween := create_tween().set_ignore_time_scale(true)
	tween.tween_property(camera, "zoom", warp_zoom, 0.35)
