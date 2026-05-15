class_name RankedViewerManager
extends Node

## 管理榜上观众角色。
## 删除条件：当榜上观众机制被移除或合并到统一观众管理器时。

const AudienceModelSelectorScript := preload("res://script/audience/AudienceModelSelector.gd")

## 榜上观众 LLM 响应完成时转发，携带解析后的行动结果。
## [param result] 观众行动结果。
signal audience_result_ready(result: AudienceEventResult)

@export var ranked_viewer_profiles: Array[RankedViewerProfileResource] = []

var viewers: Dictionary = {}


## 根据导出的 ranked_viewer_profiles 数组创建并注册所有榜上观众角色实例。
## 清除已有子节点后重建，将每个 profile 映射为 RankedViewerCharacter。
## 删除条件：当榜上观众加载逻辑改为懒加载或由外部工厂驱动时。
func load_profiles() -> void:
	for child: Node in get_children():
		child.queue_free()
	viewers.clear()
	for profile: RankedViewerProfileResource in ranked_viewer_profiles:
		if profile == null or profile.viewer_id.strip_edges().is_empty():
			continue
		var character := RankedViewerCharacter.new()
		character.viewer_id = profile.viewer_id
		character.display_name = profile.display_name
		character.name = profile.display_name if not profile.display_name.strip_edges().is_empty() else profile.viewer_id
		character.persona_prompt = profile.persona_prompt
		character.speech_style = profile.speech_style
		character.relationship_to_anchor = profile.relationship_to_anchor
		character.memory_summary = profile.memory_summary
		character.message_priority = profile.message_priority
		AudienceModelSelectorScript.apply_to_character(character, profile.min_performance_level)
		character.wallet = profile.create_wallet()
		add_child(character)
		character.audience_result_ready.connect(_on_character_result_ready)
		viewers[profile.viewer_id] = character


## 按 viewer_id 查找已注册的榜上观众角色实例。
## [param viewer_id] 观众唯一标识。
## 删除条件：当观众查找接口改为统一 get_character 时。
func get_viewer(viewer_id: String) -> RankedViewerCharacter:
	return viewers.get(viewer_id, null)


## 向指定榜上观众角色提交观众事件。
## [param viewer_id] 目标观众唯一标识。
## [param event] 观众事件。
## [param budget_labels] 钱包状态语义标签字典。
## [param priority] 请求优先级，-1 使用观众默认值。
## 删除条件：当事件提交统一走 AudienceEventHub 时。
func submit_to_viewer(viewer_id: String, event: AudienceEvent, budget_labels: Dictionary, priority: int = -1) -> void:
	var character := get_viewer(viewer_id)
	if character == null:
		push_warning("未找到榜上观众: %s" % viewer_id)
		return
	character.submit_audience_event(event, budget_labels, priority)


func _on_character_result_ready(result: AudienceEventResult) -> void:
	audience_result_ready.emit(result)
