extends TankAI
const HIT_SPEED_BOOST_MULTIPLIER := 1.3
const HIT_SPEED_BOOST_DURATION := 3.0
const AXE_THROW_SFX := preload("res://assets/Audio/sfx_skeleton_axe_trow.ogg")
const ICE_SMASH_SFX := preload("res://assets/Audio/sfx_skeleton_ice_attack.ogg")

@export var is_possessable := true
@export var ice_smash_cooldown: float = 10.0
@export var axe_throw_cooldown: float = 5.0

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var target_area: Area2D = $TargetArea
@onready var target_particles: GPUParticles2D = $TargetParticles
@onready var soul_line_particles: GPUParticles2D = $SoulLineParticles
@onready var axe: AnimatedSprite2D = $FlyingAxe

var extra_axes: Array[AnimatedSprite2D] = []
var reversing_death := false
var can_be_selected := false
var just_possessed := false
var attacking := false
var mouse_over_corpse := false
var ice_smash_scene: PackedScene = preload("res://scenes/IceSmash.tscn")
var ice_smash_active := false
var hit_speed_boost_timer := 0.0

signal selected

func _ready() -> void:
	super._ready()
	speed = possessed_move_speed / PX
	visual = sprite
	sprite.scale.x = absf(sprite.scale.x)
	add_to_group("possessable_bodies")
	collision_layer = 1
	collision_mask = 1
	sprite.animation_finished.connect(_on_animation_finished)
	target_area.input_event.connect(_on_target_area_input_event)
	target_area.mouse_entered.connect(_on_mouse_entered_corpse)
	target_area.mouse_exited.connect(_on_mouse_exited_corpse)
	var chain_texture := preload("res://assets/Sprites&Tiles/Chain.png")
	target_particles.texture = chain_texture
	soul_line_particles.texture = chain_texture
	target_particles.emitting = false
	target_particles.one_shot = false
	soul_line_particles.emitting = false
	soul_line_particles.visible = false
	var target_mat := target_particles.process_material as ParticleProcessMaterial
	target_mat.scale_min = 0.1
	target_mat.scale_max = 0.4
	var soul_mat := soul_line_particles.process_material as ShaderMaterial
	soul_mat.set_shader_parameter("scale_min", 0.1)
	soul_mat.set_shader_parameter("scale_max", 0.4)
	target_particles.material.set_shader_parameter(
		"tint", Color(0.062, 0.733, 0.871, 1.0)
	)
	soul_line_particles.material.set_shader_parameter(
		"tint", Color(0.062, 0.733, 0.871, 1.0)
	)
	if not dead_on_start:
		sprite.play("idle")

func _update_facing() -> void:
	if movement_dir.x > 0.001:
		sprite.flip_h = false
	elif movement_dir.x < -0.001:
		sprite.flip_h = true
	if alerted and not is_possessed:
		print("Tank movement:", movement_dir.x, " | flip:", sprite.flip_h)

func _process(delta: float) -> void:
	if hit_speed_boost_timer > 0.0:
		hit_speed_boost_timer = maxf(0.0, hit_speed_boost_timer - delta)
		var multiplier := (HIT_SPEED_BOOST_MULTIPLIER if hit_speed_boost_timer > 0.0 else 1.0)
		speed = (possessed_move_speed / PX) * multiplier
		_update_possessed_player_speed(multiplier)
	var player := get_parent().get_tree().get_first_node_in_group("player")
	if player == null:
		return
	if just_possessed:
		just_possessed = false
		return
	if is_possessed:
		target_particles.emitting = false
		hide_soul_chain()
		if not attacking and not reversing_death:
			if Input.is_action_just_pressed("mage_attack_left") and is_ability_ready(0):
				start_ability_cooldown(0, axe_throw_cooldown)
				throw_axe_at(get_global_mouse_position())
			elif Input.is_action_just_pressed("mage_attack_right") and is_ability_ready(1):
				start_ability_cooldown(1, ice_smash_cooldown)
				start_ice_smash()
		return
	var in_range : bool = (
		global_position.distance_to(player.global_position) <= player.warp_area.warp_radius
	)
	if can_be_selected and is_dead and in_range and mouse_over_corpse:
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

func _on_animation_finished() -> void:
	if sprite.animation == "death" and not reversing_death:
		is_dead = true
		sprite.stop()
		sprite.frame = sprite.sprite_frames.get_frame_count("death") - 1
		_finish_corpse()

func play_reverse_death() -> void:
	reversing_death = true
	is_dead = false
	sprite.visible = true
	sprite.animation = "death"
	sprite.frame = sprite.sprite_frames.get_frame_count("death") - 1
	sprite.play_backwards("death")
	await sprite.animation_finished
	if not is_inside_tree():
		return
	sprite.play("idle")
	reversing_death = false

