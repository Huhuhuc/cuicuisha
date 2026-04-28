## 虚拟主播类，挂载到 vtuber 场景下。
##
## 玩家需要培养的角色，具有情感模块和可升级的记忆系统。
## 目前只实现基础功能，后续计划将 Live2D 挂载到这下面。
@tool
extends "res://script/vtuber/BaseCharacterLLM.gd"

@export_file_path("*.cfg")
var config_path: String = "res://config/vtuber_config.cfg"


@export var label: Label



func _ready() -> void:
	# 确保在编辑器中不执行逻辑
	if Engine.is_editor_hint():
		return
	# 从配置文件加载相关配置文件
	var config: ConfigFile = ConfigFile.new()
	config.load(config_path)
	self.system_prompt = config.get_value("prompt", "default_system_prompt")
	super._ready()



func _on_line_edit_text_submitted(new_text: String) -> void:
	print("玩家输入: %s" % new_text)
	send_message(new_text)
	label.text = "响应中...."

	


func _on_chunk_received(delta: String) -> void:
	# 处理增量文本更新UI
	label.text += delta
