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

func effect(key: String):
	var now := Time.get_ticks_msec()
	# Each scoop is already gated by the active pan stroke or jar fill.
	if key != "scoop" and now - last_played.get(key, -200) < 150:
		return
	last_played[key] = now
	play_clip(CLIPS[key], -17.0, variation.randf_range(0.94, 1.06))

func machine_effect(machine: Node3D, key: String):
	spatial_effect(machine, key, Vector3.UP * 3.5)

func spatial_effect(source: Node3D, key: String, offset := Vector3.ZERO):
	var now := Time.get_ticks_msec()
	var stamp := "last_audio_" + key
	if now - source.get_meta(stamp, -200) < 150:
		return
	source.set_meta(stamp, now)
	var player := AudioStreamPlayer3D.new()
	source.add_child(player)
	player.position = offset
	player.unit_size = 3.0
	player.max_distance = 18.0
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
	player.volume_db = -11.0
	player.max_db = -11.0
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
