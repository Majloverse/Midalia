class_name Walkers
extends Node3D
## The people of Milan. The city is settled a block at a time, as the player gets near it:
## each block gets a few front doors on real walls, and a few people living behind each.
## By day they come out of their own door and walk the streets: on until they meet a wall,
## then along it, now and then off across the street. Anyone left far behind goes back
## indoors and somebody else comes out nearer by.
## You can talk to any of them (E), like anyone else in the game. Most answer in Italian; one in ten speaks English. Once someone has given
## you their number, their house is on your map.

const BLOCK := 150.0   # metres: the size of the squares the city is settled in
const HOUSES := 8      # front doors to a block
const HOUSEHOLD := 3   # people behind each door
const NEAR := 40.0     # nobody steps out of their door closer to you than this
const FAR := 110.0     # anyone further away than this goes back indoors
const NAMES := ["Giovanni", "Francesca", "Alessandro", "Martina", "Lorenzo", "Elena", "Matteo", "Sara", "Andrea", "Valentina",
	"Davide", "Federica", "Simone", "Alessia", "Riccardo", "Beatrice", "Stefano", "Camilla", "Paolo", "Giorgia",
	"Antonio", "Silvia", "Roberto", "Laura", "Fabio", "Anna", "Enrico", "Marta", "Nicola", "Irene",
	"Ahmed", "Mei", "Oksana", "Carlos", "Fatima", "Dragan", "Amara", "Wei", "Ioana", "Samir"]
const SURNAMES := ["Rossi", "Bianchi", "Ferrari", "Colombo", "Russo", "Galli", "Brambilla", "Fontana", "Villa", "Riva", "Moretti", "Conti",
	"Greco", "Sala", "Marino", "Costa", "Cattaneo", "Pozzi", "Rizzi", "Bruno", "Hassan", "Chen", "Popescu", "Silva", "Kovac", "Diallo"]
const VIBES := [
	"retired tram driver who complains about how Milan used to be",
	"stressed fashion intern who is always late",
	"pensioner who feeds pigeons and calls everyone tesoro",
	"barista who has opinions about how you drink coffee",
	"football fan who only talks about Inter",
	"delivery rider who is tired of everything",
	"lawyer in a suit who checks their phone mid-sentence",
	"art student who thinks everything is a concept",
	"grandparent type who gives life advice nobody asked for",
	"wannabe influencer who keeps mentioning their followers",
	"taxi driver who hates scooters with a passion",
	"nurse coming off a night shift, kind but exhausted",
	"aspiring DJ who invites everyone to a gig",
	"landlord type who sizes up how much money you have",
	"philosophy student who answers questions with questions",
	"gym obsessive who calls everyone bro",
	"gossip who knows everything about the whole street",
	"architect who is offended by ugly buildings",
]
const STREETS := ["GARIBALDI", "MAZZINI", "CAVOUR", "MANZONI", "PETRARCA", "LEOPARDI", "VOLTA", "TORINO", "VENEZIA", "PADOVA",
	"BOLOGNA", "GENOVA", "NAPOLI", "FIRENZE", "PISA", "LODI", "PAVIA", "COMO", "CARDUCCI", "FOSCOLO", "PASCOLI", "MONTI", "SOLFERINO", "MAGENTA"]

var _world: Node3D
var _player: Player
var _blocks := {}             # Vector2i -> the people who live in that block
var _out := {}                # Person -> their body on the street
var _named := {}              # names and addresses already taken
var _rng := RandomNumberGenerator.new()
var _centre := Vector3.ZERO   # where the player last stood on the street
var _ray := PhysicsRayQueryParameters3D.new()
var _wait := 0.0
var _frozen := false


func setup(world: Node3D, player: Player) -> void:
	_world = world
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
	# While you talk to someone, or anything else has the screen, everybody stands still.
	if Game.modal_open != _frozen:
		_frozen = Game.modal_open
		for person in _out:
			_out[person].get_meta("figure").walk = 0.0 if _frozen else 0.75
	if _frozen:
		return
	_centre = _player.global_position
	_wait -= delta
	if _wait <= 0.0:
		_wait = 0.15
		_tick()
	for person in _out:
		_walk(_out[person], delta)


## One small job at a time, so there is never a hitch: settle a block, send someone out, or call someone in.
func _tick() -> void:
	var here := Vector2i(floori(_centre.x / BLOCK), floori(_centre.z / BLOCK))
	for dx in [0, -1, 1]:
		for dz in [0, -1, 1]:
			if not _blocks.has(here + Vector2i(dx, dz)):
				_settle(here + Vector2i(dx, dz))
				return
	var wanted := _wanted()
	if _out.size() < wanted:
		_send_out(here, 15.0 if _out.size() < wanted / 2 else NEAR)
	# Whoever is furthest off goes home: always if they are out of sight, and at night as long as they are not beside you.
	var last: Person = null
	for person in _out:
		_tag(person)
		if last == null or _out[person].global_position.distance_to(_centre) > _out[last].global_position.distance_to(_centre):
			last = person
	if last != null:
		var away: float = _out[last].global_position.distance_to(_centre)
		if away > FAR or (_out.size() > wanted and away > 25.0):
			_out[last].queue_free()
			_out.erase(last)


