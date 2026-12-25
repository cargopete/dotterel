extends "res://tests/soak/chase.gd"
## Soak `bandit-cannot-reach` / `bandit-wedged`, seeds 17 (frame 4936) and 4 (frame 1140): his own home,
## player behind the third house.


func test() -> void:
	await chase(Vector3(27.39, 0, -7.43), Vector3(29, 0.2, -17), Vector3(18.38, 0.05, -15.21), "reach at the third house's corner")
