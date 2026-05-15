## 礼物目录资源，管理直播间可用的所有礼物类型。
## 由 LiveStream 在运行时加载，用于礼物查找和目录序列化。
## 删除条件：当礼物系统被移除或合并到统一物品系统时。
class_name GiftCatalogResource
extends Resource

## 礼物类型列表，每个元素为一个 GiftTypeResource。
## 增删方式：在 Inspector 中直接编辑数组元素，或创建新的 GiftTypeResource [code].tres[/code] 文件后拖入。
## 查找方式：通过 [method get_gift] 按 [code]gift_id[/code] 查找，或通过 [method to_dictionary] 获取全量字典。
@export var gifts: Array[GiftTypeResource] = []


## 将礼物列表转换为以 gift_id 为键的字典，跳过无效条目。
## 返回 Dictionary，键为 gift_id，值为对应的 GiftTypeResource。
## 删除条件：当礼物查找不再使用字典索引或礼物目录资源移除时。
func to_dictionary() -> Dictionary:
	var result: Dictionary = {}
	for gift: GiftTypeResource in gifts:
		if gift == null or gift.gift_id.strip_edges().is_empty():
			continue
		result[gift.gift_id] = gift
	return result


## 获取所有有效礼物的 ID 列表。
## 返回 Array[String]，包含所有有效礼物的 gift_id。
## 删除条件：当礼物 ID 列表不再需要独立获取或礼物目录资源移除时。
func get_gift_ids() -> Array[String]:
	var ids: Array[String] = []
	for gift: GiftTypeResource in gifts:
		if gift != null and not gift.gift_id.strip_edges().is_empty():
			ids.append(gift.gift_id)
	return ids


## 根据礼物 ID 查找对应的 GiftTypeResource。
## [param gift_id] 礼物唯一标识。
## 返回匹配的 GiftTypeResource，未找到时返回 null。
## 删除条件：当礼物查找逻辑迁移到其他模块或礼物目录资源移除时。
func get_gift(gift_id: String) -> GiftTypeResource:
	for gift: GiftTypeResource in gifts:
		if gift != null and gift.gift_id == gift_id:
			return gift
	return null