## Gives a block its houses and the people in them.
func _settle(block: Vector2i) -> void:
	var people: Array[Person] = []
	_blocks[block] = people
	# People you already know (from a saved game) still live where they lived.
	for person in Game.strangers:
		if person.door.size() == 3 and Vector2i(floori(person.door[0] / BLOCK), floori(person.door[1] / BLOCK)) == block:
			people.append(person)
			_named[person.name] = true
			_named[person.home] = true
	for house in HOUSES:
		var door = _door_in(block)
		if door == null:
			continue
		var address := ""
		while address == "" or _named.has(address):
			address = "VIA %s %d" % [STREETS[posmod(block.x * 7 + block.y * 13 + _rng.randi() % 3, STREETS.size())], _rng.randi_range(1, 99)]
		_named[address] = true
		_world.add_house(address, door)
		for i in HOUSEHOLD:
			var person := Person.random(_rng)
			var name := ""
			while name == "" or _named.has(name):
				name = "%s %s" % [NAMES[_rng.randi() % NAMES.size()], SURNAMES[_rng.randi() % SURNAMES.size()]]
			_named[name] = true
			person.name = name
			person.vibe = VIBES[_rng.randi() % VIBES.size()]
			person.home = address
			person.italian = _rng.randf() >= Settings.STREET_ENGLISH_SHARE
			person.door = [door.x, door.z, door.yaw]
			people.append(person)


## A place for a front door: a spot on a real wall in this block, facing open street. Null if none turns up.
func _door_in(block: Vector2i):
	var space := get_world_3d().direct_space_state
	for attempt in 12:
		var at := Vector3((block.x + _rng.randf()) * BLOCK, 0, (block.y + _rng.randf()) * BLOCK)
		_ray.from = at + Vector3(0, 400, 0)
		_ray.to = at + Vector3(0, 0.5, 0)
		if not space.intersect_ray(_ray).is_empty():
			continue
		# The nearest wall in any of eight directions.
		var best := {}
		var turn := _rng.randf() * TAU
		for i in 8:
			var way := Vector3(cos(turn + i * TAU / 8), 0, sin(turn + i * TAU / 8))
			_ray.from = at + Vector3(0, 1.2, 0)
			_ray.to = _ray.from + way * 30.0
			var hit := space.intersect_ray(_ray)
			if hit.is_empty() or absf(hit.normal.y) > 0.1 or not str(hit.collider.get_parent().name).begins_with("buildings"):
				continue
			if best.is_empty() or at.distance_to(hit.position) < at.distance_to(best.position):
				best = hit
		if best.is_empty() or _world.door_near(best.position, 6.0):
			continue
		# The door's own -Z points into the building, so its +Z is the wall's face.
		return {"x": best.position.x, "z": best.position.z, "yaw": atan2(best.normal.x, best.normal.z)}
	return null


## Somebody who lives nearby steps out of their front door.
func _send_out(here: Vector2i, closest: float) -> void:
	var ready: Array[Person] = []
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			for person in _blocks.get(here + Vector2i(dx, dz), []):
				if _out.has(person) or person == Game.flatmate or (person == Game.shelter_host and Game.is_night()):
					continue
				var away := _doorstep(person).distance_to(_centre)
				if away >= closest and away <= FAR - 15.0:
					ready.append(person)
	if ready.is_empty():
		return
	var person: Person = ready[_rng.randi() % ready.size()]
	var body := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.28
	capsule.height = 1.8
	shape.shape = capsule
	shape.position.y = 0.9
	body.add_child(shape)
	var figure := Body.build(person.look)
	figure.walk = 0.75
	body.add_child(figure)
	body.set_meta("figure", figure)
	body.set_meta("heading", person.door[2] + _rng.randf_range(-1.2, 1.2))   # away from their own wall
	body.set_meta("speed", _rng.randf_range(1.2, 1.8))
	body.set_meta("turn_in", _rng.randf_range(5.0, 20.0))
	body.set_meta("stuck", 0.0)
	add_child(body)
	body.global_position = _doorstep(person)
	var reach := Build.trigger(body, Vector3(0, 1, 0), Vector3(2.2, 2, 2.2), "Talk to a stranger", "talk")
	reach.set_meta("person", person)
	reach.set_meta("stranger", true)
	body.set_meta("reach", reach)
	var tag := Label3D.new()
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.font_size = 48
	tag.pixel_size = 0.006
	tag.outline_size = 12
	tag.position.y = 2.15
	tag.visible = false
	body.add_child(tag)
	body.set_meta("tag", tag)
	_out[person] = body
	_tag(person)


## Once you have talked to someone, their name is over their head.
func _tag(person: Person) -> void:
	var tag: Label3D = _out[person].get_meta("tag")
	if not tag.visible and not person.history.is_empty():
		tag.text = person.name
		tag.visible = true
		_out[person].get_meta("reach").set_meta("prompt", "Talk to %s" % person.name)


## Where someone stands when they step out of their door.
func _doorstep(person: Person) -> Vector3:
	return Vector3(person.door[0] + sin(person.door[2]) * 1.6, 0.1, person.door[1] + cos(person.door[2]) * 1.6)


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
