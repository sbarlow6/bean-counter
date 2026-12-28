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
	for i in 2:
		var machine := Node3D.new()
		root.add_child(machine)
		effects.machine_effect(machine, "sorter")
		effects.machine_effect(machine, "sorter")
		assert(machine.get_child_count() == 1)
		var player := machine.get_child(0) as AudioStreamPlayer3D
		assert(player and player.max_distance == 18.0)
		assert(player.volume_db == -11.0 and player.max_db == -11.0)
		assert(player.attenuation_model == AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE)
	await create_timer(Effects.BELL.get_length() + 0.25).timeout
	print("Audio tests passed")
	quit()

