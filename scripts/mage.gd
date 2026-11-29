extends MageAI
@export var is_possessable := true
@export var energy_ball_cooldown: float = 4.0
@export var fireball_burst_cooldown: float = 2.0
@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var target_area: Area2D = $TargetArea
@onready var target_particles: GPUParticles2D = $TargetParticles
@onready var soul_line_particles: GPUParticles2D = $SoulLineParticles

var reversing_death := false
var can_be_selected := false
var soul_particle_timer: float = 0.0
var soul_dots: Array[Sprite2D] = []
var soul_dot_count: int = 30
var mouse_over_corpse := false
var attacking := false
var attack_sequence: int = 0
var just_possessed := false
var soul_transfer_active := false

const ELECTRIC_CAST_SFX := preload("res://assets/Audio/sfx_mage_electric_cast.ogg")
const FIRE_CAST_SFX := preload("res://assets/Audio/sfx_mage_fire_cast.ogg")

signal selected

func _ready():
	super._ready()
	visual = sprite
	add_to_group("possessable_bodies")
	sprite.animation_finished.connect(_on_animation_finished)
	target_area.input_event.connect(_on_target_area_input_event)
	target_area.mouse_entered.connect(_on_mouse_entered_corpse)
	target_area.mouse_exited.connect(_on_mouse_exited_corpse)
	if not dead_on_start:
		sprite.play("idle")
	var ember_texture = preload("res://assets/Sprites&Tiles/Chain.png")
	target_particles.texture = ember_texture
	soul_line_particles.texture = preload("res://assets/Sprites&Tiles/Chain.png")
	target_particles.emitting = false
	target_particles.one_shot = false
	soul_line_particles.emitting = false
	soul_line_particles.visible = false
	var target_mat := target_particles.process_material as ParticleProcessMaterial
	target_mat.scale_min = 0.1
	target_mat.scale_max = 0.4
	var soul_line_mat := soul_line_particles.process_material as ShaderMaterial
	soul_line_mat.set_shader_parameter("scale_min", 0.1)
	soul_line_mat.set_shader_parameter("scale_max", 0.4)
	target_particles.material.set_shader_parameter("tint", Color(0.062, 0.733, 0.871, 1.0))
	soul_line_particles.material.set_shader_parameter("tint", Color(0.062, 0.733, 0.871, 1.0))

func _on_animation_finished():
	if sprite.animation == "death" and not reversing_death:
		is_dead = true
		sprite.stop()
		sprite.frame = sprite.sprite_frames.get_frame_count("death") - 1
		_finish_corpse()

func _input_event(_viewport, event, _shape_idx): 
	if not is_dead:
		return
	if not can_be_selected:
		return
	var player = get_tree().get_first_node_in_group("player")
	if global_position.distance_to(player.global_position) > player.warp_area.warp_radius:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			selected.emit()
			play_soul_transfer()
			player.possess_mage(self)

func _on_target_area_input_event(_viewport, event, _shape_idx):
	if not is_dead:
		return
	if not can_be_selected:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			var player = get_tree().get_first_node_in_group("player")
			if global_position.distance_to(player.global_position) > player.warp_area.warp_radius:
				return
			selected.emit()
			play_soul_transfer()
			player.possess_mage(self)

func _process(delta):
	var player = get_tree().get_first_node_in_group("player")
	if is_possessed and not attacking and not reversing_death and not just_possessed:
		if Input.is_action_just_pressed("mage_attack_right") and is_ability_ready(1):
			start_ability_cooldown(1, energy_ball_cooldown)
			attack_right()
		if Input.is_action_just_pressed("mage_attack_left") and is_ability_ready(0):
			start_ability_cooldown(0, fireball_burst_cooldown)
			attack_left()
	if just_possessed:
		just_possessed = false
	if is_possessed:
		target_particles.emitting = false
		if not soul_transfer_active:
			hide_soul_chain()
		return
	if soul_transfer_active:
		return
	var distance_to_player: float = global_position.distance_to(player.global_position)
	var in_range: bool = distance_to_player <= player.warp_area.warp_radius
	if can_be_selected and in_range and mouse_over_corpse:
		target_particles.emitting = true
		update_soul_chain()
	else:
		target_particles.emitting = false
		hide_soul_chain()
	if not is_dead and not is_possessed and not attacking:
		if movement_dir.length_squared() > 0.01:
			if sprite.animation != "walk":
				sprite.play("walk")
		else:
			if sprite.animation != "idle":
				sprite.play("idle")

