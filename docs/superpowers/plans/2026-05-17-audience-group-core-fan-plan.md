# 观众群体与 CoreFan 编排 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 将 RankedViewer 系统迁移为 FanProfile/CoreFan 架构，新增观众在线状态、直播生命周期、三路径编排和 LLM 调用预算。

**Architecture:** Group 主导编排不变，RankedViewer 更名为 FanProfile 并增加在线状态和 CoreFan 运行时判定。AudienceDirector 拆分为事件驱动、周期调度、回流三条路径。动态 FanProfile 由独立 LLM 调用生成。LLM Function Calling 工具同步重设计。

**Tech Stack:** Godot 4.6, GDScript, OpenAI-compatible Function Calling, BaseAICharacter LLM 管线

**Spec:** `docs/superpowers/specs/2026-05-17-audience-group-core-fan-design.md`

## Implementation Status

2026-05-17 更新：核心实现已补齐并完成验证。当前代码已迁移到 `FanProfile` / `CoreFan` 架构，场景使用 `粉丝管理器`，资源 ID 统一到 `dialogue_fans` / `gameplay_fans` 等新语义，旧 `RankedViewer` 运行时代码与 `appearance.tres` 已移除。

2026-05-17 精简更新：运行时代码、场景和资源已移除群体侧旧字段 `persona_prompt` / `preference_prompt`，FanProfile metadata 已统一为 `fan_id`，不再输出 `viewer_id` / `viewer_role` 兼容字段；`core_viewer` 和 `audience_response_threshold` 旧计数阈值也已从当前实现中删除。`FanProfileResource.persona_prompt` 保留，因为它是单个粉丝人格主字段，不属于群体兼容字段。

验证证据：

- Headless import：通过；Godot 编辑器本地布局仍记录已删除的 `appearance.tres`，但不影响运行时加载。
- Focused audience GUT：`60/60` passed。
- Full GUT：`107/107` passed。
- Coverage gate：`97.83% (45/46) >= 90.00%`。
- MCP runtime smoke：当前会话 Godot MCP 未连接（`Cannot reach Godot at ws://127.0.0.1:6550`），已使用 `res://scene/LiveStream.tscn --quit-after 3` headless smoke 作为 fallback，退出码 0。

未执行项：计划中的 per-task commit 步骤未执行；本仓库要求只有用户明确要求时才创建 git commit。

---

## Execution Rules

执行本计划时必须先确认当前代码状态，不能只照抄本文代码块：

- 先读 `script/vtuber/BaseCharacterLLM.gd`、`script/LLM/llm_tool.gd`、`script/audience/AudienceDirector.gd`、`script/audience/ranked_viewers/`、`script/audience/groups/`，确认方法签名与本文一致。
- GDScript 代码必须遵守现有工具契约：`LLMTool._init()` 中设置 `name`、`description`、`strict`、`parameters`；`BaseAICharacter.send_message(content, priority, tool_choice_override, complete_after_tool_calls, ...)` 的参数顺序不能写错。
- `BaseAICharacter` 当前是 `@abstract`，不得直接 `BaseAICharacter.new()`。需要临时 LLM 角色时，先创建一个具体子类，例如 `DynamicFanGenerationCharacter`。
- `RankedViewer*` 文件只在最终确认无引用后删除。迁移阶段优先保持兼容，不要在 scene、resource、script 引用还未全部切换时删除旧类。
- 场景节点和 Inspector 属性优先使用 Godot MCP Native；如果当前会话未暴露所需 MCP 工具，记录 fallback 原因后再手工编辑 `.tscn`。

## Verification Gates

每个 phase 完成后至少执行一次对应验证，不允许只靠静态阅读：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" --import
```

Expected: import finishes without parse errors for new `class_name` scripts.

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" -s addons/gut/gut_cmdln.gd -gdir=res://test/unit/audience -gexit
```

Expected: focused audience suite passes. If an unrelated pre-existing failure appears, record exact test name and keep the scoped audience result separate.

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" -s tools/test_coverage.gd
```

Expected: coverage gate remains at or above the project threshold.

## File Structure

### 新建文件

| 文件 | 职责 |
|------|------|
| `script/audience/fans/FanProfileResource.gd` | FanProfile 资源定义，含钱包、在线、关系字段 |
| `script/audience/fans/FanWallet.gd` | 粉丝钱包，继承 RankedViewerWallet 逻辑并扩展 |
| `script/audience/fans/FanAction.gd` | FanProfile LLM 输出解析，含 status_change 字段 |
| `script/audience/fans/CoreFanScorer.gd` | CoreFan 加权评分和升降级判定 |
| `script/audience/fans/FanProfileCharacter.gd` | FanProfile LLM 角色，含在线状态和 CoreFan 集成 |
| `script/audience/fans/FanProfileManager.gd` | FanProfile 生命周期管理，含在线状态、动态生成、进退场 |
| `script/audience/fans/DynamicFanGenerationCharacter.gd` | 动态粉丝生成专用 LLM 角色，extends BaseAICharacter，避免直接实例化 abstract 基类 |
| `script/audience/fans/DynamicFanGenerator.gd` | LLM 驱动的动态 FanProfile 生成器，持有临时 DynamicFanGenerationCharacter |
| `script/audience/tools/SubmitFanProfileActionTool.gd` | FanProfile 行动提交工具 |
| `script/audience/tools/GenerateFanProfileTool.gd` | 动态 FanProfile 生成工具 |
| `script/audience/resources/LLMBudgetConfig.gd` | LLM 调用预算配置 |
| `script/audience/resources/StreamLifecycleConfig.gd` | 直播生命周期配置（warmup、teardown） |

### 修改文件

| 文件 | 变更 |
|------|------|
| `script/audience/tools/SubmitAudienceGroupReactionTool.gd` | 新增 fan_activation、satisfaction_delta、topic_shift 参数 |
| `script/audience/groups/AudienceGroupCharacter.gd` | 解析新工具输出字段 |
| `script/audience/groups/AudienceGroupManager.gd` | 新增 @export_tool_button 创建按钮、group_online_count / group_active_count 聚合 |
| `script/audience/resources/AudienceGroupProfileResource.gd` | 新增 group_identity_prompt、crowd_voice_prompt、topic_momentum、fan_activation_policy |
| `script/audience/resources/AudienceSessionConfigResource.gd` | 新增 lifecycle config、LLM budget config、buffer weight config |
| `script/audience/AudienceDirector.gd` | 三路径编排、LLM 预算、生命周期、加权 buffer |
| `script/audience/events/AudienceEventResult.gd` | 新增 fan_profile 系列工厂方法，替代 ranked_viewer 系列 |
| `script/livestream/AnchorRuntime.gd` | audience_buffer 从计数改为加权累加 |
| `script/livestream/LiveStream.gd` | 适配新 metadata 格式 |
| `scene/LiveStream.tscn` | 榜上观众管理器 → 粉丝管理器，脚本和资源配置更新 |

### 删除文件（最后阶段）

| 文件 |
|------|
| `script/audience/ranked_viewers/RankedViewerManager.gd` |
| `script/audience/ranked_viewers/RankedViewerCharacter.gd` |
| `script/audience/ranked_viewers/RankedViewerWallet.gd` |
| `script/audience/ranked_viewers/RankedViewerAction.gd` |
| `script/audience/tools/SubmitRankedViewerActionTool.gd` |
| `script/audience/resources/RankedViewerProfileResource.gd` |
| `resources/audience/groups/appearance.tres` |

### 新建资源文件

| 文件 |
|------|
| `resources/audience/groups/girlfriend_fans.tres` |
| `resources/audience/groups/cp_fans.tres` |
| `resources/audience/groups/meme_fans.tres` |
| `resources/audience/groups/data_support_fans.tres` |
| `resources/audience/groups/critical_fans.tres` |
| `resources/audience/fans/fan_001.tres`（从 ranked_viewers/fan_001.tres 迁移） |

---

## Phase 1: 数据层

### Task 1: FanProfileResource

**Files:**
- Create: `script/audience/fans/FanProfileResource.gd`

FanProfileResource 替代 RankedViewerProfileResource，新增在线状态、群体亲和度、CoreFan 相关字段。钱包参数保留在资源内用于初始化 FanWallet。

```gdscript
## 粉丝档案资源，定义单个粉丝的人设、关系、群体亲和度和消费钱包参数。
## 由 FanProfileManager 在运行时通过目录扫描加载，驱动粉丝的弹幕生成、消费行为和 CoreFan 判定。
class_name FanProfileResource
extends Resource

## 持久化模式。静态粉丝默认 persistent，动态粉丝默认 session_only。
enum Persistence { SESSION_ONLY, PERSISTENT }

@export_group("Identity")
## 粉丝唯一标识，用于运行时查找和管理。静态粉丝在 .tres 中手写，动态粉丝由系统自动分配。
@export var fan_id: String = ""
## 粉丝在 UI 上显示的名称，弹幕和 SC 面板中使用。
@export var display_name: String = ""
## 持久化模式。决定直播结束后是否保留粉丝状态。
## 静态粉丝默认 [code]PERSISTENT[/code]，动态粉丝默认 [code]SESSION_ONLY[/code]。
@export var profile_persistence: Persistence = Persistence.PERSISTENT
## 主要所属群体 ID，如 [code]"dialogue_fans"[/code]、[code]"girlfriend_fans"[/code]。
## 用于 Group LLM 上下文构建和 CoreFan 聚合统计。
@export var primary_group_id: String = ""

@export_group("Persona")
## 粉丝人设描述，用于 LLM 上下文生成。描述粉丝的性格、看直播的习惯和动机。
@export_multiline var persona_prompt: String = ""
## 粉丝说话风格描述，影响弹幕语气、句式和口头禅。
@export_multiline var speech_style: String = ""
## 粉丝与主播的关系描述，用于 LLM 上下文生成。描述亲密度、互动历史和关系定位。
@export_multiline var relationship_to_anchor: String = ""
## 粉丝记忆摘要，由系统动态维护。记录跨场次的关键互动信息。
@export_multiline var memory_summary: String = ""
## 群体亲和度权重映射，键为 [code]group_id[/code]，值为 [code]0.0-1.0[/code] 的贴合权重。
## 例如 [code]{"girlfriend_fans": 0.8, "dialogue_fans": 0.5, "data_support_fans": 0.2}[/code]。
## 主群体权重应最高，影响粉丝被唤醒的概率和 LLM 上下文中的群体倾向。
@export var group_affinities: Dictionary = {}

@export_group("Relationship")
## 主播忠诚度，范围 0.0-1.0。
## 影响进退场概率（高忠诚更早进场、更晚退场）和 CoreFan 评分权重 [code]0.25[/code]。
@export_range(0.0, 1.0, 0.01) var anchor_loyalty: float = 0.3
## 主播亲密度，范围 0.0-1.0。
## 被 PM 点名或正面回应时上升，影响 CoreFan 评分权重 [code]0.20[/code]。
@export_range(0.0, 1.0, 0.01) var anchor_affinity: float = 0.2
## 弹幕影响力，范围 0.0-1.0。高影响粉丝的弹幕更容易被其他观众跟风。
## 影响 CoreFan 评分权重 [code]0.15[/code]。
@export_range(0.0, 1.0, 0.01) var chat_influence: float = 0.3
## 被认可需求，范围 0.0-1.0。高需求粉丝更渴望主播回应，未回应时满意度下降更快。
@export_range(0.0, 1.0, 0.01) var recognition_need: float = 0.3
## 最近活跃度评分，范围 0.0-1.0。由回流更新动态维护，[code]offline[/code] 时衰减更快。
## 影响 CoreFan 评分权重 [code]0.15[/code] 和候选池排序。
@export_range(0.0, 1.0, 0.01) var recent_activity: float = 0.3

