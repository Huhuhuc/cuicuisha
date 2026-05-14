extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/LLM/llm_connect.gd",
	"res://script/LLM/llm_request.gd",
]


func _make_provider() -> ProviderManager.ProviderConfig:
	var provider := ProviderManager.ProviderConfig.new()
	provider.name = "local"
	provider.base_url = "http://127.0.0.1:9"
	provider.api_key = "test"
	provider.default_model = "model"
	var model := ProviderManager.ModelConfig.new()
	model.name = "model"
	model.max_context = 1000
	provider.models["model"] = model
	return provider


func _make_connect(max_count: int) -> LLMConnect:
	var llm_connect := LLMConnect.new()
	llm_connect.max_concurrent = max_count
	llm_connect.providers.register_provider(_make_provider())
	llm_connect.providers.set_default_provider("local")
	return llm_connect


func test_request_init_does_not_start_http_connection() -> void:
	var llm_connect: LLMConnect = autofree(_make_connect(1))
	var req := LLMRequest.new()
	req._init_request(llm_connect, [LLMMessage.user("hello")], [], false, Callable(), Callable(), Callable(), 0, _make_provider(), "model")

	assert_eq(req.state, LLMRequest.State.IDLE)
	assert_null(req._http)


func test_pending_queue_does_not_start_request() -> void:
	var llm_connect: LLMConnect = autofree(_make_connect(0))
	var req := llm_connect.start_chat([LLMMessage.user("hello")], Callable(), Callable(), Callable())

	assert_eq(llm_connect.get_active_count(), 0)
	assert_eq(llm_connect.get_pending_count(), 1)
	assert_eq(req.state, LLMRequest.State.IDLE)
	assert_null(req._http)


func test_dequeue_starts_highest_priority_request() -> void:
	var llm_connect: LLMConnect = autofree(_make_connect(0))
	var low := llm_connect.start_chat([LLMMessage.user("low")], Callable(), Callable(), Callable(), 1)
	var high := llm_connect.start_chat([LLMMessage.user("high")], Callable(), Callable(), Callable(), 10)

	llm_connect.max_concurrent = 1
	llm_connect._dequeue_next()

	assert_eq(llm_connect.get_active_count(), 1)
	assert_eq(llm_connect.get_pending_count(), 1)
	assert_eq(llm_connect._active_requests[0], high)
	assert_eq(low.state, LLMRequest.State.IDLE)
	assert_ne(high.state, LLMRequest.State.IDLE)
