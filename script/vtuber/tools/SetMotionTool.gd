## 动作播放工具，通过 Function Calling 让 LLM 控制 Live2D 动作。
##
## 删除条件：当动作控制不再使用 Function Calling 时。
class_name SetMotionTool
extends LLMTool

var _model: GDCubismUserModel


## 初始化工具。
## [param model] Live2D 模型节点引用。
## 删除条件：当动作播放工具不再作为独立类存在时。
func _init(model: GDCubismUserModel) -> void:
	_model = model
	name = "set_motion"
	description = "播放角色动作"
	parameters = {
		"type": "object",
		"properties": {
			"group": {
				"type": "string",
				"description": "动作组名。Idle组='Idle'，默认组=''（空字符串）"
			},
			"no": {
				"type": "integer",
				"description": "动作编号。Idle组: 0。默认组: 0~2常规, 3~5特殊"
			},
			"priority": {
				"type": "integer",
				"description": "优先级：0=无, 1=空闲, 2=普通, 3=强制",
				"enum": [0, 1, 2, 3]
			}
		},
		"required": ["group", "no"]
	}


## 执行动作播放。
## [param args] LLM 传入的参数，需包含 group 和 no。
## 返回执行结果文本。
## 删除条件：当动作播放工具不再作为独立类存在时。
func execute(args: Dictionary) -> String:
	var group: String = args.get("group", "")
	var no: int = int(args.get("no", 0))
	var priority: int = int(args.get("priority", 2))
	_model.start_motion(group, no, priority)
	return "动作已播放: group='%s' no=%d priority=%d" % [group, no, priority]
