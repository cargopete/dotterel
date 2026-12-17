class_name Village
extends Node3D
## Hollin Bridge. The fixed buildings and props are children in village.tscn; scatter() adds
## trees and boulders on the surrounding hills using the terrain heights.

const TREES := [
	preload("res://scenes/props/tree_pine.tscn"),
	preload("res://scenes/props/tree_fir.tscn"),
	preload("res://scenes/props/tree_oak.tscn"),
]
const ROCKS := [
	preload("res://scenes/props/rock_a.tscn"),
	preload("res://scenes/props/rock_b.tscn"),
]


func scatter(terrain: Terrain) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var half := (Terrain.SIZE - 1) * 0.5 - 3.0
	var placed := 0
	var tries := 0
	while placed < 150 and tries < 2000:
		tries += 1
		var x := rng.randf_range(-half, half)
		var z := rng.randf_range(-half, half)
		var from_centre := (Vector2(x, z) - Terrain.VILLAGE_CENTER).length()
		if from_centre < 16.0 or absf(z - Terrain.river_z(x)) < 9.0:
			continue
		if absf(x) < 5.0 and z < 16.0:
			continue
		var h := terrain.height_at(x, z)
		if h < -0.3:
			continue
		var is_rock := rng.randf() < 0.22
		var scene: PackedScene = ROCKS[rng.randi() % ROCKS.size()] if is_rock else TREES[rng.randi() % TREES.size()]
		var node: Node3D = scene.instantiate()
		add_child(node)
		node.position = Vector3(x, h - 0.05, z)
		node.rotation.y = rng.randf() * TAU
		node.scale = Vector3.ONE * rng.randf_range(0.8, 1.35)
		placed += 1
