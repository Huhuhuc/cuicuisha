## 粉丝档案资源，定义单个粉丝的人设、关系、在线状态和消费钱包参数。
class_name FanProfileResource
extends Resource

enum Persistence { SESSION_ONLY, PERSISTENT }

const FAN_WALLET_SCRIPT := preload("res://script/audience/fans/FanWallet.gd")

@export_group("Identity")
## 粉丝唯一 ID。策划填写稳定的英文或拼音标识，例如 fan_001、momo_main。
## 运行时用它查找粉丝、记录主播回流和持久化记忆；同一资源目录内不要重复。
@export var fan_id: String = ""
## 粉丝在直播间 UI 中显示的昵称。用于弹幕发送者、SC 面板和主播上下文。
## 建议 2-8 个中文字符或短昵称，避免过长导致直播 UI 拥挤。
@export var display_name: String = ""
## 档案持久化策略。PERSISTENT 表示跨场次保留，适合预设老粉；SESSION_ONLY 表示本场临时粉丝。
## 动态生成粉丝默认应使用 SESSION_ONLY，只有互动深度足够时再升级为 PERSISTENT。
@export var profile_persistence: Persistence = Persistence.PERSISTENT
## 主要所属群体 ID。必须对应 AudienceGroupProfileResource.group_id，例如 girlfriend_fans、dialogue_fans。
## 影响该粉丝被哪个 Group 唤醒、进入哪个候选池，以及群体在线/活跃统计。
@export var primary_group_id: String = ""

@export_group("Persona")
## 粉丝人格设定。策划在这里描述性格、观看动机、常见情绪和互动习惯。
## 该字段会进入 FanProfile LLM 上下文，决定粉丝为什么发言、如何理解主播和直播间。
@export_multiline var persona_prompt: String = ""
## 粉丝说话风格。填写句长、语气、口头禅、标点习惯、是否会玩梗等。
## 只描述表达方式，不要写行动规则；行动类型由工具和钱包系统决定。
@export_multiline var speech_style: String = ""
## 粉丝与主播的关系描述。填写粉丝如何认识主播、亲近程度、支持理由和互动历史定位。
## 会影响准社会亲密感语境，但不直接等于数值亲密度；数值仍由 anchor_affinity 等字段控制。
@export_multiline var relationship_to_anchor: String = ""
## 粉丝记忆摘要。记录跨场次的重要互动，如被主播感谢、被点名、参与过某个梗。
## 初始预设粉丝可填写简短背景；运行时可追加更新，避免写成长篇履历。
@export_multiline var memory_summary: String = ""
## 群体亲和度映射，键是 group_id，值是 0.0-1.0 的贴合权重。
## 例如 {"girlfriend_fans": 0.8, "dialogue_fans": 0.5}；主群体通常最高，用于候选排序和上下文倾向。
@export var group_affinities: Dictionary = {}

@export_group("Online")
## 当前在线状态。offline 不在直播间；lurking 在线潜水；active 在线且可触发 FanProfile LLM。
## 静态资源通常填 offline，由直播生命周期逐步进场；测试或预览资源可填 active。
@export_enum("offline", "lurking", "active") var online_status: String = "offline"
## 本场进入直播间的模拟时间（秒）。由运行时维护，策划通常保留 0。
## 主要用于计算观看时长、退场概率和“刚进直播间”的上下文。
@export var entered_at: float = 0.0
## 本场累计观看时长（秒）。由运行时累计，策划通常保留 0。
## 影响退场、疲劳和老粉在当前直播中的参与强度。
@export var session_watch_duration: float = 0.0
## 最近一次活跃时间（秒）。由运行时在发言、送礼、SC、关注等行动后更新。
## 长时间未活跃的 active 粉丝可回落到 lurking，或在低满意度时退场。
@export var last_active_at: float = 0.0

@export_group("Relationship")
## 对主播的忠诚度，0.0-1.0。高值表示更稳定观看、更早进场、更不容易因短期冷场离开。
## CoreFan 评分会使用该值；预设老粉可高一些，新粉和路人应低一些。
@export_range(0.0, 1.0, 0.01) var anchor_loyalty: float = 0.3
## 对主播的亲密度，0.0-1.0。高值表示更容易使用亲近语气，也更在意主播回应。
## 被主播正面回应或长期互动后可提升；不要用它替代 relationship_to_anchor 的文本描述。
@export_range(0.0, 1.0, 0.01) var anchor_affinity: float = 0.2
## 弹幕影响力，0.0-1.0。高值表示该粉丝发言更容易带动复读、跟风或话题转向。
## 用于 CoreFan 评分和群体氛围放大，不表示消费能力。
@export_range(0.0, 1.0, 0.01) var chat_influence: float = 0.3
## 被认可需求，0.0-1.0。高值表示更期待主播点名、感谢或回应。
## 主播忽略时满意度下降更明显；被回应时关系提升也更明显。
@export_range(0.0, 1.0, 0.01) var recognition_need: float = 0.3
## 最近活跃度，0.0-1.0。表示近期发言、消费、跟风和互动的综合热度。
## offline 时衰减更快；用于候选池排序和 CoreFan 运行时判定。
@export_range(0.0, 1.0, 0.01) var recent_activity: float = 0.3

@export_group("Priority")
## 该粉丝触发主播回应时进入 AnchorRuntime 的消息优先级，0-100，越高越先处理。
## 默认 15，高于普通群体弹幕但低于玩家输入；核心粉或高额 SC 可在运行时临时提高。
@export_range(0, 100, 1) var message_priority: int = 15
## 触发该粉丝 LLM 所需的最低模型性能等级，1-5。
## 对应 config/model_setting.cfg 的 performance_level；越高越偏向更强模型，也更消耗调用预算。
@export_range(1, 5, 1) var min_performance_level: int = 4

