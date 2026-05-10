## 参数微调工具，通过 Function Calling 让 LLM 在表情之上叠加精细参数控制。
##
## 删除条件：当参数微调不再使用 Function Calling 时。
class_name SetParametersTool
extends LLMTool

var _model: GDCubismUserModel


## 初始化工具。
## [param model] Live2D 模型节点引用。
## 删除条件：当参数微调工具不再作为独立类存在时。
func _init(model: GDCubismUserModel) -> void:
	_model = model
	name = "set_parameters"
	description = "微调角色的面部和身体参数，在当前表情基础上叠加"
	parameters = {
		"type": "object",
		"properties": {
			"params": {
				"type": "array",
				"description": "要调整的参数列表",
				"items": {
					"type": "object",
					"properties": {
						"id": {
							"type": "string",
							"description": "参数ID",
							"enum": [
								"ParamAngleX", "ParamAngleY", "ParamAngleZ",
								"ParamCheek",
								"ParamEyeLOpen", "ParamEyeROpen",
								"ParamEyeLSmile", "ParamEyeRSmile",
								"ParamEyeBallX", "ParamEyeBallY",
								"ParamBrowLY", "ParamBrowRY",
								"ParamBrowLAngle", "ParamBrowRAngle",
								"ParamMouthUp", "ParamMouthDown",
								"ParamMouthAngry",
								"ParamBodyAngleX"
							]
						},
						"value": {
							"type": "number",
							"description": "参数值（需在参数值域内）"
						}
					},
					"required": ["id", "value"]
				}
			}
		},
		"required": ["params"]
	}


## 执行参数微调。
## [param args] LLM 传入的参数，需包含 params 数组。
## 对每个参数启用 hold 并 clamp 到合法值域。
## 返回执行结果文本。
## 删除条件：当参数微调工具不再作为独立类存在时。
func execute(args: Dictionary) -> String:
	var params: Array = args.get("params", [])
	if params.is_empty():
		return "警告：params 数组为空，未做任何调整"
	var all_params: Array = _model.get_parameters()
	var applied_count: int = 0
	for p: Dictionary in params:
		var target_id: String = str(p.get("id", ""))
		var target_value: float = float(p.get("value", 0.0))
		for param in all_params:
			if param.id == target_id:
				param.hold = true
				param.value = clampf(target_value, param.minimum_value, param.maximum_value)
				applied_count += 1
				break
	return "已设置 %d/%d 个参数" % [applied_count, params.size()]
