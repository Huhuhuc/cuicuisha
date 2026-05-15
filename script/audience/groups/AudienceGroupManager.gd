class_name AudienceGroupManager
extends Node

## 管理观众群体角色。
## 删除条件：当观众群体机制被移除或合并到统一观众管理器时。

const AudienceModelSelectorScript := preload("res://script/audience/AudienceModelSelector.gd")

## 群体角色 LLM 响应完成时转发，携带解析后的行动结果。
## [param result] 群体行动结果。
signal audience_result_ready(result: AudienceEventResult)

@export var group_profiles: Array[AudienceGroupProfileResource] = []

var groups: Dictionary = {}
var profiles: Dictionary = {}


## 根据导出的 group_profiles 数组创建并注册所有群体角色实例。
## 清除已有子节点后重建，将每个 profile 映射为 AudienceGroupCharacter。
## 删除条件：当群体加载逻辑改为懒加载或由外部工厂驱动时。
func load_profiles() -> void:
	for child: Node in get_children():
		child.queue_free()
	groups.clear()
	profiles.clear()
	for profile: AudienceGroupProfileResource in group_profiles:
		if profile == null or profile.group_id.strip_edges().is_empty():
			continue
		var character := AudienceGroupCharacter.new()
		character.group_id = profile.group_id
		character.display_name = profile.display_name
		character.name = profile.display_name if not profile.display_name.strip_edges().is_empty() else profile.group_id
		character.persona_prompt = profile.persona_prompt
		character.preference_prompt = profile.preference_prompt
		character.message_priority = profile.message_priority
		AudienceModelSelectorScript.apply_to_character(character, profile.min_performance_level)
		add_child(character)
		character.audience_result_ready.connect(_on_character_result_ready)
		groups[profile.group_id] = character
		profiles[profile.group_id] = profile


## 按 group_id 查找已注册的群体角色实例。
## [param group_id] 群体唯一标识。
## 删除条件：当群体查找接口改为统一 get_character 时。
func get_group(group_id: String) -> AudienceGroupCharacter:
	return groups.get(group_id, null)


## 按 group_id 查找群体配置资源。
## [param group_id] 群体唯一标识。
## 删除条件：当配置查找不再由 Manager 直接提供时。
func get_profile(group_id: String) -> AudienceGroupProfileResource:
	return profiles.get(group_id, null)


## 向指定群体角色提交观众事件。
## [param group_id] 目标群体唯一标识。
## [param event] 观众事件。
## [param priority] 请求优先级，-1 使用群体默认值。
## 删除条件：当事件提交统一走 AudienceEventHub 时。
func submit_to_group(group_id: String, event: AudienceEvent, priority: int = -1) -> void:
	var character := get_group(group_id)
	if character == null:
		push_warning("未找到观众群体: %s" % group_id)
		return
	character.submit_audience_event(event, priority)


func _on_character_result_ready(result: AudienceEventResult) -> void:
	audience_result_ready.emit(result)