@export_group("Priority")
## 消息队列优先级，范围 0-100，越高越优先。
## AnchorRuntime 按降序处理，粉丝默认 [code]15[/code]，高于群体 [code]5[/code] 但低于玩家 [code]30[/code]。
@export_range(0, 100, 1) var message_priority: int = 15
## 触发该粉丝所需的最低演出等级，范围 1-5。
## 对应 [code]config/model_setting.cfg[/code] 中模型的 [code]performance_level[/code]，默认 [code]4[/code]（需要较高性能模型）。
@export_range(1, 5, 1) var min_performance_level: int = 4

@export_group("Wallet")
## 收入等级标签，如 [code]"low" / "normal" / "high" / "comfortable"[/code]，用于生成 LLM 语义标签。
@export var income_level: String = "normal"
## 单次可用消费预算（虚拟币），范围 >= 0。
## 可用预算 = [code]min(disposable_budget, session_budget - 已消费, monthly_spend_limit - 月消费)[/code]。
@export var disposable_budget: int = 300
## 单场直播消费预算（虚拟币），范围 >= 0。
## 单场直播累计消费上限，消费压力 = [code]已消费 / session_budget[/code]。
@export var session_budget: int = 300
## 月度消费上限（虚拟币），范围 >= 0。跨场次累计月度消费上限。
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
@export_range(0.0, 1.0, 0.01) var spending_impulse: float = 0.4
## 价值敏感度，范围 0.0-1.0，越高越在意性价比。
## 事件承受力 = [code]event_intensity × (1.0 - value_sensitivity)[/code]，越敏感越不容易因事件冲动消费。
@export_range(0.0, 1.0, 0.01) var value_sensitivity: float = 0.4
## 感知控制力，范围 0.0-1.0，越高越理性消费。
## 控制惩罚 = [code](1.0 - perceived_control) × 0.25[/code]，控制力越强消费抑制越大。
@export_range(0.0, 1.0, 0.01) var perceived_control: float = 0.8
## 消费疲劳度，范围 0.0-1.0，越高越倾向于暂停消费。
## 累积公式 [code]fatigue += amount / session_budget[/code]。
## [code]>= 0.9[/code] 阻断消费、[code]>= 0.7[/code] 疲劳、[code]<= 0.25[/code] 精力充沛。
@export_range(0.0, 1.0, 0.01) var spending_fatigue: float = 0.0
## 消费后冷却时间（秒），期间不会再次触发消费。
## 冷却公式 [code]cooldown_until = 当前时间 + cooldown_after_spending[/code]。
@export var cooldown_after_spending: float = 10.0
## 可见性奖励权重，范围 0.0-1.0，越高越重视被主播关注。
## 与 [member status_display_need] 相乘后乘以 [code]0.15[/code] 加入情绪推力。
@export_range(0.0, 1.0, 0.01) var visibility_reward: float = 0.5
## 身份展示需求，范围 0.0-1.0，越高越希望通过打赏彰显身份。
## 与 [member visibility_reward] 相乘后乘以 [code]0.15[/code] 加入情绪推力。
@export_range(0.0, 1.0, 0.01) var status_display_need: float = 0.4
## 支持动机强度，范围 0.0-1.0，越高越出于支持主播而打赏。
## 消费评分公式中直接乘以 [code]0.15[/code] 加入情绪推力。
@export_range(0.0, 1.0, 0.01) var support_motivation: float = 0.5
## 触发消费决策的阈值分数，范围 0.0-1.0。
## 消费评分需超过此阈值才触发消费，默认 [code]0.45[/code]。
@export_range(0.0, 1.0, 0.01) var trigger_threshold: float = 0.45


## 根据 .tres 中的钱包参数创建 FanWallet 运行时实例。
## 返回初始化后的钱包对象，字段值从本资源复制。
func create_wallet() -> FanWallet:
	var wallet := FanWallet.new()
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
```

- [ ] **Step 1:** 创建 `script/audience/fans/` 目录和 `FanProfileResource.gd`
- [ ] **Step 2:** 在 Godot 编辑器中验证资源可以被 Inspector 正确加载（MCP: get_scene_tree 检查无报错）
- [ ] **Step 3:** Commit: `feat: add FanProfileResource replacing RankedViewerProfileResource`

---

### Task 2: FanWallet

**Files:**
- Create: `script/audience/fans/FanWallet.gd`

FanWallet 继承 RankedViewerWallet 的全部经济逻辑（spend_score 计算、clamp_action_amount、to_llm_budget_labels），重命名为粉丝钱包语义。核心公式和标签映射不变，仅调整命名。

```gdscript
## 粉丝钱包，管理消费预算、疲劳和 LLM 语义标签。
## 继承 RankedViewerWallet 的经济逻辑，更名为粉丝语义。
## LLM 只能读取 to_llm_budget_labels() 输出的语义标签，不能读取内部数字。
class_name FanWallet
extends RefCounted

const DEFAULT_TRIGGER_THRESHOLD: float = 0.45

var income_level: String = "normal"
var disposable_budget: int = 300
var session_budget: int = 300
var monthly_spend_limit: int = 1000
var spent_this_session: int = 0
var spent_this_month: int = 0
var lifetime_spend: int = 0
var base_tip_unit: int = 10
var preferred_gift_ids: Array[String] = ["heart", "star"]
var max_single_sc: int = 200
var risk_tolerance: float = 0.5
var impulse: float = 0.4
var value_sensitivity: float = 0.4
var perceived_control: float = 0.8
var visibility_reward: float = 0.5
var status_display_need: float = 0.4
var support_motivation: float = 0.5
var fatigue: float = 0.0
var cooldown_after_spending: float = 10.0
var cooldown_until: float = 0.0
var trigger_threshold: float = DEFAULT_TRIGGER_THRESHOLD


## 可用预算 = min(disposable_budget, session_budget - 已消费, monthly_spend_limit - 月消费)
func get_available_budget() -> int:
	return mini(disposable_budget,
		mini(session_budget - spent_this_session,
			monthly_spend_limit - spent_this_month))


## 判断是否应该触发 LLM 生成消费行动。
func should_trigger_llm(event_intensity: float, parasocial_affinity: float, loyalty: float, now_seconds: float) -> bool:
	if cooldown_until > now_seconds:
		return false
	if get_available_budget() <= 0:
		return false
	if fatigue >= 0.9:
		return false
	if perceived_control < 0.2:
		return false
	var score := _calculate_spend_score(event_intensity, parasocial_affinity, loyalty)
	return score >= trigger_threshold


## 校准消费金额，确保在钱包约束范围内。
func clamp_action_amount(action_type: String, amount_intent: int, _metadata: Dictionary) -> Dictionary:
	var result := {"valid": false, "final_action_type": "none", "final_amount": 0, "reason": ""}
	if fatigue >= 0.9:
		result.reason = "fatigue_too_high"
		return result
	var available := get_available_budget()
	if available <= 0:
		result.reason = "no_budget"
		return result
	var min_amount := _get_min_reasonable_amount(action_type)
	var clamped := clampi(amount_intent, min_amount, available)
	clamped = mini(clamped, max_single_sc)
	if clamped < min_amount:
		result.reason = "below_minimum"
		return result
	result.valid = true
	result.final_action_type = action_type
	result.final_amount = clamped
	return result


## 记录消费并更新疲劳和冷却。
func apply_spending(amount: int, now_seconds: float):
	spent_this_session += amount
	spent_this_month += amount
	lifetime_spend += amount
	fatigue = minf(fatigue + float(amount) / float(session_budget), 1.0)
	cooldown_until = now_seconds + cooldown_after_spending


## 转换为 LLM 可读的语义标签，不暴露内部数字。
func to_llm_budget_labels() -> Dictionary:
	return {
		"budget_state": _budget_state_label(),
		"fatigue_state": _fatigue_state_label(),
		"spending_impulse": _motivation_label(impulse),
		"support_motivation": _motivation_label(support_motivation),
		"income_level": income_level,
	}


func _calculate_spend_score(event_intensity: float, parasocial_affinity: float, loyalty: float) -> float:
	var event_affordance := event_intensity * (1.0 - value_sensitivity) * 0.25
	var relationship_push := parasocial_affinity * 0.20
	var social_push := impulse * 0.20 + visibility_reward * status_display_need * 0.15 + support_motivation * 0.15
	var spend_pressure := fatigue * 0.40
	var control_penalty := (1.0 - perceived_control) * 0.25
	var loyalty_bonus := loyalty * 0.10
	return event_affordance + relationship_push + social_push + loyalty_bonus - spend_pressure - control_penalty


func _get_min_reasonable_amount(action_type: String) -> int:
	match action_type:
		"gift": return base_tip_unit
		"sc": return base_tip_unit * 2
		_: return 1


func _budget_state_label() -> String:
	var ratio := float(get_available_budget()) / float(maxi(session_budget, 1))
	if ratio <= 0.0:
		return "exhausted"
	if ratio < 0.2:
		return "tight"
	if ratio < 0.6:
		return "enough"
	return "abundant"


func _fatigue_state_label() -> String:
	if fatigue >= 0.9:
		return "exhausted"
	if fatigue >= 0.7:
		return "tired"
	if fatigue >= 0.25:
		return "normal"
	return "fresh"


func _motivation_label(value: float) -> String:
	if value >= 0.7:
		return "high"
	if value >= 0.3:
		return "normal"
	return "low"
```

- [ ] **Step 1:** 创建 `FanWallet.gd`
- [ ] **Step 2:** 验证无语法错误（MCP: run_project 或 editor 日志检查）
- [ ] **Step 3:** Commit: `feat: add FanWallet with economic logic from RankedViewerWallet`

---

### Task 3: FanAction

**Files:**
- Create: `script/audience/fans/FanAction.gd`

FanAction 替代 RankedViewerAction，新增 `status_change` 字段供 LLM 表达在线状态意图。

```gdscript
## FanProfile LLM 输出解析后的行动意图。
## 新增 status_change 字段，允许 LLM 表达粉丝的在线状态变化意图。
class_name FanAction
extends RefCounted

var valid: bool = false
var error_message: String = ""
var action_type: String = "none"
var message: String = ""
var gift_id: String = ""
var amount_intent: int = 0
var sc_speech_act: String = ""
var memory_update: String = ""
## 粉丝在线状态变化意图：stay_active / go_lurking / leave_stream
var status_change: String = "stay_active"
var reason: String = ""


## 从 Function Calling 参数字典解析。
static func from_dictionary(data: Dictionary) -> FanAction:
	var action := FanAction.new()
	action.action_type = str(data.get("action_type", "none"))
	action.message = str(data.get("message", ""))
	action.gift_id = str(data.get("gift_id", ""))
	action.amount_intent = maxi(int(data.get("amount_intent", 0)), 0)
	action.sc_speech_act = str(data.get("sc_speech_act", ""))
	action.memory_update = str(data.get("memory_update", ""))
	action.status_change = str(data.get("status_change", "stay_active"))
	action.reason = str(data.get("reason", ""))
	action.valid = action.action_type in ["none", "message", "gift", "sc", "follow"]
	if not action.valid:
		action.error_message = "未知行动类型: %s" % action.action_type
		return action
	if action.action_type in ["message", "gift", "sc", "follow"] and action.message.strip_edges().is_empty():
		action.valid = false
		action.error_message = "行动消息不能为空"
		return action
	if action.action_type == "gift" and action.gift_id.strip_edges().is_empty():
		action.valid = false
		action.error_message = "礼物行动缺少 gift_id"
	if action.status_change not in ["stay_active", "go_lurking", "leave_stream"]:
		action.status_change = "stay_active"
	return action


