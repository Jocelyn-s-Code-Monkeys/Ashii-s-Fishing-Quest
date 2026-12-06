extends Node3D

@export var animation_player : AnimationPlayer
@export var animtion_track : StringName

func _ready() -> void:
	visibility_changed.connect(on_vis_changed)

func on_vis_changed() -> void:
	animation_player.play(animtion_track)
