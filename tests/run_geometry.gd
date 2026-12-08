extends SceneTree
## Validates SkeldGeometry: full connectivity, and that every waypoint route
## (and its segment midpoints) stays inside the walkable union. No display needed.

func _initialize() -> void:
	var fails := 0
	var rooms := SkeldGeometry.all_rooms()
	print("=== SkeldGeometry check (%d rooms) ===" % rooms.size())

	# 1. Connectivity: every room reachable from spawn.
	for r in rooms:
		if r == SkeldGeometry.SPAWN_ROOM:
			continue
		var path := SkeldGeometry.room_path(SkeldGeometry.SPAWN_ROOM, r)
		if path.is_empty():
			print("  UNREACHABLE: %s" % r)
			fails += 1

	# 2. Adjacency symmetry.
	for a in SkeldGeometry.ADJ:
		for b in SkeldGeometry.ADJ[a]:
			if not (a in SkeldGeometry.ADJ.get(b, [])):
				print("  ASYMMETRIC: %s->%s but not back" % [a, b])
				fails += 1

	# 3. Every waypoint route from spawn to each room stays walkable.
	var rects := SkeldGeometry.walkable_rects()
	var start := SkeldGeometry.center_of(SkeldGeometry.SPAWN_ROOM)
	var checked := 0
	for r in rooms:
		if r == SkeldGeometry.SPAWN_ROOM:
			continue
		var wps := SkeldGeometry.waypoints_to_room(start, r)
		if wps.is_empty():
			print("  NO WAYPOINTS to %s" % r)
			fails += 1
			continue
		var pts := [start]
		pts.append_array(wps)
		for i in range(pts.size()):
			checked += 1
			if not _in_union(pts[i], rects):
				print("  OFF-MAP vertex on route to %s: %s" % [r, str(pts[i])])
				fails += 1
			if i > 0:
				var mid: Vector2 = (pts[i - 1] + pts[i]) * 0.5
				if not _in_union(mid, rects):
					print("  OFF-MAP segment midpoint on route to %s near %s" % [r, str(mid)])
					fails += 1

	# 4. Merged outlines produce at least one solid boundary.
	var outlines := SkeldGeometry.merged_outlines()
	print("  merged outlines: %d, route points checked: %d" % [outlines.size(), checked])
	if outlines.is_empty():
		print("  NO OUTLINES")
		fails += 1

	if fails == 0:
		print("RESULT: OK — map connected and all routes walkable")
	else:
		print("RESULT: FAILED (%d problems)" % fails)
	quit(0 if fails == 0 else 1)

func _in_union(p: Vector2, rects: Array) -> bool:
	for r in rects:
		if (r as Rect2).grow(1.5).has_point(p):
			return true
	return false