## 从 LLM 原始文本解析（JSON fallback）。
static func from_json_text(raw_text: String) -> FanAction:
	var action := FanAction.new()
	var json_text := _extract_json(raw_text)
	var json := JSON.new()
	var err := json.parse(json_text)
	if err != OK:
		action.error_message = "输出不是 JSON 对象"
		return action
	var parsed: Variant = json.data
	if typeof(parsed) != TYPE_DICTIONARY:
		action.error_message = "输出不是 JSON 对象"
		return action
	return from_dictionary(parsed)


static func _extract_json(raw_text: String) -> String:
	var text := raw_text.strip_edges()
	var start := text.find("{")
	if start < 0:
		return text
	var depth := 0
	for i in range(start, text.length()):
		if text[i] == "{":
			depth += 1
		elif text[i] == "}":
			depth -= 1
			if depth == 0:
				return text.substr(start, i - start + 1)
	return text.substr(start)
```

- [ ] **Step 1:** 创建 `FanAction.gd`
- [ ] **Step 2:** Commit: `feat: add FanAction with status_change field`

---

### Task 4: CoreFanScorer

**Files:**
- Create: `script/audience/fans/CoreFanScorer.gd`

纯计算类，根据 FanProfile 字段计算 CoreFan 加权分数。无副作用，易于单独验证。

```gdscript
## CoreFan 加权评分和升降级判定。
## 纯计算，不持有状态。由 FanProfileCharacter 调用来判定运行时身份。
class_name CoreFanScorer
extends RefCounted

## 默认权重配置。
var anchor_loyalty_weight: float = 0.25
var anchor_affinity_weight: float = 0.20
var chat_influence_weight: float = 0.15
var wallet_strength_weight: float = 0.15
var memory_depth_weight: float = 0.10
var recent_activity_weight: float = 0.15

## CoreFan 阈值，超过此分数即为 CoreFan。
var core_fan_threshold: float = 0.6

## 升级冷却期（秒），防止在阈值附近频繁升降级。
var promote_cooldown_seconds: float = 60.0
## 降级冷却期（秒）。
var demote_cooldown_seconds: float = 120.0


## 计算综合 CoreFan 分数。
## [param fan] FanProfileCharacter 实例，需要提供评分所需字段。
func calculate_score(fan: FanProfileCharacter) -> float:
	return fan.anchor_loyalty * anchor_loyalty_weight \
		+ fan.anchor_affinity * anchor_affinity_weight \
		+ fan.chat_influence * chat_influence_weight \
		+ _wallet_strength(fan.wallet) * wallet_strength_weight \
		+ _memory_depth(fan) * memory_depth_weight \
		+ fan.recent_activity * recent_activity_weight


## 判定是否为 CoreFan，含冷却期检查。
func is_core_fan(fan: FanProfileCharacter, now_seconds: float) -> bool:
	var score := calculate_score(fan)
	var was_core := fan.is_core_fan

	if score >= core_fan_threshold:
		if not was_core:
			# 升级检查冷却
			if fan.last_core_fan_change_at > 0 and (now_seconds - fan.last_core_fan_change_at) < promote_cooldown_seconds:
				return false
		return true
	else:
		if was_core:
			# 降级检查冷却
			if fan.last_core_fan_change_at > 0 and (now_seconds - fan.last_core_fan_change_at) < demote_cooldown_seconds:
				return true
		return false


## 钱包强度：基于消费历史和预算充裕度。
func _wallet_strength(wallet: FanWallet) -> float:
	if wallet.session_budget <= 0:
		return 0.0
	var budget_ratio := float(wallet.disposable_budget) / float(wallet.session_budget)
	var spend_ratio := clampf(float(wallet.lifetime_spend) / float(maxi(wallet.monthly_spend_limit, 1)), 0.0, 1.0)
	# budget_ratio 权重更高，避免新粉丝因为 lifetime_spend 低而被低估。
	return clampf(budget_ratio * 0.7 + spend_ratio * 0.3, 0.0, 1.0)


## 记忆深度：基于记忆摘要长度和交互次数的近似。
func _memory_depth(fan: FanProfileCharacter) -> float:
	if fan.memory_summary.is_empty():
		return 0.0
	# 简化度量：记忆摘要越长，交互深度越高
	var length_score := clampf(float(fan.memory_summary.length()) / 500.0, 0.0, 1.0)
	return length_score
```

- [ ] **Step 1:** 创建 `CoreFanScorer.gd`
- [ ] **Step 2:** Commit: `feat: add CoreFanScorer with weighted score and cooldown`

---

### Task 5: LLMBudgetConfig

**Files:**
- Create: `script/audience/resources/LLMBudgetConfig.gd`

```gdscript
## 单 tick LLM 调用预算配置。
## 防止延迟爆炸和 token 消耗失控。实际并发仍受 LLMConnect 的 max_concurrent 控制。
class_name LLMBudgetConfig
extends Resource

@export_group("Per-Tick Budget")
## 单个 tick 最多触发的 Group LLM 调用数。
## Group LLM 负责生成 CrowdVoice + fan_activation + group_state_delta。
@export_range(1, 10, 1) var max_group_llm_per_tick: int = 2
## 单个 tick 最多触发的 FanProfile LLM 调用数（含动态生成和行动）。
## FanProfile 行动优先级高于 Group LLM，具体粉丝比群体氛围更影响直播体验。
@export_range(1, 10, 1) var max_fan_profile_llm_per_tick: int = 3
## 单个 tick 最多动态生成的 FanProfile 数。
## 预算不足时用现有候选池凑数，不再生成新粉丝。
@export_range(0, 5, 1) var max_dynamic_gen_per_tick: int = 1
## 单个 tick 的 LLM 调用总上限。
## 超过此上限的 Group 或 FanProfile 跳过本轮，不排队到下个 tick，避免累积雪崩。
@export_range(1, 15, 1) var max_total_llm_per_tick: int = 5
```

- [ ] **Step 1:** 创建 `LLMBudgetConfig.gd`
- [ ] **Step 2:** Commit: `feat: add LLMBudgetConfig resource`

---

### Task 6: StreamLifecycleConfig

**Files:**
- Create: `script/audience/resources/StreamLifecycleConfig.gd`

```gdscript
## 直播生命周期配置，覆盖开播引导、正常运行和下播收尾。
## 由 AudienceDirector 在开播时加载，控制观众进退场节奏和动态粉丝持久化。
class_name StreamLifecycleConfig
extends Resource

@export_group("Warmup")
## 开播引导阶段的 tick 数。引导期间观众逐步进场，CrowdVoice 频率较低。
@export_range(1, 30, 1) var warmup_duration_ticks: int = 5
## 每个 warmup tick 的进场人数。按 anchor_loyalty / core_fan_score 排序，核心粉丝优先进场。
@export_range(1, 5, 1) var warmup_entry_rate: int = 2
## 引导阶段的 CrowdVoice 基础频率系数，范围 0.0-1.0。
## [code]1.0[/code] 为正常运行频率，[code]0.3[/code] 表示引导期氛围为正常的 30%。
@export_range(0.0, 1.0, 0.01) var initial_atmosphere_level: float = 0.3
## active 粉丝无互动后退回 lurking 的秒数。
@export_range(10.0, 600.0, 5.0) var active_decay_seconds: float = 120.0

@export_group("Teardown")
## 动态 FanProfile 升级为 persistent 的 anchor_loyalty 阈值，范围 0.0-1.0。
## 条件：memory_summary 非空 且 anchor_loyalty >= 此阈值。
@export_range(0.0, 1.0, 0.01) var persistence_upgrade_threshold: float = 0.4
## 动态 FanProfile 持久化存档路径。不写入 [code].tres[/code]（那是手工编辑的预制资源）。
@export var dynamic_fan_archive_path: String = "user://fan_archive.json"
```

- [ ] **Step 1:** 创建 `StreamLifecycleConfig.gd`
- [ ] **Step 2:** Commit: `feat: add StreamLifecycleConfig resource`

---

### Task 7: 更新 AudienceSessionConfigResource

**Files:**
- Modify: `script/audience/resources/AudienceSessionConfigResource.gd`

在现有字段基础上新增 LLM 预算配置引用、生命周期配置引用、buffer weight 阈值和触发数量配置。

需要在现有文件末尾、`create_session_stats()` 之前添加新的 export group：

```gdscript
@export_group("LLM Budget")
## 单 tick LLM 调用预算配置。
@export var llm_budget: LLMBudgetConfig = null

@export_group("Lifecycle")
## 直播生命周期配置。
@export var lifecycle: StreamLifecycleConfig = null

@export_group("Buffer Weight")
## audience_buffer 加权阈值，替代原来的计数阈值。
@export_range(1.0, 20.0, 0.5) var audience_buffer_weight_threshold: float = 5.0

@export_group("Fan Trigger Count")
@export_range(0, 10, 1) var base_fan_actions: int = 1
@export_range(1, 100, 1) var fan_actions_viewer_unit: int = 50
@export_range(0.0, 5.0, 0.1) var fan_actions_per_unit: float = 0.5
@export_range(0, 10, 1) var heat_bonus_max: int = 2
@export_range(0, 10, 1) var activity_bonus_max: int = 2
@export_range(1, 20, 1) var max_fan_actions_per_window: int = 8
@export_range(0, 5, 1) var max_paid_actions_per_window: int = 2


## 根据在线人数、热度和活跃度计算本窗口 FanProfile 行动触发数。
## [param online_viewers] 当前在线观众数。
## [param heat_score] 当前直播热度 0.0-1.0，由 StreamSessionStats 或外部热度指标换算。
## [param activity_score] 当前互动活跃度 0.0-1.0，由弹幕/礼物/关注密度换算。
func calculate_fan_profile_trigger_count(online_viewers: int, heat_score: float, activity_score: float) -> int:
	var viewer_bonus := int(float(maxi(online_viewers, 0)) / float(fan_actions_viewer_unit) * fan_actions_per_unit)
	var heat_bonus := int(round(clampf(heat_score, 0.0, 1.0) * float(heat_bonus_max)))
	var activity_bonus := int(round(clampf(activity_score, 0.0, 1.0) * float(activity_bonus_max)))
	return clampi(base_fan_actions + viewer_bonus + heat_bonus + activity_bonus, 0, max_fan_actions_per_window)
```

同时将 `@export var ranked_viewer_llm_window_seconds` 改为 `fan_profile_llm_window_seconds`，将 `ranked_message_triggers_anchor` 改为 `fan_message_triggers_anchor`，将 `anchor_reply_ranked_event_intensity` 改为 `anchor_reply_fan_event_intensity`。保留旧字段名作为别名或直接更名（.tres 需同步更新）。

- [ ] **Step 1:** 在 AudienceSessionConfigResource.gd 添加新 export groups
- [ ] **Step 2:** 添加 `calculate_fan_profile_trigger_count()`，覆盖 spec 的 `heat_bonus` / `activity_bonus`
- [ ] **Step 3:** 重命名 ranked_ 前缀字段为 fan_ 前缀
- [ ] **Step 4:** 更新 `default_session.tres` 匹配新字段名
- [ ] **Step 5:** Commit: `feat: extend AudienceSessionConfigResource with budget, lifecycle and buffer weight`

---

### Task 8: 更新 AudienceGroupProfileResource

**Files:**
- Modify: `script/audience/resources/AudienceGroupProfileResource.gd`

新增 spec 中定义的字段：`group_identity_prompt`、`crowd_voice_prompt`、`topic_momentum`、`fan_activation_policy`。将现有 `persona_prompt` 重命名为 `group_identity_prompt`，`preference_prompt` 重命名为 `crowd_voice_prompt`。

新增字段：

```gdscript
## 群体话题动量，0.0-1.0，表示当前话题在群体中的讨论热度。
@export_range(0.0, 1.0, 0.01) var topic_momentum: float = 0.3
## 群体情绪基调。
@export var mood: String = "neutral"
## 粉丝唤醒策略：控制 Group LLM 的 fan_activation 输出倾向。
@export var fan_activation_policy: String = "moderate"
## 触发关键词列表，用于匹配主播话题与群体兴趣。
@export var trigger_keywords: Array[String] = []
```

- [ ] **Step 1:** 重命名 persona_prompt → group_identity_prompt，preference_prompt → crowd_voice_prompt
- [ ] **Step 2:** 新增 topic_momentum、mood、fan_activation_policy、trigger_keywords
- [ ] **Step 3:** 更新 dialogue.tres、gameplay.tres 中的字段名
- [ ] **Step 4:** Commit: `feat: extend AudienceGroupProfileResource with new fields`

---

## Phase 2: FanProfile 角色层

### Task 9: SubmitFanProfileActionTool

**Files:**
- Create: `script/audience/tools/SubmitFanProfileActionTool.gd`

FanProfile 行动提交工具。替代 SubmitRankedViewerActionTool，新增 `status_change` 参数。

工具定义（OpenAI Function Calling schema）：

```text
name: submit_fan_profile_action
description: 提交粉丝的行动决策。必须在每次回复中调用此工具。
parameters:
  action_type: enum [none, message, gift, sc, follow] - 行动类型
  message: string - 行动消息文本
  gift_id: string - 礼物 ID（gift 行动必填）
  amount_intent: integer - 消费意图金额
  sc_speech_act: enum ["", expressive, assertive, directive, commissive] - SC 语气
  memory_update: string - 记忆更新
  status_change: enum [stay_active, go_lurking, leave_stream] - 在线状态变化意图
  reason: string - 行动理由
