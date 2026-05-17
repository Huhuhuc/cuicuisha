class_name GenerateFanProfileTool
extends LLMTool

## 动态 FanProfile 生成工具。

const TOOL_NAME: String = "generate_fan_profile"
const STRICT_SCHEMA: bool = true

var _on_profile_ready: Callable = Callable()


func _init(on_profile_ready: Callable = Callable()) -> void:
	_on_profile_ready = on_profile_ready
	name = TOOL_NAME
	description = "生成一个新的粉丝档案候选，用于补足当前直播间缺少的具体粉丝代表。"
	strict = STRICT_SCHEMA
	parameters = {
		"type": "object",
		"additionalProperties": false,
		"properties": {
			"display_name": {"type": "string", "description": "粉丝昵称。"},
			"persona": {"type": "string", "description": "粉丝人格设定。"},
			"speech_style": {"type": "string", "description": "说话风格。"},
			"primary_group_id": {"type": "string", "description": "主要群体 ID。"},
			"group_affinities": {
				"type": "object",
				"additionalProperties": {"type": "number"},
				"description": "群体亲和度，数值会被限制到 0-1。"
			},
			"relationship_to_anchor": {"type": "string", "description": "与主播的关系。"},
			"reason": {"type": "string", "description": "生成原因。"},
		},
		"required": ["display_name", "persona", "speech_style", "primary_group_id", "group_affinities", "relationship_to_anchor", "reason"]
	}


func execute(args: Dictionary) -> String:
	var affinities: Dictionary = {}
	var raw_affinities: Dictionary = args.get("group_affinities", {})
	for key: Variant in raw_affinities.keys():
		affinities[str(key)] = clampf(float(raw_affinities[key]), 0.0, 1.0)
	var profile := {
		"display_name": str(args.get("display_name", "")).strip_edges(),
		"persona": str(args.get("persona", "")).strip_edges(),
		"speech_style": str(args.get("speech_style", "")).strip_edges(),
		"primary_group_id": str(args.get("primary_group_id", "")).strip_edges(),
		"group_affinities": affinities,
		"relationship_to_anchor": str(args.get("relationship_to_anchor", "")).strip_edges(),
		"reason": str(args.get("reason", "")).strip_edges(),
	}
	if profile.display_name.is_empty() or profile.persona.is_empty() or profile.primary_group_id.is_empty():
		return "错误：动态粉丝档案缺少 display_name、persona 或 primary_group_id"
	if _on_profile_ready.is_valid():
		_on_profile_ready.call(profile)
	return "粉丝档案已生成"
