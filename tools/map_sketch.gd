extends SceneTree
## Draws a map from above as a flat picture, from the game's own terrain and block code, so a
## sketch shows exactly what the game would build. For the map-builder skill's concepts. Runs
## headless, in a few seconds:
##
##   godot --headless --path . --script tools/map_sketch.gd -- <map.json> <out.png> [pixels]
##
## Works for both kinds of map: block maps (the map editor's) and terrain maps (organic ground
## made from features such as mesas, craters, cliffs, rivers and towns).
## Key: north (-z, the way "facing north" points in the game) is at the top. A faint white line every 100 m and a 100 m bar bottom left.
##   Terrain: sand (low) to dark rock (high), lit from the north-west; rock too steep to walk is
##   darkened; grey boxes are buildings, dark lines roads, blue water, dots boulders.
##   Blocks: pale floor; blocks shaded by height (darker is taller); ramps striped, light at the
##   bottom; decks with open space under them chequered.
##   Spawns: orange north, blue south, purple for numbered zones.

const NORTH := Color("#e8812c")
const SOUTH := Color("#2f7fd6")
const ZONE := Color("#9b59b6")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		print("usage: map_sketch.gd -- <map.json> <out.png> [pixels]")
		quit(2)
		return
	var text := FileAccess.get_file_as_string(args[0])
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		print("FAIL  %s is not a map (not a JSON object)" % args[0])
		quit(1)
		return
	var def: Dictionary = parsed
	var problems: Array[String] = []
	if BlockMap.is_block_map(def):
		problems = BlockMap.validate(def, "map")
		if problems.is_empty():
			BlockMap.finish(def)
	elif def.get("terrain", false):
		problems = Terrain.validate(def, "map")
	else:
		problems = ["only block maps (\"format\": \"blocks\") and terrain maps (\"terrain\": true) can be sketched"]
	for p in problems:
		print("FAIL  " + p)
	if not problems.is_empty():
		quit(1)
		return
	var pixels := int(args[2]) if args.size() > 2 else 900
	var image := _draw_blocks(def, pixels) if BlockMap.is_block_map(def) else _draw_terrain(def, pixels)
	image.save_png(args[1])
	print("SKETCH  %s (%d x %d px)" % [args[1], image.get_width(), image.get_height()])
	quit(0)


# ---------------------------------------------------------------- terrain

func _draw_terrain(def: Dictionary, pixels: int) -> Image:
	var grid := Terrain.rasterize(def)
	var scale := maxi(1, pixels / maxi(grid.nx, grid.nz))
	var image := Image.create(grid.nx * scale, grid.nz * scale, false, Image.FORMAT_RGB8)
	var low := INF
	var high := -INF
	var heights := PackedFloat32Array()
	heights.resize(grid.nx * grid.nz)
	for j in grid.nz:
		for i in grid.nx:
			# The ground's height is kept at cell corners: a cell takes the middle of its four.
			var h := (grid.corner(i, j) + grid.corner(i + 1, j) + grid.corner(i, j + 1) + grid.corner(i + 1, j + 1)) * 0.25
			heights[j * grid.nx + i] = h
			low = minf(low, h)
			high = maxf(high, h)
	var span := maxf(high - low, 1.0)
	var sand := Color("#dcc58f")
	var mid := Color("#a88f63")
	var rock := Color("#5b544d")
	for j in grid.nz:
		for i in grid.nx:
			var h := heights[j * grid.nx + i]
			var t := (h - low) / span
			var color := sand.lerp(mid, t * 2.0) if t < 0.5 else mid.lerp(rock, (t - 0.5) * 2.0)
			# Light from the north-west: slopes facing it brighter.
			var hx := heights[j * grid.nx + mini(i + 1, grid.nx - 1)] - heights[j * grid.nx + maxi(i - 1, 0)]
			var hz := heights[mini(j + 1, grid.nz - 1) * grid.nx + i] - heights[maxi(j - 1, 0) * grid.nx + i]
			var shade := clampf(1.0 - (hx + hz) / (grid.cell * 6.0), 0.6, 1.3)
			color = Color(color.r * shade, color.g * shade, color.b * shade)
			if grid.raised[j * grid.nx + i] != 0:
				color = color.darkened(0.3)
			_cell(image, scale, i, j, color)  # north (-z) at the top
	var to_px := func(x: float, z: float) -> Vector2:
		return Vector2((x - grid.x0) / grid.cell * scale, (z - grid.z0) / grid.cell * scale)
	for road: Dictionary in grid.roads:
		var points: Array = road["points"]
		for n in range(1, points.size()):
			_line(image, to_px.call(points[n - 1].x, points[n - 1].y), to_px.call(points[n].x, points[n].y), maxf(1.0, float(road["width"]) / grid.cell * scale * 0.5), Color("#45433f"))
	for river: Dictionary in def.get("rivers", []):
		var points: Array = river.get("points", [])
		for n in range(1, points.size()):
			_line(image, to_px.call(float(points[n - 1][0]), float(points[n - 1][1])), to_px.call(float(points[n][0]), float(points[n][1])), maxf(1.5, float(river.get("width", 20.0)) / grid.cell * scale * 0.5), Color("#3d7fc4"))
	for box: AABB in grid.buildings:
		var a: Vector2 = to_px.call(box.position.x, box.end.z)
		var b: Vector2 = to_px.call(box.end.x, box.position.z)
		_rect(image, a, b, Color("#a7a49c"), Color("#5f5d58"))
	for box: AABB in grid.boulders:
		var c: Vector2 = to_px.call(box.get_center().x, box.get_center().z)
		_disc(image, c, maxf(1.0, scale * 0.6), Color("#4a453f"))
	_spawns(image, def, func(x: float, z: float) -> Vector2: return to_px.call(x, z), scale * 2.2)
	_overlay(image, float(scale) / grid.cell, Vector2(grid.x0, grid.z0))
	return image