func _on_target_area_input_event(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if not is_dead or not can_be_selected or is_possessed:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			var player = get_parent().get_tree().get_first_node_in_group("player")
			if player == null:
				return
			if global_position.distance_to(player.global_position) > player.warp_area.warp_radius:
				return
			selected.emit()
			player.possess_mage(self)

func _on_mouse_entered_corpse() -> void:
	mouse_over_corpse = true

func _on_mouse_exited_corpse() -> void:
	mouse_over_corpse = false
	target_particles.emitting = false
	hide_soul_chain()

func update_soul_chain() -> void:
	var player := get_parent().get_tree().get_first_node_in_group("player")
	if player == null:
		hide_soul_chain()
		return
	var target_mat := target_particles.process_material as ParticleProcessMaterial
	var target_radius: float = target_mat.emission_ring_radius
	target_mat.emission_ring_inner_radius = target_radius - 5.0
	var circle_center: Vector2 = target_particles.global_position
	var player_position: Vector2 = player.global_position
	var direction := (player_position - circle_center).normalized()
	if direction == Vector2.ZERO:
		hide_soul_chain()
		return
	var start := circle_center + direction * target_radius
	var end := player_position
	var line := end - start
	var line_length: float = line.length()
	if line_length <= 1.0:
		hide_soul_chain()
		return
	soul_line_particles.global_position = start + line * 0.5
	soul_line_particles.rotation = line.angle()
	var mat := soul_line_particles.process_material as ShaderMaterial
	mat.set_shader_parameter("line_half_length", line_length * 0.5)
	mat.set_shader_parameter("line_half_width", 2.5)
	soul_line_particles.amount = 30
	soul_line_particles.lifetime = 0.15
	soul_line_particles.preprocess = 0.5
	soul_line_particles.local_coords = true
	soul_line_particles.emitting = true
	soul_line_particles.visible = true

func hide_soul_chain() -> void:
	soul_line_particles.emitting = false
	soul_line_particles.visible = false

func start_ice_smash(target_position: Vector2 = Vector2.ZERO) -> void:
	if (not is_possessed and not alerted) or ice_smash_active:
		return
	if target_position == Vector2.ZERO:
		target_position = get_global_mouse_position()
	ice_smash_active = true
	attacking = true
	var attack_sprite: AnimatedSprite2D = $AttackSprite
	var facing_right := target_position.x >= global_position.x
	sprite.flip_h = not facing_right
	attack_sprite.flip_h = not facing_right
	sprite.visible = false
	attack_sprite.visible = true
	attack_sprite.play("sword_slam")
	await get_tree().create_timer(0.333).timeout
	if not is_inside_tree() or is_dead:
		return
	AudioManager.play_sfx_2d(ICE_SMASH_SFX, global_position)
	var smash = ice_smash_scene.instantiate()
	smash.range_multiplier = (1.0 + SoulManager.get_upgrade_total("Tank", "IceSmashRange"))
	get_parent().add_child(smash)
	smash.start(global_position, self)
	await attack_sprite.animation_finished
	if not is_inside_tree() or is_dead:
		return
	sprite.visible = true
	sprite.play("idle")
	attack_sprite.visible = false
	attacking = false
	ice_smash_active = false

func throw_axe_at(target_position: Vector2) -> void:
	if not (is_possessed or alerted) or attacking:
		return
	attacking = true
	var attack_sprite: AnimatedSprite2D = $AttackSprite
	var facing_right := target_position.x >= global_position.x
	sprite.flip_h = not facing_right
	attack_sprite.flip_h = not facing_right
	sprite.visible = false
	attack_sprite.visible = true
	attack_sprite.play("axe_throw")
	while attack_sprite.animation == "axe_throw" and attack_sprite.frame < 3:
		await get_tree().process_frame
	if not is_inside_tree() or is_dead:
		return
	var additional_axes := int(SoulManager.get_upgrade_total("Tank", "AdditionalAxes"))
	var total_axes := 1 + additional_axes
	var axes: Array[AnimatedSprite2D] = [axe]
	while extra_axes.size() < additional_axes:
		var extra_axe := axe.duplicate() as AnimatedSprite2D
		add_child(extra_axe)
		extra_axes.append(extra_axe)
	for extra_axe in extra_axes:
		if axes.size() >= total_axes:
			break
		axes.append(extra_axe)
	AudioManager.play_sfx_2d(AXE_THROW_SFX, global_position)
	var base_direction := (target_position - global_position).normalized()
	var throw_distance := global_position.distance_to(target_position)
	var spread := deg_to_rad(12.0)
	for i in range(total_axes):
		var offset := (float(i) - float(total_axes - 1) / 2.0) * spread
		var direction := base_direction.rotated(offset)
		var individual_target := global_position + direction * throw_distance
		axes[i].launch(global_position, individual_target)
	await attack_sprite.animation_finished
	if not is_inside_tree() or is_dead:
		return
	sprite.visible = true
	sprite.play("idle")
	attack_sprite.visible = false
	attacking = false

func _play_death() -> void:
	reversing_death = false
	$AttackSprite.visible = false
	sprite.visible = true
	sprite.play("death")
	if SoulManager.has_upgrade("ice_death"):
		var smash = ice_smash_scene.instantiate()
		smash.range_multiplier = (1.0 + SoulManager.get_upgrade_total("Tank", "IceSmashRange"))
		smash.affect_all_factions = true 
		get_parent().add_child(smash)
		smash.start(global_position, self)

func _show_corpse_pose() -> void:
	reversing_death = false
	sprite.stop()
	sprite.animation = "death"
	sprite.frame = sprite.sprite_frames.get_frame_count("death") - 1

func _play_revive() -> void:
	play_reverse_death()

func _abort_actions() -> void:
	attacking = false
	ice_smash_active = false
	$AttackSprite.visible = false
	sprite.visible = true
	hide_soul_chain()

func _get_damage_reduction() -> float:
	return clampf(SoulManager.get_upgrade_total("Tank", "DamageReduction"), 0.0, 0.75)

func _on_tank_attack_hit() -> void:
	if not SoulManager.has_upgrade("tank_booster_2"):
		return
	hit_speed_boost_timer = HIT_SPEED_BOOST_DURATION
	speed = (possessed_move_speed / PX) * HIT_SPEED_BOOST_MULTIPLIER
	_update_possessed_player_speed(HIT_SPEED_BOOST_MULTIPLIER)

func _update_possessed_player_speed(multiplier: float) -> void:
	for body in get_tree().get_nodes_in_group("player"):
		if body == self:
			continue
		if body.get("controlled_body") == self:
			body.set("current_move_speed", possessed_move_speed * multiplier)
