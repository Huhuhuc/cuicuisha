# 核心观众 Agent 与 BarrageHub 设计

## 目标

在现有 AI VTuber 直播系统中引入一个由 LLM 驱动的核心观众 Agent。核心观众会像真实观众一样生成弹幕，主播只回复核心观众和玩家输入。普通本地模拟弹幕保留为背景弹幕，不触发主播 LLM。

第一版只实现一个核心观众，短期记忆仅保留在运行期，不持久化。好感度机制不参与本设计。

## 现状

现有直播链路由 `LiveStream.gd` 直接连接 `LocalSimulator.barrage_received`，再通过 `_on_barrage_received()` 渲染 UI，并根据事件类型决定是否送入主播 LLM。

现有 AI 角色能力集中在 `BaseCharacterLLM.gd`：

- 持有 system prompt 和对话历史。
- 复用 `/root/LLM` 的 Provider、模型配置、请求队列。
- 处理流式 chunk、完成回调、错误回调和上下文压缩。

因此核心观众不应复制一套 LLM 管线，应继承 `BaseAICharacter`。

## 架构

新增一个弹幕域汇聚节点 `BarrageHub`，把本地模拟弹幕和 AI 核心观众收束到同一个场景子树下。

```text
LiveStream.tscn
├── 主布局 / UI
├── 虚拟主播: VtuberCharacter extends BaseAICharacter
├── Barrage: BarrageHub
│   ├── LocalSimulator extends BarrageSource
│   └── CoreAudienceCharacter extends BaseAICharacter
└── 弹幕飘屏层
```

职责边界：

- `LiveStream`：直播间编排器，负责 UI 渲染、主播回复队列、主播回复完成后的回调分发。
- `BarrageHub`：弹幕域编排器，负责连接所有弹幕生产者、统一转发弹幕事件、向 AI 观众广播主播回复。
- `LocalSimulator`：非 AI 背景弹幕源，负责生成普通背景弹幕、礼物或 SC 事件。
- `CoreAudienceCharacter`：AI 核心观众，继承 `BaseAICharacter`，负责根据主播回复和短期记忆生成下一条核心观众弹幕。

## 信号协议

`BarrageHub` 对外只暴露一个统一信号：

```gdscript
signal barrage_received(user: String, text: String, metadata: Dictionary)
```

`LocalSimulator` 和 `CoreAudienceCharacter` 都对 `BarrageHub` 暴露同名信号：

```gdscript
signal barrage_received(user: String, text: String, metadata: Dictionary)
```

`BarrageHub` 在 `_ready()` 中连接子节点的 `barrage_received` 信号，并重新 emit 给 `LiveStream`。这样 `LiveStream` 不需要知道弹幕来自本地模拟还是 AI 观众。

## 核心观众循环

核心观众第一版采用单 Agent 闭环：

```text
CoreAudienceCharacter.start_conversation()
  -> send_message("直播刚开始，请作为核心观众发第一条自然弹幕")
  -> LLM 生成观众弹幕
  -> barrage_received.emit(viewer_name, viewer_text, {"type": "core_viewer", "priority": 10})
  -> BarrageHub 转发
  -> LiveStream 渲染并送主播 LLM
  -> VtuberCharacter.presentation_completed(full_text)
  -> LiveStream 调用 BarrageHub.notify_anchor_reply(full_text)
  -> BarrageHub 调用 CoreAudienceCharacter.receive_anchor_reply(full_text)
  -> 核心观众进入冷却
  -> 冷却结束后继续生成下一条弹幕
```

核心观众状态机：

```text
IDLE
GENERATING
WAITING_ANCHOR
COOLDOWN
ERROR_BACKOFF
```

状态约束：

- `GENERATING` 时不接受新的生成请求。
- 发出核心观众弹幕后进入 `WAITING_ANCHOR`。
- 收到主播回复后进入 `COOLDOWN`。
- 冷却结束后再触发下一轮生成，避免两个 LLM 高频递归。
- 观众 LLM 失败时进入 `ERROR_BACKOFF`，退避后重试或等待下一次主播回复。

