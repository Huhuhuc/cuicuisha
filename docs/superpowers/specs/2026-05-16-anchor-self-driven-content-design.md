# 主播自驱内容设计

日期：2026-05-16

## 问题描述

主播当前完全被动——只有收到弹幕才说话，没有自己的状态、日常话题或主动分享的内容。真实直播中，主播有自己的正在做的事情、今天的心情、最近感兴趣的事，这些自驱内容穿插在回应弹幕之间，让直播有"这个人真的在生活"的感觉。

本 spec 与 `2026-05-16-livestream-pacing-rhythm-design.md` 是配套关系：节奏 spec 解决"怎么聊"，本 spec 解决"聊什么"。

## 设计方案：场景主题 + 提示词引导

### 核心思路

在 `VtuberCharacterConfigResource` 中新增 `stream_theme: String` 字段，描述本次直播的主题或主播当前状态。开播前由场景配置或未来 UI 注入，对话提示词中引用该字段，让主播在回复中自然围绕主题展开自驱内容。

### 改动范围

| 文件 | 改动类型 | 说明 |
|------|---------|------|
| `script/vtuber/resources/VtuberCharacterConfigResource.gd` | 修改 | 新增 `stream_theme` 字段 |
| `resources/vtuber/default_vtuber_config.tres` | 修改 | 新增默认 stream_theme 值 |
| `script/vtuber/VtuberCharacter.gd` | 修改 | `_apply_character_config()` 将 stream_theme 注入系统提示词 |

不在本次范围：
- 直播开始前的主题选择 UI（后续迭代）
- `AnchorRuntime` 定时自言自语机制

### 第一节：VtuberCharacterConfigResource 新增字段

```gdscript
## 本次直播主题或主播当前状态描述。
## 开播前由场景或 UI 注入，为空时使用默认状态。
## 示例："今天想聊聊最近在追的番剧，还在练习一首新歌"
## 删除条件：当直播主题改为由独立 ThemeManager 管理时。
@export_multiline var stream_theme: String = ""
```

### 第二节：默认主题配置

在 `default_vtuber_config.tres` 中设置默认值：

```
stream_theme = "今天心情不错，刚吃了个好吃的布丁，想和大家聊聊日常"
```

此默认值可被场景中的覆盖配置替换。

### 第三节：提示词注入

`VtuberCharacter._apply_character_config()` 中，将 `stream_theme` 拼接到系统提示词末尾：

```
你是一个正在直播的 VTuber 主播，拥有自己的日常状态和心情。

## 回复节奏
{...节奏 spec 中的内容...}

## 语气适配
{...节奏 spec 中的内容...}

## 话题衔接
{...节奏 spec 中的内容...}

## 自驱内容

- 你是一个正在直播的人，不只是在回应弹幕。你有自己正在做的事情和想法。
- 在回复中自然穿插自己的状态和想法，而不是完全围绕观众的话题转。
- 回复中至少有一半内容是你主动分享的，不是对观众的直接回应。

## 当前状态

{stream_theme}

围绕这个状态自然展开话题，不要机械地复述。

## 禁止规则
{...节奏 spec 中的内容...}
```

### 关键设计决策

- `stream_theme` 放在 `VtuberCharacterConfigResource` 而非硬编码，允许每次开播配置不同主题
- 默认值提供一个合理的 fallback，确保即使不配置也不会空白
- 提示词中"当前状态"是动态注入的，修改 `stream_theme` 后下次对话自动生效
- 不做定时自言自语——先通过提示词让主播在回应中自然带出自驱内容，后续如果需要"没人发弹幕时主播也要说话"再加定时机制

### 数据流

```
开播前：场景配置 stream_theme（或使用默认值）
  → VtuberCharacter._apply_character_config()
  → stream_theme 拼入系统提示词
  → 每次对话 LLM 都能看到主播当前状态
  → 主播回复中自然围绕主题展开自驱内容
```

## 验证方式

1. 使用相同输入序列，检查主播回复中是否出现围绕 `stream_theme` 的自驱内容
2. 修改 `stream_theme` 后，检查主播是否自然切换到新话题
3. 通过 Godot MCP Native 运行项目并检查日志输出