# ---------------------------------------------------------------- blocks

func _draw_blocks(def: Dictionary, pixels: int) -> Image:
	var n := BlockMap.grid_size(def)
	var scale := maxi(2, pixels / maxi(n.x, n.y))
	var image := Image.create(n.x * scale, n.y * scale, false, Image.FORMAT_RGB8)
	image.fill(Color("#8ec5e8") if BlockMap.is_round(def) else Color("#3b4148"))
	# Per cell: the top of the tallest solid there, whether it has open space under it, a ramp.
	var tops := {}
	var decks := {}
	var ramps := {}
	var spawn_cells := {}
	for block: Array in def.get("blocks", []):
		var kind := BlockMap.block_def(str(block[0]))
		var end := str(kind.get("spawn", ""))
		for c: Vector3i in BlockMap.cells_of(block):
			var key := Vector2i(c.x, c.z)
			if end != "":
				spawn_cells[key] = end
				continue
			if str(block[0]) == "ramp":
				ramps[key] = [int(block[4]), c.y]
			var top := (c.y + 1) * BlockMap.layer()
			if top > float(tops.get(key, 0.0)):
				tops[key] = top
			if str(block[0]) == "deck" and c.y >= 1:
				decks[key] = true
			elif str(block[0]) != "deck":
				decks.erase(key)
	var tallest := 4.0
	for top: Variant in tops.values():
		tallest = maxf(tallest, float(top))
	for k in n.y:
		for i in n.x:
			if not BlockMap.cell_inside(def, i, k):
				continue
			var key := Vector2i(i, k)
			var row := k  # north (-z, low k) at the top
			var color := Color("#e4e7ea") if (i + k) % 2 == 0 else Color("#d9dde1")
			if spawn_cells.has(key):
				color = NORTH if spawn_cells[key] == "north" else SOUTH
			elif tops.has(key):
				var t := float(tops[key]) / tallest
				color = Color("#b9c0c7").lerp(Color("#2f3a46"), t)
			_cell(image, scale, i, row, color)
			if decks.has(key):
				_chequer(image, scale, i, row, Color("#e4e7ea"))
			if ramps.has(key):
				_ramp(image, scale, i, row, int(ramps[key][0]))
	_spawns(image, def, func(x: float, z: float) -> Vector2:
		var h := BlockMap.half_extent(def)
		return Vector2((x + h.x) / BlockMap.cell() * scale, (z + h.y) / BlockMap.cell() * scale), scale * 0.9)
	var h := BlockMap.half_extent(def)
	_overlay(image, float(scale) / BlockMap.cell(), Vector2(-h.x, -h.y))
	return image