func create_soul_dots():
	var dot_texture := target_particles.texture
	for i in range(soul_dot_count):
		var dot := Sprite2D.new()
		dot.texture = dot_texture
		dot.scale = Vector2(0.3, 0.3)
		dot.modulate = Color(1.0, 1.0, 1.0, 0.8)
		dot.z_index = 100
		dot.visible = false
		add_child(dot)
		soul_dots.append(dot)

func update_soul_chain():
	var player = get_tree().get_first_node_in_group("player")
	var target_mat := target_particles.process_material as ParticleProcessMaterial
	var target_radius: float = target_mat.emission_ring_radius
	target_mat.emission_ring_inner_radius = target_radius - 5.0
	var circle_center: Vector2 = target_particles.global_position
	var player_position: Vector2 = player.global_position
	var direction := (player_position - circle_center).normalized()
	if direction == Vector2.ZERO:
		soul_line_particles.emitting = false
		return
	var start := circle_center + direction * target_radius
	var end := player_position
	var line := end - start
	var line_length: float = line.length()
	if line_length <= 1.0:
		soul_line_particles.emitting = false
		return
	soul_line_particles.global_position = start + line * 0.5
	soul_line_particles.rotation = line.angle()
	var mat := soul_line_particles.process_material as ShaderMaterial
	mat.set_shader_parameter(
		"line_half_length",
		line_length * 0.5
	)
	mat.set_shader_parameter(
		"line_half_width",
		2.5
	)
	soul_line_particles.amount = 30
	soul_line_particles.lifetime = 0.15
	soul_line_particles.preprocess = 0.5
	soul_line_particles.local_coords = true
	soul_line_particles.emitting = true
	soul_line_particles.visible = true

func hide_soul_chain():
	soul_line_particles.emitting = false
	soul_line_particles.visible = false

func play_reverse_death():
	reversing_death = true
	is_dead = false
	var death_frames := sprite.sprite_frames.get_frame_count("death")
	sprite.visible = true
	sprite.animation = "death"
	sprite.frame = death_frames - 1
	sprite.play_backwards("death")
	await sprite.animation_finished
	sprite.play("idle")
	reversing_death = false

func _on_mouse_entered_corpse():
	mouse_over_corpse = true
	if can_be_selected and is_dead and not is_possessed:
		target_particles.emitting = true

func _on_mouse_exited_corpse():
	mouse_over_corpse = false
	target_particles.emitting = false
	hide_soul_chain()

func attack_right(target_position: Vector2 = Vector2.INF):
	attack_sequence += 1
	var sequence := attack_sequence
	attacking = true
	var aim_position := get_global_mouse_position() if target_position == Vector2.INF else target_position
	var direction := (aim_position - global_position).normalized()
	sprite.visible = false
	$AttackSprite.visible = true
	$AttackSprite.stop()
	$AttackSprite.frame = 0
	$AttackSprite.play("slam")
	while $AttackSprite.frame < 11:
		await get_tree().process_frame
		if sequence != attack_sequence or is_dead:
			return
	AudioManager.play_sfx_2d(ELECTRIC_CAST_SFX, global_position)
	var orb_count := 1 + int(SoulManager.get_upgrade_total("Mage", "AdditionalLightningBalls"))
	var damage_multiplier := 1.0 + SoulManager.get_upgrade_total("Mage", "MageDamageBoost")
	var orb_multiplier := SoulManager.get_upgrade_total("Mage", "ElectricOrbSpeedAndAOE")
	var orb_speed_multiplier := 2.0 if orb_multiplier > 0.0 else 1.0
	var orb_aoe_multiplier := 2.0 if orb_multiplier > 0.0 else 1.0
	for i in range(orb_count):
		var ball = preload("res://scenes/EnergyBall.tscn").instantiate()
		ball.direct_damage *= damage_multiplier
		ball.lightning_damage *= damage_multiplier
		ball.speed *= orb_speed_multiplier
		ball.lightning_hitbox_size *= orb_aoe_multiplier
		ball.owner_instance_id = get_instance_id()
		ball.owner_was_possessed = is_possessed
		get_parent().get_parent().get_node("Map").add_child(ball)
		ball.global_position = global_position
		var spread := deg_to_rad(8.0)
		var offset := (float(i) - float(orb_count - 1) / 2.0) * spread
		ball.direction = direction.rotated(offset).normalized()
	while $AttackSprite.frame < 15:
		await get_tree().process_frame
		if sequence != attack_sequence or is_dead:
			return
	sprite.visible = true
	$AttackSprite.visible = false
	attacking = false

