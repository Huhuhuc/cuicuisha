class_name LiveStream
extends Control

## 直播主场景控制器。
## 负责观众事件分发、UI 渲染编排和 VTuber 交互。
##
## 观众事件流：AudienceEventHub → _on_audience_event_received → 按类型分发渲染 + 入队 LLM
## LLM 请求流：_enqueue_llm → 优先级排序 → _try_send_next_llm_message → VTuber 回调解锁队列
##
## 删除条件：当直播场景架构拆分为独立子系统（弹幕、礼物、LLM 队列）时。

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
@onready var audience_events: AudienceEventHub = %观众事件
@onready var vtuber: Node = %虚拟主播

@export var gift_catalog: GiftCatalogResource

# 礼物类型配置，从 GiftCatalogResource 加载。
var gift_types: Dictionary = {}

var affection_points: int = 0
var _llm_busy: bool = false
# 按优先级降序排列的 LLM 请求队列，串行消费
var _message_queue: Array[Dictionary] = []


## 初始化场景：加载礼物配置、校验 VTuber 节点、连接 UI 信号。
## 删除条件：当初始化逻辑拆分为独立的生命周期管理器时。
func _ready() -> void:
	_load_gift_catalog()
	_init_vtuber()
	_connect_signals()
	_update_ui()


## 校验 VTuber 节点存在；表现完成和错误信号由场景连接。
## 删除条件：当 VTuber 信号绑定移至场景编辑器完成时。
func _init_vtuber() -> void:
	if vtuber == null:
		push_warning("LiveStream 缺少虚拟主播节点")
		return
	if not vtuber.presentation_completed.is_connected(_on_vtuber_presentation_completed):
		push_warning("LiveStream: presentation_completed 信号未连接")
	if not vtuber.response_error.is_connected(_on_vtuber_response_error):
		push_warning("LiveStream: response_error 信号未连接")


## 连接 UI 按钮的信号。
## 删除条件：当信号连接移至场景编辑器完成时。
func _connect_signals() -> void:
	send_button.pressed.connect(_on_send_button_pressed)
	gift_button.pressed.connect(_on_gift_button_pressed)
	line_edit.text_submitted.connect(_on_line_edit_text_submitted)


## 从 Resource 加载礼物类型定义。
## 删除条件：当礼物配置迁移到专用内容数据库时。
func _load_gift_catalog() -> void:
	gift_types.clear()
	if gift_catalog == null:
		push_warning("LiveStream 缺少礼物目录资源")
		return
	gift_types = gift_catalog.to_dictionary()


## 刷新顶部信息栏和好感度显示。
## 删除条件：当 UI 更新改为数据绑定自动刷新时。
func _update_ui() -> void:
	info_bar.text = "主播: 虚拟女孩 | 在线人数: 1234 | Token: 500 | 时长: 00:12:34"
	affection_bar.value = affection_points
	affection_label.text = "好感度: %d" % affection_points


## 观众事件分发入口。根据 metadata.type 分流到对应的渲染和入队逻辑。
## 只有 player 和显式 anchor_trigger 的观众事件会触发主播 LLM。
## [param user] 发送者名称。
## [param text] 事件文本。
## [param metadata] 事件元数据，至少包含 type 字段。
## 删除条件：当事件分发改为 EventBus 模式时。
func _on_audience_event_received(user: String, text: String, metadata: Dictionary) -> void:
	var event_type := str(metadata.get("type", "normal"))
	match event_type:
		"sc":
			_render_sc(user, text, int(metadata.get("amount", 0)))
			_render_chat_line(user, text, Color(1.0, 0.85, 0.25))
			_spawn_danmaku(text, Color(1.0, 0.85, 0.25))
			_add_affection(int(float(metadata.get("amount", 0)) / 10.0))
		"gift":
			_render_gift(user, str(metadata.get("gift_id", text)))
			if not text.strip_edges().is_empty():
				_render_chat_line(user, text, Color(1.0, 0.5, 0.9))
				_spawn_danmaku(text, Color(1.0, 0.5, 0.9))
		"follow":
			_render_chat_line(user, "关注了直播间", Color(0.55, 1.0, 0.75))
			_spawn_danmaku("%s 关注了直播间" % user, Color(0.55, 1.0, 0.75))
		"player":
			_render_chat_line(user, text, Color.CYAN)
			_spawn_danmaku(text, Color.CYAN)
			_enqueue_llm(user, text, int(metadata.get("priority", 30)))
			return  # player 消息直接入队，无需 anchor_trigger 判断
		"core_viewer":
			_render_chat_line(user, text, Color(0.65, 0.95, 1.0))
			_spawn_danmaku(text, Color(0.65, 0.95, 1.0))
		_:
			_render_chat_line(user, text, Color.WHITE)
			_spawn_danmaku(text, Color.WHITE)
	if bool(metadata.get("anchor_trigger", false)):
		_enqueue_llm(user, text, int(metadata.get("anchor_priority", metadata.get("priority", 10))))


## 渲染右侧弹幕列表中的一行消息，并自动滚动到底部。
## [param user] 用户名
## [param text] 消息内容
## [param color] 文字颜色（按事件类型区分）
## 删除条件：当弹幕列表改为虚拟化列表组件时。
func _render_chat_line(user: String, text: String, color: Color) -> void:
	var label := Label.new()
	label.text = "%s: %s" % [user, text]
	label.modulate = color
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	chat_list.add_child(label)
	await get_tree().process_frame
	chat_display.scroll_vertical = int(chat_display.get_v_scroll_bar().max_value)


