@tool
class_name RankedViewerCharacter
extends "res://script/vtuber/BaseCharacterLLM.gd"

## LLM 驱动的榜上观众人格。
## 每个实例代表一个持久粉丝，独立保存 prompt、history、memory 和 wallet。
## 删除条件：当榜上观众机制被移除或合并到统一观众角色系统时。

## 榜上观众 LLM 响应完成时发射，携带解析后的行动结果。
## [param result] 观众行动结果（消息、SC、礼物、关注等）。
signal audience_result_ready(result: AudienceEventResult)

@export var viewer_id: String = ""
@export var display_name: String = "榜上观众"
@export_multiline var persona_prompt: String = ""
@export_multiline var speech_style: String = ""
@export_multiline var relationship_to_anchor: String = ""
@export_multiline var memory_summary: String = ""
@export var message_priority: int = 15

var wallet: RankedViewerWallet = RankedViewerWallet.new()


## 初始化榜上观众角色：构建系统提示词并调用父类就绪逻辑。
## 编辑器模式下跳过运行时初始化。
## 删除条件：当 _ready 生命周期不再需要额外初始化时。
func _ready() -> void:
	if Engine.is_editor_hint():
		return
	system_prompt = _build_system_prompt()
	super._ready()


## 向榜上观众角色提交一个观众事件，触发 LLM 生成行动。
## [param event] 观众事件（弹幕、礼物、SC 等）。
## [param budget_labels] 钱包状态语义标签字典。
## [param priority] 请求优先级，-1 使用默认 message_priority。
## 删除条件：当榜上观众事件提交接口被重构为统一事件总线时。
func submit_audience_event(event: AudienceEvent, budget_labels: Dictionary, priority: int = -1) -> void:
	var request_priority := message_priority if priority < 0 else priority
	var context := event.to_llm_context()
	context["budget"] = budget_labels
	context["memory_summary"] = memory_summary
	send_message(JSON.stringify(context), request_priority)


## LLM 响应流式完成后回调，解析行动 JSON 并更新记忆，发射结果信号。
## [param full_text] LLM 完整输出文本。
## [param finish_reason] 停止原因（stop / length / tool_calls 等）。
## [param usage] token 用量字典。
## 删除条件：当流式完成回调改为统一事件分发时。
func _on_complete(full_text: String, finish_reason: String, usage: Dictionary) -> void:
	super._on_complete(full_text, finish_reason, usage)
	var action := RankedViewerAction.from_json_text(full_text)
	if not action.valid:
		push_warning("榜上观众 LLM 输出解析失败: %s" % action.error_message)
		return
	_apply_memory_update(action.memory_update)
	var result := _action_to_result(action)
	if result != null:
		audience_result_ready.emit(result)


## 拼接 persona、speech_style、relationship 与记忆摘要，附加 JSON 输出格式指令。
## 删除条件：当系统提示词构建逻辑迁移到外部资源或配置驱动时。
func _build_system_prompt() -> String:
	return "%s\n%s\n%s\n当前记忆摘要：%s\n只输出 JSON，不要输出解释。字段：action_type,message,gift_id,amount_intent,sc_speech_act,memory_update,reason。" % [
		persona_prompt,
		speech_style,
		relationship_to_anchor,
		memory_summary,
	]


## 将 LLM 输出的 memory_update 字段写入角色记忆摘要。
## 空白文本会被忽略，不覆盖已有记忆。
## [param update_text] LLM 输出的新记忆摘要文本。
## 删除条件：当记忆管理迁移到独立的 MemoryStore 类时。
func _apply_memory_update(update_text: String) -> void:
	var trimmed := update_text.strip_edges()
	if trimmed.is_empty():
		return
	memory_summary = trimmed


## 将解析后的行动意图转换为 AudienceEventResult 工厂调用。
## 支持 message / sc / gift / follow 四种行动类型，未知类型返回 null。
## [param action] 已解析的行动意图对象。
## 删除条件：当行动转换逻辑迁移到独立的 ActionMapper 时。
func _action_to_result(action: RankedViewerAction) -> AudienceEventResult:
	match action.action_type:
		"message":
			return AudienceEventResult.ranked_viewer_message(display_name, action.message, viewer_id, message_priority)
		"sc":
			return AudienceEventResult.ranked_viewer_sc(display_name, action.message, viewer_id, action.amount_intent, message_priority)
		"gift":
			return AudienceEventResult.ranked_viewer_gift(display_name, action.message, viewer_id, action.gift_id, action.amount_intent, message_priority)
		"follow":
			return AudienceEventResult.ranked_viewer_follow(display_name, action.message, viewer_id, message_priority)
		_:
			return null
