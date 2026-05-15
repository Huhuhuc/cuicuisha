## 排名观众档案资源，定义单个观众的人设、关系和消费钱包参数。
## 由 AudienceDirector 在运行时加载，驱动排名观众的弹幕生成和消费行为模拟。
## 删除条件：当排名观众系统被移除或合并到统一 Agent 架构时。
class_name RankedViewerProfileResource
extends Resource

## 观众唯一标识。
@export var viewer_id: String = ""
## 观众在 UI 上显示的名称。
@export var display_name: String = ""
## 观众人设描述，用于 LLM 上下文生成。
@export_multiline var persona_prompt: String = ""
## 观众说话风格描述，影响弹幕语气。
@export_multiline var speech_style: String = ""
## 观众与主播的关系描述，用于 LLM 上下文生成。
@export_multiline var relationship_to_anchor: String = ""
## 观众记忆摘要，由系统动态维护。
@export_multiline var memory_summary: String = ""
## 观众消息在队列中的优先级，范围 0-100，越高越优先。
## AnchorRuntime 按降序处理，榜上观众默认 [code]15[/code]，高于群体 [code]5[/code] 但低于玩家 [code]30[/code]。
@export_range(0, 100, 1) var message_priority: int = 15
## 触发该观众所需的最低演出等级，范围 1-5。
## 对应 config/model_setting.cfg 中模型的 performance_level，默认 [code]4[/code]（需要较高性能模型），由 AudienceModelSelector 选最低满足模型。
@export_range(1, 5, 1) var min_performance_level: int = 4

@export_group("Wallet")
## 收入等级标签，如 "low" / "normal" / "high"。
## 有效值 [code]"low" / "normal" / "high" / "comfortable"[/code]，用于生成 LLM 语义标签。
@export var income_level: String = "normal"
## 单次可用消费预算（虚拟币），范围 >= 0。
## 可用预算 = min(disposable_budget, session_budget - 已消费, monthly_spend_limit - 月消费)。
@export var disposable_budget: int = 300
## 单场直播消费预算（虚拟币），范围 >= 0。
## 单场直播累计消费上限，消费压力 = 已消费 / session_budget。
@export var session_budget: int = 300
## 月度消费上限（虚拟币），范围 >= 0。
## 跨场次累计月度消费上限。
@export var monthly_spend_limit: int = 1000
## 基础打赏单位（虚拟币），范围 >= 0。
## 预算紧张判定阈值为 [code]base_tip_unit × 2[/code]，预算充裕阈值为 [code]session_budget × 0.5[/code]。
@export var base_tip_unit: int = 10
## 偏好礼物 ID 列表，影响礼物选择概率。
@export var preferred_gift_ids: Array[String] = ["heart", "star"]
## 单次 Super Chat 最大金额（虚拟币），范围 >= 0。
@export var max_single_sc: int = 200
## 风险承受度，范围 0.0-1.0，越高越倾向于高消费。
## 参与消费评分公式中的情绪推力计算。
@export_range(0.0, 1.0, 0.01) var risk_tolerance: float = 0.5
## 冲动消费倾向，范围 0.0-1.0，越高越容易冲动打赏。
## 消费评分公式中 impulse 直接乘以 [code]0.20[/code] 加入情绪推力。
@export_range(0.0, 1.0, 0.01) var impulse: float = 0.4
## 价值敏感度，范围 0.0-1.0，越高越在意性价比。
## 事件承受力 = event_intensity × [code](1.0 - value_sensitivity)[/code]，越敏感越不容易因事件冲动消费。
@export_range(0.0, 1.0, 0.01) var value_sensitivity: float = 0.4
## 感知控制力，范围 0.0-1.0，越高越理性消费。
## 控制惩罚 = [code](1.0 - perceived_control) × 0.25[/code]，控制力越强消费抑制越大；[code]< 0.2[/code] 时直接阻断消费。
@export_range(0.0, 1.0, 0.01) var perceived_control: float = 0.8
## 可见性奖励权重，范围 0.0-1.0，越高越重视被主播关注。
## 与 [member status_display_need] 相乘后乘以 [code]0.15[/code] 加入情绪推力。
@export_range(0.0, 1.0, 0.01) var visibility_reward: float = 0.5
## 身份展示需求，范围 0.0-1.0，越高越希望通过打赏彰显身份。
## 与 [member visibility_reward] 相乘后乘以 [code]0.15[/code] 加入情绪推力。
@export_range(0.0, 1.0, 0.01) var status_display_need: float = 0.4
## 支持动机强度，范围 0.0-1.0，越高越出于支持主播而打赏。
## 消费评分公式中直接乘以 [code]0.15[/code] 加入情绪推力。
@export_range(0.0, 1.0, 0.01) var support_motivation: float = 0.5
## 消费疲劳度，范围 0.0-1.0，越高越倾向于暂停消费。
## 累积公式 [code]fatigue += amount / session_budget[/code]。
## 分档——[code]>= 0.9[/code] 阻断消费、[code]>= 0.7[/code] 疲劳、[code]<= 0.25[/code] 精力充沛；在评分公式中乘以 [code]0.40[/code] 作为情绪推力减项。
@export_range(0.0, 1.0, 0.01) var fatigue: float = 0.0
## 消费后冷却时间（秒），期间不会再次触发消费。
## 冷却公式 [code]cooldown_until = 当前时间 + cooldown_after_spending[/code]。
@export var cooldown_after_spending: float = 10.0
## 触发消费决策的阈值分数，范围 0.0-1.0。
## 消费评分需超过此阈值才触发消费，默认 [constant RankedViewerWallet.DEFAULT_TRIGGER_THRESHOLD] [code]0.45[/code]。
@export_range(0.0, 1.0, 0.01) var trigger_threshold: float = RankedViewerWallet.DEFAULT_TRIGGER_THRESHOLD


## 根据档案中的钱包参数创建 RankedViewerWallet 运行时实例。
## 返回初始化后的钱包对象，字段值从本资源复制。
## 删除条件：当钱包创建逻辑迁移到 RankedViewerWallet 自身工厂方法或排名观众系统移除时。
func create_wallet() -> RankedViewerWallet:
	var wallet := RankedViewerWallet.new()
	wallet.income_level = income_level
	wallet.disposable_budget = disposable_budget
	wallet.session_budget = session_budget
	wallet.monthly_spend_limit = monthly_spend_limit
	wallet.base_tip_unit = base_tip_unit
	wallet.preferred_gift_ids = preferred_gift_ids.duplicate()
	wallet.max_single_sc = max_single_sc
	wallet.risk_tolerance = risk_tolerance
	wallet.impulse = impulse
	wallet.value_sensitivity = value_sensitivity
	wallet.perceived_control = perceived_control
	wallet.visibility_reward = visibility_reward
	wallet.status_display_need = status_display_need
	wallet.support_motivation = support_motivation
	wallet.fatigue = fatigue
	wallet.cooldown_after_spending = cooldown_after_spending
	wallet.trigger_threshold = trigger_threshold
	return wallet
