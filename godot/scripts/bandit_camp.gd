class_name BanditCamp
extends Node3D
## Where the bandit sleeps: a lean-to, a cold fire and his chest. Nothing here is solid, so the
## ground he walks and his navigation mesh are as they were.

## Coming this close to the middle counts as having found the camp.
const RADIUS := 9.0
## Metres from the middle, along the ground.
const CHEST := Vector2(3.0, -4.5)

var chest: Node3D

var _lid: Node3D


static func make(terrain: Terrain, at: Vector3) -> BanditCamp:
	var camp := BanditCamp.new()
	camp.name = "BanditCamp"
	camp.position = Vector3(at.x, terrain.height_at(at.x, at.z), at.z)

	var hide := camp._spot(terrain, Vector2(-2.0, -5.5))
	var roof := PrismMesh.new()
	roof.size = Vector3(2.6, 1.3, 2.2)
	_part(hide, roof, Color(0.45, 0.36, 0.24), Vector3(0, 0.65, 0))

	var fire := camp._spot(terrain, Vector2(0.5, -3.5))
	var stone := SphereMesh.new()
	stone.radius = 0.17
	stone.height = 0.24
	for i in 7:
		var a := i * TAU / 7.0
		_part(fire, stone, Color(0.4, 0.4, 0.42), Vector3(cos(a) * 0.55, 0.08, sin(a) * 0.55))
	var ash := CylinderMesh.new()
	ash.top_radius = 0.4
	ash.bottom_radius = 0.45
	ash.height = 0.06
	_part(fire, ash, Color(0.08, 0.07, 0.07), Vector3(0, 0.05, 0))

	camp.chest = camp._spot(terrain, CHEST)
	var box := BoxMesh.new()
	box.size = Vector3(1.0, 0.55, 0.65)
	_part(camp.chest, box, Color(0.3, 0.18, 0.09), Vector3(0, 0.3, 0))
	var band := BoxMesh.new()
	band.size = Vector3(1.04, 0.08, 0.69)
	_part(camp.chest, band, Color(0.12, 0.12, 0.14), Vector3(0, 0.45, 0))
	# Hinged along the back.
	camp._lid = Node3D.new()
	camp._lid.position = Vector3(0, 0.58, -0.325)
	camp.chest.add_child(camp._lid)
	var lid := BoxMesh.new()
	lid.size = Vector3(1.04, 0.16, 0.69)
	_part(camp._lid, lid, Color(0.38, 0.23, 0.11), Vector3(0, 0.08, 0.325))
	return camp


func set_opened(opened: bool) -> void:
	_lid.rotation.x = -1.9 if opened else 0.0


## A node on the ground `offset` from the middle of the camp.
func _spot(terrain: Terrain, offset: Vector2) -> Node3D:
	var node := Node3D.new()
	var x := position.x + offset.x
	var z := position.z + offset.y
	node.position = Vector3(offset.x, terrain.height_at(x, z) - position.y, offset.y)
	add_child(node)
	return node


static func _part(under: Node3D, mesh: Mesh, colour: Color, at: Vector3) -> void:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	node.material_override = m
	under.add_child(node)
