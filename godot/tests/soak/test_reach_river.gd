extends "res://tests/soak/chase.gd"
## Soak `bandit-wedged`, seed 25 frame 130260: a bandit under the bridge (loaded there from a save).


func test() -> void:
	await chase(Vector3(0.06, -2.2, 24.0), Vector3(0, -2.2, 23.98), Vector3(5.58, 0.05, 6.78), "reach from under the bridge")
