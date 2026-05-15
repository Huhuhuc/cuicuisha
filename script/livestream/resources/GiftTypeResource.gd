## 礼物类型资源，定义单个礼物的 ID、名称、图标和价格属性。
## 由 GiftCatalogResource 统一管理，供 LiveStream 和观众系统消费时引用。
## 删除条件：当礼物系统被移除或合并到统一物品系统时。
class_name GiftTypeResource
extends Resource

## 礼物唯一标识，用于目录索引和消费逻辑。
@export var gift_id: String = ""
## 礼物在 UI 上显示的名称。
@export var display_name: String = ""
## 礼物图标文件路径，支持 SVG / PNG / WebP 格式。
@export_file("*.svg", "*.png", "*.webp")
var icon_path: String = ""
## 礼物价格（虚拟币），范围 >= 0。
## 视觉缩放：[code]>= 1000[/code] 3x、[code]>= 200[/code] 2x、其余 1.5x。
@export var price: int = 0
## 礼物好感度加成，范围 >= 0，影响主播对观众的好感度。
## 直接累加至好感度总分，上限 [code]100[/code]。SC 好感度换算为 [code]amount / 10.0[/code]。
@export var affection: int = 0
