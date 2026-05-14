# LLM 观众 Agent 架构设计

## 目标

在现有 AI VTuber 直播系统中，将第一版单核心观众扩展为由 LLM 驱动的观众经营系统。第一版仍只做单场直播内结算，但需要让不同观众群体和榜上观众以不同身份参与直播，并明确哪些观众事件会触发主播回复。

数值、钱包、打赏公式、科研参数映射放在配套文档：`docs/superpowers/specs/2026-05-13-audience-economy-model-design.md`。

## 复用现有基础设施

项目已有可复用基建：

- `BaseAICharacter`：提供 `system_prompt`、`history`、`send_message()`、`switch_provider()`、`compress_history()` 和 LLM 请求回调。
- `LLMConnect`：全局 LLM 请求入口，已有并发限制和优先队列。
- `ProviderManager.ModelConfig.performance_level`：已有 1-5 模型性能等级。
- `BarrageHub`：统一汇聚 `barrage_received(user, text, metadata)`。
- `LiveStream`：已有 `normal`、`gift`、`sc`、`player`、`core_viewer` 等事件渲染路径。
- `CoreAudienceCharacter`：已证明观众角色可以继承 `BaseAICharacter` 并接入 `BarrageHub`。

设计约束：

- 不新增 LLM 客户端。
- 不新增模型等级体系。
- 不把公式系数、阈值或钱包内部数字交给 LLM。
- 具备独立 prompt、history、LLM 请求生命周期的观众对象必须继承 `BaseAICharacter`。

## 总体架构

```text
LiveStream / VtuberCharacter / 后续游戏系统
  -> AudienceEvent
  -> AudienceDirector
  -> AudienceGroupManager / RankedViewerManager
  -> AudienceGroupCharacter / RankedViewerCharacter
  -> BaseAICharacter.send_message(priority)
  -> LLMConnect 全局队列
  -> Agent 输出结构化 JSON
  -> AudienceDirector 解析、校验、结算
  -> StreamSessionStats 更新
  -> AudienceEventResult
  -> BarrageHub.barrage_received
  -> LiveStream 渲染或触发主播
```

`AudienceDirector` 是唯一调度入口。它负责接收直播事件、调用数值模型判断是否触发 LLM、选择观众角色、选择模型等级、解析 LLM 输出，并把合法结果转成直播事件。

LLM 只读取语义化上下文，例如“本次事件强度较高”“该观众预算紧张”“这次更偏向支持主播而不是展示身份”。LLM 不读取公式权重、阈值、原始预算数字或内部评分。

## 目录结构

```text
script/audience/
├── AudienceDirector.gd
├── session/
│   ├── StreamSessionStats.gd
│   └── StreamStatsSnapshot.gd
├── groups/
│   ├── AudienceGroupCharacter.gd
│   ├── AudienceGroupManager.gd
│   └── AudienceGroupProfile.gd
├── ranked_viewers/
│   ├── RankedViewerCharacter.gd
│   ├── RankedViewerManager.gd
│   ├── RankedViewerWallet.gd
│   └── RankedViewerAction.gd
└── events/
    ├── AudienceEvent.gd
    └── AudienceEventResult.gd
```

配置目录：

```text
config/audience/
├── groups.cfg
├── ranked_viewers.cfg
└── session.cfg
```

## 场景节点架构

新观众系统在 `scene/LiveStream.tscn` 中用节点表达运行时架构，不只依赖脚本字段。第一版推荐节点树：

```text
直播间 (LiveStream.gd)
├── Barrage (BarrageHub.gd)
│   ├── 本地模拟器 (LocalSimulator.gd)
│   └── 核心观众 (CoreAudienceCharacter.gd, legacy)
└── AudienceDirector (AudienceDirector.gd)
    ├── AudienceGroupManager (AudienceGroupManager.gd)
    └── RankedViewerManager (RankedViewerManager.gd)
```

`AudienceDirector` 是新系统的场景入口，两个 Manager 是它的子节点。Manager 在运行时从配置生成或持有对应的 `AudienceGroupCharacter` / `RankedViewerCharacter`，使场景树能直接观测“调度器 -> 群体池 / 榜上观众池”的架构。

