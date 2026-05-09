class_name GiftEffect
extends TextureRect

## 礼物特效组件。
## 自包含弹出→放大→停留→渐隐动画，结束后自动 queue_free()。
##
## 动画时序：
##   0.0s ~ 1.0s — 从底部弹入 + 缩放到目标倍率
##   1.0s ~ 2.5s — 停留展示
##   2.5s ~ 3.0s — 渐隐消失
##
## 缩放规则：price >= 1000 → 3x、price >= 200 → 2x、其余 → 1.5x
##
## 用法：preload 场景 → instantiate → add_child → setup(icon_path, price, container_size)
##
## 删除条件：当礼物特效系统改为粒子/Shader 方案时。

## 特效播放完毕时发射，在 queue_free() 之前。
## 删除条件：当外部不再需要监听特效完成事件时。
signal completed

var _tween: Tween = null


## 初始化并播放礼物特效。
## [param gift_icon_path] 礼物图标资源路径
## [param gift_price] 礼物价格（决定缩放倍率）
## [param container_size] 容器尺寸，用于计算动画起止位置
## 删除条件：当特效组件改为对象池复用模式时。
func setup(gift_icon_path: String, gift_price: int, container_size: Vector2) -> void:
	_load_texture(gift_icon_path)
	_animate(gift_price, container_size)


## 加载礼物图标，文件不存在时回退到默认图标。
## [param path] 图标资源路径
## 删除条件：当图标资源改为预加载缓存时。
func _load_texture(path: String) -> void:
	if ResourceLoader.exists(path):
		texture = load(path)
	else:
		texture = load("res://icon.svg")


## 播放弹出+缩放动画，完成后链式调用渐隐。
## [param price] 礼物价格
## [param container_size] 容器尺寸
## 删除条件：当动画方案改为 AnimationPlayer 驱动时。
func _animate(price: int, container_size: Vector2) -> void:
	var target_scale := _get_target_scale(price)
	var half_icon := 32.0 * target_scale

	# 起始位置：容器底部水平居中
	position = Vector2(container_size.x * 0.5 - 32.0, container_size.y)

	_tween = create_tween().set_parallel(true)
	# Y 轴弹入动画（带回弹缓动）
	var tween_prop := _tween.tween_property(self, "position:y", container_size.y * 0.5 - half_icon, 1.0)
	tween_prop.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# 缩放动画
	_tween.tween_property(self, "scale", Vector2(target_scale, target_scale), 0.5)
	# 弹入完成后开始渐隐
	_tween.chain().tween_callback(_start_fade)


## 停留 1.5s 后渐隐并自毁。
## 删除条件：当动画方案改为 AnimationPlayer 驱动时。
func _start_fade() -> void:
	await get_tree().create_timer(1.5).timeout
	var fade := create_tween()
	fade.tween_property(self, "modulate:a", 0.0, 0.5)
	fade.finished.connect(func() -> void:
		completed.emit()
		queue_free()
	)


## 根据价格返回缩放倍率。
## [param price] 礼物价格
## [return] 缩放倍率
## 删除条件：当缩放规则改为配置文件驱动时。
func _get_target_scale(price: int) -> float:
	if price >= 1000:
		return 3.0
	if price >= 200:
		return 2.0
	return 1.5


## 节点销毁时终止动画，防止悬空回调。
## [param what] 通知类型常量。
## 删除条件：当 Godot 版本升级后 Tween 自动随节点销毁时。
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _tween != null:
		_tween.kill()
