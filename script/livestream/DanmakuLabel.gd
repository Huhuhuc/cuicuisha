class_name DanmakuLabel
extends Label

## 飘屏弹幕标签。
## 从右向左飞越屏幕，动画结束后自动 queue_free()。
## 飞行时长随机 8~12 秒，Y 轴位置随机分布。
##
## 用法：DanmakuLabel.new() → add_child → setup(text, color, container_size)
##
## 删除条件：当飘屏弹幕改为对象池复用模式时。

var _tween: Tween = null


## 初始化并播放飞屏动画。
## [param danmaku_text] 弹幕文本
## [param color] 文字颜色
## [param container_size] 容器尺寸，用于计算起止位置
## 删除条件：当飘屏弹幕改为对象池复用模式，setup 改为 reset 时。
func setup(danmaku_text: String, color: Color, container_size: Vector2) -> void:
	text = danmaku_text
	modulate = color
	add_theme_constant_override("outline_size", 2)

	# 随机 Y 轴位置，避免弹幕重叠
	var container_height := maxf(80.0, container_size.y)
	var random_y := randf_range(20.0, container_height - 40.0)
	position = Vector2(container_size.x, random_y)

	# 延迟一帧以获取正确的 label 宽度，确保飞出屏幕的终止位置准确
	await get_tree().process_frame
	var duration := randf_range(8.0, 12.0)
	_tween = create_tween()
	_tween.tween_property(self, "position:x", -size.x - 500.0, duration)
	_tween.finished.connect(func() -> void: queue_free())


## 节点销毁时终止动画，防止悬空回调。
## [param what] 通知类型常量。
## 删除条件：当 Godot 版本升级后 Tween 自动随节点销毁时。
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _tween != null:
		_tween.kill()
