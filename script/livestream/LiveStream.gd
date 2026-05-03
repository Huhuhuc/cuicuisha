class_name LiveStream
extends Control

@onready var info_bar: Label = %主播信息栏
@onready var affection_bar: ProgressBar = %好感度条
@onready var affection_label: Label = %好感度标签
@onready var live_frame: Control = %直播画面
@onready var barrage_overlay: Control = %弹幕飘屏层
@onready var subtitle_area: Label = %字幕区
@onready var sc_msg_area: VBoxContainer = %醒目留言区
@onready var chat_display: ScrollContainer = %弹幕滚动区
@onready var chat_list: VBoxContainer = %弹幕列表
@onready var line_edit: LineEdit = %输入框
@onready var send_button: Button = %发送按钮
@onready var gift_button: Button = %送礼按钮
@onready var simulator: LocalSimulator = %本地模拟器
@onready var vtuber: Node = %虚拟主播

var gift_types := {
	"heart": {"name": "小爱心", "icon": "res://assets/livestream/heart.svg", "price": 10, "affection": 2},
	"star": {"name": "闪耀星星", "icon": "res://assets/livestream/star.svg", "price": 50, "affection": 10},
	"gift_box": {"name": "超级礼盒", "icon": "res://assets/livestream/gift.svg", "price": 200, "affection": 50},
	"rocket": {"name": "大火箭", "icon": "res://assets/livestream/rocket.svg", "price": 1000, "affection": 200}
}

var affection_points: int = 0
var _vtuber: Node = null
var _llm_busy: bool = false
var _message_queue: Array[Dictionary] = []


func _ready() -> void:
	randomize()
	_init_vtuber()
	_connect_signals()
	_update_ui()
	simulator.start()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and simulator != null:
		simulator.stop()


func _init_vtuber() -> void:
	_vtuber = vtuber
	if _vtuber.has_signal("presentation_completed"):
		_vtuber.presentation_completed.connect(_on_vtuber_presentation_completed)
	if _vtuber.has_signal("response_error"):
		_vtuber.response_error.connect(_on_vtuber_response_error)


func _connect_signals() -> void:
	send_button.pressed.connect(_on_send_button_pressed)
	gift_button.pressed.connect(_on_gift_button_pressed)
	line_edit.text_submitted.connect(_on_line_edit_text_submitted)
	simulator.barrage_received.connect(_on_barrage_received)


func _update_ui() -> void:
	info_bar.text = "主播: 虚拟女孩 | 在线人数: 1234 | Token: 500 | 时长: 00:12:34"
	affection_bar.value = affection_points
	affection_label.text = "好感度: %d" % affection_points


# 弹幕事件分发
func _on_barrage_received(user: String, text: String, metadata: Dictionary) -> void:
	var event_type := str(metadata.get("type", "normal"))
	match event_type:
		"sc":
			_render_sc(user, text, int(metadata.get("amount", 0)))
			_render_chat_line(user, text, Color(1.0, 0.85, 0.25))
			_spawn_danmaku(text, Color(1.0, 0.85, 0.25))
			_add_affection(int(metadata.get("amount", 0)) / 10)
			_enqueue_llm(user, text, int(metadata.get("priority", 20)))
		"gift":
			_render_gift(user, str(metadata.get("gift_id", text)))
		"player":
			_render_chat_line(user, text, Color.CYAN)
			_spawn_danmaku(text, Color.CYAN)
			_enqueue_llm(user, text, int(metadata.get("priority", 30)))
		_:
			_render_chat_line(user, text, Color.WHITE)
			_spawn_danmaku(text, Color.WHITE)
			_enqueue_llm(user, text, int(metadata.get("priority", 1)))


# 渲染弹幕列表条目
func _render_chat_line(user: String, text: String, color: Color) -> void:
	var label := Label.new()
	label.text = "%s: %s" % [user, text]
	label.modulate = color
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	chat_list.add_child(label)
	await get_tree().process_frame
	chat_display.scroll_vertical = chat_display.get_v_scroll_bar().max_value


# 飘屏弹幕动画
func _spawn_danmaku(text: String, color: Color) -> void:
	var label := Label.new()
	label.text = text
	label.modulate = color
	label.add_theme_constant_override("outline_size", 2)
	barrage_overlay.add_child(label)

	var container_height := maxf(80.0, barrage_overlay.size.y)
	var random_y := randf_range(20.0, container_height - 40.0)
	label.position = Vector2(barrage_overlay.size.x, random_y)

	var duration := randf_range(8.0, 12.0)
	var tween := create_tween()
	tween.tween_property(label, "position:x", -label.size.x - 500.0, duration)
	tween.finished.connect(func() -> void: label.queue_free())


