extends SceneTree

const Effects = preload("res://audio/effects.gd")

func _initialize():
	var bell := Effects.coin_clip(1)
	assert(bell.format == AudioStreamWAV.FORMAT_16_BITS and not bell.stereo)
	assert(is_equal_approx(Effects.interval(100), 0.008))
	assert(Effects.interval(150) == Effects.interval(100))
	for count in [2, 5, 100, 150]:
		var data := Effects.coin_clip(count).data
		var offset := 0
		var previous := 0
		var cursor := roundi(bell.mix_rate * 0.065) * 2
		for remaining in range(count, 1, -1):
			var step := roundi(bell.mix_rate * Effects.interval(remaining)) * 2
			assert(step >= previous)
			if remaining <= 5:
				assert(step == roundi(bell.mix_rate * 0.1) * 2)
				assert(data.slice(offset, offset + step) == bell.data.slice(0, step))
			if Effects.interval(remaining) <= 0.04:
				if cursor + step > roundi(bell.mix_rate * 0.145) * 2:
					cursor = roundi(bell.mix_rate * 0.065) * 2
				var fade := roundi(bell.mix_rate * 0.001) * 2
				assert(data.slice(offset + fade, offset + step - fade) == bell.data.slice(cursor + fade, cursor + step - fade))
				cursor += step
			offset += step
			previous = step
		assert(data.slice(offset) == bell.data)
		print(count, " coins to final strike: ", offset / (2.0 * bell.mix_rate))
	check_players.call_deferred()

func check_players():
	var effects := Effects.new()
	root.add_child(effects)
	effects.payout(1)
	assert(is_equal_approx(effects.get_child(0).volume_linear, db_to_linear(-10.0) * 0.5))
	var clips := []
	for bounds in [[1,1], [2,2], [3,5], [6,20], [21,50], [51,1000]]:
		var cue := effects.landing_cue(bounds[0])
		assert(cue.clip == effects.landing_cue(bounds[1]).clip)
		assert(not clips.has(cue.clip) and cue.clip.get_length() < 0.4)
		clips.append(cue.clip)
		var before := effects.get_child_count()
		effects.land(cue, Vector3.ZERO)
		effects.land(cue, Vector3.ZERO)
		assert(effects.get_child_count() == before + 1)
		assert(effects.get_child(-1) is AudioStreamPlayer)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	for i in 2:
		var machine := Node3D.new()
		root.add_child(machine)
		effects.machine_effect(machine, "sorter")
		effects.machine_effect(machine, "sorter")
		assert(machine.get_child_count() == 1)
		var player := machine.get_child(0) as Effects.SorterPlayer
		assert(player and player.max_distance == 0.0)
		assert(player.attenuation_model == AudioStreamPlayer3D.ATTENUATION_DISABLED)
		var minimum := 81.0 / 289.0
		for point in [[0, 1.0], [9, 1.0], [12, 0.5625], [15, 0.36], [17, minimum], [50, minimum]]:
			camera.position = player.global_position + Vector3.RIGHT * point[0]
			player.update_gain()
			assert(is_equal_approx(player.volume_linear, db_to_linear(-11.0) * point[1]))
		effects.spatial_effect(machine, "pour")
		var jar := machine.get_child(1) as AudioStreamPlayer3D
		assert(jar.max_distance == 18.0)
		assert(jar.attenuation_model == AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE)
	await create_timer(Effects.BELL.get_length() + 0.25).timeout
	print("Audio tests passed")
	quit()

