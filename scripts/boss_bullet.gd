extends Area2D
@export var speed: float = 180.0
@export var rotation_speed: float = 360.0
@export var lifetime: float = 8.0
@export var emission_strength: float = 4.0

@onready var sprite: Sprite2D = $Sprite2D

var direction: Vector2 = Vector2.DOWN
var active := true

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	get_tree().create_timer(lifetime).timeout.connect(queue_free)

func _physics_process(delta: float) -> void:
	if not active:
		return
	global_position += direction.normalized() * speed * delta
	sprite.rotation += deg_to_rad(rotation_speed) * delta

func launch(new_direction: Vector2) -> void:
	direction = new_direction.normalized()

func _on_body_entered(body: Node2D) -> void:
	if not active:
		return
	if not body.is_in_group("player"):
		return
	if body.is_in_group("base_player"):
		body.take_damage(9999999.0, self)
	active = false
	set_physics_process(false)
	monitoring = false
	var world := get_tree().get_first_node_in_group("world")
	#if world != null and world.has_method("reset_current_level"):
		#world.reset_current_level()
	queue_free()