场景信号连接应通过 Godot 编辑器或 Godot MCP Native 写入 `.tscn`，而不是只在 `_ready()` 中临时连接：

```text
Barrage.barrage_received -> 直播间._on_barrage_received
AudienceDirector.barrage_ready -> 直播间._on_audience_director_barrage_ready
虚拟主播.presentation_completed -> 直播间._on_vtuber_presentation_completed
虚拟主播.response_error -> 直播间._on_vtuber_response_error
```

如果当前 MCP wrapper 未暴露 `connect_signal` / `update_node_property`，实施时应记录工具缺口，并使用 Godot 编辑器或 Native MCP 完成信号绑定后再保存场景。不得把手写大段 `.tscn` 作为默认路径。

## 观众角色

### AudienceGroupCharacter

`AudienceGroupCharacter` 继承 `BaseAICharacter`，一个实例代表一种观众群体，例如颜值观众、对话观众、游戏观众。

它表示“群体意识”，不是单个用户。一次 LLM 输出代表该观众群体的一批反应。群体角色可以生成：

- 群体情绪变化。
- 样本弹幕。
- 关注意向。
- 小额礼物意向。
- 是否出现一个高价值代表问题。

默认群体：

| group_id | 名称 | 主要关注 |
| --- | --- | --- |
| `appearance` | 颜值观众 | Live2D、表情、动作、角色一致性 |
| `dialogue` | 对话观众 | 回复质量、陪伴感、接梗、记忆连续性 |
| `gameplay` | 游戏观众 | 操作、高光、失败、节目效果 |

### RankedViewerCharacter

`RankedViewerCharacter` 继承 `BaseAICharacter`，一个实例代表一个高消费榜上观众。

榜上观众拥有：

- 独立人格 prompt。
- 独立 `history`。
- 场内短期记忆和摘要。
- 钱包与消费习惯，由 `RankedViewerWallet` 管理。
- 发言、礼物、SC、关注等个人行动。

榜上观众是持久粉丝人格的第一版形态。第一版只在运行期使用长期记忆字段，不落盘。

## LLM 输出 JSON 协议

所有观众 LLM 输出必须是可解析 JSON，不接受自由文本作为协议数据。

`AudienceGroupCharacter` 输出：

```json
{
  "reaction_type": "silent | chat | follow | gift | mixed",
  "mood": "negative | neutral | positive | excited",
  "activity": "low | normal | high",
  "sample_messages": ["这个表情好可爱"],
  "representative_question": "",
  "reason": "Live2D 表现命中了颜值观众偏好"
}
```

`RankedViewerCharacter` 输出：

```json
{
  "action_type": "none | message | gift | sc | follow",
  "message": "",
  "gift_id": "",
  "amount_intent": 0,
  "sc_speech_act": "expressive | assertive | directive | commissive",
  "memory_update": "",
  "reason": ""
}
```

解析失败时，本轮结果丢弃，不生成伪事件，不更新 `StreamSessionStats`。

## 事件协议

`AudienceEvent` 是观众系统输入：

```text
event_type
timestamp
source
content_text
content_tags
intensity_label
anchor_reply_quality_label
live2d_appeal_label
avatar_performance_label
expertise_label
social_interaction_label
gameplay_score_label
target_group
metadata
```

注意：输入给 LLM 的事件只使用 label，不暴露原始评分和公式系数。原始数值只在 `AudienceDirector` 和数值模型内部使用。

典型事件：

```text
anchor_reply_completed
live2d_expression_changed
live2d_motion_played
game_highlight
game_fail
gift_received
sc_received
player_message
tick_30s
```

`AudienceEventResult` 是输出：

```text
result_type
viewer_name
text
amount
gift_id
priority
audience_group
viewer_id
spending_tier
reason
metadata
```

第一版输出类型：

```text
normal
follow
gift
sc
ranked_viewer_message
stat_update
```

## 主播触发协议

观众事件不默认触发主播 LLM。只有 `AudienceDirector` 可以设置：

```text
metadata.anchor_trigger = true
metadata.anchor_priority = int
metadata.anchor_reason = String
```

`LiveStream` 渲染事件后，只根据 `metadata.anchor_trigger == true` 入队主播：

