extends "res://tests/soak/chase.gd"
## Soak `bandit-cannot-reach`, seed 29 frame 164623.


func test() -> void:
	await chase(Vector3(10.96, 0, -8.57), Vector3(-14.07, 0, -9.24), Vector3(15.06, 0.05, -15.07), "reach at the second house's corner")
