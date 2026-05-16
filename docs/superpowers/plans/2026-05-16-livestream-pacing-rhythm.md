# 直播节奏改进 — 实施计划

日期：2026-05-16
Spec：`docs/superpowers/specs/2026-05-16-livestream-pacing-rhythm-design.md`
分支：`dev-livestream-pacing`

## 目标

解决主播回复节奏单一、话题衔接生硬、氛围弹幕与直播间实际脱节三个问题，并让氛围弹幕拥有 LLM 自生成的拟真观众名字。

## 影响文件

| 文件 | 改动 |
|------|------|
| `resources/vtuber/default_vtuber_config.tres` | 替换 `default_system_prompt` 为结构化提示词 |
| `script/audience/events/AudienceEvent.gd` | 新增 `livestream_context` 字段，更新 `to_llm_context()` |
| `script/audience/tools/SubmitAudienceGroupReactionTool.gd` | schema 新增 `speaker_name`，`execute()` 提取并透传 |
| `script/audience/AudienceDirector.gd` | 新增 `_build_livestream_context()`，分发事件时注入上下文 |
| `script/audience/groups/AudienceGroupCharacter.gd` | 系统提示词追加感知规则和自命名指令，`submit_audience_event()` 拼入上下文前缀，新增 `llm_speaker_name` 字段 |
| `script/audience/ranked_viewers/RankedViewerCharacter.gd` | `submit_audience_event()` 拼入上下文前缀 |

## 任务

### Task 1：替换主播对话提示词

**文件**：`resources/vtuber/default_vtuber_config.tres`

将 `default_system_prompt` 替换为 spec 中的结构化提示词（回复节奏、话题衔接、多人对话、禁止规则）。

改动内容：`default_system_prompt` 字段值从单段描述替换为四个 `##` 模块。`control_system_prompt` 不动。

### Task 2：AudienceEvent 新增 livestream_context

**文件**：`script/audience/events/AudienceEvent.gd`

1. 新增 `var livestream_context: String = ""`
2. 在 `to_llm_context()` 返回字典中添加 `"livestream_context": livestream_context`

### Task 3：SubmitAudienceGroupReactionTool 新增 speaker_name

**文件**：`script/audience/tools/SubmitAudienceGroupReactionTool.gd`

1. 在 `parameters.properties` 中新增 `speaker_name` 字段（type string，description 见 spec）
2. `execute()` 中从 `args` 提取 `speaker_name`，写入 `result.metadata["speaker_name"]`

### Task 4：AudienceGroupCharacter 系统提示词 + 自命名存储 + 上下文注入

**文件**：`script/audience/groups/AudienceGroupCharacter.gd`

1. 新增 `var llm_speaker_name: String = ""`
2. `_build_system_prompt()` 末尾追加两条规则：
   - 状态感知：「你生成的弹幕必须与当前直播间状态一致…」
   - 自命名指令：「第一次调用工具时，在 speaker_name 字段为你自己起一个 2-4 字的观众网名…」
3. `_on_group_tool_result()` 中：如果 `result.metadata` 含 `speaker_name` 且 `llm_speaker_name` 为空，保存之
4. `submit_audience_event()` 中：在 `send_message()` 前，将 `event.livestream_context` 作为纯文本前缀拼入 user message

### Task 5：RankedViewerCharacter 上下文注入

**文件**：`script/audience/ranked_viewers/RankedViewerCharacter.gd`

`submit_audience_event()` 中：在 `send_message()` 前，将 `event.livestream_context` 作为纯文本前缀拼入 user message。格式与群体角色一致。

### Task 6：AudienceDirector 上下文构建与注入

**文件**：`script/audience/AudienceDirector.gd`

1. 新增 `_build_livestream_context() -> String`：
   - `active_anchor_context` 非空时，用 viewer_id 等信息拼出简短描述（如「主播正在和 xxx 互动」）
   - 为空时返回「直播间安静，主播在待机中」
   - 长度控制在 50 字以内
2. 在 `dispatch_group_event()` 中调用 `_build_livestream_context()` 并设置 `event.livestream_context`
3. 在 `dispatch_ranked_viewer_event()` 中同样注入
4. `_queue_atmosphere_messages()` 中：发布氛围弹幕时，查找对应 group character 的 `llm_speaker_name`，有则使用，否则回退到 `result.viewer_name`

注：`_queue_atmosphere_messages()` 获取 `llm_speaker_name` 的方式为从 `group_manager.get_group(group_id).llm_speaker_name` 读取。

### Task 7：Godot MCP 运行验证

1. 启动项目，通过 MCP 收集运行日志
2. 发送玩家弹幕若干条，观察：
   - 主播回复是否有短/长交替
   - 话题衔接是否先接话再延伸
   - 连续回复不同观众时是否有过渡
3. 触发氛围弹幕，观察：
   - 主播互动中氛围弹幕是否与场景一致
   - 氛围弹幕的用户名是否为 LLM 生成的网名
4. 检查日志中无异常报错

## 验收标准

- [ ] 主播提示词已替换为包含四个模块的结构化版本
- [ ] `AudienceEvent.livestream_context` 字段存在且 `to_llm_context()` 包含该字段
- [ ] `SubmitAudienceGroupReactionTool` schema 含 `speaker_name`
- [ ] `AudienceGroupCharacter.llm_speaker_name` 存在，首次工具调用后保存 LLM 生成的名字
- [ ] 群体角色和榜上角色的 user message 前拼有直播间状态前缀
- [ ] `AudienceDirector._build_livestream_context()` 实现并注入到两类事件
- [ ] 氛围弹幕发布时使用 `llm_speaker_name`（回退 `display_name`）
- [ ] 运行项目无报错，主播回复节奏和氛围弹幕质量符合预期
