extends Node2D
@export var level_6_scene: PackedScene
@export var soul_reward: int = 5

@onready var door: AnimatedSprite2D = $Map/Sprite2D
@onready var exit_trigger: Area2D = $ExitTrigger

var remaining_enemies: int = 0
var door_opening: bool = false
var level_unlocked: bool = false
var soul_awarded: bool = false
var counted_enemy_ids: Dictionary = {}

const DOOR_OPEN_SFX := preload("res://assets/Audio/sfx_door_opens.ogg")

func _ready() -> void:
	door.stop()
	door.frame = 0
	door.sprite_frames.set_animation_loop(&"default", false)
	exit_trigger.monitoring = false
	door.animation_finished.connect(_on_door_animation_finished)
	exit_trigger.body_entered.connect(_on_exit_trigger_body_entered)
	for enemy in $Enemies.get_children():
		if enemy is EnemyAI:
			if not enemy.dead_on_start and not enemy.is_dead:
				remaining_enemies += 1
				var enemy_id := enemy.get_instance_id()
				counted_enemy_ids[enemy_id] = true
				enemy.died.connect(_on_enemy_died)
	print("Enemies remaining: ", remaining_enemies)
	if remaining_enemies == 0:
		_open_door()

func _on_enemy_died(body: EnemyAI) -> void:
	var enemy_id := body.get_instance_id()
	if not counted_enemy_ids.has(enemy_id):
		return
	counted_enemy_ids.erase(enemy_id)
	remaining_enemies = maxi(0, remaining_enemies - 1)
	print("Enemies remaining: ", remaining_enemies)
	if remaining_enemies == 0:
		_open_door()

func _open_door() -> void:
	if door_opening:
		return
	door_opening = true
	AudioManager.play_sfx_2d(DOOR_OPEN_SFX, door.global_position)
	door.play("default")

func _on_door_animation_finished() -> void:
	if door.animation == &"default":
		level_unlocked = true
		exit_trigger.monitoring = true
		if not soul_awarded:
			soul_awarded = true
			SoulManager.add_souls(soul_reward)
		print("Level 1 completed. Exit unlocked")

func _on_exit_trigger_body_entered(body: Node2D) -> void:
	if not level_unlocked:
		return
	if not body.is_in_group("player"):
		return
	if level_6_scene == null:
		push_error("level 6 scene has not been assigned")
		return
	get_parent().change_level(level_6_scene)
