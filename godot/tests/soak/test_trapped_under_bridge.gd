extends "res://tests/soak/trap.gd"
## Soak `trapped-travel`, seeds 139 (frame 152140), 153 (69669) and 122 (144714): in the river bed
## under the deck, where the player can neither walk nor jump more than a few centimetres.


func test() -> void:
	await trap(Vector3(-0.921237, -2.176854, 23.02058), "under the bridge")
