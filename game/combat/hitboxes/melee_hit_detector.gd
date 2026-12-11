extends RefCounted

const Hurtbox = preload("res://game/actors/components/hurtbox_component.gd")
const HURTBOX_GROUP: StringName = &"attack_hurtbox"
const QUERY_BATCH_SIZE: int = 32
const MAX_ARC_STEP_DEGREES: float = 5.0


static func build_sector(attack_range: float, attack_angle: float) -> PackedVector2Array:
	var points := PackedVector2Array([Vector2.ZERO])
	var segment_count := maxi(2, ceili(attack_angle / MAX_ARC_STEP_DEGREES))
	var half_angle := deg_to_rad(attack_angle) * 0.5
	for step in range(segment_count + 1):
		var angle := lerpf(-half_angle, half_angle, float(step) / float(segment_count))
		points.append(Vector2.from_angle(angle) * attack_range)
	return points


static func query_targets(
	space: PhysicsDirectSpaceState2D, shape: ConvexPolygonShape2D, transform: Transform2D,
	kind: Hurtbox.Kind = Hurtbox.Kind.TARGET,
) -> Array[Node2D]:
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = transform
	query.collision_mask = Hurtbox.PLAYER_LAYER_MASK if kind == Hurtbox.Kind.PLAYER else Hurtbox.TARGET_LAYER_MASK
	query.collide_with_bodies = false
	query.collide_with_areas = true

	var targets: Array[Node2D] = []
	var seen_targets: Dictionary[int, bool] = {}
	var excluded: Array[RID] = []
	var seen_colliders: Dictionary[RID, bool] = {}
	while true:
		var overlaps := space.intersect_shape(query, QUERY_BATCH_SIZE)
		for overlap in overlaps:
			var collider_rid: RID = overlap["rid"]
			if not seen_colliders.has(collider_rid):
				seen_colliders[collider_rid] = true
				excluded.append(collider_rid)
			var area := overlap["collider"] as Area2D
			if area == null:
				continue
			if kind == Hurtbox.Kind.TARGET and not area.is_in_group(HURTBOX_GROUP):
				continue
			if kind == Hurtbox.Kind.PLAYER and not (area is Hurtbox):
				continue
			if area is Hurtbox and (area.kind != kind or not area.can_receive_hit()):
				continue
			var target := area.get_parent() as Node2D
			if target == null or target.is_queued_for_deletion():
				continue
			var target_id := target.get_instance_id()
			if not seen_targets.has(target_id):
				seen_targets[target_id] = true
				targets.append(target)
		if overlaps.size() < QUERY_BATCH_SIZE:
			break
		# Exclude colliders already visited so a full page cannot hide other targets.
		query.exclude = excluded
	return targets
