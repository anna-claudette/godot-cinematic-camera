class_name ShotSequence
extends RefCounted
## Chains multiple camera shots into a timed sequence.
##
## Each shot is a dictionary describing where the camera should go:
## [codeblock]
## var seq := ShotSequence.new(camera)
## seq.add_shot({
##     "position": Vector3(0, 5, 10),
##     "look_at": Vector3.ZERO,
##     "fov": 50.0,
##     "duration": 2.0,
##     "transition": ShotSequence.Transition.SMOOTH,
##     "hold": 1.0,          # optional: seconds to hold before next shot
##     "profile": null,      # optional: CameraProfile to apply
##     "on_enter": Callable, # optional: called when this shot begins
##     "on_exit": Callable,  # optional: called when this shot ends
## })
## seq.play()
## await seq.sequence_completed
## [/codeblock]

# ── Signals ──────────────────────────────────────────────────────────────────

## Emitted when the entire sequence finishes.
signal sequence_completed
## Emitted when a new shot begins. [param index] is the 0-based shot index.
signal shot_changed(index: int)
## Emitted when the sequence is paused or resumed.
signal paused_changed(is_paused: bool)

# ── Enums ────────────────────────────────────────────────────────────────────

enum Transition {
	CUT,    ## Instant teleport.
	SMOOTH, ## Tween-based smooth move.
}

# ── Public state ─────────────────────────────────────────────────────────────

## The camera this sequence drives.
var camera: CinematicCamera = null

## Read-only: the index of the currently playing shot, or -1.
var current_index: int = -1:
	get:
		return _current_index

# ── Private state ────────────────────────────────────────────────────────────

var _shots: Array[Dictionary] = []
var _current_index: int = -1
var _playing: bool = false
var _paused: bool = false
var _hold_timer: SceneTreeTimer = null
var _active_tween: Tween = null

# ── Construction ─────────────────────────────────────────────────────────────

func _init(p_camera: CinematicCamera = null) -> void:
	camera = p_camera

# ── Public API ───────────────────────────────────────────────────────────────

## Append a shot dictionary to the sequence.
## Required keys: "position" (Vector3), "look_at" (Vector3).
## Optional keys: "fov" (float), "duration" (float, default 1.0),
## "transition" (Transition, default SMOOTH), "hold" (float, seconds to wait
## after arriving), "profile" (CameraProfile), "on_enter" (Callable),
## "on_exit" (Callable).
func add_shot(shot: Dictionary) -> ShotSequence:
	assert(shot.has("position"), "ShotSequence: shot must have 'position'.")
	assert(shot.has("look_at"), "ShotSequence: shot must have 'look_at'.")
	_shots.append(shot)
	return self  # Allow chaining.


## Remove all shots.
func clear() -> void:
	stop()
	_shots.clear()


## Return the number of shots in the sequence.
func size() -> int:
	return _shots.size()


## Start playing from the first shot (or from [param from_index]).
func play(from_index: int = 0) -> void:
	if _shots.is_empty():
		push_warning("ShotSequence: no shots to play.")
		return
	if not camera:
		push_error("ShotSequence: no camera assigned.")
		return

	_playing = true
	_paused = false
	_current_index = clampi(from_index, 0, _shots.size() - 1)
	_execute_shot(_current_index)


## Pause the sequence. The current shot freezes in place.
func pause() -> void:
	if not _playing:
		return
	_paused = true
	if _active_tween and _active_tween.is_valid():
		_active_tween.pause()
	paused_changed.emit(true)


## Resume after [method pause].
func unpause() -> void:
	if not _paused:
		return
	_paused = false
	if _active_tween and _active_tween.is_valid():
		_active_tween.play()
	paused_changed.emit(false)


## Skip to the next shot immediately. If on the last shot, completes.
func skip() -> void:
	if not _playing:
		return
	_finish_current_shot()
	_advance()


## Stop and reset the sequence.
func stop() -> void:
	_kill_tween()
	_playing = false
	_paused = false
	_current_index = -1


## Reset to the beginning without stopping (call [method play] to restart).
func reset() -> void:
	stop()


## Return true if the sequence is currently playing.
func is_playing() -> bool:
	return _playing


## Return true if paused.
func is_paused() -> bool:
	return _paused

# ── Internal ─────────────────────────────────────────────────────────────────

func _execute_shot(index: int) -> void:
	if index < 0 or index >= _shots.size():
		return

	var shot: Dictionary = _shots[index]
	shot_changed.emit(index)

	# Apply profile if present.
	if shot.has("profile") and shot["profile"] is CameraProfile:
		camera.apply_profile(shot["profile"])

	# Fire on_enter callback.
	if shot.has("on_enter") and shot["on_enter"] is Callable:
		shot["on_enter"].call()

	var pos: Vector3 = shot["position"]
	var look: Vector3 = shot["look_at"]
	var fov_val: float = shot.get("fov", 0.0)
	var duration: float = shot.get("duration", 1.0)
	var transition: Transition = shot.get("transition", Transition.SMOOTH) as Transition

	match transition:
		Transition.CUT:
			camera.hold_at(pos, look, fov_val, true)
			_on_shot_move_done(index)
		Transition.SMOOTH:
			if duration <= 0.0:
				camera.hold_at(pos, look, fov_val, true)
				_on_shot_move_done(index)
			else:
				_active_tween = camera.move_to(pos, look, fov_val, duration)
				_active_tween.finished.connect(_on_shot_move_done.bind(index))


func _on_shot_move_done(index: int) -> void:
	if not _playing or index != _current_index:
		return

	var shot: Dictionary = _shots[index]
	var hold_time: float = shot.get("hold", 0.0)

	if hold_time > 0.0:
		# Hold at this position before advancing.
		_hold_timer = camera.get_tree().create_timer(hold_time)
		_hold_timer.timeout.connect(func() -> void:
			_finish_current_shot()
			_advance()
		)
	else:
		_finish_current_shot()
		_advance()


func _finish_current_shot() -> void:
	_kill_tween()
	if _current_index >= 0 and _current_index < _shots.size():
		var shot: Dictionary = _shots[_current_index]
		if shot.has("on_exit") and shot["on_exit"] is Callable:
			shot["on_exit"].call()


func _advance() -> void:
	_current_index += 1
	if _current_index >= _shots.size():
		_playing = false
		_current_index = -1
		sequence_completed.emit()
	else:
		_execute_shot(_current_index)


func _kill_tween() -> void:
	if _active_tween and _active_tween.is_valid():
		_active_tween.kill()
	_active_tween = null
