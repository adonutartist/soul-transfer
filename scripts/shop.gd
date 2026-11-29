extends Node2D
const SKILL_TREE_SCENE: PackedScene = preload("res://scenes/SkillTree.tscn")
const DOOR_OPEN_SFX := preload("res://assets/Audio/sfx_door_opens.ogg")

@onready var interaction_area: Area2D = $Sprite2D/InteractionArea
@onready var shop_door: AnimatedSprite2D = $Map/Sprite2D
@onready var exit_trigger: Area2D = $ExitTrigger

var player_in_range := false
var player_controller: Node = null
var skill_tree: Control
var enter_was_pressed := false
var door_opened := false
var level_unlocked := false

func _ready() -> void:
	interaction_area.body_entered.connect(_on_body_entered)
	interaction_area.body_exited.connect(_on_body_exited)
	exit_trigger.monitoring = false
	exit_trigger.body_entered.connect(_on_exit_trigger_body_entered)
	player_controller = get_parent().get_node_or_null("Player")
	SoulManager.balance_changed.connect(_on_souls_changed)
	shop_door.stop()
	shop_door.frame = 0
	shop_door.sprite_frames.set_animation_loop(&"default", false)
	shop_door.animation_finished.connect(_on_door_animation_finished)
	_create_skill_tree()
	if SoulManager.souls <= 0:
		_open_shop_door()

func _process(_delta: float) -> void:
	var enter_pressed := (
		Input.is_key_pressed(KEY_ENTER)
		or Input.is_key_pressed(KEY_KP_ENTER)
	)
	if enter_pressed and not enter_was_pressed:
		if player_in_range and not skill_tree.visible:
			open_skill_tree()
	enter_was_pressed = enter_pressed

func _create_skill_tree() -> void:
	var canvas := CanvasLayer.new()
	canvas.layer = 0
	add_child(canvas)
	var world := get_parent()
	var custom_cursor := world.get_node_or_null("CustomCursor")
	if custom_cursor:
		world.move_child(custom_cursor, world.get_child_count() - 1)
	skill_tree = SKILL_TREE_SCENE.instantiate() as Control
	canvas.add_child(skill_tree)
	_set_skill_tree_light_mask(skill_tree)
	skill_tree.visible = false

func _set_skill_tree_light_mask(node: Node) -> void:
	if node is CanvasItem:
		node.light_mask = 2
	for child in node.get_children():
		_set_skill_tree_light_mask(child)

func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		player_in_range = true

func _on_body_exited(body: Node2D) -> void:
	if body.is_in_group("player"):
		player_in_range = false

func open_skill_tree() -> void:
	if not player_in_range or SoulManager.souls <= 0 or door_opened:
		return
	AudioManager.play_sfx_2d(preload("res://assets/Audio/sfx_merchant_interaction.ogg"), $Sprite2D.global_position)
	skill_tree.visible = true
	if is_instance_valid(player_controller):
		player_controller.transitioning = true

func _on_souls_changed(new_balance: int) -> void:
	if new_balance <= 0:
		if is_instance_valid(skill_tree) and skill_tree.visible:
			skill_tree.visible = false
		if is_instance_valid(player_controller):
			player_controller.transitioning = false
		_open_shop_door()

func _open_shop_door() -> void:
	if door_opened:
		return
	door_opened = true
	AudioManager.play_sfx_2d(DOOR_OPEN_SFX, shop_door.global_position)
	shop_door.play("default")

func _on_door_animation_finished() -> void:
	if shop_door.animation == &"default":
		level_unlocked = true
		exit_trigger.monitoring = true
		print("Shop completed. Exit unlocked")

func _on_exit_trigger_body_entered(body: Node2D) -> void:
	if not level_unlocked:
		return
	if not body.is_in_group("player"):
		return
	var world = get_parent()
	if world.shop_next_scene_path.is_empty():
		push_error("Shop destination has not been set")
		return
	var destination := load(world.shop_next_scene_path) as PackedScene
	if destination == null:
		push_error("couldnt load shop destination")
		return
	world.change_level(destination)
