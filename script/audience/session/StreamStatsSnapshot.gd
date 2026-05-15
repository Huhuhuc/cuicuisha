class_name StreamStatsSnapshot
extends RefCounted

## 本场直播数值快照。
## 由 StreamSessionStats 生成，供 UI 或调试读取。

var stream_id: String = ""
var elapsed_seconds: float = 0.0
var online_viewers: int = 0
var heat: float = 0.0
var followers_gained: int = 0
var revenue: int = 0
var total_gifts: int = 0
var total_sc: int = 0
var average_satisfaction: float = 0.0
var average_activity: float = 0.0