# SC 面板渲染
func _render_sc(user: String, text: String, amount: int) -> void:
	var sc_panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	var bg_color := Color(0.1, 0.5, 0.8, 0.9)
	if amount >= 1000:
		bg_color = Color(0.8, 0.2, 0.2, 0.9)
	elif amount >= 500:
		bg_color = Color(0.9, 0.5, 0.1, 0.9)
	elif amount >= 100:
		bg_color = Color(0.8, 0.7, 0.1, 0.9)
	style.bg_color = bg_color
	style.set_corner_radius_all(5)
	style.border_width_left = 4
	style.border_color = Color(1, 1, 1, 0.3)
	sc_panel.add_theme_stylebox_override("panel", style)

	var v_box := VBoxContainer.new()
	var name_label := Label.new()
	name_label.text = "￥%d | %s" % [amount, user]
	name_label.add_theme_font_size_override("font_size", 14)
	name_label.modulate = Color(1, 1, 1, 0.8)
	var content_label := Label.new()
	content_label.text = text
	content_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content_label.add_theme_font_size_override("font_size", 16)

	v_box.add_child(name_label)
	v_box.add_child(content_label)
	sc_panel.add_child(v_box)
	sc_msg_area.add_child(sc_panel)


# 礼物特效渲染
func _render_gift(user: String, gift_id: String) -> void:
	if not gift_types.has(gift_id):
		gift_id = "heart"
	var gift: Dictionary = gift_types[gift_id]
	_add_affection(int(gift.affection))
	_render_chat_line(user, "赠送了%s" % str(gift.name), Color(1.0, 0.5, 0.9))

	var icon := TextureRect.new()
	if FileAccess.file_exists(str(gift.icon)):
		icon.texture = load(str(gift.icon))
	else:
		icon.texture = load("res://icon.svg")
	icon.custom_minimum_size = Vector2(64, 64)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	barrage_overlay.add_child(icon)

	icon.position = Vector2(barrage_overlay.size.x * 0.5 - 32.0, barrage_overlay.size.y)
	var target_scale := 1.5
	if int(gift.price) >= 1000:
		target_scale = 3.0
	elif int(gift.price) >= 200:
		target_scale = 2.0

	var tween := create_tween().set_parallel(true)
	tween.tween_property(icon, "position:y", barrage_overlay.size.y * 0.5 - 32.0 * target_scale, 1.0).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(icon, "scale", Vector2(target_scale, target_scale), 0.5)

	await get_tree().create_timer(1.5).timeout
	var fade := create_tween()
	fade.tween_property(icon, "modulate:a", 0.0, 0.5)
	fade.finished.connect(func() -> void: icon.queue_free())


# 好感度更新
func _add_affection(points: int) -> void:
	affection_points = clampi(affection_points + points, 0, 100)
	_update_ui()


# LLM 请求队列：串行化，避免弹幕取消活跃请求
func _enqueue_llm(user: String, text: String, priority: int) -> void:
	_message_queue.append({
		"user": user,
		"text": text,
		"priority": priority
	})
	_message_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.priority) > int(b.priority)
	)
	_try_send_next_llm_message()


func _try_send_next_llm_message() -> void:
	if _llm_busy or _message_queue.is_empty() or _vtuber == null:
		return
	var item: Dictionary = _message_queue.pop_front()
	_llm_busy = true
	subtitle_area.text = "响应中...."
	var content := "%s: %s" % [str(item.user), str(item.text)]
	if _vtuber.has_method("submit_chat_message"):
		_vtuber.submit_chat_message(content, int(item.priority))
	else:
		_vtuber.send_message(content, int(item.priority))


# VTuber 表现完成回调
func _on_vtuber_presentation_completed(full_text: String) -> void:
	_llm_busy = false
	_show_anchor_text(full_text)
	_try_send_next_llm_message()


# VTuber 响应错误回调
func _on_vtuber_response_error(msg: String) -> void:
	_llm_busy = false
	subtitle_area.text = "响应异常: %s" % msg
	_try_send_next_llm_message()


# 字幕显示动画
func _show_anchor_text(text: String) -> void:
	subtitle_area.text = text
	subtitle_area.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(subtitle_area, "modulate:a", 1.0, 0.3)


func _on_send_button_pressed() -> void:
	var text := line_edit.text.strip_edges()
	if text.is_empty():
		return
	line_edit.clear()
	_on_barrage_received("我", text, {"type": "player", "priority": 30})


func _on_line_edit_text_submitted(new_text: String) -> void:
	var text := new_text.strip_edges()
	if text.is_empty():
		return
	line_edit.clear()
	_on_barrage_received("我", text, {"type": "player", "priority": 30})


# 送礼按钮：礼物 ID 稳定一致
func _on_gift_button_pressed() -> void:
	var keys := gift_types.keys()
	var gift_id: String = keys.pick_random()
	_on_barrage_received("我", gift_id, {"type": "gift", "gift_id": gift_id})