func attack_left(target_position: Vector2 = Vector2.INF):
	attack_sequence += 1
	var sequence := attack_sequence
	attacking = true
	sprite.visible = false
	$AttackSprite.visible = true
	$AttackSprite.stop()
	$AttackSprite.frame = 0
	$AttackSprite.play("slam")
	var aim_position := get_global_mouse_position() if target_position == Vector2.INF else target_position
	var direction := (aim_position - global_position).normalized()
	var fireballs: Array[Area2D] = []
	var fireball_count := 8 + int(SoulManager.get_upgrade_total("Mage", "AdditionalFireballs"))
	var circle_radius := 35.0
	for i in range(fireball_count):
		var fireball = preload("res://scenes/Fireball.tscn").instantiate()
		var damage_multiplier := 1.0 + SoulManager.get_upgrade_total("Mage", "MageDamageBoost")
		fireball.damage *= damage_multiplier
		fireball.owner_was_possessed = is_possessed
		get_parent().add_child(fireball)
		var angle := (TAU / fireball_count) * i
		fireball.global_position = global_position + Vector2(cos(angle), sin(angle)) * circle_radius
		fireballs.append(fireball)
		AudioManager.play_sfx_2d(FIRE_CAST_SFX, global_position)
		await get_tree().create_timer(0.08).timeout
		if sequence != attack_sequence or is_dead:
			return
	while $AttackSprite.frame < 11:
		await get_tree().process_frame
		if sequence != attack_sequence or is_dead:
			return
	AudioManager.play_sfx_2d(FIRE_CAST_SFX, global_position)
	for fireball in fireballs:
		if is_instance_valid(fireball):
			var random_angle := deg_to_rad(randf_range(-0.5, 0.5))
			var random_speed := randf_range(280.0, 300.0)
			fireball.direction = direction.rotated(random_angle)
			fireball.speed = random_speed
			fireball.launched = true
	while $AttackSprite.frame < 15:
		await get_tree().process_frame
		if sequence != attack_sequence or is_dead:
			return
	sprite.visible = true
	$AttackSprite.visible = false
	attacking = false

func play_soul_transfer():
	soul_transfer_active = true
	var chain_shader := soul_line_particles.material as ShaderMaterial
	soul_line_particles.visible = true
	soul_line_particles.emitting = true
	chain_shader.set_shader_parameter("dissolve_position", -1.0)
	var duration := 10.0
	var elapsed := 0.0
	while elapsed < duration:
		await get_tree().process_frame
		if not is_inside_tree():
			return
		elapsed += get_process_delta_time()
		var progress := elapsed / duration
		chain_shader.set_shader_parameter(
			"dissolve_position",
			progress
		)
	soul_line_particles.emitting = false
	soul_line_particles.visible = false
	soul_transfer_active = false

func _play_death() -> void:
	reversing_death = false
	if SoulManager.has_upgrade("fireball_death"):
		_spawn_death_fireballs()
	sprite.play("death")

func _spawn_death_fireballs() -> void:
	var fireball_count := 8 + int(SoulManager.get_upgrade_total("Mage", "AdditionalFireballs"))
	var damage_multiplier := 1.0 +SoulManager.get_upgrade_total("Mage", "MageDamageBoost")
	for i in range(fireball_count):
		var fireball = preload("res://scenes/Fireball.tscn").instantiate()
		fireball.damage *= damage_multiplier
		fireball.owner_was_possessed = is_possessed
		get_parent().add_child(fireball)
		fireball.global_position = global_position
		var angle := TAU * float(i) / float(fireball_count)
		fireball.direction = Vector2.from_angle(angle)
		fireball.speed = randf_range(280.0, 300.0)
		fireball.launched = true

func _show_corpse_pose() -> void:
	reversing_death = false
	sprite.stop()
	sprite.animation = "death"
	sprite.frame = sprite.sprite_frames.get_frame_count("death") - 1

func _play_revive() -> void:
	play_reverse_death()

func _abort_actions() -> void:
	attack_sequence += 1
	attacking = false
	soul_transfer_active = false
	hide_soul_chain()
	$AttackSprite.visible = false
	sprite.visible = true
