@tool
class_name RailFollower
extends Node3D
## Moves a [CinematicCamera] along a [Path3D] rail.
##
## Attach this node as a child or sibling of a [Path3D]. Assign the camera and
## path, then call [method start]. The camera will smoothly follow the path
## while optionally looking at a target node.
##
## [codeblock]
## rail.path = $CameraRail
## rail.camera = $CinematicCamera
## rail.look_at_target = $Player
## rail.start()
## [/codeblock]

# ── Signals ──────────────────────────────────────────────────────────────────

## Emitted when the camera begins following the rail.
signal rail_started
## Emitted when the camera reaches the end of the rail.
signal rail_completed
## Emitted every frame with the current progress ratio (0-1).
signal progress_updated(ratio: float)

# ── Exports ──────────────────────────────────────────────────────────────────

## The Path3D to follow.
@export var path: Path3D = null
## The CinematicCamera to drive.
@export var camera: CinematicCamera = null
## Optional look-at target. If null, the camera faces along the path tangent.
@export var look_at_target: Node3D = null

@export_group("Movement")
## Speed along the path in units per second.
@export_range(0.01, 100, 0.01) var speed: float = 5.0
## If true the camera loops back to the start when it reaches the end.
@export var loop: bool = false
## If true the follower plays automatically when the scene starts.
@export var autoplay: bool = false
## Easing curve applied to the progress (null = linear).
@export var ease_curve: Curve = null

@export_group("Smoothing")
## Position smoothing factor for the camera. 0 = instant.
@export_range(0, 50, 0.1) var position_smoothing: float = 8.0
## Look-at smoothing factor. 0 = instant.
@export_range(0, 50, 0.1) var look_smoothing: float = 10.0

# ── State ────────────────────────────────────────────────────────────────────

var _running: bool = false
var _paused: bool = false
## Raw linear progress in distance units along the curve.
var _distance: float = 0.0
var _path_length: float = 0.0

# ── Lifecycle ────────────────────────────────────────────────────────────────

func _ready() -> void:
	set_process(false)
	if autoplay:
		# Defer so sibling nodes have time to initialize.
		call_deferred("start")


func _process(delta: float) -> void:
	if not _running or _paused:
		return
	if not path or not path.curve or path.curve.point_count < 2:
		push_warning("RailFollower: path has no valid curve.")
		stop()
		return

	_distance += speed * delta
	var ratio := _distance / _path_length

	if ratio >= 1.0:
		if loop:
			_distance = fmod(_distance, _path_length)
			ratio = _distance / _path_length
		else:
			ratio = 1.0
			_distance = _path_length
			_running = false
			set_process(false)
			_apply_position(ratio, delta)
			rail_completed.emit()
			return

	_apply_position(ratio, delta)
	progress_updated.emit(ratio)

# ── Public API ───────────────────────────────────────────────────────────────

## Begin following the rail from the start.
func start() -> void:
	if not path or not path.curve or path.curve.point_count < 2:
		push_error("RailFollower: cannot start without a valid Path3D with >= 2 points.")
		return
	_path_length = path.curve.get_baked_length()
	_distance = 0.0
	_running = true
	_paused = false
	set_process(true)
	rail_started.emit()


## Pause rail movement. Call [method resume] to continue.
func pause() -> void:
	_paused = true


## Resume after [method pause].
func resume() -> void:
	_paused = false


## Stop and reset progress to the beginning.
func stop() -> void:
	_running = false
	_paused = false
	_distance = 0.0
	set_process(false)


## Return the current progress ratio (0 to 1).
func get_progress_ratio() -> float:
	if _path_length <= 0.0:
		return 0.0
	return clampf(_distance / _path_length, 0.0, 1.0)


## Jump to a specific progress ratio (0 to 1) without animation.
func seek(ratio: float) -> void:
	ratio = clampf(ratio, 0.0, 1.0)
	if _path_length > 0.0:
		_distance = ratio * _path_length


## Return true if the follower is currently running (even if paused).
func is_running() -> bool:
	return _running


## Return true if paused.
func is_paused() -> bool:
	return _paused

# ── Internal ─────────────────────────────────────────────────────────────────

func _apply_position(ratio: float, delta: float) -> void:
	# Apply easing curve if present.
	var eased_ratio := ratio
	if ease_curve:
		eased_ratio = ease_curve.sample(ratio)

	var curve: Curve3D = path.curve
	var pos := path.global_transform * curve.sample_baked(eased_ratio * _path_length)

	if camera:
		# Smoothly interpolate position.
		if position_smoothing > 0.0:
			camera.global_position = camera.global_position.lerp(pos, clampf(position_smoothing * delta, 0.0, 1.0))
		else:
			camera.global_position = pos

		# Look direction.
		var look_pos: Vector3
		if look_at_target and is_instance_valid(look_at_target):
			look_pos = look_at_target.global_position
		else:
			# Look along the path tangent — sample slightly ahead.
			var ahead_dist := minf(eased_ratio * _path_length + 0.5, _path_length)
			look_pos = path.global_transform * curve.sample_baked(ahead_dist)

		if camera.global_position.distance_squared_to(look_pos) > 0.001:
			if look_smoothing > 0.0:
				var current_basis := camera.global_transform.basis
				var target_tf := camera.global_transform.looking_at(look_pos)
				camera.global_transform.basis = current_basis.slerp(target_tf.basis, clampf(look_smoothing * delta, 0.0, 1.0))
			else:
				camera.look_at(look_pos)
	else:
		# If no camera assigned, move self.
		global_position = pos
