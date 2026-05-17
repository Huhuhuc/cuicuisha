class_name LiveStream
extends Control

## 直播主场景控制器。
## 负责直播 UI 渲染和玩家输入事件发布。
##
## 观众事件流：AudienceEventHub → _on_audience_event_received → 按类型分发渲染。
##
## 删除条件：当直播场景架构拆分为独立子系统（弹幕、礼物、LLM 队列）时。

@onready var info_bar: Label = %主播信息栏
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
@onready var anchor_runtime: AnchorRuntime = %主播运行时

@export var gift_catalog: GiftCatalogResource

# 礼物类型配置，从 GiftCatalogResource 加载。
var gift_types: Dictionary = {}


## 初始化场景：加载礼物配置、校验 VTuber 节点、连接 UI 信号。
## 删除条件：当初始化逻辑拆分为独立的生命周期管理器时。
func _ready() -> void:
	_load_gift_catalog()
	_connect_signals()
	_update_ui()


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


## 刷新顶部信息栏。
## 删除条件：当 UI 更新改为数据绑定自动刷新时。
func _update_ui() -> void:
	info_bar.text = "主播: 虚拟女孩 | 在线人数: %d | Token: 500 | 时长: 00:12:34" % _get_online_viewer_count()


## 获取当前观众调度器，用于读取直播间运行时状态。
func _get_audience_director() -> AudienceDirector:
	if audience_events == null:
		return null
	return audience_events.get_node_or_null("观众调度器") as AudienceDirector


## 获取当前在线人数；调度器尚未初始化时保持 0。
func _get_online_viewer_count() -> int:
	var director := _get_audience_director()
	if director == null or director.session_stats == null:
		return 0
	return director.session_stats.online_viewers


## 观众事件渲染入口。根据 metadata.type 分流到对应的 UI 呈现。
## [param user] 发送者名称。
## [param text] 事件文本。
## [param metadata] 事件元数据，至少包含 type 字段。
## 删除条件：当事件分发改为 EventBus 模式时。
func _on_audience_event_received(user: String, text: String, metadata: Dictionary) -> void:
	_update_ui()
	var event_type := str(metadata.get("type", "normal"))
	match event_type:
		"sc":
			_render_sc(user, text, int(metadata.get("amount", 0)))
			_render_chat_line(user, text, Color(1.0, 0.85, 0.25))
			_spawn_danmaku(text, Color(1.0, 0.85, 0.25))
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
		"fan_profile_intent":
			_render_fan_profile_intent(user, text, metadata)
		_:
			_render_chat_line(user, text, Color.WHITE)
			_spawn_danmaku(text, Color.WHITE)
	_log_audience_transcript(user, text, metadata)
	if not bool(metadata.get("atmosphere", false)) and anchor_runtime != null:
		anchor_runtime.buffer_audience_event(user, text, metadata)


## SIMPLE 日志模式下输出观众文字稿。
## [param user] 发言人名称。
## [param text] 原始事件文本。
## [param metadata] 事件元数据。
## 删除条件：当日志系统迁移到统一结构化 logger 时。
func _log_audience_transcript(user: String, text: String, metadata: Dictionary) -> void:
	if LLM.log_level < LLM.LogLevel.SIMPLE:
		return
	var line := _format_audience_transcript_line(user, text, metadata)
	if line != "":
		print(line)


## 将观众事件格式化为直播文字稿行。
## 返回格式为 [code]发言人: 内容[/code]，不添加额外日志前缀。
## [param user] 发言人名称。
## [param text] 原始事件文本。
## [param metadata] 事件元数据。
## 删除条件：当日志系统迁移到统一结构化 logger 时。
func _format_audience_transcript_line(user: String, text: String, metadata: Dictionary) -> String:
	var speaker := user.strip_edges()
	if speaker == "":
		speaker = "观众"
	var event_type := str(metadata.get("type", "normal"))
	var content := text.strip_edges()
	match event_type:
		"sc":
			var sc_amount := int(metadata.get("amount", 0))
			content = "[SC %d] %s" % [sc_amount, content] if sc_amount > 0 else "[SC] %s" % content
		"gift":
			var gift_id := str(metadata.get("gift_id", content)).strip_edges()
			if gift_id == "":
				gift_id = "礼物"
			var gift_amount := int(metadata.get("amount", metadata.get("count", 1)))
			content = "送出 %s x%d" % [gift_id, maxi(gift_amount, 1)]
		"follow":
			content = "关注了直播间"
		"fan_profile_intent":
			content = _format_fan_profile_transcript_content(content, metadata)
	if content == "":
		return ""
	return _format_transcript_lines(speaker, content)