## Stripes across a ramp cell, lighter toward its low end, so the way it climbs shows.
func _ramp(image: Image, scale: int, i: int, row: int, turn: int) -> void:
	for y in scale:
		for x in scale:
			# How far up the slope this pixel is, 0 at the bottom: turn 0 climbs north (-z, up the
			# picture), 1 west, 2 south, 3 east.
			var up: float = [1.0 - float(y) / scale, 1.0 - float(x) / scale, float(y) / scale, float(x) / scale][turn]
			if (x + y) % 3 == 0:
				image.set_pixel(i * scale + x, row * scale + y, Color("#f5f1e3").lerp(Color("#59626b"), up))


func _chequer(image: Image, scale: int, i: int, row: int, color: Color) -> void:
	for y in scale:
		for x in scale:
			if (x / maxi(scale / 4, 1) + y / maxi(scale / 4, 1)) % 2 == 0:
				image.set_pixel(i * scale + x, row * scale + y, color.lerp(image.get_pixel(i * scale + x, row * scale + y), 0.5))


# ---------------------------------------------------------------- shared

func _spawns(image: Image, def: Dictionary, to_px: Callable, radius: float) -> void:
	for zone: String in def.get("spawns", {}):
		var color := NORTH if zone == "north" else (SOUTH if zone == "south" else ZONE)
		for point: Array in def["spawns"][zone].get("points", []):
			var at: Vector2 = to_px.call(float(point[0]), float(point[1]))
			_disc(image, at, radius + 1.0, Color.WHITE)
			_disc(image, at, radius, color)


## A faint line every 100 m, and a 100 m bar in the bottom-left corner.
func _overlay(image: Image, px_per_m: float, top_left: Vector2) -> void:
	var w := image.get_width()
	var h := image.get_height()
	var step := 100.0 * px_per_m
	if step >= 8.0:
		var first_x := fposmod(-top_left.x, 100.0) * px_per_m
		var x := first_x
		while x < w:
			for y in h:
				image.set_pixel(int(x), y, image.get_pixel(int(x), y).lerp(Color.WHITE, 0.25))
			x += step
		var first_y := fposmod(-top_left.y, 100.0) * px_per_m
		var y := first_y
		while y < h:
			for xx in w:
				image.set_pixel(xx, int(y), image.get_pixel(xx, int(y)).lerp(Color.WHITE, 0.25))
			y += step
	var bar := int(step)
	for yy in range(h - 14, h - 8):
		for xx in range(10, mini(10 + bar, w - 1)):
			image.set_pixel(xx, yy, Color.WHITE if yy > h - 13 and yy < h - 9 else Color.BLACK)


func _cell(image: Image, scale: int, i: int, row: int, color: Color) -> void:
	image.fill_rect(Rect2i(i * scale, row * scale, scale, scale), color)


func _rect(image: Image, a: Vector2, b: Vector2, fill: Color, edge: Color) -> void:
	var lo := Vector2i(int(minf(a.x, b.x)), int(minf(a.y, b.y)))
	var hi := Vector2i(int(maxf(a.x, b.x)), int(maxf(a.y, b.y)))
	var rect := Rect2i(lo, (hi - lo).max(Vector2i.ONE)).intersection(Rect2i(Vector2i.ZERO, image.get_size()))
	if rect.size.x <= 0 or rect.size.y <= 0:
		return
	image.fill_rect(rect, edge)
	if rect.size.x > 2 and rect.size.y > 2:
		image.fill_rect(rect.grow(-1), fill)


func _disc(image: Image, c: Vector2, r: float, color: Color) -> void:
	for y in range(int(c.y - r), int(c.y + r) + 1):
		for x in range(int(c.x - r), int(c.x + r) + 1):
			if x >= 0 and y >= 0 and x < image.get_width() and y < image.get_height() and Vector2(x, y).distance_to(c) <= r:
				image.set_pixel(x, y, color)


func _line(image: Image, a: Vector2, b: Vector2, half_width: float, color: Color) -> void:
	var steps := int(a.distance_to(b)) + 1
	for s in steps + 1:
		var p := a.lerp(b, float(s) / float(steps))
		_disc(image, p, half_width, color)