required: [action_type, message, gift_id, amount_intent, sc_speech_act, memory_update, status_change, reason]
```

```gdscript
class_name SubmitFanProfileActionTool
extends LLMTool

const TOOL_NAME: String = "submit_fan_profile_action"
const STRICT_SCHEMA: bool = true

var _on_action_ready: Callable = Callable()


func _init(on_action_ready: Callable = Callable()) -> void:
	_on_action_ready = on_action_ready
	name = TOOL_NAME
	description = "提交粉丝的一次行动意图。该意图不会直接决定最终金额或主播触发。"
	strict = STRICT_SCHEMA
	parameters = _build_tool_definition()


func execute(args: Dictionary) -> String:
	var action := FanAction.from_dictionary(args)
	if not action.valid:
		return "错误：%s" % action.error_message
	if _on_action_ready.is_valid():
		_on_action_ready.call(action)
	return "行动已提交"


func _build_tool_definition() -> Dictionary:
	return {
		"type": "object",
		"additionalProperties": false,
		"properties": {
			"action_type": {
				"type": "string",
				"enum": ["none", "message", "gift", "sc", "follow"],
				"description": "行动类型。none 表示本轮不行动。"
			},
			"message": {
				"type": "string",
				"description": "行动消息。message/follow 行动为弹幕文本，gift 为送礼附言，sc 为 SC 正文。none 时可留空。"
			},
			"gift_id": {
				"type": "string",
				"description": "礼物标识。gift 行动必填，可用值参考礼物目录。"
			},
			"amount_intent": {
				"type": "integer",
				"description": "消费意图金额。系统会根据钱包状态校准实际金额。"
			},
			"sc_speech_act": {
				"type": "string",
				"enum": ["", "expressive", "assertive", "directive", "commissive"],
				"description": "SC 语气类型。"
			},
			"memory_update": {
				"type": "string",
				"description": "更新你的记忆摘要。简要记录本轮互动的关键信息。"
			},
			"status_change": {
				"type": "string",
				"enum": ["stay_active", "go_lurking", "leave_stream"],
				"description": "你接下来的在线状态意图。stay_active 继续互动，go_lurking 暂时潜水，leave_stream 离开直播间。"
			},
			"reason": {
				"type": "string",
				"description": "你做出这个决定的内在理由。"
			},
		},
		"required": ["action_type", "message", "gift_id", "amount_intent", "sc_speech_act", "memory_update", "status_change", "reason"],
	}
```

- [ ] **Step 1:** 创建 `SubmitFanProfileActionTool.gd`
- [ ] **Step 2:** Commit: `feat: add SubmitFanProfileActionTool with status_change`

---

### Task 10: FanProfileCharacter

**Files:**
- Create: `script/audience/fans/FanProfileCharacter.gd`

FanProfileCharacter 替代 RankedViewerCharacter，扩展 BaseAICharacter。新增在线状态、CoreFan 判定、群体亲和度支持。

```gdscript
## FanProfile LLM 角色，管理单个粉丝的人设、在线状态和 CoreFan 判定。
@tool
class_name FanProfileCharacter
extends BaseAICharacter

signal audience_result_ready(result: AudienceEventResult)

## 在线状态枚举。
enum OnlineStatus { OFFLINE, LURKING, ACTIVE }

@export var fan_id: String = ""
@export var display_name: String = "粉丝"
@export_multiline var persona_prompt: String = ""
@export_multiline var speech_style: String = ""
@export_multiline var relationship_to_anchor: String = ""
@export var primary_group_id: String = ""
@export var message_priority: int = 15

## 在线状态
var online_status: OnlineStatus = OnlineStatus.OFFLINE
var entered_at: float = 0.0
var session_watch_duration: float = 0.0
var last_active_at: float = 0.0

## 关系与影响力
var anchor_loyalty: float = 0.3
var anchor_affinity: float = 0.2
var chat_influence: float = 0.3
var recognition_need: float = 0.3
var recent_activity: float = 0.3
var memory_summary: String = ""

## 群体亲和度
var group_affinities: Dictionary = {}

## CoreFan 运行时状态
var is_core_fan: bool = false
var core_fan_score: float = 0.0
var last_core_fan_change_at: float = 0.0
var profile_persistence: FanProfileResource.Persistence = FanProfileResource.Persistence.PERSISTENT

## 钱包
var wallet: FanWallet = FanWallet.new()
var core_fan_scorer: CoreFanScorer = null

## 工具相关
var _pending_tool_action: FanAction = null
var tool_failure_count: int = 0
var _tool_failure_backoff_until_msec: int = 0
@export var tool_failure_backoff_seconds: float = 2.0


## 从 FanProfileResource 初始化字段。
func load_from_resource(resource: FanProfileResource) -> void:
	fan_id = resource.fan_id
	display_name = resource.display_name
	primary_group_id = resource.primary_group_id
	group_affinities = resource.group_affinities.duplicate()
	persona_prompt = resource.persona_prompt
	speech_style = resource.speech_style
	relationship_to_anchor = resource.relationship_to_anchor
	memory_summary = resource.memory_summary
	profile_persistence = resource.profile_persistence
	anchor_loyalty = resource.anchor_loyalty
	anchor_affinity = resource.anchor_affinity
	chat_influence = resource.chat_influence
	recognition_need = resource.recognition_need
	message_priority = resource.message_priority
	wallet = resource.create_wallet()


## 提交观众事件，触发 LLM 生成行动。
func submit_audience_event(event: AudienceEvent, budget_labels: Dictionary, priority: int = -1) -> void:
	if online_status == OnlineStatus.OFFLINE:
		return
	var now_msec := Time.get_ticks_msec()
	if now_msec < _tool_failure_backoff_until_msec:
		return
	_pending_tool_action = null
	var event_context := event.to_llm_context()
	event_context["budget"] = budget_labels
	event_context["online_status"] = OnlineStatus.keys()[online_status].to_lower()
	event_context["core_fan"] = is_core_fan
	var user_msg := JSON.stringify(event_context)
	_register_audience_tool()
	var request_priority := message_priority if priority < 0 else priority
	send_message(
		user_msg,
		request_priority,
		false,
		true
	)


## LLM 完成回调。
func _on_complete(full_text: String, finish_reason: String, usage: Dictionary) -> void:
	super._on_complete(full_text, finish_reason, usage)
	if _pending_tool_action == null:
		if full_text.strip_edges() != "":
			# JSON fallback
			var action := FanAction.from_json_text(full_text)
			if action.valid:
				_pending_tool_action = action
	if _pending_tool_action == null:
		_record_tool_failure("LLM 未调用工具且无法解析输出")
		return
	var result := _action_to_result(_pending_tool_action)
	_apply_memory_update(_pending_tool_action.memory_update)
	_apply_status_change(_pending_tool_action.status_change)
	audience_result_ready.emit(result)


## 构建 system prompt。
func _build_system_prompt() -> String:
	var core_label := "普通粉丝"
	if is_core_fan:
		core_label = "核心粉丝"
	return """你是 {name}，主播直播间的一个{core_label}。

人设：{persona}
说话风格：{speech}
与主播的关系：{relation}
记忆摘要：{memory}
群体归属：{group}
状态：{status}

你正在看直播。根据直播上下文决定你的行动。必须调用 submit_fan_profile_action 工具提交行动。""".format({
		"name": display_name,
		"core_label": core_label,
		"persona": persona_prompt,
		"speech": speech_style,
		"relation": relationship_to_anchor,
		"memory": memory_summary,
		"group": primary_group_id,
		"status": OnlineStatus.keys()[online_status].to_lower(),
	})


func _register_audience_tool() -> void:
	_tools.clear()
	var tool := SubmitFanProfileActionTool.new(_on_fan_tool_action)
	_tools.append(tool)


func _on_fan_tool_action(action: FanAction) -> void:
	_pending_tool_action = action


func _action_to_result(action: FanAction) -> AudienceEventResult:
	match action.action_type:
		"message":
			return AudienceEventResult.fan_profile_message(display_name, action.message, fan_id, message_priority, is_core_fan)
		"gift":
			return AudienceEventResult.fan_profile_gift(display_name, action.message, fan_id, action.gift_id, action.amount_intent, message_priority)
		"sc":
			return AudienceEventResult.fan_profile_sc(display_name, action.message, fan_id, action.amount_intent, message_priority)
		"follow":
			return AudienceEventResult.fan_profile_follow(display_name, action.message, fan_id, message_priority)
		_:
			return AudienceEventResult.fan_profile_message(display_name, action.message, fan_id, message_priority, is_core_fan)


func _apply_memory_update(update_text: String) -> void:
	if update_text.strip_edges().is_empty():
		return
	if memory_summary.is_empty():
		memory_summary = update_text
	else:
		memory_summary += "\n" + update_text


func _apply_status_change(change: String) -> void:
	match change:
		"go_lurking":
			if online_status == OnlineStatus.ACTIVE:
				online_status = OnlineStatus.LURKING
		"leave_stream":
			online_status = OnlineStatus.OFFLINE


func _record_tool_failure(message: String) -> void:
	tool_failure_count += 1
	_tool_failure_backoff_until_msec = Time.get_ticks_msec() + int(tool_failure_backoff_seconds * 1000.0)
	push_warning("FanProfileCharacter[%s] tool failure: %s (count: %d)" % [fan_id, message, tool_failure_count])


## 重算 CoreFan 分数。
func update_core_fan_status(scorer: CoreFanScorer, now_seconds: float) -> void:
	var was_core := is_core_fan
	core_fan_score = scorer.calculate_score(self)
	is_core_fan = scorer.is_core_fan(self, now_seconds)
	if is_core_fan != was_core:
		last_core_fan_change_at = now_seconds