## 生成飘屏弹幕，由 DanmakuLabel 组件自包含动画和销毁。
## [param text] 弹幕文本
## [param color] 文字颜色
## 删除条件：当飘屏弹幕由专用管理器统一调度时。
func _spawn_danmaku(text: String, color: Color) -> void:
	var label := DanmakuLabel.new()
	barrage_overlay.add_child(label)
	label.setup(text, color, barrage_overlay.size)


## 渲染 SC 面板，配色由 ScPanel 组件内部按金额决定。
## [param user] 发送者名称
## [param text] 留言内容
## [param amount] SC 金额
## 删除条件：当 SC 面板改为对象池复用模式时。
func _render_sc(user: String, text: String, amount: int) -> void:
	var panel: ScPanel = preload("res://scene/ScPanel.tscn").instantiate()
	sc_msg_area.add_child(panel)
	panel.setup(user, text, amount)


## 渲染礼物特效并更新好感度。
## 礼物动画由 GiftEffect 组件自包含管理，无需手动清理。
## [param user] 赠送者名称
## [param gift_id] 礼物 ID，对应 GiftCatalogResource 中的资源
## 删除条件：当礼物渲染由专用管理器统一调度时。
func _render_gift(user: String, gift_id: String) -> void:
	if not gift_types.has(gift_id):
		gift_id = "heart"
	if not gift_types.has(gift_id):
		push_warning("LiveStream: 兜底礼物 heart 不存在于 gift_catalog 中")
		return
	var gift: GiftTypeResource = gift_types[gift_id]
	_add_affection(gift.affection)
	_render_chat_line(user, "赠送了%s" % gift.display_name, Color(1.0, 0.5, 0.9))

	var effect: GiftEffect = preload("res://scene/GiftEffect.tscn").instantiate()
	barrage_overlay.add_child(effect)
	effect.setup(gift.icon_path, gift.price, barrage_overlay.size)


## 累加好感度，clamp 到 [0, 100]。
## [param points] 本次增减的好感度值
## 删除条件：当好感度系统独立为专用组件时。
func _add_affection(points: int) -> void:
	affection_points = clampi(affection_points + points, 0, 100)
	_update_ui()


## 将消息入队 LLM 请求队列，按优先级降序排列后尝试发送。
## 队列保证同时只有一个 LLM 请求在执行，避免弹幕并发覆盖活跃回复。
## [param user] 发送者名称
## [param text] 消息内容
## [param priority] 优先级（越大越优先）
## 删除条件：当 LLM 请求队列独立为专用组件时。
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


## 尝试发送队列中优先级最高的消息。
## 当 _llm_busy 为 true 时跳过，由 VTuber 回调解锁后再触发。
## 删除条件：当 LLM 请求队列独立为专用组件时。
func _try_send_next_llm_message() -> void:
	if _llm_busy or _message_queue.is_empty():
		return
	var item: Dictionary = _message_queue.pop_front()
	_llm_busy = true
	subtitle_area.text = "响应中...."
	var content := "%s: %s" % [str(item.user), str(item.text)]
	# 优先使用两阶段管线接口，回退到基础接口
	if vtuber.has_method("submit_chat_message"):
		vtuber.submit_chat_message(content, int(item.priority))
	else:
		vtuber.send_message(content, int(item.priority))


## VTuber 表现完成回调：解锁队列、显示字幕、处理下一条消息。
## [param full_text] VTuber 的完整回复文本
## 删除条件：当 VTuber 回调机制改为信号总线模式时。
func _on_vtuber_presentation_completed(full_text: String) -> void:
	_llm_busy = false
	_show_anchor_text(full_text)
	if audience_events != null:
		audience_events.notify_anchor_reply(full_text)
	_try_send_next_llm_message()


## VTuber 响应错误回调：解锁队列、显示错误信息。
## [param msg] 错误描述
## 删除条件：当错误处理改为全局 ErrorHandler 组件时。
func _on_vtuber_response_error(msg: String) -> void:
	_llm_busy = false
	subtitle_area.text = "响应异常: %s" % msg
	_try_send_next_llm_message()


## 字幕区淡入动画。
## [param text] 要显示的字幕文本
## 删除条件：当字幕显示由专用字幕组件管理时。
func _show_anchor_text(text: String) -> void:
	subtitle_area.text = text
	subtitle_area.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(subtitle_area, "modulate:a", 1.0, 0.3)


## 发送按钮回调。
## 删除条件：当 UI 交互由输入管理器统一处理时。
func _on_send_button_pressed() -> void:
	_submit_player_message(line_edit.text)


## 输入框回车回调。
## [param new_text] 输入框内容。
## 删除条件：当 UI 交互由输入管理器统一处理时。
func _on_line_edit_text_submitted(new_text: String) -> void:
	_submit_player_message(new_text)


## 以玩家身份（优先级 30）提交弹幕，清空输入框。
## [param raw_text] 原始输入文本
## 删除条件：当玩家输入由独立输入组件处理时。
func _submit_player_message(raw_text: String) -> void:
	var text := raw_text.strip_edges()
	if text.is_empty():
		return
	line_edit.clear()
	_on_audience_event_received("我", text, {"type": "player", "priority": 30})


## 送礼按钮回调：随机选择一种礼物类型触发。
## 删除条件：当礼物按钮由独立输入组件处理时。
func _on_gift_button_pressed() -> void:
	var keys := gift_types.keys()
	if keys.is_empty():
		push_warning("没有可用礼物资源")
		return
	var gift_id: String = keys.pick_random()
	_on_audience_event_received("我", "", {"type": "gift", "gift_id": gift_id})
