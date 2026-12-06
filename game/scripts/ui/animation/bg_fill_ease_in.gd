extends Button

class_name BtnProgressBarFill

@export var progress_bar: ProgressBar = null

const REST_FILL_PERCENT := 0
const HOVER_FILL_PERCENT := 100
const DURATION := 0.2

var _tween: Tween = null
# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	offset_transform_enabled = true
	mouse_entered.connect(_on_anim_button_mousse_entered)
	mouse_exited.connect(_on_anim_button_mousse_exited)
	button_down.connect(_on_anim_button_button_down)


func _on_anim_button_mousse_entered() -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(progress_bar, "value", HOVER_FILL_PERCENT, DURATION).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	pass

func _on_anim_button_mousse_exited() -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(progress_bar, "value", REST_FILL_PERCENT, DURATION).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	pass

func _on_anim_button_button_down() -> void:
	pass