```text
if metadata.anchor_trigger == true:
  _enqueue_llm(user, text, metadata.anchor_priority)
```

触发规则：

| 来源 | 默认触发主播 | 条件 |
| --- | --- | --- |
| 玩家输入 | 是 | 保持现有 `player` 最高优先级 |
| 榜上观众普通发言 | 是 | `RankedViewerCharacter` 输出 `message` 且通过校验 |
| 榜上观众 SC | 是 | `RankedViewerCharacter` 输出 `sc`，钱包校验通过 |
| 观众群体代表弹幕 | 否 | 只有被 Director 标记为高价值代表问题时触发 |
| 普通群体弹幕 | 否 | 只渲染，不进入主播 LLM |
| 关注事件 | 否 | 只更新关注数与系统提示 |
| 小额礼物 | 否 | 只渲染礼物与更新收入 |
| 账本更新 | 否 | 不进入 `BarrageHub` 或主播队列 |

主播回复完成后：

```text
VtuberCharacter.presentation_completed(full_text)
  -> LiveStream._on_vtuber_presentation_completed(full_text)
  -> AudienceDirector.receive_anchor_reply(full_text, active_anchor_context)
  -> AudienceDirector 生成 anchor_reply_completed 事件
  -> 更新相关 AudienceGroupCharacter 或 RankedViewerCharacter 的 history
  -> 根据节流规则触发下一轮观众反应
```

`BarrageHub.notify_anchor_reply(full_text)` 可保留给旧 `CoreAudienceCharacter` 兼容使用。新系统的回流入口应放在 `AudienceDirector`。

递归约束：

- 一个主播回复完成事件最多触发 1 个观众群体角色和 0-1 个榜上观众角色。
- 由 `anchor_reply_completed` 生成的普通群体弹幕默认不再次触发主播。
- Agent 自身不能直接设置 `anchor_trigger = true`。

## 模型等级与优先级

模型能力复用现有 `ProviderManager.ModelConfig.performance_level`。

| 场景 | performance_level |
| --- | --- |
| 背景群体反应、低强度 tick | 1-2 |
| 主要群体反应、小额礼物、关注倾向 | 3-4 |
| 榜上观众高额 SC、大额礼物、关系记忆更新 | 5 |

请求优先级复用 `BaseAICharacter.send_message(content, priority)` 与 `LLMConnect` 队列：

| 请求 | priority |
| --- | --- |
| 玩家输入 | 30 |
| 大额榜上观众决策 | 25 |
| 普通榜上观众决策 | 15 |
| 对话群体反应 | 8 |
| 颜值或游戏群体反应 | 5 |
| 背景 tick 群体反应 | 1 |

可以给 `ProviderManager` 增加按最低 `performance_level` 查找模型的轻量方法，但不得引入新的模型路由配置。

## 调用预算

为避免观众系统占满 `LLMConnect.max_concurrent=3`：

- 每个 30 秒窗口最多触发 1 次观众群体 LLM。
- 每个 30 秒窗口最多触发 1 次榜上观众 LLM。
- 玩家输入不受观众预算限制。
- 高优先级榜上观众请求不能抢占正在进行的主播回复，只能进入现有优先队列。

## CoreAudienceCharacter 迁移策略

第一版不删除现有 `CoreAudienceCharacter`。

实施时建议提供开关：

```text
legacy_core_audience_enabled=false
audience_economy_enabled=true
```

新系统启用时，旧核心观众默认停用，避免两个观众闭环同时触发主播。若需要兼容演示，可把旧核心观众视为一个 `RankedViewerCharacter` 的迁移来源，但不在第一版内强制完成迁移。

## 验收条件

- `AudienceGroupCharacter` 和 `RankedViewerCharacter` 都继承 `BaseAICharacter`。
- 观众角色通过 `send_message(priority)` 进入现有 LLM 队列。
- LLM 输入不包含公式系数、阈值或原始钱包数字。
- `AudienceDirector` 是唯一能设置 `anchor_trigger` 的节点。
- 榜上观众 SC 能触发主播回复。
- 普通群体弹幕、关注、小额礼物默认不触发主播。
- 新系统启用时不会与旧 `CoreAudienceCharacter` 同时递归触发主播。
