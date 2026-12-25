extends "res://tests/soak/trap.gd"
## Soak `trapped-travel` seed 214 frame 27105: walked into the rocks on the eastern hill.
## soak-fixes.md has it as still open (its seed 139); soak.md does not list it.
## The body overlaps a rock by 6 mm while it stands on the slope, and no motion at all is left.


func test() -> void:
	await trap(Vector3(91.38663, 7.643321, -10.07548), "wedged in the hill rocks")
