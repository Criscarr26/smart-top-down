class_name Potion
extends Node2D
## Healing potion. Usable by ANY actor:
## the player keeps it in the inventory and uses it when they want, enemies
## consume it when they pick it up.
##
## Pickup is resolved by the Arena by distance, not by an Area2D, so it is
## deterministic within the same tick.

var available: bool = true
## Ticks to respawn. -1 = does not respawn.
var respawn_ticks: int = -1
var _respawn_left: int = 0
var _sprite: Sprite2D = null
var _bob: float = 0.0


func enable_visuals() -> void:
	var tex := AssetLibrary.texture("potion")
	if tex == null:
		return
	_sprite = Sprite2D.new()
	_sprite.texture = tex
	add_child(_sprite)
	set_process(true)


func _process(delta: float) -> void:
	if _sprite == null:
		return
	# Gentle bobbing: it draws attention to a pickup without
	# needing particles or animation.
	_bob += delta * 3.0
	_sprite.position.y = sin(_bob) * 2.5
	_sprite.visible = available


func take() -> bool:
	if not available:
		return false
	available = false
	_respawn_left = respawn_ticks
	visible = false
	return true


func sim_tick() -> void:
	if available or respawn_ticks < 0:
		return
	_respawn_left -= 1
	if _respawn_left <= 0:
		available = true
		visible = true
		queue_redraw()


func reset() -> void:
	available = true
	visible = true
	_respawn_left = 0
	queue_redraw()


func _draw() -> void:
	if not available or _sprite != null:
		return
	draw_circle(Vector2.ZERO, 7.0, Color(0.25, 0.9, 0.45))
	draw_circle(Vector2.ZERO, 3.0, Color(0.85, 1.0, 0.9))