@export_group("Wallet")
## 收入等级语义标签，例如 low、normal、high、comfortable。
## 只作为 LLM 上下文的语义描述，不直接决定金额；实际可用预算由下面的预算字段共同约束。
@export var income_level: String = "normal"
## 单次可支配预算。表示这位粉丝当前愿意拿出来消费的上限。
## 最终可用预算会取 disposable_budget、session_budget 剩余和 monthly_spend_limit 剩余三者最小值。
@export var disposable_budget: int = 300
## 单场直播消费预算。限制本场直播累计打赏、礼物和 SC 的总额。
## 数值越低越容易进入预算紧张或疲劳状态；普通粉丝应明显低于高消费粉丝。
@export var session_budget: int = 300
## 月度消费上限。用于跨场次约束长期粉丝的总消费。
## 如果未来接入持久化账本，该值会防止单场高情绪导致长期消费失真。
@export var monthly_spend_limit: int = 1000
## 基础打赏单位。影响最低合理金额和预算紧张阈值。
## SC 最低会至少使用 max(base_tip_unit, 10)，礼物等行动最低会至少使用 base_tip_unit。
@export var base_tip_unit: int = 10
## 偏好礼物 ID 列表。填写资源中存在的礼物 ID，例如 heart、star、rocket。
## 运行时选择 gift 行动时优先从该列表取值；空列表表示没有明显偏好。
@export var preferred_gift_ids: Array[String] = ["heart", "star"]
## 单次 Super Chat 最大金额。限制 LLM 金额意图被校准后的 SC 上限。
## 不应超过该粉丝的人设消费能力；高消费核心粉可以较高，普通粉丝应保守。
@export var max_single_sc: int = 200
## 风险承受度，0.0-1.0。高值表示更能接受一次性较高消费或冲动支持。
## 当前第一阶段保留为钱包语义字段，后续可参与更细的消费决策公式。
@export_range(0.0, 1.0, 0.01) var risk_tolerance: float = 0.5
## 冲动消费倾向，0.0-1.0。高值表示被情绪、节目效果或主播回应刺激时更容易消费。
## 会映射到 FanWallet.impulse，直接参与消费触发评分。
@export_range(0.0, 1.0, 0.01) var spending_impulse: float = 0.4
## 价值敏感度，0.0-1.0。高值表示更在意性价比，不容易因为单次事件冲动消费。
## 在消费评分中会削弱 event_intensity 的作用；理性粉丝可填高。
@export_range(0.0, 1.0, 0.01) var value_sensitivity: float = 0.4
## 感知控制力，0.0-1.0。高值表示消费更自控，低值表示容易失控。
## 低于 0.2 时钱包会直接阻断消费类行动，转为普通消息或沉默。
@export_range(0.0, 1.0, 0.01) var perceived_control: float = 0.8
## 当前消费疲劳度，0.0-1.0。高值表示本场已经花得多或消费意愿下降。
## 达到 0.9 左右会阻断消费；运行时每次消费后按金额占 session_budget 的比例增加。
@export_range(0.0, 1.0, 0.01) var spending_fatigue: float = 0.0
## 消费后的冷却时间（秒）。一次消费后，在冷却结束前不会再次触发消费类行动。
## 用于避免连续刷礼物或 SC 显得机械；高消费粉丝也应保留合理冷却。
@export var cooldown_after_spending: float = 10.0
## 可见性奖励权重，0.0-1.0。高值表示粉丝更看重被主播和直播间看见。
## 与 status_display_need 共同提升消费动机，适合喜欢上榜、被感谢、被围观的人设。
@export_range(0.0, 1.0, 0.01) var visibility_reward: float = 0.5
## 身份展示需求，0.0-1.0。高值表示更希望通过 SC、礼物或榜单展示自己的粉丝身份。
## 与 visibility_reward 相乘参与消费评分；数据应援粉或核心粉可较高。
@export_range(0.0, 1.0, 0.01) var status_display_need: float = 0.4
## 支持动机强度，0.0-1.0。高值表示更愿意为支持主播而消费，而非只为被看见。
## 会直接提升消费评分；单推老粉、妈妈粉、数据应援粉通常较高。
@export_range(0.0, 1.0, 0.01) var support_motivation: float = 0.5
## 触发消费决策的阈值，0.0-1.0。消费评分达到该阈值才会调用或接受消费行动。
## 默认 0.45；调高会更克制，调低会更容易送礼或发 SC。
@export_range(0.0, 1.0, 0.01) var trigger_threshold: float = 0.45


## 根据 .tres 中的钱包参数创建 FanWallet 运行时实例。
func create_wallet() -> RefCounted:
	var wallet: RefCounted = FAN_WALLET_SCRIPT.new()
	wallet.income_level = income_level
	wallet.disposable_budget = disposable_budget
	wallet.session_budget = session_budget
	wallet.monthly_spend_limit = monthly_spend_limit
	wallet.base_tip_unit = base_tip_unit
	wallet.preferred_gift_ids = preferred_gift_ids.duplicate()
	wallet.max_single_sc = max_single_sc
	wallet.risk_tolerance = risk_tolerance
	wallet.impulse = spending_impulse
	wallet.value_sensitivity = value_sensitivity
	wallet.perceived_control = perceived_control
	wallet.fatigue = spending_fatigue
	wallet.cooldown_after_spending = cooldown_after_spending
	wallet.visibility_reward = visibility_reward
	wallet.status_display_need = status_display_need
	wallet.support_motivation = support_motivation
	wallet.trigger_threshold = trigger_threshold
	return wallet
