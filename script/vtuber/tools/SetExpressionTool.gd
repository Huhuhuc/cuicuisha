## 表情切换工具，通过 Function Calling 让 LLM 控制 Live2D 表情。
##
## 删除条件：当表情控制不再使用 Function Calling 时。
class_name SetExpressionTool
extends LLMTool

var _model: Object
var _on_started: Callable = Callable()


## 初始化工具。
## [param model] Live2D 模型节点引用。
## 删除条件：当表情切换工具不再作为独立类存在时。
func _init(model: Object, on_started: Callable = Callable()) -> void:
	_model = model
	_on_started = on_started
	name = "set_expression"
	description = "设置角色表情"
	parameters = {
		"type": "object",
		"properties": {
			"expression_id": {
				"type": "string",
				"enum": ["exp_01", "exp_02", "exp_03", "exp_04", "exp_05", "exp_06", "exp_07", "exp_08"],
				"description": "表情ID"
			}
		},
		"required": ["expression_id"]
	}


## 执行表情切换。
## [param args] LLM 传入的参数，需包含 expression_id。
## 返回执行结果文本。
## 删除条件：当表情切换工具不再作为独立类存在时。
func execute(args: Dictionary) -> String:
	var id: String = args.get("expression_id", "")
	if id == "":
		return "错误：缺少 expression_id 参数"
	if _model == null or not _model.has_method("start_expression"):
		return "错误：Live2D 模型不支持 start_expression"
	_model.start_expression(id)
	if _on_started.is_valid():
		_on_started.call(id)
	return "表情已切换为: %s" % id
