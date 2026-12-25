extends "res://tests/soak/trap.gd"
## Soak `trapped-travel`, seed 36 frame 98099 (and seed 123 frame 21303 at (84.34, 4.94, 63.55)): a spot in the eastern hills where the player hangs
## with no floor under them and cannot walk or jump out.


func test() -> void:
	await trap(Vector3(99.35094, 15.34225, -35.47502), "frozen on the eastern slope")