## 为可能包含多行的内容补齐每行发言人前缀。
## [param speaker] 发言人名称。
## [param content] 发言内容。
## 删除条件：当日志系统迁移到统一结构化 logger 时。
func _format_transcript_lines(speaker: String, content: String) -> String:
	var result: Array[String] = []
	for raw_line: String in content.split("\n"):
		var line := raw_line.strip_edges()
		if line != "":
			result.append("%s: %s" % [speaker, line])
	return "\n".join(result)


## 根据 FanProfile action_type 生成文字稿内容。
func _format_fan_profile_transcript_content(content: String, metadata: Dictionary) -> String:
	match str(metadata.get("action_type", "message")):
		"sc":
			var sc_amount := int(metadata.get("amount", metadata.get("amount_intent", 0)))
			return "[SC %d] %s" % [sc_amount, content] if sc_amount > 0 else "[SC] %s" % content
		"gift":
			var gift_id := str(metadata.get("gift_id", content)).strip_edges()
			if gift_id == "":
				gift_id = "礼物"
			var gift_amount := int(metadata.get("amount", metadata.get("count", 1)))
			return "送出 %s x%d" % [gift_id, maxi(gift_amount, 1)]
		"follow":
			return "关注了直播间"
		_:
			return content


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
	var panel: ScPanel = preload("res://scene/prefab/ScPanel.tscn").instantiate()
	sc_msg_area.add_child(panel)
	panel.setup(user, text, amount)


## 渲染礼物特效。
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
	_render_chat_line(user, "赠送了%s" % gift.display_name, Color(1.0, 0.5, 0.9))

	var effect: GiftEffect = preload("res://scene/prefab/GiftEffect.tscn").instantiate()
	barrage_overlay.add_child(effect)
	effect.setup(gift.icon_path, gift.price, barrage_overlay.size)


## 渲染 FanProfile 统一 metadata，并按 action_type 复用普通消息、SC、礼物和关注展示路径。
func _render_fan_profile_intent(user: String, text: String, metadata: Dictionary) -> void:
	var is_core_fan := bool(metadata.get("is_core_fan", false))
	var base_color := Color(0.9, 0.8, 1.0) if is_core_fan else Color(0.65, 0.95, 1.0)
	match str(metadata.get("action_type", "message")):
		"sc":
			_render_sc(user, text, int(metadata.get("amount", metadata.get("amount_intent", 0))))
			_render_chat_line(user, text, Color(1.0, 0.85, 0.25))
			_spawn_danmaku(text, Color(1.0, 0.85, 0.25))
		"gift":
			_render_gift(user, str(metadata.get("gift_id", text)))
			if not text.strip_edges().is_empty():
				_render_chat_line(user, text, Color(1.0, 0.5, 0.9))
				_spawn_danmaku(text, Color(1.0, 0.5, 0.9))
		"follow":
			_render_chat_line(user, "关注了直播间", Color(0.55, 1.0, 0.75))
			_spawn_danmaku("%s 关注了直播间" % user, Color(0.55, 1.0, 0.75))
		_:
			_render_chat_line(user, text, base_color)
			_spawn_danmaku(text, base_color)


## 主播字幕更新回调。
## [param text] 字幕文本
func _on_anchor_subtitle_changed(text: String) -> void:
	_show_anchor_text(text)


## 主播响应错误回调：显示错误信息。
## [param msg] 错误描述
func _on_anchor_subtitle_error(msg: String) -> void:
	subtitle_area.text = "响应异常: %s" % msg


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
	audience_events.publish_event("我", text, {"type": "player", "priority": 30})


## 送礼按钮回调：随机选择一种礼物类型触发。
## 删除条件：当礼物按钮由独立输入组件处理时。
func _on_gift_button_pressed() -> void:
	var keys := gift_types.keys()
	if keys.is_empty():
		push_warning("没有可用礼物资源")
		return
	var gift_id: String = keys.pick_random()
	audience_events.publish_event("我", "", {"type": "gift", "gift_id": gift_id})
