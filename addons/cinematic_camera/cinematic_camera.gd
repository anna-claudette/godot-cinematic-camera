@tool
class_name CinematicCamera
extends Camera3D
## A production-ready cinematic camera for Godot 4.x.
##
## Provides smooth tracking, scripted moves, orbit framing, and screen shake.
## Use [method hold_at] for instant cuts, [method move_to] for smooth transitions,
## and [method set_framing] to configure orbit-style framing around a tracked target.

# ── Signals ──────────────────────────────────────────────────────────────────

## Emitted when a scripted [method move_to] tween finishes.
signal move_completed
## Emitted when screen shake finishes.
signal shake_completed
## Emitted when tracking targets change.
signal tracking_changed(primary: Node3D, secondary: Node3D)

# ── Exports ──────────────────────────────────────────────────────────────────

@export_group("Defaults")
## Default field of view in degrees.
@export_range(1, 179, 0.5) var default_fov: float = 70.0
## Position smoothing speed (higher = snappier). Set to 0 for instant.
@export_range(0, 50, 0.1) var smoothing_speed: float = 5.0
## Look-at smoothing speed. Set to 0 for instant.
@export_range(0, 50, 0.1) var look_smoothing_speed: float = 8.0

@export_group("Framing")
## Orbit distance from the primary target.
@export_range(0.1, 200, 0.1) var framing_distance: float = 10.0
## Height offset relative to the target.
@export var framing_height: float = 2.0
## Horizontal orbit angle in degrees.
@export_range(-180, 180, 0.1) var framing_angle: float = 0.0
## Vertical tilt in degrees (positive = look down).
@export_range(-89, 89, 0.1) var framing_tilt: float = 0.0

@export_group("Shake")
## Maximum trauma value (clamped internally).
@export_range(0, 1, 0.01) var max_trauma: float = 1.0
## How fast trauma decays per second.
@export_range(0, 10, 0.1) var trauma_decay: float = 1.5
## Maximum shake offset in each axis (units).
@export var shake_max_offset := Vector3(0.5, 0.4, 0.1)
## Maximum rotation offset in degrees.
@export var shake_max_rotation := Vector3(2.0, 2.0, 1.0)

# ── Enums ────────────────────────────────────────────────────────────────────

enum State {
	IDLE,       ## Not tracking; camera is manually positioned.
	TRACKING,   ## Following the primary target with orbit framing.
	SCRIPTED,   ## Executing a scripted move_to tween.
}

# ── Private state ────────────────────────────────────────────────────────────

var _state: State = State.IDLE
var _primary_target: Node3D = null
var _secondary_target: Node3D = null

var _desired_position: Vector3 = Vector3.ZERO
var _desired_look_at: Vector3 = Vector3.ZERO
var _desired_fov: float = 70.0

var _active_tween: Tween = null

# Shake
var _trauma: float = 0.0
var _shake_time: float = 0.0
var _pre_shake_transform: Transform3D

# Noise for organic shake (seeded once)
var _noise := FastNoiseLite.new()

# ── Lifecycle ────────────────────────────────────────────────────────────────

func _ready() -> void:
	_desired_fov = default_fov
	fov = default_fov
	_noise.seed = randi()
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 2.0


func _process(delta: float) -> void:
	match _state:
		State.TRACKING:
			_update_tracking(delta)
		State.IDLE:
			_apply_smoothing(delta)
		State.SCRIPTED:
			pass  # Tween handles position; we still apply look-at smoothing below.

	# Smooth FOV regardless of state.
	if not is_equal_approx(fov, _desired_fov):
		fov = lerpf(fov, _desired_fov, _clamp_lerp_weight(look_smoothing_speed * delta))

	# Shake overlay.
	if _trauma > 0.0:
		_apply_shake(delta)

# ── Public API ───────────────────────────────────────────────────────────────

## Instantly cut (or smoothly move if [param cut] is false) to a world position
## looking at [param look_at_pos] with the given [param fov_deg].
## When [param cut] is true the camera teleports immediately.
func hold_at(pos: Vector3, look_at_pos: Vector3, fov_deg: float = 0.0, cut: bool = true) -> void:
	_kill_active_tween()
	_state = State.IDLE
	_desired_fov = fov_deg if fov_deg > 0.0 else default_fov
	_desired_position = pos
	_desired_look_at = look_at_pos
	if cut:
		global_position = pos
		look_at(look_at_pos)
		fov = _desired_fov


