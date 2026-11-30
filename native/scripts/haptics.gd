extends Node
## Taptic feedback (iOS Core Haptics through Godot's vibrate_handheld). Autoload "Haptics".
var on := true

func tick(ms := 8) -> void:
	if on: Input.vibrate_handheld(ms, 0.35)

func pulse(level := 1, ms := 20) -> void:
	if on: Input.vibrate_handheld(ms + level * 6, clampf(0.35 + level * 0.13, 0.0, 1.0))
