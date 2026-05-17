class_name SubmitFanProfileActionTool
extends LLMTool

## FanProfile 行动提交工具。

const TOOL_NAME: String = "submit_fan_profile_action"
const STRICT_SCHEMA: bool = true

var _on_action_ready: Callable = Callable()


func _init(on_action_ready: Callable = Callable()) -> void:
	_on_action_ready = on_action_ready
	name = TOOL_NAME
	description = "提交粉丝档案的一次行动意图。该意图不会直接决定最终金额或主播触发。"
	strict = STRICT_SCHEMA
	parameters = {
		"type": "object",
		"additionalProperties": false,
		"properties": {
			"action_type": {
				"type": "string",
				"enum": ["none", "message", "gift", "sc", "follow"],
				"description": "行动意图类型。"
			},
			"message": {
				"type": "string",
				"description": "展示给直播间的粉丝文本。"
			},
			"gift_id": {
				"type": "string",
				"description": "礼物 ID，仅 gift 行动需要。"
			},
			"amount_intent": {
				"type": "integer",
				"description": "消费意图金额，最终金额由 FanWallet 校准。"
			},
			"sc_speech_act": {
				"type": "string",
				"enum": ["", "expressive", "assertive", "directive", "commissive"],
				"description": "SC 话语行为，非 SC 可为空。"
			},
			"memory_update": {
				"type": "string",
				"description": "需要写入持久粉丝人格的记忆摘要更新。"
			},
			"status_change": {
				"type": "string",
				"enum": ["stay_active", "go_lurking", "leave_stream"],
				"description": "行动后的在线状态意图。"
			},
			"reason": {
				"type": "string",
				"description": "生成该行动的内部原因。"
			},
		},
		"required": ["action_type", "message", "gift_id", "amount_intent", "sc_speech_act", "memory_update", "status_change", "reason"]
	}


func execute(args: Dictionary) -> String:
	var action := FanAction.from_dictionary(args)
	if not action.valid:
		return "错误：%s" % action.error_message
	if _on_action_ready.is_valid():
		_on_action_ready.call(action)
	return "行动已提交"
