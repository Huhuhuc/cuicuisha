extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/LLM/llm_request.gd",
	"res://script/LLM/llm_tool_call.gd",
	"res://script/vtuber/tools/SetExpressionTool.gd",
]


class FakeExpressionModel:
	extends RefCounted
	var started_expression: String = ""

	func start_expression(expression_id: String) -> void:
		started_expression = expression_id


class CallbackRecorder:
	extends RefCounted
	var expression_id: String = ""

	func record(id: String) -> void:
		expression_id = id


func test_missing_tool_generates_error_result() -> void:
	var req := LLMRequest.new()
	var tc := LLMToolCall.new()
	tc.id = "call_1"
	tc.function_name = "missing_tool"
	req._tool_calls.append(tc)

	req._execute_tool_calls()

	assert_eq(req._pending_messages.size(), 2)
	assert_string_contains(str(req._pending_messages[1].get("content", "")), "未找到工具")


func test_tool_call_round_limit_sets_error() -> void:
	var req := LLMRequest.new()
	var tc := LLMToolCall.new()
	tc.id = "call_1"
	tc.function_name = "missing_tool"
	req._tool_calls.append(tc)
	req._tool_call_rounds = req._max_tool_call_rounds

	req._check_tool_calls()

	assert_eq(req.state, LLMRequest.State.ERROR)
	assert_string_contains(req.get_error(), "工具调用超过最大重入次数")


func test_set_expression_notifies_expression_started() -> void:
	var model := FakeExpressionModel.new()
	var recorder := CallbackRecorder.new()
	var tool := SetExpressionTool.new(model, Callable(recorder, "record"))

	var result := tool.execute({"expression_id": "exp_07"})

	assert_eq(model.started_expression, "exp_07")
	assert_eq(recorder.expression_id, "exp_07")
	assert_string_contains(result, "exp_07")
