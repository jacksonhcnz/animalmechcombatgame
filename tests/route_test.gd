extends SceneTree
## Checks the computer pilots' route finding on Mesa Basin, where much of the high ground cannot be
## walked to: a target up there still gets a quick route to the nearest reachable spot, instead of a
## search of the whole map that finds nothing (which, done every frame, made the game crawl).
## Run with:
##   godot --headless --path . --script tests/route_test.gd

var _checks := 0
var _failures := 0


func _initialize() -> void:
	create_timer(120.0).timeout.connect(func() -> void:
		printerr("FAIL: route test timed out")
		quit(1))
	_run()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)


func _run() -> void:
	var grid := Canyon.grid_for(Canyon.load_map("mesa_basin"))
	var pilot := AiPilot.new("hard")
	pilot.grid = grid
	var south: Vector3 = Arena.map_spawn("mesa_basin", "south", 0).origin
	pilot.plan(south, south)  # sets up the route map once

	# Every spot on the map gets a route, ending as close to it as the ground allows.
	var empty := 0
	var slowest := 0
	var total := 0
	var count := 0
	var furthest := 0.0
	for z in range(int(grid.z0) + 20, int(grid.z0 + grid.nz * grid.cell) - 20, 40):
		for x in range(int(grid.x0) + 20, int(grid.x0 + grid.nx * grid.cell) - 20, 40):
			var target := Vector3(x, 0.0, z)
			var started := Time.get_ticks_usec()
			var route := pilot.plan(south, target)
			var took := Time.get_ticks_usec() - started
			slowest = maxi(slowest, took)
			total += took
			count += 1
			if route.is_empty():
				empty += 1
			else:
				var end := route[route.size() - 1]
				furthest = maxf(furthest, Vector2(end.x - x, end.z - z).length())
				for p in route:
					if grid.blocked_at(p.x, p.z):
						empty += 1000  # a route over rock is as bad as none
						break
	_check(empty == 0, "every spot gets a route over open ground (%d without)" % empty)
	_check(furthest < 200.0, "an unreachable spot's route ends close by (furthest %.0f m)" % furthest)
	_check(total / count < 15000, "routes are quick to find (%d us on average, slowest %d us)" % [total / count, slowest])

	# Two plans for the same trip are the same.
	var target := Vector3(140.0, 0.0, -300.0)
	_check(pilot.plan(south, target) == pilot.plan(south, target), "planning is repeatable")

	print("route_test: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)
