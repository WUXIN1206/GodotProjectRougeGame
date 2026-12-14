extends Node

const DamageContext = preload("res://game/combat/damage/damage_context.gd")
const DamageResult = preload("res://game/combat/damage/damage_result.gd")
const DamageImmunityComponent = preload("res://game/actors/components/damage_immunity_component.gd")
const HealthComponent = preload("res://game/actors/components/health_component.gd")
const HurtboxComponent = preload("res://game/actors/components/hurtbox_component.gd")
const ENEMY_GROUP: StringName = &"enemies"

signal damage_dealt(result: DamageResult)
signal damage_blocked(result: DamageResult)
signal kill_confirmed(result: DamageResult)

var _last_attack_by_source: Dictionary[int, Dictionary] = {}
var _observed_entities: Dictionary[int, bool] = {}


func resolve(context: DamageContext) -> DamageResult:
	var result := DamageResult.new()
	result.context = context
	if context == null:
		return _reject(result, &"invalid_context")
	if not _is_live_node(context.source) or context.source_id != context.source.get_instance_id():
		return _reject(result, &"invalid_source")
	if not _is_live_node(context.target):
		return _reject(result, &"invalid_target")
	if context.source == context.target:
		return _reject(result, &"self_damage")
	var source_health := context.source.get_node_or_null(^"HealthComponent") as HealthComponent
	if source_health != null and source_health.is_dead:
		return _reject(result, &"invalid_source")
	if not is_finite(context.base_damage) or context.base_damage < 0.0:
		return _reject(result, &"invalid_damage")
	if not is_finite(context.hit_flash_duration) or context.hit_flash_duration < 0.0:
		return _reject(result, &"invalid_feedback")
	if not context.attack_direction.is_finite():
		return _reject(result, &"invalid_direction")
	if context.attack_id <= 0:
		return _reject(result, &"invalid_attack_id")
	if context.damage_type not in [DamageContext.DamageType.MELEE, DamageContext.DamageType.AREA_TICK, DamageContext.DamageType.CONTACT]:
		return _reject(result, &"unsupported_damage_type")
	var source_is_enemy := context.source.is_in_group(ENEMY_GROUP)
	if context.damage_type == DamageContext.DamageType.CONTACT and not source_is_enemy:
		return _reject(result, &"invalid_source")

	var target_kind: HurtboxComponent.Kind = HurtboxComponent.Kind.PLAYER
	if context.damage_type == DamageContext.DamageType.MELEE and not source_is_enemy:
		target_kind = HurtboxComponent.Kind.TARGET
	var hurtbox := _find_hurtbox(context.target, target_kind)
	var health := hurtbox.get_health() if hurtbox != null else null
	if health == null:
		return _reject(result, &"target_ineligible")
	result.health_before = health.current_health
	result.health_after = health.current_health
	if health.is_dead:
		return _reject(result, &"target_dead")
	if not hurtbox.can_receive_hit():
		return _reject(result, &"target_ineligible")
	var target_id := context.target.get_instance_id()
	var last_attack_by_type: Dictionary = _last_attack_by_source.get(context.source_id, {})
	var last_attack_by_target: Dictionary = last_attack_by_type.get(context.damage_type, {})
	if context.attack_id <= int(last_attack_by_target.get(target_id, 0)):
		return _reject(result, &"duplicate_request")
	if health.is_processing_change():
		return _reject(result, &"target_busy")

	# Commit before listeners run. Each source/type/target channel has its own watermark.
	last_attack_by_target[target_id] = context.attack_id
	last_attack_by_type[context.damage_type] = last_attack_by_target
	_last_attack_by_source[context.source_id] = last_attack_by_type
	_watch_entity(context.source)
	_watch_entity(context.target)
	result.resolved_damage = context.base_damage
	var immunity := context.target.get_node_or_null(^"DamageImmunityComponent") as DamageImmunityComponent
	if immunity != null and immunity.is_immune(context.damage_type):
		result.rejection_reason = &"invulnerable"
		damage_blocked.emit(result)
		return result

	result.accepted = true
	if health.apply_damage(result.resolved_damage, result) > 0.0:
		var killed := result.killed
		damage_dealt.emit(result)
		if killed:
			kill_confirmed.emit(result)
	return result


func _find_hurtbox(target: Node2D, kind: HurtboxComponent.Kind) -> HurtboxComponent:
	for child in target.get_children():
		if child is HurtboxComponent and child.kind == kind and _is_live_node(child):
			return child
	return null


func _is_live_node(node: Variant) -> bool:
	# A typed Node parameter rejects a freed Object before this validation can run.
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()


func _reject(result: DamageResult, reason: StringName) -> DamageResult:
	result.rejection_reason = reason
	return result


func _watch_entity(entity: Node2D) -> void:
	var entity_id := entity.get_instance_id()
	if _observed_entities.has(entity_id):
		return
	_observed_entities[entity_id] = true
	entity.tree_exited.connect(_forget_entity.bind(entity_id), CONNECT_ONE_SHOT)


func _forget_entity(entity_id: int) -> void:
	_observed_entities.erase(entity_id)
	_last_attack_by_source.erase(entity_id)
	for last_attack_by_type: Dictionary in _last_attack_by_source.values():
		for type: DamageContext.DamageType in last_attack_by_type.keys():
			var last_attack_by_target: Dictionary = last_attack_by_type[type]
			last_attack_by_target.erase(entity_id)
			if last_attack_by_target.is_empty():
				last_attack_by_type.erase(type)
