@tool
class_name CameraProfile
extends Resource
## A reusable camera framing profile.
##
## Stores distance, height, FOV, angle, tilt, and smoothing values that can be
## applied to a [CinematicCamera] via [method CinematicCamera.apply_profile].
## Use the static factory methods for common presets or create your own in the
## Inspector.

## Display name for this profile (used in editor and debugging).
@export var profile_name: String = "default"

## Orbit distance from the tracking target.
@export_range(0.1, 200, 0.1) var distance: float = 10.0

## Height offset relative to the target.
@export var height: float = 2.0

## Field of view in degrees.
@export_range(1, 179, 0.5) var fov: float = 70.0

## Horizontal orbit angle in degrees.
@export_range(-180, 180, 0.1) var angle: float = 0.0

## Vertical tilt in degrees (positive = look down).
@export_range(-89, 89, 0.1) var tilt: float = 0.0

## Smoothing speed override. Values <= 0 leave the camera's existing smoothing
## unchanged.
@export_range(0, 50, 0.1) var smoothing: float = 0.0


## Create a profile with all values specified.
static func create(p_name: String, p_distance: float, p_height: float,
		p_fov: float, p_angle: float = 0.0, p_tilt: float = 0.0,
		p_smoothing: float = 0.0) -> CameraProfile:
	var profile := CameraProfile.new()
	profile.profile_name = p_name
	profile.distance = p_distance
	profile.height = p_height
	profile.fov = p_fov
	profile.angle = p_angle
	profile.tilt = p_tilt
	profile.smoothing = p_smoothing
	return profile


# ── Presets ──────────────────────────────────────────────────────────────────

## Tight close-up, low FOV for portrait-style framing.
static func close_up() -> CameraProfile:
	return create("close_up", 2.5, 1.5, 35.0, 0.0, 0.0, 10.0)


## Standard medium shot, good for dialogue and general gameplay.
static func medium_shot() -> CameraProfile:
	return create("medium_shot", 6.0, 2.0, 55.0, 0.0, 0.0, 6.0)


## Wide establishing shot that captures more of the environment.
static func wide_shot() -> CameraProfile:
	return create("wide_shot", 18.0, 4.0, 70.0, 0.0, 5.0, 4.0)


## Low-angle dramatic shot looking up at the subject.
static func dramatic_low() -> CameraProfile:
	return create("dramatic_low", 5.0, -2.0, 40.0, 15.0, -15.0, 8.0)


## High bird's-eye view looking down on the scene.
static func birds_eye() -> CameraProfile:
	return create("birds_eye", 25.0, 20.0, 60.0, 0.0, 60.0, 3.0)


## Over-the-shoulder shot, offset to the right.
static func over_the_shoulder() -> CameraProfile:
	return create("over_the_shoulder", 3.0, 1.8, 50.0, 25.0, 5.0, 8.0)


## Long telephoto shot with compressed perspective.
static func telephoto() -> CameraProfile:
	return create("telephoto", 40.0, 3.0, 20.0, 0.0, 2.0, 3.0)
