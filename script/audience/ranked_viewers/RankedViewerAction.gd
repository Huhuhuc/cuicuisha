class_name RankedViewerAction
extends RefCounted

## 榜上观众 LLM 输出解析后的行动意图。
## 该对象只表达意图，不决定最终金额和主播触发权限。
## 删除条件：当榜上观众行动解析逻辑被合并到统一 Action 解析器时。

var valid: bool = false
var error_message: String = ""
var action_type: String = "none"
var message: String = ""
var gift_id: String = ""
var amount_intent: int = 0
var sc_speech_act: String = ""
var memory_update: String = ""
var reason: String = ""


## 从 LLM 原始输出文本解析为 RankedViewerAction 实例。
## 期望 JSON 对象格式，包含 action_type、message、gift_id 等字段。
## 自动剥离 markdown 代码块标记和多余空白。
## 解析失败时 valid 为 false，error_message 包含原因。
## [param raw_text] LLM 原始输出文本。
## 删除条件：当行动解析迁移到独立的 Parser 类时。
static func from_json_text(raw_text: String) -> RankedViewerAction:
	var action := RankedViewerAction.new()
	var json_text := _extract_json(raw_text)
	var json := JSON.new()
	var err := json.parse(json_text)
	if err != OK:
		action.error_message = "输出不是 JSON 对象"
		return action
	var parsed: Variant = json.data
	if typeof(parsed) != TYPE_DICTIONARY:
		action.error_message = "输出不是 JSON 对象"
		return action
	var data: Dictionary = parsed
	return from_dictionary(data)


## 从工具参数字典解析为 RankedViewerAction 实例。
## [param data] Function Calling 传入的参数字典。
## 返回校验完成的行动意图。
## 删除条件：当行动解析迁移到独立的 Parser 类时。
static func from_dictionary(data: Dictionary) -> RankedViewerAction:
	var action := RankedViewerAction.new()
	action.action_type = str(data.get("action_type", "none"))
	action.message = str(data.get("message", ""))
	action.gift_id = str(data.get("gift_id", ""))
	action.amount_intent = maxi(int(data.get("amount_intent", 0)), 0)
	action.sc_speech_act = str(data.get("sc_speech_act", ""))
	action.memory_update = str(data.get("memory_update", ""))
	action.reason = str(data.get("reason", ""))
	action.valid = action.action_type in ["none", "message", "gift", "sc", "follow"]
	if not action.valid:
		action.error_message = "未知行动类型: %s" % action.action_type
		return action
	if action.action_type in ["message", "gift", "sc", "follow"] and action.message.strip_edges().is_empty():
		action.valid = false
		action.error_message = "行动消息不能为空"
		return action
	if action.action_type == "gift" and action.gift_id.strip_edges().is_empty():
		action.valid = false
		action.error_message = "礼物行动缺少 gift_id"
	return action


## 从 LLM 输出中提取 JSON 字符串，剥离 markdown 代码块和前后多余文本。
## [param raw_text] LLM 原始输出。
## 返回清理后的 JSON 字符串。
## 删除条件：当 LLM 输出不再需要清理时。
static func _extract_json(raw_text: String) -> String:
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
