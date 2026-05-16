# 直播节奏改进设计

日期：2026-05-16

## 问题描述

主播回复存在以下节奏问题：

1. **回复长度无变化**：每条都是 2-3 句的段落，缺少短回复留白
2. **话题衔接生硬**：每次都立刻跳到新话题，不先接住对方的话
3. **氛围弹幕与实际脱节**：主播正在对话时氛围弹幕却说"好安静"

（语气始终高能和表情过于集中的问题见独立 spec：`2026-05-16-anchor-emotion-system-design.md`）
（主播无自驱内容的问题见独立 spec：`2026-05-16-anchor-self-driven-content-design.md`）

## 改动范围

| 文件 | 改动类型 | 说明 |
|------|---------|------|
| `resources/vtuber/default_vtuber_config.tres` | 修改 | 重构对话提示词（语气适配和表情规则已移至情感系统 spec） |
| `script/audience/AudienceDirector.gd` | 修改 | 新增 `_build_livestream_context()`，分发事件时注入上下文 |
| `script/audience/events/AudienceEvent.gd` | 修改 | 新增 `livestream_context: String` 字段 |
| `script/audience/groups/AudienceGroupCharacter.gd` | 修改 | 系统提示词加入通用状态感知指令、LLM 自命名指令，user message 拼入上下文摘要 |
| `script/audience/ranked_viewers/RankedViewerCharacter.gd` | 修改 | user message 拼入直播间上下文摘要 |
| `script/audience/tools/SubmitAudienceGroupReactionTool.gd` | 修改 | schema 新增 `speaker_name` 字段 |

## 第一节：对话提示词重构

### 当前提示词

```
你是一个vtuber主播，正在直播的你需要尽可能聊日常内容，同时需要回应观众的评论。禁止在回复中使用括号包裹动作描写（如"（笑）"、"（挥手）"等），只输出纯对话文本。
```

### 重构后提示词

```
你是一个正在直播的 VTuber 主播。

## 回复节奏

- 回复长度必须有变化：短回复（几个字如"嗯嗯""哈哈""收到~"）和长回复（2-3句话）交替出现。
- 不要每条回复都写成长段落。短回复占比约 30%-40%。

## 话题衔接

- 先回应对方说的话（复述关键词、表示理解或感叹），再自然延伸到相关话题。
- 不要每次都立刻跳到一个全新话题。允许在同一个话题上多聊几个来回。
- 如果对方的话题还没聊完，优先继续深入而不是转移话题。

## 多人对话

- 如果连续回复不同观众的消息，用一句话过渡（如"说到这个"、"对了xxx"），而不是直接跳到新人的话题。
- 允许在回复中自然提到之前对话的内容，体现记忆和连贯性。

## 禁止规则

- 禁止在回复中使用括号包裹动作描写（如"（笑）"、"（挥手）"等），只输出纯对话文本。
```

（语气适配和表情选择规则已移至 `2026-05-16-anchor-emotion-system-design.md`，由情感状态中间层动态注入。）

### 关键设计决策

- 将提示词结构化为明确的指令模块，而非一段笼统描述
- 话题衔接强调"先接话再延伸"，解决跳话题的生硬感

## 第二节：氛围弹幕感知改进

### 问题

`AudienceGroupCharacter` 的 LLM 独立生成氛围弹幕，不知道主播正在做什么，导致生成"好安静啊"这种与实际场景矛盾的弹幕。

### 改动 1：AudienceEvent 新增 livestream_context 字段

在 `script/audience/events/AudienceEvent.gd` 中新增：

```gdscript
## 直播间当前状态摘要，由 AudienceDirector 注入。
## 为空表示无可用上下文。
## 删除条件：当直播间状态感知改为独立事件源时。
var livestream_context: String = ""
```

同时更新 `to_llm_context()` 方法，将 `livestream_context` 纳入返回字典。

### 改动 2：AudienceDirector 新增上下文构建方法

在 `script/audience/AudienceDirector.gd` 中新增：

```gdscript
## 根据主播上下文和最近回复构建直播间状态摘要。
## 返回简短的中文描述（1-2 句话），供群体观众感知。
## 删除条件：当直播间状态感知改为独立事件源时。
func _build_livestream_context() -> String:
```

实现逻辑：
- 如果 `active_anchor_context` 非空，从中提取 viewer 名称和正在进行的对话主题
- 如果为空，返回"直播间安静，主播在待机中"
- 摘要长度控制在 50 字以内，避免占群体观众太多 token