```

- [ ] **Step 1:** 创建 `FanProfileCharacter.gd`
- [ ] **Step 2:** Commit: `feat: add FanProfileCharacter with online status and CoreFan`

---

### Task 11: AudienceEventResult 新增工厂方法

**Files:**
- Modify: `script/audience/events/AudienceEventResult.gd`

新增 `fan_profile_message`、`fan_profile_sc`、`fan_profile_gift`、`fan_profile_follow` 四个工厂方法。这些方法产出的 metadata 使用 `viewer_role = "fan_profile"` 和 `is_core_fan` 字段，替代旧 `ranked_viewer_*` 方法中的 `viewer_role = "ranked_viewer"`。

```gdscript
## 创建 FanProfile 普通消息结果。
static func fan_profile_message(user: String, message: String, id: String, message_priority: int, is_core_fan: bool = false) -> AudienceEventResult:
	var result := AudienceEventResult.new()
	result.result_type = "fan_profile_message"
	result.viewer_name = user
	result.text = message
	result.viewer_id = id
	result.priority = message_priority
	result.metadata = {
		"type": "fan_profile_intent",
		"fan_id": id,
		"viewer_role": "fan_profile",
		"is_core_fan": is_core_fan,
	}
	return result


## 创建 FanProfile Super Chat 结果。
static func fan_profile_sc(user: String, message: String, id: String, amount_intent: int, message_priority: int) -> AudienceEventResult:
	var result := fan_profile_message(user, message, id, message_priority)
	result.result_type = "sc"
	result.amount = amount_intent
	result.metadata["type"] = "fan_profile_intent"
	result.metadata["action_type"] = "sc"
	result.metadata["amount_intent"] = amount_intent
	return result


## 创建 FanProfile 礼物结果。
static func fan_profile_gift(user: String, message: String, id: String, gift: String, amount_intent: int, message_priority: int) -> AudienceEventResult:
	var result := fan_profile_message(user, message, id, message_priority)
	result.result_type = "gift"
	result.gift_id = gift
	result.amount = amount_intent
	result.metadata["type"] = "fan_profile_intent"
	result.metadata["action_type"] = "gift"
	result.metadata["gift_id"] = gift
	result.metadata["amount_intent"] = amount_intent
	return result


## 创建 FanProfile 关注结果。
static func fan_profile_follow(user: String, message: String, id: String, message_priority: int) -> AudienceEventResult:
	var result := fan_profile_message(user, message, id, message_priority)
	result.result_type = "follow"
	result.metadata["type"] = "fan_profile_intent"
	result.metadata["action_type"] = "follow"
	return result
```

- [ ] **Step 1:** 在 AudienceEventResult.gd 添加四个 fan_profile 工厂方法
- [ ] **Step 2:** Commit: `feat: add fan_profile factory methods to AudienceEventResult`

---

### Task 12: FanProfileManager

**Files:**
- Create: `script/audience/fans/FanProfileManager.gd`

FanProfileManager 替代 RankedViewerManager。新增在线状态管理、CoreFan 评分调度、群体聚合统计。

```gdscript
## FanProfile 生命周期管理器。
## 管理所有 FanProfileCharacter 实例，包括静态加载和动态生成。
## 负责在线状态聚合、CoreFan 评分和候选池选择。
## 编辑器中通过 Inspector 暴露粉丝列表和创建按钮。
@tool
class_name FanProfileManager
extends Node

const AudienceModelSelectorScript := preload("res://script/audience/AudienceModelSelector.gd")

signal audience_result_ready(result: AudienceEventResult)

## 静态粉丝档案列表。Inspector 中直接编辑，支持拖拽 .tres 或通过创建按钮新增。
@export var fan_profiles: Array[FanProfileResource] = []

## 编辑器按钮：创建模板粉丝档案。点击后生成默认 FanProfileResource 并保存为 .tres。
@export_tool_button("Create Fan Profile", "Add") var _create_fan_action: Callable = _on_create_fan_profile

## 运行时实例
var _characters: Dictionary = {}  # fan_id -> FanProfileCharacter
var _core_fan_scorer: CoreFanScorer = CoreFanScorer.new()
var _dynamic_id_counter: int = 0
var _archived_dynamic_profiles: Array[FanProfileResource] = []

## 在线状态聚合
var group_online_counts: Dictionary = {}  # group_id -> int
var group_active_counts: Dictionary = {}  # group_id -> int


## 加载 fan_profiles 数组中的所有资源并创建运行时角色。
func load_profiles() -> void:
	for child: Node in get_children():
		child.queue_free()
	_characters.clear()
	for profile in fan_profiles:
		if profile == null or profile.fan_id.is_empty():
			continue
		var character := FanProfileCharacter.new()
		character.load_from_resource(profile)
		character.core_fan_scorer = _core_fan_scorer
		AudienceModelSelectorScript.apply_to_character(character, profile.min_performance_level)
		_characters[profile.fan_id] = character
		character.audience_result_ready.connect(_on_character_result_ready)
		add_child(character)
	_recalculate_group_counts()


## 编辑器回调：创建模板 FanProfileResource 并保存为 .tres 文件。
func _on_create_fan_profile() -> void:
	if not Engine.is_editor_hint():
		return
	var index := _find_next_fan_index()
	var profile := FanProfileResource.new()
	profile.fan_id = "fan_%03d" % index
	profile.display_name = "新粉丝"
	profile.primary_group_id = "dialogue_fans"
	profile.persona_prompt = "一个普通的直播观众"
	profile.speech_style = "随意、简短"
	profile.relationship_to_anchor = "路人观众，刚开始看直播"
	profile.profile_persistence = FanProfileResource.Persistence.PERSISTENT
	# 保存为 .tres 文件
	var save_path := "res://resources/audience/fans/fan_%03d.tres" % index
	var err := ResourceSaver.save(profile, save_path)
	if err == OK:
		fan_profiles.append(profile)
		print("FanProfileManager: 已创建 %s" % save_path)
	else:
		push_error("FanProfileManager: 保存失败 %s (error %d)" % [save_path, err])


## 查找下一个可用 fan_XXX 编号，避免删除资源后重名。
func _find_next_fan_index() -> int:
	var used: Dictionary = {}
	for profile in fan_profiles:
		if profile == null:
			continue
		var id := profile.fan_id
		if id.begins_with("fan_"):
			used[int(id.trim_prefix("fan_"))] = true
	var index := 1
	while used.has(index):
		index += 1
	return index


## 提交事件到指定粉丝。
func submit_to_fan(fan_id: String, event: AudienceEvent, budget_labels: Dictionary, priority: int = -1) -> void:
	var character := get_character(fan_id)
	if character == null:
		return
	character.submit_audience_event(event, budget_labels, priority)


## 获取指定粉丝角色。
func get_character(fan_id: String) -> FanProfileCharacter:
	return _characters.get(fan_id) as FanProfileCharacter


## 获取所有在线（非 offline）粉丝。
func get_online_fans() -> Array[FanProfileCharacter]:
	var result: Array[FanProfileCharacter] = []
	for character in _characters.values():
		if character.online_status != FanProfileCharacter.OnlineStatus.OFFLINE:
			result.append(character)
	return result


## 获取所有活跃粉丝。
func get_active_fans() -> Array[FanProfileCharacter]:
	var result: Array[FanProfileCharacter] = []
	for character in _characters.values():
		if character.online_status == FanProfileCharacter.OnlineStatus.ACTIVE:
			result.append(character)
	return result


## 选择 FanProfile 候选池（从 active 粉丝中选取）。
func select_candidates(max_count: int) -> Array[FanProfileCharacter]:
	var active := get_active_fans()
	if active.size() <= max_count:
		return active
	# 按 core_fan_score 降序排列，优先高分
	active.sort_custom(func(a, b): return a.core_fan_score > b.core_fan_score)
	return active.slice(0, max_count)


## 添加动态生成的 FanProfile。
func add_dynamic_fan(resource: FanProfileResource) -> FanProfileCharacter:
	_dynamic_id_counter += 1
	if resource.fan_id.is_empty():
		resource.fan_id = "dynamic_%03d" % _dynamic_id_counter
	var character := FanProfileCharacter.new()
	character.load_from_resource(resource)
	character.core_fan_scorer = _core_fan_scorer
	AudienceModelSelectorScript.apply_to_character(character, resource.min_performance_level)
	character.online_status = FanProfileCharacter.OnlineStatus.ACTIVE
	character.entered_at = Time.get_ticks_msec() / 1000.0
	character.last_active_at = character.entered_at
	_characters[resource.fan_id] = character
	character.audience_result_ready.connect(_on_character_result_ready)
	add_child(character)
	_recalculate_group_counts()
	return character


