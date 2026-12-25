class_name NavBake
extends RefCounted
## How the ground the bandit can walk is worked out from the solid world. dev/bake_navmesh.gd
## saves the result; tests/steering.gd bakes again to see that the saved one is not out of date.

const PATH := "res://scenes/village/navmesh.res"
## Everything solid stands inside this box. Beyond it there is only open ground, and the bandit
## walks straight.
const AREA := AABB(Vector3(-64, -4, -64), Vector3(128, 16, 128))


## `world` holds the terrain and the village and is in the tree, so the terrain has its collider.
static func bake(world: Node) -> NavigationMesh:
	var mesh := NavigationMesh.new()
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	# The world layer only: nobody who can be hit is part of the ground.
	mesh.geometry_collision_mask = 1
	# Wider than his capsule (0.38), and a whole number of 0.25 m cells, as are the next two.
	mesh.agent_radius = 0.5
	mesh.agent_height = 1.75
	# He cannot step up.
	mesh.agent_max_climb = 0.25
	# Drops the scraps of floor on top of the wagon and the like, which he cannot get to. Left in,
	# a player standing up there draws the way to a place that is not joined to the ground.
	mesh.region_min_size = 6.0
	mesh.filter_baking_aabb = AREA
	var source := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(mesh, source, world)
	NavigationServer3D.bake_from_source_geometry_data(mesh, source)
	return mesh


## The terrain and the village alone, for baking outside the game.
static func world() -> Node3D:
	var out := Node3D.new()
	out.add_child((load("res://scenes/terrain/terrain.tscn") as PackedScene).instantiate())
	out.add_child((load("res://scenes/village/village.tscn") as PackedScene).instantiate())
	return out