## Smoothly move the camera to [param pos] looking at [param look_at_pos] over
## [param duration] seconds. Returns the [Tween] so callers can chain or await.
func move_to(pos: Vector3, look_at_pos: Vector3, fov_deg: float = 0.0, duration: float = 1.0) -> Tween:
	_kill_active_tween()
	_state = State.SCRIPTED

	var target_fov := fov_deg if fov_deg > 0.0 else default_fov

	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "global_position", pos, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(self, "fov", target_fov, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	# Animate look-at via an intermediate variable.
	var look_start := _get_look_target()
	tw.tween_method(
		func(t: float) -> void:
			var look_pos := look_start.lerp(look_at_pos, t)
			if global_position.distance_squared_to(look_pos) > 0.001:
				look_at(look_pos),
		0.0, 1.0, duration
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	tw.finished.connect(_on_move_tween_finished)
	_active_tween = tw
	_desired_position = pos
	_desired_look_at = look_at_pos
	_desired_fov = target_fov
	return tw


## Configure orbit-style framing around the tracked target.
## Call [method track] first to set a target. Values persist until changed.
func set_framing(distance: float = -1.0, height: float = -INF, fov_deg: float = -1.0,
		angle: float = -INF, tilt: float = -INF) -> void:
	if distance > 0.0:
		framing_distance = distance
	if height != -INF:
		framing_height = height
	if fov_deg > 0.0:
		_desired_fov = fov_deg
	if angle != -INF:
		framing_angle = angle
	if tilt != -INF:
		framing_tilt = tilt


## Set the primary (and optional secondary) tracking target.
## Enters TRACKING state automatically.
func track(target: Node3D, secondary: Node3D = null) -> void:
	_kill_active_tween()
	_primary_target = target
	_secondary_target = secondary
	_state = State.TRACKING
	tracking_changed.emit(_primary_target, _secondary_target)


## Resume tracking after a scripted move. No-op if no target is set.
func resume_tracking() -> void:
	if _primary_target and is_instance_valid(_primary_target):
		_kill_active_tween()
		_state = State.TRACKING
	else:
		_state = State.IDLE


## Apply screen shake with the given [param intensity] (0-1) lasting
## [param duration] seconds. Multiple calls stack additively.
func shake(intensity: float = 0.5, duration: float = 0.3) -> void:
	_trauma = clampf(_trauma + intensity, 0.0, max_trauma)
	# Use a timer for duration-based decay override.
	if duration > 0.0:
		var timer := get_tree().create_timer(duration)
		timer.timeout.connect(func() -> void:
			_trauma = 0.0
			shake_completed.emit()
		)


## Apply a [CameraProfile] resource, setting framing + FOV in one call.
func apply_profile(profile: CameraProfile) -> void:
	set_framing(profile.distance, profile.height, profile.fov, profile.angle, profile.tilt)
	if profile.smoothing > 0.0:
		smoothing_speed = profile.smoothing
		look_smoothing_speed = profile.smoothing


## Return the current [enum State].
func get_state() -> State:
	return _state


## Return the current primary tracking target, or null.
func get_primary_target() -> Node3D:
	return _primary_target


## Return the current secondary tracking target, or null.
func get_secondary_target() -> Node3D:
	return _secondary_target


# ── Internal ─────────────────────────────────────────────────────────────────

func _update_tracking(delta: float) -> void:
	if not _primary_target or not is_instance_valid(_primary_target):
		_state = State.IDLE
		return

	var target_pos := _primary_target.global_position
	var angle_rad := deg_to_rad(framing_angle)
	var tilt_rad := deg_to_rad(framing_tilt)

	# Compute orbit position around target.
	var offset := Vector3(
		sin(angle_rad) * cos(tilt_rad) * framing_distance,
		framing_height + sin(tilt_rad) * framing_distance,
		cos(angle_rad) * cos(tilt_rad) * framing_distance
	)
	_desired_position = target_pos + offset

	# Look at the target, or midpoint if secondary exists.
	if _secondary_target and is_instance_valid(_secondary_target):
		_desired_look_at = target_pos.lerp(_secondary_target.global_position, 0.5)
	else:
		_desired_look_at = target_pos

	_apply_smoothing(delta)


func _apply_smoothing(delta: float) -> void:
	if smoothing_speed > 0.0:
		global_position = global_position.lerp(_desired_position, _clamp_lerp_weight(smoothing_speed * delta))
	else:
		global_position = _desired_position

	if global_position.distance_squared_to(_desired_look_at) > 0.001:
		if look_smoothing_speed > 0.0:
			var current_basis := global_transform.basis
			var target_transform := global_transform.looking_at(_desired_look_at)
			global_transform.basis = current_basis.slerp(target_transform.basis, _clamp_lerp_weight(look_smoothing_speed * delta))
		else:
			look_at(_desired_look_at)


func _apply_shake(delta: float) -> void:
	_shake_time += delta
	var shake_amount := _trauma * _trauma  # Quadratic falloff feels better.

	var offset := Vector3(
		shake_max_offset.x * shake_amount * _noise.get_noise_2d(1.0, _shake_time * 50.0),
		shake_max_offset.y * shake_amount * _noise.get_noise_2d(100.0, _shake_time * 50.0),
		shake_max_offset.z * shake_amount * _noise.get_noise_2d(200.0, _shake_time * 50.0)
	)
	var rot := Vector3(
		deg_to_rad(shake_max_rotation.x * shake_amount * _noise.get_noise_2d(300.0, _shake_time * 50.0)),
		deg_to_rad(shake_max_rotation.y * shake_amount * _noise.get_noise_2d(400.0, _shake_time * 50.0)),
		deg_to_rad(shake_max_rotation.z * shake_amount * _noise.get_noise_2d(500.0, _shake_time * 50.0))
	)

	# Apply shake as local offset so it stacks on top of position/rotation.
	global_position += global_transform.basis * offset
	rotation += rot

	# Natural decay.
	_trauma = maxf(0.0, _trauma - trauma_decay * delta)


func _get_look_target() -> Vector3:
	# Best guess at what we're currently looking at, 10 units ahead.
	return global_position - global_transform.basis.z * 10.0


func _kill_active_tween() -> void:
	if _active_tween and _active_tween.is_valid():
		_active_tween.kill()
	_active_tween = null


func _on_move_tween_finished() -> void:
	_active_tween = null
	if _state == State.SCRIPTED:
		_state = State.IDLE
	move_completed.emit()


static func _clamp_lerp_weight(w: float) -> float:
	return clampf(w, 0.0, 1.0)
