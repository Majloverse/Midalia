class_name Walkers
extends Node3D
## Strangers walking the streets round the player. They keep going until they meet a wall,
## then follow it; now and then they turn off across the street. Anyone left far behind is
## moved to somewhere new nearby, so the streets you are in always have people in them.
## They only speak Italian: E gets you one line and no more.

const NEAR := 45.0     # nobody appears closer to you than this
const FAR := 110.0     # anyone further away than this is moved
const LINES := [
	"\"Scusa, ho fretta!\"", "\"Permesso...\"", "\"Non parlo inglese, mi dispiace.\"", "\"Buongiorno!\"", "\"Che vuoi?\"",
	"\"Ciao, ciao.\"", "\"Mamma mia, che traffico.\"", "\"Boh.\"", "\"Dai, dai, dai.\"", "\"Sei perso? Eh, anch'io.\"",
	"\"Attento al tram!\"", "\"Non ho spicci, mi spiace.\"",
]

var _player: Player
var _people: Array[CharacterBody3D] = []
var _rng := RandomNumberGenerator.new()
var _centre := Vector3.ZERO   # where the player last stood on the street
var _ray := PhysicsRayQueryParameters3D.new()
var _wait := 0.0


func setup(player: Player) -> void:
	_player = player
	_rng.randomize()


## How many people are out at this hour.
func _wanted() -> int:
	var hour := Game.hour()
	var share := 1.0
	if hour < 5.0:
		share = 0.2
	elif hour < 7.5:
		share = 0.45
	elif hour >= 23.0:
		share = 0.35
	elif hour >= 20.5:
		share = 0.7
	return int(round(Settings.WALKERS * share))


func _physics_process(delta: float) -> void:
	if Game.inside != "":
		return   # the streets wait while you are indoors
	_centre = _player.global_position
	# One newcomer or one move at a time, so there is never a hitch.
	_wait -= delta
	if _wait <= 0.0:
		_wait = 0.15
		var wanted := _wanted()
		if _people.size() < wanted:
			var spot = _somewhere(15.0 if _people.size() < wanted / 2 else NEAR)
			if spot != null:
				_add(spot)
		if _people.size() > wanted:
			# It is getting late: whoever is furthest off goes home, as long as they are not right beside you.
			var last: CharacterBody3D = _people[0]
			for person in _people:
				if person.global_position.distance_to(_centre) > last.global_position.distance_to(_centre):
					last = person
			if last.global_position.distance_to(_centre) > 25.0:
				_people.erase(last)
				last.queue_free()
		for person in _people:
			if person.global_position.distance_to(_centre) > FAR:
				if _people.size() > wanted:
					_people.erase(person)
					person.queue_free()
				else:
					var spot = _somewhere(NEAR)
					if spot != null:
						person.global_position = spot
						person.set_meta("heading", _rng.randf() * TAU)
				break
	for person in _people:
		_walk(person, delta)


func _walk(person: CharacterBody3D, delta: float) -> void:
	var heading: float = person.get_meta("heading")
	var speed: float = person.get_meta("speed")
	var turn_in: float = person.get_meta("turn_in") - delta
	if turn_in <= 0.0:
		# Off across the street, or round the corner.
		heading += (PI / 2 if _rng.randf() < 0.5 else -PI / 2) + _rng.randf_range(-0.3, 0.3)
		turn_in = _rng.randf_range(8.0, 25.0)
	var way := Vector3(sin(heading), 0, cos(heading))
	person.velocity = Vector3(way.x * speed, person.velocity.y - Settings.GRAVITY * delta if not person.is_on_floor() else 0.0, way.z * speed)
	var before := person.global_position
	person.move_and_slide()
	for i in person.get_slide_collision_count():
		var hit := person.get_slide_collision(i)
		var normal := hit.get_normal()
		if absf(normal.y) > 0.5:
			continue
		if hit.get_collider() is CharacterBody3D:
			heading += 0.9   # step round whoever is in the way
		else:
			# Along the wall, whichever way is closer to where they were going, and a touch away from it.
			var along := Vector3(-normal.z, 0, normal.x)
			if along.dot(way) < 0.0:
				along = -along
			along = (along + normal * 0.12).normalized()
			heading = atan2(along.x, along.z)
		break
	# Wedged in a corner: turn right round.
	var stuck: float = person.get_meta("stuck") + (delta if before.distance_to(person.global_position) < speed * delta * 0.3 else -delta)
	stuck = clampf(stuck, 0.0, 2.0)
	if stuck > 1.0:
		heading += PI + _rng.randf_range(-0.6, 0.6)
		stuck = 0.0
	person.set_meta("heading", heading)
	person.set_meta("turn_in", turn_in)
	person.set_meta("stuck", stuck)
	var figure: Figure = person.get_meta("figure")
	figure.rotation.y = lerp_angle(figure.rotation.y, heading + PI, minf(1.0, delta * 6.0))   # figures face -Z
	# Too far off to make out: don't draw all their parts.
	figure.visible = person.global_position.distance_to(_centre) < 90.0


func _add(at: Vector3) -> void:
	var person := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.28
	capsule.height = 1.8
	shape.shape = capsule
	shape.position.y = 0.9
	person.add_child(shape)
	var look := Body.random_look(_rng)
	var figure := Body.build(look)
	figure.walk = 0.75
	person.add_child(figure)
	person.set_meta("figure", figure)
	person.set_meta("heading", _rng.randf() * TAU)
	person.set_meta("speed", _rng.randf_range(1.2, 1.8))
	person.set_meta("turn_in", _rng.randf_range(5.0, 20.0))
	person.set_meta("stuck", 0.0)
	add_child(person)
	person.global_position = at
	var reach := Build.trigger(person, Vector3(0, 1, 0), Vector3(1.8, 2, 1.8), "Say hi", "message")
	reach.set_meta("message", LINES[_rng.randi() % LINES.size()])
	_people.append(person)


## A spot of open street at least `closest` metres from the player, or null if this try landed on a roof.
func _somewhere(closest: float):
	var turn := _rng.randf() * TAU
	var at := _centre + Vector3(cos(turn), 0, sin(turn)) * _rng.randf_range(closest, FAR - 15.0)
	_ray.from = Vector3(at.x, 400.0, at.z)
	_ray.to = Vector3(at.x, 0.5, at.z)
	if not get_world_3d().direct_space_state.intersect_ray(_ray).is_empty():
		return null
	return Vector3(at.x, 0.1, at.z)