## 事件类型

第一版事件类型约定：

| type | 来源 | UI 渲染 | 触发主播 LLM |
| --- | --- | --- | --- |
| `core_viewer` | `CoreAudienceCharacter` | 是 | 是 |
| `player` | 输入框 | 是 | 是 |
| `normal` | `LocalSimulator` | 是 | 否 |
| `sc` | `LocalSimulator` 或后续 AI 观众扩展 | 是 | 第一版否 |
| `gift` | `LocalSimulator` 或后续 AI 观众扩展 | 是 | 否 |

第一版核心观众只生成普通文本弹幕，不生成 SC 或礼物。SC 与礼物保留为后续扩展，以免影响核心闭环验收。

## 配置

新增 `config/audience.cfg`，用于配置核心观众：

```ini
[core_viewer]
display_name="核心观众"
provider="deepseek"
model="deepseek-v4-flash"
min_cooldown=3.0
max_cooldown=8.0
max_memory_rounds=8

[prompt]
system_prompt="你是直播间的一名核心观众。你会根据主播刚才的回复，发出自然、简短、有互动感的弹幕。只输出一条弹幕文本，不要输出动作描写、解释或多条候选。"
```

短期记忆使用 `BaseAICharacter.history`，只保留运行期最近若干轮。第一版不写入文件，不做跨运行记忆。

## LiveStream 修改点

`LiveStream.gd` 不再直接连接 `LocalSimulator`，而是连接 `BarrageHub`：

```gdscript
barrage.barrage_received.connect(_on_barrage_received)
```

主播 LLM 入队条件调整为：

```text
metadata.type in ["core_viewer", "player"]
```

主播回复完成后：

```gdscript
barrage.notify_anchor_reply(full_text)
```

好感度 UI 与逻辑第一版不参与。实现时可以先隐藏相关 UI 或保留显示但不再由核心观众逻辑驱动。

## Godot 设计约束

本设计遵守项目内 Godot skills 的关键约束：

- 使用 typed signals。
- 父节点连接子节点信号，符合 signal up / call down。
- `LiveStream` 不直接管理每个弹幕生产者的内部逻辑。
- `CoreAudienceCharacter` 继承 `BaseAICharacter`，复用现有 AI 角色能力。
- `BarrageHub` 是组合节点，不承载 LLM 逻辑。

## 错误处理

- `CoreAudienceCharacter` LLM 请求失败：发出错误日志，进入退避，不生成伪弹幕。
- 主播 LLM 请求失败：`LiveStream` 继续解锁主播队列，并把错误文本或空回复回传给 `BarrageHub`；核心观众可等待下一轮或根据错误生成低优先级后续。
- `BarrageHub` 找不到核心观众：背景弹幕仍可运行，核心闭环不可用并输出 warning。
- `config/audience.cfg` 缺失：使用脚本内默认值，但输出 warning。

## 测试与验收

单元测试优先覆盖纯逻辑和信号：

- `BarrageHub` 能连接子节点并转发 `barrage_received`。
- `BarrageHub.notify_anchor_reply()` 只调用具备 `receive_anchor_reply()` 的子节点。
- `CoreAudienceCharacter` 在生成中不会重复发起请求。
- `CoreAudienceCharacter` 发出 `core_viewer` metadata。

集成验收：

- 启动直播场景后，核心观众能生成第一条弹幕。
- 核心观众弹幕会渲染在右侧列表和飘屏层。
- 主播只回复 `core_viewer` 和 `player`。
- 普通 `normal` 背景弹幕不触发主播 LLM。
- 主播回复完成后，核心观众能基于该回复继续生成下一条。
- 冷却期间不会出现高频递归请求。

## 非目标

- 不接入真实直播平台弹幕。
- 不实现多个核心观众。
- 不实现长期记忆持久化。
- 不让普通背景弹幕触发主播 LLM。
- 不让核心观众生成 SC 或礼物。
- 不重构 `BaseCharacterLLM.gd`。
