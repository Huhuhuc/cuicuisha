# 主播情感系统设计

日期：2026-05-16

## 问题描述

主播语气始终高能、表情集中——不管观众语气如何，每条回复都用最大热情回应，Live2D 表情只在 exp_07/exp_08 之间切换。核心原因是主播没有可追踪的情感状态，无法根据对话内容和时间自然调节自己的情绪表达。

本 spec 设计一个独立的有状态情感模型，作为对话 LLM 和控制 LLM 的共同中间层。

## 情感模型

### 二维状态

| 维度 | 范围 | 含义 | 基线 |
|------|------|------|------|
| `mood` | [-1.0, 1.0] | 消极到积极 | 0.3（略偏积极，符合主播人设） |
| `energy` | [0.0, 1.0] | 低能到高能 | 0.5（中等能量） |

两个值各有基线（baseline），不受外界刺激时自然衰减趋向基线。

### 状态描述生成

`AnchorEmotionState` 提供一个 `to_description() -> String` 方法，将当前 (mood, energy) 映射为简短中文描述，供提示词注入：

| mood 范围 | energy 范围 | 描述示例 |
|-----------|------------|---------|
| [-1.0, -0.3] | [0.0, 0.3] | "心情不好，提不起劲" |
| [-1.0, -0.3] | (0.3, 0.7] | "有点郁闷，但还在撑着直播" |
| [-1.0, -0.3] | (0.7, 1.0] | "虽然不太开心但还是想给大家带来快乐" |
| (-0.3, 0.3] | [0.0, 0.3] | "状态平淡，比较安静" |
| (-0.3, 0.3] | (0.3, 0.7] | "心情平静，正常直播中" |
| (-0.3, 0.3] | (0.7, 1.0] | "挺有精神的，状态不错" |
| (0.3, 1.0] | [0.0, 0.3] | "心情不错，但有点累了" |
| (0.3, 1.0] | (0.3, 0.7] | "心情很好，开心直播中" |
| (0.3, 1.0] | (0.7, 1.0] | "超级开心，元气满满" |

映射表放在 `AnchorEmotionState` 内部，不依赖 LLM 计算。

## 架构

### 类结构

```
AnchorEmotionState (Resource)
├── mood: float [-1.0, 1.0]
├── energy: float [0.0, 1.0]
├── mood_baseline: float = 0.3
├── energy_baseline: float = 0.5
├── mood_decay_rate: float = 0.01/秒
├── energy_decay_rate: float = 0.02/秒
├── to_description() -> String
├── apply_stimulus(stimulus_type: String, intensity: float)
├── apply_decay(delta_seconds: float)
└── reset()
```

### 场景中的位置

`AnchorEmotionState` 作为 `VtuberCharacter` 的子节点或导出变量。`VtuberCharacter` 和 `Live2DController` 都持有对它的引用，在两阶段 LLM 请求前读取当前状态。

### 数据流

```
观众事件到达 / 主播回复完成 / 定时 tick
  → AnchorEmotionState.apply_stimulus() 或 apply_decay()
  → mood / energy 更新
  → VtuberCharacter 在构建对话提示词时读取 emotion_state.to_description()
  → Live2DController 在构建控制提示词时读取 emotion_state
  → 两阶段 LLM 根据情感状态调整输出
```

## 改动范围

| 文件 | 改动类型 | 说明 |
|------|---------|------|
| `script/vtuber/AnchorEmotionState.gd` | 新增 | 情感状态 Resource 类 |
| `script/vtuber/VtuberCharacter.gd` | 修改 | 持有情感状态引用，在对话请求前注入状态描述 |
| `script/vtuber/Live2DController.gd` | 修改 | `analyze_and_apply()` 接收情感状态，注入控制上下文 |
| `resources/vtuber/default_vtuber_config.tres` | 修改 | 更新对话提示词和控制提示词，引用情感状态 |
| `script/livestream/LiveStream.gd` | 修改 | 观众事件到达时更新情感状态 |

