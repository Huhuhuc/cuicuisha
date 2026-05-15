@tool
class_name AudienceGroupCharacter
extends "res://script/vtuber/BaseCharacterLLM.gd"

## LLM 驱动的观众群体角色。
## 一个实例代表一类观众的群体意识，不代表单个用户。
## 删除条件：当观众群体机制被移除或合并到统一观众角色系统时。

## 观众群体 LLM 响应完成时发射，携带解析后的行动结果。
## [param result] 群体行动结果（弹幕消息、情绪等）。
signal audience_result_ready(result: AudienceEventResult)

@export var group_id: String = ""
@export var display_name: String = "观众群体"
@export_multiline var persona_prompt: String = ""
@export_multiline var preference_prompt: String = ""
@export var message_priority: int = 5


## 初始化群体角色：构建系统提示词并调用父类就绪逻辑。
## 编辑器模式下跳过运行时初始化。
## 删除条件：当 _ready 生命周期不再需要额外初始化时。
func _ready() -> void:
	if Engine.is_editor_hint():
		return
	system_prompt = _build_system_prompt()
	super._ready()


## 向群体角色提交一个观众事件，触发 LLM 生成群体反应。
## [param event] 观众事件（弹幕、礼物、SC 等）。
## [param priority] 请求优先级，-1 表示使用默认 message_priority。
## 删除条件：当群体事件提交接口被重构为统一事件总线时。
func submit_audience_event(event: AudienceEvent, priority: int = -1) -> void:
	var request_priority := message_priority if priority < 0 else priority
	send_message(JSON.stringify(event.to_llm_context()), request_priority)


## LLM 响应流式完成后回调，解析群体反应并发射结果信号。
## [param full_text] LLM 完整输出文本。
## [param finish_reason] 停止原因（stop / length / tool_calls 等）。
## [param usage] token 用量字典。
## 删除条件：当流式完成回调改为统一事件分发时。
func _on_complete(full_text: String, finish_reason: String, usage: Dictionary) -> void:
	super._on_complete(full_text, finish_reason, usage)
	var result := _parse_group_response(full_text)
	if result != null:
		audience_result_ready.emit(result)


## 拼接 persona_prompt 与 preference_prompt，附加 JSON 输出格式指令。
## 删除条件：当系统提示词构建逻辑迁移到外部资源或配置驱动时。
func _build_system_prompt() -> String:
	return "%s\n%s\n只输出 JSON，不要输出解释。字段：reaction_type,mood,activity,sample_messages,representative_question,reason。" % [
		persona_prompt,
		preference_prompt,
	]


## 将 LLM 原始输出解析为 AudienceEventResult。
## 期望 JSON 格式，至少包含 sample_messages 数组；取第一条作为群体代表消息。
## 自动剥离 markdown 代码块标记和多余空白。
## [param raw_text] LLM 原始输出文本。
## 删除条件：当群体响应解析逻辑迁移到独立的 Parser 类时。
func _parse_group_response(raw_text: String) -> AudienceEventResult:
	var json_text := _extract_json(raw_text)
	var parsed: Variant = JSON.parse_string(json_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("观众群体 LLM 输出不是 JSON: %s" % raw_text.left(200))
		return null
	var data: Dictionary = parsed
	var messages: Array = data.get("sample_messages", [])
	if messages.is_empty():
		return null
	var message := str(messages[0])
	if message.strip_edges().is_empty():
		return null
	return AudienceEventResult.normal_message(display_name, message, group_id)


## 从 LLM 输出中提取 JSON 字符串，剥离 markdown 代码块和前后多余文本。
## [param raw_text] LLM 原始输出。
## 返回清理后的 JSON 字符串。
## 删除条件：当 LLM 输出不再需要清理时。
func _extract_json(raw_text: String) -> String:
	var text := raw_text.strip_edges()
	var start := text.find("{")
	if start < 0:
		return text
	var depth := 0
	for i in range(start, text.length()):
		if text[i] == "{":
			depth += 1
		elif text[i] == "}":
			depth -= 1
			if depth == 0:
				return text.substr(start, i - start + 1)
	return text.substr(start)
