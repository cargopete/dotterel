class_name VillageLayout
extends RefCounted
## Where Hollin Bridge's buildings stand. Shared by the scene builder (dev/build_scenes.gd) and
## the scatter scripts, so grass, trees and rocks stay out of footprints. A building's local
## +z is its front; yaw 0 faces south (+z), 180 faces north, 90 faces east.

const BRIDGE_X := 0.0
## (x, z, radius) kept free of grass for the inn bed; rust/sim's `INN_BED` says where it is.
const INN_BED_CLEAR := Vector3(12.5, 2.8, 1.6)
## Spots the overlook vista (tests/vistas.gd) looks out from; tall scenery keeps clear of them.
const VISTA_CLEAR := [Vector3(-62.0, -50.0, 10.0)]
## scene name, x, z, yaw in degrees, half extents (x, z) in metres.
const HOUSES := [
	["cottage_b", -22.0, -13.5, 3.0],
	["cottage_a", -7.0, -13.0, -2.0],
	["cottage_a", 8.0, -13.0, 3.0],
	["cottage_b", 23.0, -13.5, -4.0],
	["cottage_a", -12.5, 8.5, 180.0],
	["cottage_a", 12.5, 8.5, 178.0],
	["cottage_b", -40.0, -12.0, 8.0],
	["cottage_a", 40.0, -11.0, -6.0],
	["cottage_a", -10.0, 40.0, 182.0],
	["cottage_b", 13.0, 41.0, 176.0],
]
const HALF := {"cottage_a": Vector2(3.6, 4.6), "cottage_b": Vector2(4.6, 5.6)}


static func footprint_distance(x: float, z: float) -> float:
	## Distance from (x, z) to the nearest building footprint; negative inside one.
	var best := 1.0e9
	for h: Array in HOUSES:
		var half: Vector2 = HALF[h[0]]
		var local := Vector2(x - h[1], z - h[2]).rotated(deg_to_rad(h[3]))
		var d := Vector2(absf(local.x) - half.x, absf(local.y) - half.y)
		var out := Vector2(maxf(d.x, 0.0), maxf(d.y, 0.0)).length() + minf(maxf(d.x, d.y), 0.0)
		best = minf(best, out)
	return best