## 从 user:// 存档加载上场升级为 persistent 的动态 FanProfile。
func load_archived_fans(archive_path: String) -> void:
	if not FileAccess.file_exists(archive_path):
		return
	var file := FileAccess.open(archive_path, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not (parsed is Array):
		return
	for item: Variant in parsed:
		if not (item is Dictionary):
			continue
		var resource := FanProfileResource.new()
		resource.fan_id = str(item.get("fan_id", ""))
		resource.display_name = str(item.get("display_name", ""))
		resource.primary_group_id = str(item.get("primary_group_id", ""))
		resource.group_affinities = item.get("group_affinities", {})
		resource.persona_prompt = str(item.get("persona_prompt", ""))
		resource.speech_style = str(item.get("speech_style", ""))
		resource.relationship_to_anchor = str(item.get("relationship_to_anchor", ""))
		resource.memory_summary = str(item.get("memory_summary", ""))
		resource.anchor_loyalty = float(item.get("anchor_loyalty", 0.3))
		resource.anchor_affinity = float(item.get("anchor_affinity", 0.2))
		resource.profile_persistence = FanProfileResource.Persistence.PERSISTENT
		if not resource.fan_id.is_empty():
			_archived_dynamic_profiles.append(resource)
			add_dynamic_fan(resource)


## 将满足升级条件的动态 FanProfile 写入 user:// 存档，而不是改写 .tres 预制资源。
func archive_persistent_fans(archive_path: String) -> void:
	var payload: Array[Dictionary] = []
	for character: FanProfileCharacter in _characters.values():
		if character.profile_persistence != FanProfileResource.Persistence.PERSISTENT:
			continue
		if not character.fan_id.begins_with("dynamic_"):
			continue
		payload.append({
			"fan_id": character.fan_id,
			"display_name": character.display_name,
			"primary_group_id": character.primary_group_id,
			"group_affinities": character.group_affinities,
			"persona_prompt": character.persona_prompt,
			"speech_style": character.speech_style,
			"relationship_to_anchor": character.relationship_to_anchor,
			"memory_summary": character.memory_summary,
			"anchor_loyalty": character.anchor_loyalty,
			"anchor_affinity": character.anchor_affinity,
		})
	var file := FileAccess.open(archive_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(payload))


## 更新所有粉丝的 CoreFan 状态。
func update_core_fan_statuses(now_seconds: float) -> void:
	for character in _characters.values():
		character.update_core_fan_status(_core_fan_scorer, now_seconds)


## 重算群体在线统计。
func _recalculate_group_counts() -> void:
	group_online_counts.clear()
	group_active_counts.clear()
	for character in _characters.values():
		if character.online_status == FanProfileCharacter.OnlineStatus.OFFLINE:
			continue
		var gid := character.primary_group_id
		group_online_counts[gid] = group_online_counts.get(gid, 0) + 1
		if character.online_status == FanProfileCharacter.OnlineStatus.ACTIVE:
			group_active_counts[gid] = group_active_counts.get(gid, 0) + 1


func _on_character_result_ready(result: AudienceEventResult) -> void:
	_recalculate_group_counts()
	audience_result_ready.emit(result)
```

- [ ] **Step 1:** 创建 `FanProfileManager.gd`
- [ ] **Step 2:** 实现 `load_archived_fans()` 和 `archive_persistent_fans()`，满足 spec 的动态 persistent FanProfile 存档要求
- [ ] **Step 3:** Commit: `feat: add FanProfileManager with online aggregation and CoreFan`

---

## Phase 3: Group 工具增强

### Task 13: 更新 SubmitAudienceGroupReactionTool

**Files:**
- Modify: `script/audience/tools/SubmitAudienceGroupReactionTool.gd`

新增 `fan_activation`（粉丝唤醒意图）和 `satisfaction_delta`、`topic_shift`（群体状态增量）参数。这些字段由 Group LLM 输出，由 AudienceGroupCharacter 解析并传递给 AudienceDirector。

新增的参数定义：

```text
fan_activation:
  type: object
  properties:
    intent: enum [none, wake_existing, need_new_fan]
    target_affinity: string - 目标唤醒粉丝的群体亲和倾向
    count: integer - 建议唤醒或新增数量
    reason: string
  required: [intent]

satisfaction_delta: enum [up, same, down]
topic_shift: string - 群体话题方向微调
```

在 `execute()` 中，将 `fan_activation`、`satisfaction_delta`、`topic_shift` 存入 result.metadata：

```gdscript
# 在 execute() 中追加
result.metadata["fan_activation"] = args.get("fan_activation", {"intent": "none"})
result.metadata["satisfaction_delta"] = str(args.get("satisfaction_delta", "same"))
result.metadata["topic_shift"] = str(args.get("topic_shift", ""))
```

当前 `SubmitAudienceGroupReactionTool` 直接在 `_init()` 中设置 `parameters` 字典，没有 `_build_tool_definition()`。执行时在 `_init()` 的 `parameters.properties` 和 `required` 中加入新参数，并在 `execute()` 里透传 metadata。

- [ ] **Step 1:** 在 `SubmitAudienceGroupReactionTool.gd` 的 `_init()` 参数 schema 中添加新参数
- [ ] **Step 2:** 在 `execute()` 中将新参数写入 result.metadata
- [ ] **Step 3:** Commit: `feat: add fan_activation and group_state_delta to group reaction tool`

---

### Task 14: 更新 AudienceGroupCharacter

**Files:**
- Modify: `script/audience/groups/AudienceGroupCharacter.gd`

适配新工具输出。在 `_on_complete()` 中，将 metadata 里的 `fan_activation` 传递给 result。system prompt 更新，提示 LLM 使用新的 `fan_activation` 和 `satisfaction_delta` 参数。

关键变更：

1. 新增 `@export var fan_activation_policy: String = "moderate"`、`@export var crowd_voice_prompt: String = ""`，迁移时可保留 `preference_prompt` 兼容旧资源。
2. `_build_system_prompt()` 中增加 fan_activation_policy 提示，要求 CrowdVoice 默认 `anchor_trigger=false`。
3. `_on_complete()` 中从 tool result metadata 提取 fan_activation 并附加到最终 emit 的 result 中。
4. 新增 `group_id` getter 供 AudienceGroupManager 聚合使用。

- [ ] **Step 1:** 更新 `_build_system_prompt()` 包含 fan_activation_policy
- [ ] **Step 2:** 更新 `_on_complete()` 透传 fan_activation metadata
- [ ] **Step 3:** 更新 `AudienceGroupManager.load_profiles()`，将 `group_identity_prompt` / `crowd_voice_prompt` / `fan_activation_policy` 写入角色；旧字段保留 fallback
- [ ] **Step 4:** Commit: `feat: update AudienceGroupCharacter for fan_activation output`

---

### Task 15: 更新 AudienceGroupManager

**Files:**
- Modify: `script/audience/groups/AudienceGroupManager.gd`

保留 `@export var group_profiles` 导出数组模式，新增 `@export_tool_button` 创建按钮。新增 `get_groups_with_online_fans()` 聚合方法。

```gdscript
@tool

## 编辑器按钮：创建模板群体档案。
@export_tool_button("Create Group Profile", "Add") var _create_group_action: Callable = _on_create_group_profile

## 编辑器回调：创建模板 AudienceGroupProfileResource 并保存为 .tres。
func _on_create_group_profile() -> void:
	if not Engine.is_editor_hint():
		return
	var group_id := "new_group_%d" % (group_profiles.size() + 1)
	var profile := AudienceGroupProfileResource.new()
	profile.group_id = group_id
	profile.display_name = "新观众群体"
	profile.group_identity_prompt = "一个观众群体的集体意识"
	profile.crowd_voice_prompt = "刷屏、跟风、起哄"
	var save_path := "res://resources/audience/groups/%s.tres" % group_id
	var err := ResourceSaver.save(profile, save_path)
	if err == OK:
		group_profiles.append(profile)
		print("AudienceGroupManager: 已创建 %s" % save_path)
	else:
		push_error("AudienceGroupManager: 保存失败 %s (error %d)" % [save_path, err])

## 获取有在线粉丝的群体 ID 列表。
func get_groups_with_online_fans(fan_manager: FanProfileManager) -> Array[String]:
	var result: Array[String] = []
	for profile in group_profiles:
		if profile == null: continue
		var group_id := profile.group_id
		if group_id.is_empty(): continue
		if fan_manager.group_online_counts.get(group_id, 0) > 0:
			result.append(group_id)
	return result
```

- [ ] **Step 1:** 新增 `@tool`、`@export_tool_button` 和创建回调
- [ ] **Step 2:** 新增 `get_groups_with_online_fans()` 方法
- [ ] **Step 3:** Commit: `feat: add tool button and online aggregation to AudienceGroupManager`

---

## Phase 4: 生命周期与动态生成

### Task 16: GenerateFanProfileTool

**Files:**
- Create: `script/audience/tools/GenerateFanProfileTool.gd`

动态 FanProfile 生成工具。由 DynamicFanGenerator 使用，LLM 通过此工具输出生成粉丝的字段。

```gdscript
class_name GenerateFanProfileTool
extends LLMTool

const TOOL_NAME: String = "generate_fan_profile"
const STRICT_SCHEMA: bool = true

var _on_profile_ready: Callable = Callable()


func _init(on_profile_ready: Callable = Callable()) -> void:
	_on_profile_ready = on_profile_ready
	name = TOOL_NAME
	description = "生成一个动态 FanProfile 的人设字段。钱包、fan_id 和持久化状态由系统补全。"
	strict = STRICT_SCHEMA
	parameters = _build_tool_definition()


func execute(args: Dictionary) -> String:
	var display_name := str(args.get("display_name", ""))
	var persona := str(args.get("persona", ""))
	var speech_style := str(args.get("speech_style", ""))
	var primary_group_id := str(args.get("primary_group_id", ""))
	var group_affinities: Dictionary = {}
	var raw_affinities = args.get("group_affinities", {})
	if raw_affinities is Dictionary:
		for key in raw_affinities:
			group_affinities[str(key)] = clampf(float(raw_affinities[key]), 0.0, 1.0)
	var relationship := str(args.get("relationship_to_anchor", ""))
	var reason := str(args.get("reason", ""))

	if display_name.is_empty() or persona.is_empty() or primary_group_id.is_empty():
		return "错误：display_name、persona 和 primary_group_id 不能为空"

	var result := {
		"display_name": display_name,
		"persona": persona,
		"speech_style": speech_style,
		"primary_group_id": primary_group_id,
		"group_affinities": group_affinities,
		"relationship_to_anchor": relationship,
		"reason": reason,
	}
	if _on_profile_ready.is_valid():
		_on_profile_ready.call(result)
	return "粉丝档案已生成"


func _build_tool_definition() -> Dictionary:
	return {
		"type": "object",
		"additionalProperties": false,
		"properties": {
			"display_name": {
				"type": "string",
				"description": "粉丝的显示昵称，2-8 个字符，要像一个真实直播观众。"
			},
			"persona": {
				"type": "string",
				"description": "粉丝的人格描述，包括性格特点、看直播的习惯和动机。"
			},
			"speech_style": {
				"type": "string",
				"description": "说话风格描述，包括常用语气、句式和口头禅。"
			},
			"primary_group_id": {
				"type": "string",
				"description": "主要所属群体 ID，如 girlfriend_fans、cp_fans、gameplay_fans、dialogue_fans、meme_fans、data_support_fans、critical_fans。"
			},
			"group_affinities": {
				"type": "object",
				"additionalProperties": {"type": "number"},
				"description": "群体亲和度映射，键为 group_id，值为 0.0-1.0 的权重。主群体应最高。"
			},
			"relationship_to_anchor": {
				"type": "string",
				"description": "与主播的初始关系描述，通常较低。"
			},
			"reason": {
				"type": "string",
				"description": "为什么生成这个粉丝，以及她/他应该带来什么直播间效果。"
			},
		},
		"required": ["display_name", "persona", "speech_style", "primary_group_id", "group_affinities", "reason"],
	}
```

- [ ] **Step 1:** 创建 `GenerateFanProfileTool.gd`
- [ ] **Step 2:** Commit: `feat: add GenerateFanProfileTool for dynamic fan generation`

---

### Task 17: DynamicFanGenerator

**Files:**
- Create: `script/audience/fans/DynamicFanGenerationCharacter.gd`
- Create: `script/audience/fans/DynamicFanGenerator.gd`

DynamicFanGenerator 使用 LLM 生成新 FanProfile。由于 `BaseAICharacter` 是 `@abstract`，不得直接 `BaseAICharacter.new()`。先创建具体子类 `DynamicFanGenerationCharacter` 负责工具注册和完成信号，再由 `DynamicFanGenerator` 持有临时角色并把工具输出转换为 `FanProfileResource`。

`DynamicFanGenerationCharacter.gd`:

```gdscript
## 动态 FanProfile 生成专用 LLM 角色。
@tool
class_name DynamicFanGenerationCharacter
extends BaseAICharacter

signal profile_generated(profile_data: Dictionary)

var _pending_profile: Dictionary = {}


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	system_prompt = "你是直播间观众生成器。你必须调用 generate_fan_profile 工具提交新粉丝档案。"
	remove_tool(GenerateFanProfileTool.TOOL_NAME)
	register_tool(GenerateFanProfileTool.new(Callable(self, "_on_profile_generated")))
	super._ready()


func request_profile(prompt: String, priority: int = 0) -> void:
	_pending_profile = {}
	send_message(prompt, priority, false, true)


func _on_profile_generated(profile_data: Dictionary) -> void:
	_pending_profile = profile_data


func _on_complete(full_text: String, finish_reason: String, usage: Dictionary) -> void:
	super._on_complete(full_text, finish_reason, usage)
	if _pending_profile.is_empty():
		if LLM.log_level >= LLM.LogLevel.SIMPLE:
			print("[动态粉丝生成] LLM 未调用工具 | finish_reason=%s | output=%s" % [finish_reason, full_text.left(120)])
		profile_generated.emit({})
		return
	profile_generated.emit(_pending_profile)


func _on_error(msg: String) -> void:
	super._on_error(msg)
	if LLM.log_level >= LLM.LogLevel.SIMPLE:
		print("[动态粉丝生成] %s" % msg)
	profile_generated.emit({})
```

`DynamicFanGenerator.gd`:

```gdscript
## LLM 驱动的动态 FanProfile 生成器。
## 由 FanProfileManager 在候选池不足时调用。
## 系统补全 fan_id、wallet 和初始关系值，LLM 只生成人设相关字段。
class_name DynamicFanGenerator
extends Node

signal generation_completed(resource: FanProfileResource)

var _temp_character: DynamicFanGenerationCharacter = null
var _pending_group_context: Dictionary = {}


## 请求生成一个新的 FanProfile。
## [param group_context] 触发生成的群体上下文（group_id、已有粉丝数等）。
## [param livestream_context] 当前直播间状态摘要。
## 异步：完成后通过 generation_completed 信号返回结果。
func request_generation(group_context: Dictionary, livestream_context: String) -> void:
	_cleanup_temp_character()
	_pending_group_context = group_context.duplicate(true)
	_temp_character = DynamicFanGenerationCharacter.new()
	_temp_character.name = "TempFanGen"
	_temp_character.profile_generated.connect(_on_profile_generated, Object.CONNECT_ONE_SHOT)
	add_child(_temp_character)
	_temp_character.request_profile(_build_generation_prompt(group_context, livestream_context))


## BaseAICharacter 工具回调：LLM 调用了 generate_fan_profile 工具。
func _on_profile_generated(profile_data: Dictionary) -> void:
	_cleanup_temp_character()
	if profile_data.is_empty():
		generation_completed.emit(null)
		return

	var resource := FanProfileResource.new()
	resource.display_name = profile_data.get("display_name", "")
	resource.persona_prompt = profile_data.get("persona", "")
	resource.speech_style = profile_data.get("speech_style", "")
	resource.primary_group_id = profile_data.get("primary_group_id", "")
	resource.group_affinities = profile_data.get("group_affinities", {})
	resource.relationship_to_anchor = profile_data.get("relationship_to_anchor", "")
	resource.profile_persistence = FanProfileResource.Persistence.SESSION_ONLY
	resource.anchor_loyalty = 0.2
	resource.anchor_affinity = 0.1
	_set_default_wallet(resource, _pending_group_context)
	resource.memory_summary = "本场直播中被 %s 群体氛围带入直播间。" % resource.primary_group_id
	generation_completed.emit(resource)


func _build_generation_prompt(group_context: Dictionary, livestream_context: String) -> String:
	return """你是一个直播间观众生成器。根据当前直播状态和群体信息，生成一个新的观众粉丝档案。

当前直播状态：{context}
群体信息：{group}

要求：
- 生成一个真实感强的粉丝
- 性格和说话风格要符合主要所属群体的特征
- 群体亲和度要合理（主群体最高）
- 初始关系通常较低

必须调用 generate_fan_profile 工具提交结果。""".format({
		"context": livestream_context,
		"group": JSON.stringify(group_context),
	})


func _set_default_wallet(resource: FanProfileResource, group_context: Dictionary) -> void:
	var spending_power := clampf(float(group_context.get("spending_power", 0.35)), 0.0, 1.0)
	var average_budget := int(group_context.get("average_disposable_budget", int(lerpf(80.0, 600.0, spending_power))))
	var variance := int(maxi(average_budget / 3, 20))
	resource.income_level = "normal"
	if spending_power >= 0.7:
		resource.income_level = "high"
	elif spending_power <= 0.25:
		resource.income_level = "low"
	resource.disposable_budget = maxi(randi_range(average_budget - variance, average_budget + variance), 20)
	resource.session_budget = resource.disposable_budget
	resource.monthly_spend_limit = resource.disposable_budget * 3
	resource.base_tip_unit = 10
	resource.preferred_gift_ids = ["heart", "star"]
	resource.max_single_sc = 100


func _cleanup_temp_character() -> void:
	if _temp_character == null:
		return
	_temp_character.queue_free()
	_temp_character = null
```

**集成说明：** DynamicFanGenerator 使用具体 `DynamicFanGenerationCharacter` 作为临时子节点，复用 `BaseAICharacter` 的工具调用、错误处理和历史管理。FanProfileManager 将 DynamicFanGenerator 作为子节点添加，通过 `generation_completed` 信号接收生成结果。

- [ ] **Step 1:** 创建 `DynamicFanGenerationCharacter.gd`
- [ ] **Step 2:** 创建 `DynamicFanGenerator.gd`
- [ ] **Step 3:** Run: `/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" --import`
- [ ] **Step 4:** Expected: import 不出现 `Cannot instantiate abstract class BaseAICharacter` 或新脚本 parse error
- [ ] **Step 5:** Commit: `feat: add DynamicFanGenerator with concrete BaseAICharacter subclass`

---

## Phase 5: 编排重写

### Task 18: AudienceDirector 重写

**Files:**
- Modify: `script/audience/AudienceDirector.gd`

这是最大的改动。AudienceDirector 从单管线改为三路径编排，集成 LLM 预算、生命周期和在线状态管理。

执行时不要一次性重写整个文件。按下面 5 个 checkpoint 分批完成，每个 checkpoint 都要 import 一次，避免同时引入命名迁移、生命周期和调度逻辑造成不可定位的 parse/runtime 错误。

```text
18A 兼容接线：新增 fan_profile_manager，同时保留 ranked_viewer_manager fallback。
18B 元数据迁移：_get_fan_profile() / _validate_result_for_publish() / _build_publish_metadata() 支持 fan_profile。
18C 生命周期：新增 WARMUP / RUNNING / TEARDOWN 状态机，但先保持原 tick 行为可用。
18D 周期调度：接入预算、online 状态、CrowdVoice 立即发布、FanProfile 候选触发。
18E 回流收尾：receive_anchor_reply() 状态更新、CoreFan 重算、begin_teardown()、持久化归档。
```

关键变更清单：

1. **替换 RankedViewerManager 为 FanProfileManager**
   - `group_manager` 保留
   - `ranked_viewer_manager` → `fan_profile_manager: FanProfileManager`
   - 更新 `_ready()` 中的初始化
   - `_ready()` 在加载静态 `fan_profiles` 后调用 `fan_profile_manager.load_archived_fans(session_config.lifecycle.dynamic_fan_archive_path)`，把上场升级为 persistent 的动态 FanProfile 带回本场

2. **新增生命周期状态机**
   ```gdscript
   enum LifecyclePhase { WARMUP, RUNNING, TEARDOWN }
   var _lifecycle_phase: LifecyclePhase = LifecyclePhase.WARMUP
   var _warmup_tick_count: int = 0
   ```

3. **新增 LLM 调用预算追踪**
   ```gdscript
   var _llm_calls_this_tick: int = 0
   var _group_calls_this_tick: int = 0
   var _fan_calls_this_tick: int = 0
   var _dynamic_gen_this_tick: int = 0
   ```

4. **拆分 `_on_tick()` 为三条路径**
   - `_on_tick()` 根据生命周期阶段分发：
     - WARMUP → `_tick_warmup()`
     - RUNNING → `_tick_running()`
     - TEARDOWN → 不触发 tick
   - `_tick_running()` 实现周期调度路径：
     1. 重置 tick 预算
     2. 更新在线状态（进退场）
     3. 选择受影响群体（只看有在线观众的）
     4. 触发 Group LLM（受预算限制）
     5. CrowdVoice 立即发布
     6. 选择 FanProfile 候选（受预算限制）
     7. 候选不足时触发动态生成
     8. 触发 FanProfile LLM
     9. 发布结果

5. **事件驱动路径**
   - 新增 `handle_external_event()` 方法
   - 跳过 Group LLM，直接触发目标 FanProfile 或进入主播队列
   - 不受 tick 预算限制

6. **回流路径更新**
   - `receive_anchor_reply()` 更新 FanProfile 而非 RankedViewer
   - 更新 CoreFan 分数
   - 更新 Group 的 topic_momentum、satisfaction

7. **CrowdVoice 立即发布**
   - Group LLM 完成后，CrowdVoice 部分直接发布
   - fan_activation 部分进入候选选择逻辑
   - group_state_delta 直接应用到 Group 状态

8. **buffer weight 集成**
   - `publish_result()` 中根据 `is_core_fan` 计算 buffer weight
   - 传递给 AnchorRuntime 的 `buffer_audience_event()`

9. **进退场事件注入 Group LLM 上下文**
   - `_tick_running()` 步骤 2 中，进退场事件作为字符串追加到 Group LLM 上下文
   - 例如："有个老粉（core_fan）刚进来"、"一个 meme_fans 粉丝离开了"
   - 实现方式：在构建 Group LLM event_context 时追加 `entry_exit_summary` 字段

10. **lurking 唤醒机制**
    - Group LLM 输出 `fan_activation.intent = "wake_existing"` 时，从 lurking 粉丝中选择匹配的粉丝唤醒为 active
    - 匹配逻辑：优先唤醒 `primary_group_id` 匹配目标亲和倾向的 lurking 粉丝
    - 唤醒后更新 `last_active_at`，重算 group counts

11. **active 衰减为 lurking**
    - `_tick_running()` 步骤 2 中，检查每个 active 粉丝的 `last_active_at`
    - 超过 `active_decay_seconds`（建议配置在 StreamLifecycleConfig 中，默认 120 秒）无互动的 active 粉丝退回 lurking
    - 重算 group counts

12. **下播收尾（teardown）**
    - 新增 `begin_teardown()` 方法，设置 `_lifecycle_phase = TEARDOWN`
    - 停止 tick 定时器
    - 等待进行中的 LLM 调用完成或超时
    - 评估动态 FanProfile 持久化：
      ```gdscript
      func _evaluate_persistence() -> void:
          var threshold := session_config.lifecycle.persistence_upgrade_threshold
          for character in fan_profile_manager._characters.values():
              if character.profile_persistence == FanProfileResource.Persistence.SESSION_ONLY:
                  if not character.memory_summary.is_empty() and character.anchor_loyalty >= threshold:
                      _archive_fan(character)
      ```
    - 调用 `FanProfileManager.archive_persistent_fans(session_config.lifecycle.dynamic_fan_archive_path)` 写入 `user://fan_archive.json`
    - 重置所有 Group 状态（topic_momentum、mood 不跨场保留）
    - 清理 session_only FanProfile

- [ ] **Step 1:** 18A 新增 `fan_profile_manager`、`_get_fan_profile()`、manager signal connect，保留 `ranked_viewer_manager` fallback，并在 `_ready()` 中加载 archived dynamic fans
- [ ] **Step 2:** Run: `/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" --import`
- [ ] **Step 3:** Expected: `AudienceDirector.gd` 无 parse error，旧 `RankedViewerManager` 路径仍可加载
- [ ] **Step 4:** Commit: `refactor: add FanProfile manager compatibility path`
- [ ] **Step 5:** 18B 更新 `_validate_result_for_publish()` 和 `_build_publish_metadata()`，消费校验读取 `FanWallet.clamp_action_amount()` 的 `valid/final_action_type/final_amount`
- [ ] **Step 6:** Run: focused audience GUT: `/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" -s addons/gut/gut_cmdln.gd -gdir=res://test/unit/audience -gexit`
- [ ] **Step 7:** Expected: fan_profile metadata 不破坏现有 ranked/group 测试；如需新增测试，放在 `test/unit/audience/`
- [ ] **Step 8:** Commit: `feat: publish FanProfile metadata through AudienceDirector`
- [ ] **Step 9:** 18C 新增生命周期状态机、warmup 计数和 teardown 入口，先不改变 `_try_dispatch_group_tick()` / `_try_dispatch_ranked_tick()` 的旧行为
- [ ] **Step 10:** Run import，Expected: 生命周期字段可被脚本加载，旧 tick 仍可启动
- [ ] **Step 11:** Commit: `feat: add audience lifecycle state machine`
- [ ] **Step 12:** 18D 接入 LLM tick 预算、online 状态聚合、CrowdVoice 立即发布、FanProfile 候选触发和动态生成预算
- [ ] **Step 13:** Run focused audience GUT + MCP `run_project` / `get_editor_logs`（如 MCP 暴露）；Expected: no null manager, no missing method, no abstract BaseAICharacter instantiate
- [ ] **Step 14:** Commit: `feat: orchestrate audience tick with FanProfile budget`
- [ ] **Step 15:** 18E 实现 `receive_anchor_reply()` 回流状态更新、CoreFan 重算、`begin_teardown()` 和 `_evaluate_persistence()`
- [ ] **Step 16:** Run import + focused audience GUT + coverage gate
- [ ] **Step 17:** Expected: 回流路径不触发新 LLM 调用，coverage gate 仍通过
- [ ] **Step 18:** Commit: `feat: complete FanProfile orchestration lifecycle`

---

### Task 19: AnchorRuntime buffer weight

**Files:**
- Modify: `script/livestream/AnchorRuntime.gd`

将 `audience_buffer` 从简单计数升级为加权累加。

当前逻辑（需替换）：
```gdscript
# buffer_audience_event() 中
_audience_buffer.append(...)
if _audience_buffer.size() >= audience_response_threshold:
    # 触发回应轮
```

新逻辑：
```gdscript
# 新增加权阈值追踪
var _audience_buffer_weight: float = 0.0

# buffer_audience_event() 中
var weight := _calculate_buffer_weight(metadata)
_audience_buffer_weight += weight
_audience_weighted_buffer.append({"user": user, "text": text, "metadata": metadata, "weight": weight})
if _audience_buffer_weight >= audience_buffer_weight_threshold:
    # 触发回应轮

# 权重计算
func _calculate_buffer_weight(metadata: Dictionary) -> float:
	var type := str(metadata.get("type", ""))
	var is_core := bool(metadata.get("is_core_fan", false))
	var action := str(metadata.get("action_type", ""))
	if type == "normal" or bool(metadata.get("atmosphere", false)):
		return 0.0
	if type == "fan_profile_intent":
		if is_core:
			if action == "sc" or action == "gift":
				return 3.0  # CoreFan 付费行动 = 高价值
			return 2.0  # CoreFan 普通消息
		return 1.0  # FanProfile light_action
	return 1.0
```

同时更新 `_consume_buffer_snapshot()` 清零 weight。

- [ ] **Step 1:** 新增 `_audience_buffer_weight` 和 `_calculate_buffer_weight()`
- [ ] **Step 2:** 更新 `buffer_audience_event()` 使用加权累加
- [ ] **Step 3:** 更新阈值判定从计数改为加权
- [ ] **Step 4:** 更新 `_consume_buffer_snapshot()` 清零 weight
- [ ] **Step 5:** Commit: `feat: upgrade AnchorRuntime audience buffer to weighted threshold`

---

### Task 20: LiveStream.gd 适配

**Files:**
- Modify: `script/livestream/LiveStream.gd`

适配新 metadata 格式。主要变更：

1. `_on_audience_event_received()` 中 `type == "fan_profile_intent"` 的处理逻辑（替代 `ranked_viewer_intent`）
2. 使用 `metadata.is_core_fan` 控制 UI 显示样式（核心粉丝弹幕可以用不同颜色）
3. 保留 `metadata.atmosphere` 的 atmosphere 逻辑不变

- [ ] **Step 1:** 在 `_on_audience_event_received()` 添加 `fan_profile_intent` 分支
- [ ] **Step 2:** 适配 CoreFan 弹幕样式
- [ ] **Step 3:** Commit: `feat: adapt LiveStream for fan_profile metadata format`

---

## Phase 6: 场景与资源集成

### Task 21: 场景节点更新

**Files:**
- Modify: `scene/LiveStream.tscn`

使用 Godot MCP Native 更新场景节点。变更：

1. 榜上观众管理器节点重命名为粉丝管理器
2. 脚本从 `RankedViewerManager` 改为 `FanProfileManager`
3. 资源数组从 `ranked_viewer_profiles` 改为 `fan_profiles`
4. 观众群体管理器的 `group_profiles` 更新为 7 个群体（移除 appearance.tres，新增 5 个）
5. AudienceDirector 的 session_config 保持

目标节点结构：

```text
观众事件 (Node) [AudienceEventHub]
└── 观众调度器 (Node) [AudienceDirector]
    ├── 观众群体管理器 (Node) [AudienceGroupManager]
    │   - group_profiles: [girlfriend_fans.tres, cp_fans.tres, gameplay.tres,
    │       dialogue.tres, meme_fans.tres, data_support_fans.tres, critical_fans.tres]
    │   - Inspector 中可见 [Create Group Profile] 按钮
    └── 粉丝管理器 (Node) [FanProfileManager]
        - fan_profiles: [fan_001.tres]
        - Inspector 中可见 [Create Fan Profile] 按钮
```

- [ ] **Step 1:** MCP: rename 榜上观众管理器 → 粉丝管理器
- [ ] **Step 2:** MCP: update 粉丝管理器 script to FanProfileManager
- [ ] **Step 3:** MCP: update 粉丝管理器 fan_profiles resource array
- [ ] **Step 4:** MCP: update 观众群体管理器 group_profiles
- [ ] **Step 5:** MCP: save scene
- [ ] **Step 6:** Commit: `feat: update LiveStream.tscn node structure for FanProfile`

---

### Task 22: 新建群体 .tres 资源

**Files:**
- Create: `resources/audience/groups/girlfriend_fans.tres`
- Create: `resources/audience/groups/cp_fans.tres`
- Create: `resources/audience/groups/meme_fans.tres`
- Create: `resources/audience/groups/data_support_fans.tres`
- Create: `resources/audience/groups/critical_fans.tres`
- Modify: `resources/audience/groups/dialogue.tres`（字段重命名）
- Modify: `resources/audience/groups/gameplay.tres`（字段重命名）
- Delete: `resources/audience/groups/appearance.tres`

每个新 .tres 需要根据 spec 中的群体定义填写 group_identity_prompt、crowd_voice_prompt、trigger_keywords 等字段。使用 Godot MCP Native 创建资源或手动编写 .tres 文本。

**girlfriend_fans.tres 参考结构：**
```ini
[gd_resource load_steps=2 format=3]
[ext_resource path="res://script/audience/resources/AudienceGroupProfileResource.gd" type="Script" id="1"]
[resource]
script = ExtResource("1")
group_id = "girlfriend_fans"
display_name = "女友粉"
group_identity_prompt = "你是一群女友粉的集体意识。你们重视与主播的陪伴感和独占感..."
crowd_voice_prompt = "刷'好甜'、'今天是你的'、'不许看别人'等占有力强的短句..."
activity = 0.6
satisfaction = 0.5
spending_power = 0.5
group_size = 400
parasocial_affinity = 0.5
mood = "excited"
topic_momentum = 0.4
fan_activation_policy = "aggressive"
trigger_keywords = ["甜", "陪伴", "独占"]
```

- [ ] **Step 1:** 创建 5 个新群体 .tres 文件
- [ ] **Step 2:** 更新 dialogue.tres 和 gameplay.tres 的字段名
- [ ] **Step 3:** 删除 appearance.tres
- [ ] **Step 4:** Commit: `feat: create new group profiles and remove appearance_fans`

---

### Task 23: 迁移 fan_001.tres

**Files:**
- Create: `resources/audience/fans/fan_001.tres`
- Delete: `resources/audience/ranked_viewers/fan_001.tres`

将 fan_001.tres 从 RankedViewerProfileResource 格式转换为 FanProfileResource 格式。字段映射：

```text
viewer_id → fan_id
persona_prompt → persona_prompt (保留)
speech_style → speech_style (保留)
relationship_to_anchor → relationship_to_anchor (保留)
新增: primary_group_id = "dialogue_fans"
新增: group_affinities = {"dialogue_fans": 0.8, "meme_fans": 0.3}
新增: anchor_loyalty = 0.6
新增: anchor_affinity = 0.4
新增: chat_influence = 0.5
新增: recognition_need = 0.3
新增: profile_persistence = PERSISTENT
Wallet 字段不变（income_level, disposable_budget 等）
```

- [ ] **Step 1:** 创建 `resources/audience/fans/fan_001.tres`
- [ ] **Step 2:** 删除 `resources/audience/ranked_viewers/fan_001.tres`
- [ ] **Step 3:** Commit: `feat: migrate fan_001.tres to FanProfileResource format`

---

### Task 24: 清理废弃文件

**Files:**
- Delete: `script/audience/ranked_viewers/RankedViewerManager.gd`
- Delete: `script/audience/ranked_viewers/RankedViewerCharacter.gd`
- Delete: `script/audience/ranked_viewers/RankedViewerWallet.gd`
- Delete: `script/audience/ranked_viewers/RankedViewerAction.gd`
- Delete: `script/audience/tools/SubmitRankedViewerActionTool.gd`
- Delete: `script/audience/resources/RankedViewerProfileResource.gd`

确认场景和所有引用已切换到新类后再执行删除。使用全局搜索确认无残留引用。

- [ ] **Step 1:** 全局搜索 `RankedViewer` 确认无残留引用
- [ ] **Step 2:** 删除 6 个废弃文件
- [ ] **Step 3:** MCP: run_project 验证无加载错误
- [ ] **Step 4:** Commit: `chore: remove deprecated RankedViewer classes`

---

### Task 25: 最终验证与运行检查

**Files:**
- Verify: `scene/LiveStream.tscn`
- Verify: `script/audience/`
- Verify: `script/livestream/AnchorRuntime.gd`
- Verify: `script/livestream/LiveStream.gd`
- Verify: `resources/audience/`

最终验收必须覆盖导入、测试、覆盖率、场景运行和日志。若 MCP 当前会话没有暴露 Godot 工具，记录 fallback 原因，并使用 headless import + GUT 作为最低验证。

- [ ] **Step 1:** Run import

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" --import
```

Expected: 无 `Parse Error`、`Cannot instantiate abstract class`、`Script inherits from native type` 相关错误。

- [ ] **Step 2:** Run focused audience suite

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" -s addons/gut/gut_cmdln.gd -gdir=res://test/unit/audience -gexit
```

Expected: audience 单元测试通过。若新增 FanProfile 测试，测试文件按模块放在 `test/unit/audience/fans/` 或对应子目录。

- [ ] **Step 3:** Run full GUT when focused suite passes

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" -s addons/gut/gut_cmdln.gd -gexit
```

Expected: full suite passes，或仅存在已确认的无关历史失败并在最终报告中写清楚 exact test name。

- [ ] **Step 4:** Run coverage gate

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" -s tools/test_coverage.gd
```

Expected: coverage remains `>= 90.0%` by project file-level coverage script.

- [ ] **Step 5:** MCP runtime smoke test

```text
MCP: open_scene res://scene/LiveStream.tscn
MCP: run_project
MCP: get_editor_logs
MCP: stop_project
```

Expected: `LiveStream.tscn` 启动后无 missing node、missing script、null manager、tool schema 或 LLM queue 相关 fatal error。

- [ ] **Step 6:** Commit final integration

```bash
git add docs/superpowers/plans/2026-05-17-audience-group-core-fan-plan.md script/audience script/livestream scene/LiveStream.tscn resources/audience test/unit/audience
git commit -m "feat: migrate audience system to FanProfile orchestration"
```

---

## Task 依赖关系

```text
Phase 1 (Task 1-8) → 无内部依赖，可并行
Phase 2 (Task 9-12) → 依赖 Phase 1
Phase 3 (Task 13-15) → 依赖 Phase 1
Phase 4 (Task 16-17) → 依赖 Task 9 (GenerateFanProfileTool)
Phase 5 (Task 18-20) → 依赖 Phase 2, 3, 4
Phase 6 (Task 21-24) → 依赖 Phase 5
Task 25 → 依赖 Phase 6
```

Phase 2 和 Phase 3 可以并行执行。Phase 4 依赖 Phase 2 的工具定义。

---

## Spec 覆盖检查

| Spec 章节 | 覆盖任务 |
|----------|---------|
| AudienceGroupProfile | Task 8, 22 |
| CrowdVoice | Task 13, 14, 18 |
| 观众在线与进退场 | Task 10, 12, 18 |
| FanProfile | Task 1, 10, 12 |
| FanProfile 来源（静态/动态） | Task 1, 12, 16, 17 |
| FanWallet | Task 2 |
| CoreFan 判定 | Task 4, 10, 12 |
| 直播生命周期 | Task 6, 18 |
| LLM 编排流程（三路径） | Task 18 |
| LLM 调用预算 | Task 5, 18 |
| 触发数量配置 | Task 7, 18 |
| 主播回应接入 | Task 19, 20 |
| 回流更新 | Task 18 |
| 迁移关系 | Task 21, 23, 24 |
