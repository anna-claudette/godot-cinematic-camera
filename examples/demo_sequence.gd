extends Node3D
## Demo script showing how to use the Cinematic Camera system.
##
## Attach this to the root of demo_scene.tscn. It demonstrates tracking,
## profiles, shot sequences, rails, and screen shake.

@onready var camera: CinematicCamera = $CinematicCamera
@onready var target: Node3D = $Target
@onready var secondary_target: Node3D = $SecondaryTarget
@onready var rail_path: Path3D = $CameraRail
@onready var rail_follower: RailFollower = $RailFollower

var _sequence: ShotSequence
var _demo_step: int = 0


func _ready() -> void:
	# Start with a wide establishing shot.
	camera.hold_at(Vector3(0, 8, 20), Vector3.ZERO, 60.0, true)
	print("[Demo] Press SPACE to advance through demo steps.")
	print("[Demo] Press R to reset.")


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				_advance_demo()
			KEY_R:
				_reset_demo()


func _advance_demo() -> void:
	_demo_step += 1
	match _demo_step:
		1:
			_demo_tracking()
		2:
			_demo_profiles()
		3:
			_demo_move_to()
		4:
			_demo_shake()
		5:
			_demo_sequence()
		6:
			_demo_rail()
		_:
			print("[Demo] Sequence complete! Press R to reset.")


func _reset_demo() -> void:
	_demo_step = 0
	if _sequence:
		_sequence.stop()
	rail_follower.stop()
	camera.hold_at(Vector3(0, 8, 20), Vector3.ZERO, 60.0, true)
	print("[Demo] Reset. Press SPACE to begin.")


# ── Demo Steps ───────────────────────────────────────────────────────────────

func _demo_tracking() -> void:
	print("[Demo 1] Tracking target with default framing.")
	camera.track(target)


func _demo_profiles() -> void:
	print("[Demo 2] Applying close-up profile.")
	camera.apply_profile(CameraProfile.close_up())

	# After 2 seconds, switch to dramatic low angle.
	await get_tree().create_timer(2.0).timeout
	print("[Demo 2] Switching to dramatic low angle.")
	camera.apply_profile(CameraProfile.dramatic_low())


func _demo_move_to() -> void:
	print("[Demo 3] Smooth move to a scripted position.")
	var tween := camera.move_to(Vector3(10, 3, 10), target.global_position, 40.0, 3.0)
	await tween.finished
	print("[Demo 3] Move complete. Resuming tracking.")
	camera.resume_tracking()


func _demo_shake() -> void:
	print("[Demo 4] Screen shake!")
	camera.shake(0.7, 0.5)
	await camera.shake_completed
	print("[Demo 4] Shake finished.")


func _demo_sequence() -> void:
	print("[Demo 5] Playing a 3-shot sequence.")
	_sequence = ShotSequence.new(camera)
	_sequence.add_shot({
		"position": Vector3(-8, 2, 8),
		"look_at": target.global_position,
		"fov": 35.0,
		"duration": 2.0,
		"transition": ShotSequence.Transition.SMOOTH,
		"hold": 1.0,
		"on_enter": func() -> void: print("  Shot 1: Close approach"),
	})
	_sequence.add_shot({
		"position": Vector3(0, 12, 0.1),
		"look_at": target.global_position,
		"fov": 60.0,
		"duration": 1.5,
		"transition": ShotSequence.Transition.SMOOTH,
		"hold": 0.5,
		"on_enter": func() -> void: print("  Shot 2: Bird's eye"),
	})
	_sequence.add_shot({
		"position": Vector3(5, 1, 5),
		"look_at": target.global_position,
		"fov": 45.0,
		"duration": 2.0,
		"transition": ShotSequence.Transition.SMOOTH,
		"on_enter": func() -> void: print("  Shot 3: Low dramatic"),
	})

	_sequence.shot_changed.connect(func(idx: int) -> void:
		print("  [Sequence] Now on shot %d" % idx)
	)
	_sequence.sequence_completed.connect(func() -> void:
		print("[Demo 5] Sequence complete.")
	)

	_sequence.play()


func _demo_rail() -> void:
	print("[Demo 6] Rail camera follow.")
	rail_follower.camera = camera
	rail_follower.path = rail_path
	rail_follower.look_at_target = target
	rail_follower.speed = 4.0
	rail_follower.rail_completed.connect(func() -> void:
		print("[Demo 6] Rail complete. Resuming tracking.")
		camera.track(target)
	)
	rail_follower.start()
