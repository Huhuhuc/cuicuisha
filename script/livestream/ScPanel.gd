class_name ScPanel
extends PanelContainer

## 醒目留言 (SC) 面板组件。
## 显示 SC 发送者、金额和留言内容，按金额阈值自动选择背景色。
##
## 配色规则：>=1000 红、>=500 橙、>=100 黄、<100 蓝
##
## 用法：preload 场景 → instantiate → add_child → setup(user, text, amount)
##
## 删除条件：当 SC 面板改为主题化 UI 框架时。

@onready var _name_label: Label = %NameLabel
@onready var _content_label: Label = %ContentLabel


## 初始化 SC 面板内容并应用样式。
## [param user] 发送者名称
## [param text] 留言内容
## [param amount] SC 金额（决定面板配色）
## 删除条件：当 SC 面板改为对象池复用模式时。
func setup(user: String, text: String, amount: int) -> void:
	_name_label.text = "￥%d | %s" % [amount, user]
	_content_label.text = text
	_apply_style(amount)


## 根据 SC 金额创建并应用 StyleBoxFlat 样式。
## [param amount] SC 金额
## 删除条件：当样式改为 Theme 资源方案时。
func _apply_style(amount: int) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = _get_bg_color(amount)
	style.set_corner_radius_all(5)
	style.border_width_left = 4
	style.border_color = Color(1, 1, 1, 0.3)
	add_theme_stylebox_override("panel", style)


## 返回金额对应的背景色。
## [param amount] SC 金额
## [return] 背景颜色
## 删除条件：当配色规则改为配置文件驱动时。
func _get_bg_color(amount: int) -> Color:
	if amount >= 1000:
		return Color(0.8, 0.2, 0.2, 0.9)
	if amount >= 500:
		return Color(0.9, 0.5, 0.1, 0.9)
	if amount >= 100:
		return Color(0.8, 0.7, 0.1, 0.9)
	return Color(0.1, 0.5, 0.8, 0.9)
