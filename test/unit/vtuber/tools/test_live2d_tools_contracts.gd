extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/vtuber/tools/SetExpressionTool.gd",
	"res://script/vtuber/tools/SetMotionTool.gd",
	"res://script/vtuber/tools/SetParametersTool.gd",
]


func test_set_expression_rejects_missing_expression_id() -> void:
	var tool := SetExpressionTool.new(null)

	var result := tool.execute({})

	assert_string_contains(result, "缺少 expression_id")


func test_set_expression_rejects_model_without_expression_api() -> void:
	var tool := SetExpressionTool.new(RefCounted.new())

	var result := tool.execute({"expression_id": "exp_01"})

	assert_string_contains(result, "不支持 start_expression")


func test_set_motion_tool_declares_required_schema() -> void:
	var tool := SetMotionTool.new(null)

	assert_eq(tool.name, "set_motion")
	assert_has(tool.parameters.required, "group")
	assert_has(tool.parameters.required, "no")
	assert_eq(tool.parameters.properties.priority.enum, [0, 1, 2, 3])


func test_set_parameters_empty_payload_is_noop() -> void:
	var tool := SetParametersTool.new(null)

	var result := tool.execute({"params": []})

	assert_string_contains(result, "params 数组为空")
