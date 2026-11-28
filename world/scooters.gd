class_name Scooters
extends Node3D
## Rental scooters parked round the neighbourhood. E unlocks one for a fee, then it costs money
## for as long as you ride. F parks it wherever you are; walking into a building parks it too.
## Scooters stay where they were left until the game is closed; they are not saved.

const GREEN := Color(0.55, 0.85, 0.15)
const WHITE := Color(0.92, 0.93, 0.9)
const DARK := Color(0.1, 0.1, 0.11)

var _player: Player
var _hud: Hud
var _parked: Array[Node3D] = []
var _ridden: Node3D          # the parked scooter that is out on a ride (hidden meanwhile), or null
var _under: Node3D           # the scooter drawn under the player's feet while riding
var _paid_until := 0         # Game.total_minutes() the money so far covers


func setup(player: Player, hud: Hud, spots: Array) -> void:
	_player = player
	_hud = hud
	if not InputMap.has_action("park"):
		InputMap.add_action("park")
		var key := InputEventKey.new()
		key.physical_keycode = KEY_F
		InputMap.action_add_event("park", key)
	# Beside every few street lamps, a little way along the pavement.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in range(0, spots.size(), maxi(1, spots.size() / Settings.SCOOTERS)):
		if _parked.size() >= Settings.SCOOTERS:
			break
		var turn := rng.randf() * TAU
		var scooter := _model()
		scooter.position = Vector3(spots[i][0], 0, spots[i][1]) + Vector3(cos(turn), 0, sin(turn)) * 1.3
		scooter.rotation.y = rng.randf() * TAU
		add_child(scooter)
		var reach := Build.trigger(scooter, Vector3(0, 0.8, 0), Vector3(2.8, 1.6, 2.8),
			"Rent the scooter: %d euro, then %d euro every %d minutes" % [Settings.SCOOTER_UNLOCK, Settings.SCOOTER_FEE, Settings.SCOOTER_FEE_MINUTES], "scooter")
		reach.set_meta("scooter", scooter)
		scooter.set_meta("reach", reach)
		_parked.append(scooter)
	_under = _model()
	_under.visible = false
	_player.add_child(_under)


## Where the scooters you could rent are standing, for the map.
func parked() -> Array:
	return _parked.filter(func(s): return s != _ridden).map(func(s): return s.global_position)


func riding() -> bool:
	return _ridden != null


## E at a parked scooter.
func rent(scooter: Node3D) -> void:
	if riding():
		return
	if not Game.pay(Settings.SCOOTER_UNLOCK):
		_hud.show_message("The scooter beeps at you. Unlocking costs %d euro and you don't have it." % Settings.SCOOTER_UNLOCK)
		return
	_ridden = scooter
	scooter.visible = false
	scooter.get_meta("reach").get_child(0).set_deferred("disabled", true)
	_under.visible = true
	_player.ride_speed = Settings.SCOOTER_SPEED
	Game.ride_cost = Settings.SCOOTER_UNLOCK
	_paid_until = Game.total_minutes() + Settings.SCOOTER_FEE_MINUTES
	_hud.show_message("Unlocked for %d euro. It costs %d euro every %d minutes until you park it. F to park." % [Settings.SCOOTER_UNLOCK, Settings.SCOOTER_FEE, Settings.SCOOTER_FEE_MINUTES])


## Leaves the scooter where the player is standing and ends the ride.
func park(why: String = "") -> void:
	if not riding():
		return
	var side := Vector3(cos(_player.facing()), 0, -sin(_player.facing()))  # to the player's right
	_ridden.global_position = Vector3(_player.global_position.x, 0, _player.global_position.z) + side * 0.7
	_ridden.rotation.y = _player.facing()
	_ridden.visible = true
	_ridden.get_meta("reach").get_child(0).set_deferred("disabled", false)
	_ridden = null
	_under.visible = false
	_player.ride_speed = 0.0
	var cost := Game.ride_cost
	Game.ride_cost = -1
	_hud.show_message("%sYou park the scooter. The ride cost %d euro." % [why, cost])


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("park") and riding() and not Game.modal_open and not Game.phone_open:
		park()


func _process(_delta: float) -> void:
	if not riding():
		return
	_under.rotation.y = _player.facing()
	if Game.inside != "":
		park("You can't take it indoors. ")
	elif Game.total_minutes() >= _paid_until:
		if Game.pay(Settings.SCOOTER_FEE):
			Game.ride_cost += Settings.SCOOTER_FEE
			_paid_until += Settings.SCOOTER_FEE_MINUTES
		else:
			park("You're out of money and the scooter locks its wheels. ")


## A stand-up electric scooter, about life size. Its front points to -Z, wheels on the ground.
func _model() -> Node3D:
	var scooter := Node3D.new()
	Build.box(scooter, Vector3(0, 0.13, 0.05), Vector3(0.16, 0.05, 0.62), DARK)              # the deck you stand on
	Build.box(scooter, Vector3(0, 0.165, 0.05), Vector3(0.14, 0.02, 0.5), WHITE)
	for z in [-0.42, 0.45]:
		var wheel := MeshInstance3D.new()
		var tyre := CylinderMesh.new()
		tyre.top_radius = 0.11
		tyre.bottom_radius = 0.11
		tyre.height = 0.05
		wheel.mesh = tyre
		wheel.rotation.z = PI / 2
		wheel.position = Vector3(0, 0.11, z)
		var rubber := StandardMaterial3D.new()
		rubber.albedo_color = DARK
		wheel.material_override = rubber
		scooter.add_child(wheel)
	Build.box(scooter, Vector3(0, 0.2, 0.42), Vector3(0.1, 0.04, 0.26), GREEN)               # rear mudguard
	var stem := Build.box(scooter, Vector3(0, 0.62, -0.36), Vector3(0.05, 1.0, 0.05), GREEN)  # the post up to the handlebar
	stem.rotation.x = -0.12
	Build.box(scooter, Vector3(0, 0.3, -0.36), Vector3(0.09, 0.3, 0.09), WHITE)
	Build.box(scooter, Vector3(0, 1.1, -0.3), Vector3(0.46, 0.035, 0.035), DARK)             # handlebar
	for side in [-1, 1]:
		Build.box(scooter, Vector3(side * 0.2, 1.1, -0.3), Vector3(0.1, 0.045, 0.045), GREEN)  # grips
	Build.glow(Build.box(scooter, Vector3(0, 0.95, -0.4), Vector3(0.05, 0.04, 0.03), Color.WHITE), Color(1.0, 1.0, 0.9), 1.5)   # headlight
	return scooter