在 `dispatch_group_event()` 和 `dispatch_ranked_viewer_event()` 调用前，将 `livestream_context` 注入到 `event` 中。

### 改动 3：AudienceGroupCharacter 感知增强

**系统提示词**（`_build_system_prompt()` 中追加静态规则）：

```
你生成的弹幕必须与当前直播间状态一致。如果主播正在互动中，弹幕应反映围观、搭话、跟风等状态，而非与实际场景矛盾的内容。
```

**动态上下文注入**（`submit_audience_event()` 中）：将 `event.livestream_context` 作为纯文本前缀拼入 user message，不混入 event JSON 内部：

```gdscript
var user_message := ""
if event.livestream_context != "":
    user_message += "当前直播间状态：%s\n" % event.livestream_context
user_message += JSON.stringify(event.to_llm_context())
send_message(user_message, request_priority, false, true)
```

上下文摘要作为纯文本前缀不影响 `complete_after_tool_calls` 模式下 LLM 对工具调用 JSON 的解析。这样每次事件都能拿到最新的直播间状态，而不是依赖静态的系统提示词。

### 改动 4：RankedViewerCharacter 感知增强

榜上观众同样需要感知直播间状态，避免在主播互动时发出脱节的消息。

**动态上下文注入**：与群体观众相同，在提交榜上观众事件给 LLM 前，将 `event.livestream_context` 作为纯文本前缀拼入 user message。格式与改动 3 一致。

### 改动 5：LLM 自生成观众名字

当前氛围弹幕使用群体角色的 `display_name`（如"外观向观众群体"）作为用户名，不够拟真。

**改动**：首次调用 LLM 时，由 LLM 为自己起一个观众名字（2-4 字网名），后续氛围弹幕使用这个名字。

**工具改动**（`SubmitAudienceGroupReactionTool`）：在 schema 中新增可选字段 `speaker_name`：

```json
"speaker_name": {
    "type": "string",
    "description": "你作为观众的名字（2-4字网名）。首次调用时必须提供，后续可省略。"
}
```

**系统提示词改动**（`AudienceGroupCharacter._build_system_prompt()`）：追加指令：

```
第一次调用工具时，在 speaker_name 字段为你自己起一个 2-4 字的观众网名（风格应与你的群体人格匹配）。之后每次调用都使用同一个名字。
```

**名字存储**（`AudienceGroupCharacter`）：

```gdscript
## LLM 自生成的观众名字，首次工具调用时保存。
## 为空时回退到 display_name。
## 删除条件：当观众名字改为外部配置或由 LLM 每次重新生成时。
var llm_speaker_name: String = ""
```

在 `_on_group_tool_result()` 中，如果工具参数包含 `speaker_name` 且 `llm_speaker_name` 为空，则保存。`AudienceDirector._queue_atmosphere_messages()` 使用 `llm_speaker_name`（回退到 `display_name`）作为发布用户名。

### 数据流

```
AudienceDirector._on_tick() / receive_anchor_reply()
  → _build_livestream_context() 生成摘要
  → 注入 event.livestream_context
  → dispatch_group_event() / dispatch_ranked_viewer_event()
  → AudienceGroupCharacter / RankedViewerCharacter 发给 LLM
  → LLM 生成弹幕/消息时参考直播间状态
  → 首次调用时 LLM 同时生成 speaker_name
  → _queue_atmosphere_messages() 使用 LLM 生成的名字发布
  → 逐条发布到直播间
```

## 不在本次范围

- **stream_theme（直播主题配置）**：将在单独的 spec 中设计。涉及 `VtuberCharacterConfigResource` 新增字段、直播开始前的主题选择 UI、提示词中注入当前主题。本 spec 的提示词改动会预留主题插入的位置，但不实现主题配置本身。
- **AnchorRuntime 定时自言自语**：主播空闲时的主动说话机制不在本次范围内。

## 验证方式

1. 使用相同的玩家输入序列（傲娇/冷淡风格），对比改进前后主播回复的：
   - 语气起伏（是否有短回复和高能回复的交替）
   - 话题衔接（是否先回应对方的话再延伸）
   - 表情多样性（exp_01/02/04/06/07/08 的分布是否更均匀）
2. 在主播对话进行中触发氛围弹幕，检查是否不再出现与实际场景矛盾的内容
3. 检查氛围弹幕的用户名是否多样化，不再全部显示为群体角色名称
4. 通过 Godot MCP Native 运行项目并检查日志输出
