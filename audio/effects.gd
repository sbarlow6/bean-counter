extends Node

const BELL: AudioStreamWAV = preload("res://audio/coin.wav")
const CLIPS := {
	"scoop": preload("res://audio/scoop.wav"),
	"pour": preload("res://audio/pour.wav"),
	"tap": preload("res://audio/tap.wav"),
	"pan": preload("res://audio/pan.wav"),
	"jar": preload("res://audio/jar.wav"),
	"sorter": preload("res://audio/sorter.wav"),
	"complete": preload("res://audio/complete.wav"),
}
var last_played := {}
var variation := RandomNumberGenerator.new()

class LandingCue:
	var clip: AudioStream
	var spatial: bool
	var played := false

# One cue is shared by all flights from a dump, including multi-frame pours.
func landing_cue(count: int, spatial := false) -> LandingCue:
	var cue := LandingCue.new()
	cue.spatial = spatial
	if count == 1:
		cue.clip = preload("res://audio/land_one.wav")
	elif count == 2:
		cue.clip = preload("res://audio/land_two.wav")
	elif count <= 5:
		cue.clip = preload("res://audio/land_few.wav")
	elif count <= 20:
		cue.clip = preload("res://audio/land_small.wav")
	elif count <= 50:
		cue.clip = preload("res://audio/land_medium.wav")
	else:
		cue.clip = preload("res://audio/land_large.wav")
	return cue

func land(cue: LandingCue, center: Vector3):
	if cue.played: return
	cue.played = true
	var pitch := variation.randf_range(0.97, 1.03)
	if not cue.spatial:
		play_clip(cue.clip, -17.0, pitch)
		return
	var player := SorterPlayer.new()
	add_child(player)
	player.global_position = center
	player.stream = cue.clip
	player.pitch_scale = pitch
	player.volume_db = -11.0
	player.max_db = -11.0
	player.update_gain()
	player.finished.connect(player.queue_free)
	player.play()

func effect(key: String):
	var now := Time.get_ticks_msec()
	# Each scoop is already gated by the active pan stroke or jar fill.
	if key != "scoop" and now - last_played.get(key, -200) < 150:
		return
	last_played[key] = now
	play_clip(CLIPS[key], -17.0, variation.randf_range(0.94, 1.06))

class SorterPlayer extends AudioStreamPlayer3D:
	const NEAR_DISTANCE := 9.0
	const FAR_DISTANCE := 17.0

	func _init():
		attenuation_model = ATTENUATION_DISABLED
		max_distance = 0.0

	func update_gain():
		var camera := get_viewport().get_camera_3d()
		if camera:
			var distance := global_position.distance_to(camera.global_position)
			var ratio := NEAR_DISTANCE / clampf(distance, NEAR_DISTANCE, FAR_DISTANCE)
			volume_db = max_db + linear_to_db(ratio * ratio)

	func _process(_delta: float):
		update_gain()

func create_servo(arm: Node3D) -> AudioStreamPlayer3D:
	var player := SorterPlayer.new()
	player.stream = preload("res://audio/servo.wav")
	player.max_db = -19.0
	arm.add_child(player)
	player.update_gain()
	return player

func create_optical_voice(machine: Node3D) -> AudioStreamPlayer3D:
	var player := SorterPlayer.new()
	# One premixed mechanism and jar hit per bean, with room for overlap.
	player.stream = preload("res://audio/optical.wav")
	player.max_db = -13.0
	player.position = Vector3.UP * 3.5
	machine.add_child(player)
	return player

func play_optical_voice(player: SorterPlayer):
	player.update_gain()
	player.pitch_scale = variation.randf_range(0.94, 1.06)
	player.play()

func machine_effect(machine: Node3D, key: String):
	spatial_effect(machine, key, true)

func spatial_effect(source: Node3D, key: String, sorter := false):
	var now := Time.get_ticks_msec()
	var stamp := "last_audio_" + key
	if now - source.get_meta(stamp, -200) < 150:
		return
	source.set_meta(stamp, now)
	var player: AudioStreamPlayer3D = SorterPlayer.new() if sorter else AudioStreamPlayer3D.new()
	source.add_child(player)
	player.volume_db = -11.0
	player.max_db = -11.0
	if player is SorterPlayer:
		player.position = Vector3.UP * 3.5
		player.update_gain()
	else:
		player.unit_size = 3.0
		player.max_distance = 18.0
		player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
	player.stream = CLIPS[key]
	player.pitch_scale = variation.randf_range(0.94, 1.06)
	player.finished.connect(player.queue_free)
	player.play()

func play_clip(clip: AudioStream, gain: float, pitch: float):
	var player := AudioStreamPlayer.new()
	add_child(player)
	player.stream = clip
	player.volume_db = gain
	player.pitch_scale = pitch
	player.finished.connect(player.queue_free)
	player.play()

func payout(count: int):
	if count > 0:
		play_clip(coin_clip(count), -10.0 + linear_to_db(0.5), 1.0)

static func interval(remaining: int) -> float:
	var progress := clampf((100.0 - remaining) / 95.0, 0.0, 1.0)
	return lerpf(0.008, 0.1, pow(progress, 7.0))

static func coin_clip(count: int) -> AudioStreamWAV:
	if count == 1:
		return BELL
	# Uncompressed mono PCM16. Assemble in sample time, independent of FPS.
	var samples := BELL.data
	var sequence := PackedByteArray()
	var ring_start := roundi(BELL.mix_rate * 0.065)
	var ring_end := roundi(BELL.mix_rate * 0.145)
	var cursor := ring_start
	for remaining in range(count, 1, -1):
		var duration := interval(remaining)
		var frames := roundi(BELL.mix_rate * duration)
		# Follow the bright resonance instead of resetting its phase every 8 ms.
		var start := roundi(ring_start * (1.0 - smoothstep(0.04, 0.08, duration)))
		if duration <= 0.04:
			if cursor + frames > ring_end:
				cursor = ring_start
			start = cursor
			cursor += frames
		var attack := samples.slice(start * 2, (start + frames) * 2)
		# Keep the pulse subtle while strikes are close together.
		if remaining > 5:
			var fade := roundi(BELL.mix_rate * minf(0.001, duration * 0.04))
			for j in fade:
				var gain := float(j) / fade
				if start > 0:
					attack.encode_s16(j * 2, roundi(attack.decode_s16(j * 2) * gain))
				var offset := (frames - j - 1) * 2
				attack.encode_s16(offset, roundi(attack.decode_s16(offset) * gain))
		sequence.append_array(attack)
	sequence.append_array(samples)
	var clip := AudioStreamWAV.new()
	clip.format = BELL.format
	clip.mix_rate = BELL.mix_rate
	clip.data = sequence
	return clip
