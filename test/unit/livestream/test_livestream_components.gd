extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/livestream/BarrageHub.gd",
	"res://script/livestream/BarrageSource.gd",
	"res://script/livestream/DanmakuLabel.gd",
	"res://script/livestream/GiftEffect.gd",
	"res://script/livestream/LocalSimulator.gd",
	"res://script/livestream/ScPanel.gd",
]

const ScPanelScene := preload("res://scene/ScPanel.tscn")


class FakeSource:
	extends BarrageSource

	var started := false
	var stopped := false
	var received_replies: Array[String] = []

	func start() -> void:
		started = true

	func stop() -> void:
		stopped = true

	func receive_anchor_reply(full_text: String) -> void:
		received_replies.append(full_text)

	func emit_barrage() -> void:
		barrage_received.emit("viewer", "hello", {"type": "normal", "priority": 1})


func test_barrage_source_exposes_lifecycle_and_signal() -> void:
	var source: BarrageSource = autofree(BarrageSource.new())

	assert_true(source.has_signal("barrage_received"))
	source.start()
	source.stop()
	assert_true(true, "base lifecycle methods are safe noops")


func test_barrage_hub_forwards_child_messages_and_lifecycle() -> void:
	var hub: BarrageHub = autofree(BarrageHub.new())
	var source := FakeSource.new()
	hub.add_child(source)
	add_child_autoqfree(hub)
	watch_signals(hub)

	source.emit_barrage()
	hub.start()
	hub.notify_anchor_reply("reply")
	hub.stop()

	assert_signal_emitted_with_parameters(hub, "barrage_received", ["viewer", "hello", {"type": "normal", "priority": 1}])
	assert_true(source.started)
	assert_true(source.stopped)
	assert_eq(source.received_replies, ["reply"])


func test_local_simulator_timer_start_stop_and_gift_pick() -> void:
	var simulator: LocalSimulator = autofree(LocalSimulator.new())
	add_child_autoqfree(simulator)
	await wait_seconds(0.01)

	simulator.min_interval = 0.5
	simulator.max_interval = 0.5
	simulator.start()
	assert_false(simulator._timer.is_stopped())
	assert_eq(simulator._timer.wait_time, 0.5)
	assert_has(simulator._gift_ids, simulator._pick_gift_id())

	simulator.stop()
	assert_true(simulator._timer.is_stopped())


func test_danmaku_label_setup_applies_text_color_and_start_position() -> void:
	var label: DanmakuLabel = autofree(DanmakuLabel.new())
	add_child_autoqfree(label)

	label.setup("hello", Color.CYAN, Vector2(640, 360))
	assert_eq(label.position.x, 640.0)
	await wait_seconds(0.05)

	assert_eq(label.text, "hello")
	assert_eq(label.modulate, Color.CYAN)
	assert_lt(label.position.x, 640.0)
	assert_between(label.position.y, 20.0, 320.0)


func test_gift_effect_scale_thresholds_and_fallback_texture() -> void:
	var effect: GiftEffect = autofree(GiftEffect.new())

	assert_eq(effect._get_target_scale(50), 1.5)
	assert_eq(effect._get_target_scale(200), 2.0)
	assert_eq(effect._get_target_scale(1000), 3.0)
	effect._load_texture("res://missing_gift_icon.svg")
	assert_not_null(effect.texture)


func test_sc_panel_setup_formats_labels_and_amount_color() -> void:
	var panel: ScPanel = ScPanelScene.instantiate()
	add_child_autoqfree(panel)
	await wait_seconds(0.01)

	panel.setup("Alice", "great stream", 500)

	assert_eq(panel._name_label.text, "￥500 | Alice")
	assert_eq(panel._content_label.text, "great stream")
	assert_eq(panel._get_bg_color(99), Color(0.1, 0.5, 0.8, 0.9))
	assert_eq(panel._get_bg_color(100), Color(0.8, 0.7, 0.1, 0.9))
	assert_eq(panel._get_bg_color(500), Color(0.9, 0.5, 0.1, 0.9))
	assert_eq(panel._get_bg_color(1000), Color(0.8, 0.2, 0.2, 0.9))
