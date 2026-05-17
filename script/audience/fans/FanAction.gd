class_name FanAction
extends RefCounted

## FanProfile LLM 输出解析后的行动意图。
## 该对象只表达意图，不决定最终金额、主播触发权限或在线状态最终变更。

var valid: bool = false
var error_message: String = ""
var action_type: String = "none"
var message: String = ""
var gift_id: String = ""
var amount_intent: int = 0
var sc_speech_act: String = ""
var memory_update: String = ""
var status_change: String = "stay_active"
var reason: String = ""


static func from_dictionary(data: Dictionary) -> FanAction:
	var action := FanAction.new()
	action.action_type = str(data.get("action_type", "none"))
	action.message = str(data.get("message", ""))
	action.gift_id = str(data.get("gift_id", ""))
	action.amount_intent = maxi(int(data.get("amount_intent", 0)), 0)
	action.sc_speech_act = str(data.get("sc_speech_act", ""))
	action.memory_update = str(data.get("memory_update", ""))
	action.status_change = str(data.get("status_change", "stay_active"))
	action.reason = str(data.get("reason", ""))
	action.valid = action.action_type in ["none", "message", "gift", "sc", "follow"]
	if not action.valid:
		action.error_message = "未知行动类型: %s" % action.action_type
		return action
	if action.status_change not in ["stay_active", "go_lurking", "leave_stream"]:
		action.valid = false
		action.error_message = "未知在线状态变更: %s" % action.status_change
		return action
	if action.action_type in ["message", "gift", "sc", "follow"] and action.message.strip_edges().is_empty():
		action.valid = false
		action.error_message = "行动消息不能为空"
		return action
	if action.action_type == "gift" and action.gift_id.strip_edges().is_empty():
		action.valid = false
		action.error_message = "礼物行动缺少 gift_id"
	return action


static func from_json_text(raw_text: String) -> FanAction:
	var json_text := _extract_json(raw_text)
	var json := JSON.new()
	var err := json.parse(json_text)
	if err != OK:
		var invalid := FanAction.new()
		invalid.error_message = "输出不是 JSON 对象"
		return invalid
	var parsed: Variant = json.data
	if typeof(parsed) != TYPE_DICTIONARY:
		var invalid := FanAction.new()
		invalid.error_message = "输出不是 JSON 对象"
		return invalid
	return from_dictionary(parsed)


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