## 第一节：AnchorEmotionState

### 位置

`script/vtuber/AnchorEmotionState.gd`

### 接口

```gdscript
class_name AnchorEmotionState
extends Resource

## 主播情感状态，作为对话 LLM 和控制 LLM 的共同中间层。
## 删除条件：当情感模型重构为多维向量或由独立 EmotionManager 管理时。

@export_range(-1.0, 1.0, 0.01) var mood: float = 0.3
@export_range(0.0, 1.0, 0.01) var energy: float = 0.5
@export_range(-1.0, 1.0, 0.01) var mood_baseline: float = 0.3
@export_range(0.0, 1.0, 0.01) var energy_baseline: float = 0.5
@export_range(0.0, 0.1, 0.001) var mood_decay_rate: float = 0.01
@export_range(0.0, 0.1, 0.001) var energy_decay_rate: float = 0.02

## 将当前 (mood, energy) 映射为简短中文描述。
## 返回供提示词注入的情感状态描述。
## 删除条件：当描述生成改为由 LLM 或外部模板引擎驱动时。
func to_description() -> String

## 根据刺激类型和强度更新情感状态。
## [param stimulus_type] 刺激类型（见下方刺激表）。
## [param intensity] 刺激强度 [0.0, 1.0]。
## 删除条件：当刺激处理改为规则引擎或 LLM 驱动时。
func apply_stimulus(stimulus_type: String, intensity: float) -> void

## 按时间差衰减 mood 和 energy，趋向各自的基线。
## [param delta_seconds] 距上次衰减的秒数。
## 删除条件：当衰减改为由 Timer 驱动时。
func apply_decay(delta_seconds: float) -> void

## 重置到基线。
## 删除条件：当重置逻辑不再需要时。
func reset() -> void
```

### 刺激类型与影响

| stimulus_type | mood 影响 | energy 影响 | 典型场景 |
|---------------|----------|------------|---------|
| `gift` | +0.1 ~ +0.3 | +0.1 ~ +0.2 | 收到礼物 |
| `sc` | +0.1 ~ +0.3 | +0.1 ~ +0.2 | 收到 SC |
| `follow` | +0.05 ~ +0.1 | +0.05 ~ +0.1 | 新关注 |
| `warm_message` | +0.05 ~ +0.1 | +0.02 ~ +0.05 | 温暖的弹幕 |
| `cold_message` | -0.02 ~ 0.0 | -0.05 ~ -0.02 | 冷淡弹幕 |
| `trolling` | -0.05 ~ -0.1 | 0.0 ~ +0.05 | 恶意弹幕 |
| `positive_reply` | +0.02 ~ +0.05 | +0.02 ~ +0.05 | 主播自己说了开心的话 |
| `idle_tick` | 0.0 | -0.02 ~ 0.0 | 空闲时能量微降 |

`intensity` 参数用于在类型范围内调节具体值。例如礼物金额越大 `intensity` 越高，mood 上升越多。

### 衰减机制

每帧（或由 `VtuberCharacter._process()` 驱动）调用 `apply_decay(delta)`：
- `mood` 向 `mood_baseline` 以 `mood_decay_rate * delta` 速率移动
- `energy` 向 `energy_baseline` 以 `energy_decay_rate * delta` 速率移动
- 移动方向是趋近基线（高于基线则减小，低于则增大）

### 值域保护

`mood` 和 `energy` 在所有操作后 clamp 到各自的合法范围。

## 第二节：VtuberCharacter 集成

### 新增属性

```gdscript
## 主播情感状态实例，对话和控制阶段均读取。
## 删除条件：当情感状态改为全局单例或由场景根节点管理时。
@export var emotion_state: AnchorEmotionState = null
```

### 对话提示词注入

在 `send_message()` 构建消息前，将情感状态描述拼入系统提示词：

