@tool
class_name DynamicFanGenerationCharacter
extends BaseAICharacter

## 使用 LLM 生成动态 FanProfile 候选的临时角色。

signal fan_profile_generated(profile_data: Dictionary)

var _pending_profile: Dictionary = {}


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	system_prompt = "你负责为直播间生成一个具体粉丝档案。必须调用 generate_fan_profile 工具，不要输出普通文本。"
	register_tool(GenerateFanProfileTool.new(Callable(self, "_on_profile_ready")))
	super._ready()


func generate(context: Dictionary, priority: int = 1) -> void:
	_pending_profile = {}
	send_message(JSON.stringify(context), priority, false, true)


func _on_profile_ready(profile: Dictionary) -> void:
	_pending_profile = profile


func _on_complete(full_text: String, finish_reason: String, usage: Dictionary) -> void:
	super._on_complete(full_text, finish_reason, usage)
	if not _pending_profile.is_empty():
		fan_profile_generated.emit(_pending_profile)
	else:
		fan_profile_generated.emit({})
	_pending_profile = {}


func _on_error(msg: String) -> void:
	super._on_error(msg)
	fan_profile_generated.emit({})
