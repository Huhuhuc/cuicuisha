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


func test_tool_strict_flag_is_serialized() -> void:
	var tool := LLMTool.new()
	tool.name = "submit_test"
	tool.description = "测试工具"
	tool.strict = true
	tool.parameters = {"type": "object", "properties": {}, "required": []}

	var serialized := tool.to_dict()

	assert_true(serialized.function.strict)


func test_request_body_supports_json_object_response_format() -> void:
	var req := LLMRequest.new()
	req._model = "test-model"
	req._pending_messages = [{"role": "user", "content": "return json"}]
	req._response_format_mode = "json_object"

	var body := req._build_request_body()

	assert_eq(body.response_format, {"type": "json_object"})


func test_request_body_supports_json_schema_response_format_when_schema_present() -> void:
	var req := LLMRequest.new()
	req._model = "test-model"
	req._pending_messages = [{"role": "user", "content": "return json"}]
	req._response_format_mode = "json_schema"
	req._json_schema = {
		"name": "test_schema",
		"schema": {
			"type": "object",
			"properties": {"value": {"type": "string"}},
			"required": ["value"],
		}
	}

	var body := req._build_request_body()

	assert_eq(body.response_format.type, "json_schema")
	assert_eq(body.response_format.json_schema.name, "test_schema")


func test_request_body_omits_response_format_by_default() -> void:
	var req := LLMRequest.new()
	req._model = "test-model"
	req._pending_messages = [{"role": "user", "content": "hello"}]

	var body := req._build_request_body()

	assert_false(body.has("response_format"))


func test_tool_choice_override_supports_required_and_named_function() -> void:
	var req := LLMRequest.new()
	req._tool_choice_override = "required"
	assert_eq(req._build_tool_choice(), "required")

	req._tool_choice_override = "submit_ranked_viewer_action"
	var choice: Dictionary = req._build_tool_choice()
	assert_eq(choice.type, "function")
	assert_eq(choice.function.name, "submit_ranked_viewer_action")


func test_complete_after_tool_calls_finishes_without_reentry() -> void:
	var req := LLMRequest.new()
	var tool := SetExpressionTool.new(FakeExpressionModel.new())
	var tc := LLMToolCall.new()
	tc.id = "call_1"
	tc.function_name = "set_expression"
	tc.function_arguments = {"expression_id": "exp_07"}
	req._pending_tools = [tool]
	req._tool_calls.append(tc)
	req._complete_after_tool_calls = true

	req._execute_tool_calls()

	assert_eq(req.state, LLMRequest.State.COMPLETED)
	assert_eq(req._pending_messages.size(), 2)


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