```
{原有系统提示词}

## 当前情感状态
{emotion_state.to_description()}
```

注意：不能直接修改 `system_prompt` 字段（它是基类属性），而是在构建 messages 数组时动态拼接。

具体实现：在 `VtuberCharacter._on_complete()` 或重写 `send_message()` 时，将系统提示词替换为带有情感状态描述的版本。

### 情感状态更新时机

1. **`_on_complete()` 回调中**：主播回复完成后，分析回复内容（简单启发式或标记），调用 `emotion_state.apply_stimulus("positive_reply", 0.3)`
2. **由 `LiveStream` 外部调用**：观众事件到达时，`LiveStream` 通过 `VtuberCharacter` 暴露的方法更新情感状态

### 情感状态衰减

在 `_process()` 中调用 `emotion_state.apply_decay(delta)`。编辑器模式下跳过。

## 第三节：Live2DController 集成

### analyze_and_apply 签名扩展

```gdscript
func analyze_and_apply(
    full_text: String,
    character_prompt: String,
    recent_history: Array,
    on_complete: Callable,
    emotion_description: String = ""  # 新增参数
) -> void:
```

### 控制上下文注入

在 `build_control_context_text()` 中新增情感状态段：

```
## 角色设定
{character_prompt}

## 当前情感状态
{emotion_description}

## 近期对话
{recent_history}

## 当前发言
{full_text}

请根据以上内容和当前情感状态，选择最合适的表情和动作。
```

### 表情约束强化

控制提示词中新增基于能量值的表情约束规则：

```
当前能量值 {energy_value}，对应约束：
- 能量 < 0.3：优先 exp_01（中性）或 exp_04（惬意），禁止 exp_08
- 能量 0.3-0.7：可用 exp_01/04/07，exp_08 仅限真正惊喜时
- 能量 > 0.7：可自由选择，但 exp_08 使用频率仍应低于 20%

连续两次回复不应使用相同表情。
```

## 第四节：LiveStream 集成

### 观众事件到达时更新情感

在 `LiveStream._on_audience_event_received()` 中，根据事件类型调用 `emotion_state.apply_stimulus()`：

```gdscript
# 伪代码
match event_type:
    "gift":
        emotion_state.apply_stimulus("gift", amount / max_gift_amount)
    "sc":
        emotion_state.apply_stimulus("sc", amount / max_sc_amount)
    "follow":
        emotion_state.apply_stimulus("follow", 0.5)
    "player":
        emotion_state.apply_stimulus("warm_message", 0.3)
```

需要 `LiveStream` 持有对 `VtuberCharacter.emotion_state` 的引用（通过场景节点路径获取）。

## 第五节：对话提示词和控制提示词更新

### 对话提示词

从节奏 spec 中移除"语气适配"相关内容（由情感状态中间层替代）。对话提示词保留回复节奏、话题衔接、禁止规则。新增情感状态段由代码动态注入。

### 控制提示词

从节奏 spec 中移除表情多样性规则（由能量值约束替代）。控制提示词保留工具调用规则和表情描述。能量值约束由代码动态注入。

## 不在本次范围

- **情感状态的 LLM 分析**：当前刺激类型由规则驱动（启发式），不使用 LLM 分析观众语气。后续可扩展为 LLM 驱动的情感分析。
- **情感状态可视化 UI**：直播间内展示主播心情/能量条的 UI 不在本次范围内。
- **观众情感感知**：群体观众/榜上观众的情感状态不在本次范围内。

## 验证方式

1. 运行项目，发送冷淡弹幕若干条，检查主播 energy 是否下降、语气是否变平静
2. 发送礼物/SC，检查 mood 和 energy 上升、主播语气变热情
3. 停止交互一段时间，检查 energy 自然衰减
4. 对比改进前后 Live2D 表情分布：exp_01/02/04/06/07/08 是否更均匀
5. 通过日志输出追踪 mood/energy 值的变化轨迹
