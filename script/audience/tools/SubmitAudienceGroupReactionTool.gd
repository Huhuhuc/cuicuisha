class_name SubmitAudienceGroupReactionTool
extends LLMTool

## 观众群体反应提交工具。
## 删除条件：当观众群体不再通过 Function Calling 输出结构化行动时。

const TOOL_NAME: String = "submit_audience_group_reaction"
const STRICT_SCHEMA: bool = true

var _display_name: String = ""
var _group_id: String = ""
var _on_result_ready: Callable = Callable()


func _init(display_name: String = "", group_id: String = "", on_result_ready: Callable = Callable()) -> void:
	_display_name = display_name
	_group_id = group_id
	_on_result_ready = on_result_ready
	name = TOOL_NAME
	description = "提交观众群体的一次直播间反应。必须用 sample_messages 给出 2-5 条代表弹幕。"
	strict = STRICT_SCHEMA
	parameters = {
		"type": "object",
		"additionalProperties": false,
		"properties": {
			"reaction_type": {
				"type": "string",
				"enum": ["silent", "chat", "follow", "gift", "mixed"],
				"description": "群体反应类型。"
			},
			"mood": {
				"type": "string",
				"enum": ["negative", "neutral", "positive", "excited"],
				"description": "群体情绪。"
			},
			"activity": {
				"type": "string",
				"enum": ["low", "normal", "high"],
				"description": "群体活跃度。"
			},
			"sample_messages": {
				"type": "array",
				"items": {"type": "string"},
				"description": "代表弹幕候选，2-5 条，单条应简短自然。"
			},
			"representative_question": {
				"type": "string",
				"description": "群体代表问题，没有则为空字符串。"
			},
			"reason": {
				"type": "string",
				"description": "生成该反应的内部原因。"
			},
				"speaker_name": {
					"type": "string",
					"description": "你作为观众的名字（2-4字网名）。首次调用时必须提供，后续可省略。"
				},
				"fan_activation": {
					"type": "object",
					"additionalProperties": true,
					"description": "建议唤醒或生成具体粉丝的意图，例如 intent、target_affinity、count、reason。"
				},
				"satisfaction_delta": {
					"type": "string",
					"enum": ["down", "flat", "up"],
					"description": "本次群体反应对满意度的影响方向。"
				},
				"topic_shift": {
					"type": "string",
					"description": "群体希望带动的话题变化，没有则为空字符串。"
				},
			},
			"required": ["reaction_type", "mood", "activity", "sample_messages", "representative_question", "reason"]
		}


func execute(args: Dictionary) -> String:
	var messages: Array = args.get("sample_messages", [])
	var cleaned_messages: Array[String] = []
	for item: Variant in messages:
		var message := str(item).strip_edges()
		if not message.is_empty():
			cleaned_messages.append(message)
	if cleaned_messages.size() < 2:
		return "错误：sample_messages 至少需要 2 条非空弹幕"
	if cleaned_messages.size() > 5:
		cleaned_messages.resize(5)
	var result := AudienceEventResult.normal_message(_display_name, cleaned_messages[0], _group_id)
	result.reason = str(args.get("reason", ""))
	result.metadata["sample_messages"] = cleaned_messages
	result.metadata["reaction_type"] = str(args.get("reaction_type", "chat"))
	result.metadata["mood"] = str(args.get("mood", "neutral"))
	result.metadata["activity"] = str(args.get("activity", "normal"))
	result.metadata["representative_question"] = str(args.get("representative_question", ""))
	var speaker_name := str(args.get("speaker_name", "")).strip_edges()
	if not speaker_name.is_empty():
		result.metadata["speaker_name"] = speaker_name
	result.metadata["fan_activation"] = args.get("fan_activation", {})
	result.metadata["satisfaction_delta"] = str(args.get("satisfaction_delta", "flat"))
	result.metadata["topic_shift"] = str(args.get("topic_shift", ""))
	if _on_result_ready.is_valid():
		_on_result_ready.call(result)
	return "观众群体反应已提交"
