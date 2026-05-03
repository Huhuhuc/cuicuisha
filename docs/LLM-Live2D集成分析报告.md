# LLM 与 Live2D 集成分析报告

> 项目：cuicuisha  
> 引擎：Godot 4.6  
> 日期：2026-04-30

---

## 一、当前状态

### 1.1 LLM 对话系统（已完成）

LLM 管线已基本搭建完毕，具备完整的多 Provider 对话能力：

| 模块 | 文件 | 状态 |
|------|------|------|
| HTTP 连接管理 | `script/LLM/llm_connect.gd` | 完成 |
| 多 Provider 注册 | `script/LLM/llm_provider.gd` | 完成 |
| 消息数据结构 | `script/LLM/llm_message.gd` | 完成 |
| Function Calling 基类 | `script/LLM/llm_tool.gd` | 完成 |
| 工具调用解析 | `script/LLM/llm_tool_call.gd` | 完成 |
| 角色基类 | `script/vtuber/BaseCharacterLLM.gd` | 完成 |
| VTuber 角色实现 | `script/vtuber/VtuberCharacter.gd` | 完成 |

已实现功能：
- 流式 / 非流式双模式
- SSE 逐 chunk 解析与实时 UI 更新
- Function Calling 自动重入（LLM 返回 tool_calls 时自动执行并重新请求）
- 优先级队列与有限并发管理
- 上下文压缩（FIFO 策略，基于 token 估算）
- 编辑器内动态下拉框选择 Provider / Model

### 1.2 Live2D 插件（未集成）

gd_cubism 插件文件存在于 `addons/gd_cubism/`，但在 `project.godot` 中**被禁用**：

```ini
[gdextension]
gd_cubism=false
```

### 1.3 场景现状

当前 `Vtuber.tscn` 的节点树：

```
Vtuber (Node2D, VtuberCharacter.gd)
  +-- kokomi (Sprite2D)        # 静态 JPG 贴图
  +-- LineEdit                  # 文字输入框
  +-- Label                     # LLM 响应文本显示
```

**LLM 输出与 Live2D 之间没有任何数据通道。**

---

## 二、数据流分析

### 2.1 当前数据流（纯文本）

```
用户输入 (LineEdit)
    |
    v
VtuberCharacter.send_message()
    |
    v
BaseAICharacter -> history 压缩 -> LLMConnect.start_chat()
    |
    v
LLMRequest 状态机 (CONNECTING -> REQUESTING -> READING)
    |
    v
SSE 流式解析 (_parse_sse_buffer)
    |
    +-- delta.content -> _on_chunk -> chunk_received signal
    |                                      |
    |                                      v
    |                               Label.text += delta  (仅文本显示)
    |
    +-- delta.tool_calls -> _accumulate_tool_calls -> _execute_tool_calls
                                                         |
                                                         v
                                                   重入发起新请求
```

### 2.2 缺失环节

1. **无 GDCubismUserModel 节点** — 场景中没有 Live2D 模型节点
2. **无 LLMTool 子类** — `_tools` 数组始终为空，LLM 无法通过 Function Calling 控制角色
3. **无 LLM 输出解析器** — `_on_chunk_received` 只更新 Label，不解析情感 / 指令标签
4. **无情绪到表情的映射层** — 不存在从 LLM 文本推断角色情绪的逻辑

---

## 三、gd_cubism 插件 API 概览

gd_cubism 是一个 Godot 4 GDExtension 插件，封装了 Live2D Cubism Native SDK Core。

### 3.1 核心节点类

| 类名 | 父类 | 说明 |
|------|------|------|
| `GDCubismUserModel` | Node2D | 核心节点，加载和显示 Live2D 模型 |
| `GDCubismEffect` | Node | 效果基类（虚拟类），作为子节点挂载到 UserModel |
| `GDCubismEffectBreath` | GDCubismEffect | 自动呼吸动画 |
| `GDCubismEffectEyeBlink` | GDCubismEffect | 自动眨眼 |
| `GDCubismEffectCustom` | GDCubismEffect | 自定义效果（信号钩子） |
| `GDCubismEffectHitArea` | GDCubismEffect | 碰撞区域检测 |
| `GDCubismEffectTargetPoint` | GDCubismEffect | 视线追踪 |

### 3.2 数据类

| 类名 | 说明 |
|------|------|
| `GDCubismParameter` | 模型参数控制（眼睛、嘴巴等） |
| `GDCubismPartOpacity` | 部件透明度控制 |
| `GDCubismMotionQueueEntryHandle` | 动作句柄 |
| `GDCubismMotionEntry` | 当前播放动作信息 |

### 3.3 GDCubismUserModel 核心属性

| 属性 | 类型 | 默认值 | 说明 |
|------|------|--------|------|
| `assets` | String | "" | `.model3.json` 文件路径，设置后立即加载 |
| `load_expressions` | bool | true | 是否加载表情 |
| `load_motions` | bool | true | 是否加载动作 |
| `parameter_mode` | enum | FULL_PARAMETER | FULL_PARAMETER(播放motion) / NONE_PARAMETER(手动控制) |
| `physics_evaluate` | bool | true | 物理模拟 |
| `speed_scale` | float | 1.0 | 动画速度 (0.0 ~ 256.0) |

### 3.4 动作优先级

| 常量 | 值 | 说明 |
|------|----|------|
| `PRIORITY_NONE` | 0 | 无优先级 |
| `PRIORITY_IDLE` | 1 | 空闲动作 |
| `PRIORITY_NORMAL` | 2 | 普通动作 |
| `PRIORITY_FORCE` | 3 | 强制播放（覆盖当前动作） |

### 3.5 核心 API

```gdscript
# 模型查询
model.get_motions()          # -> Dictionary {"idle": 3, "tap_body": 2}
model.get_expressions()      # -> Array ["happy", "angry", "sad"]
model.get_parameters()       # -> Array[GDCubismParameter]
model.get_canvas_info()      # -> {size_in_pixels, origin_in_pixels, pixels_per_unit}

# 动作控制
model.start_motion(group, no, priority)              # -> Handle
model.start_motion_loop(group, no, priority, loop)   # -> Handle
model.stop_motion()

# 表情控制
model.start_expression(expression_id)
model.stop_expression()
```

---

## 四、精细控制能力

### 4.1 可控参数清单

gd_cubism 通过 `get_parameters()` 暴露模型中所有参数，每个参数是一个 `GDCubismParameter` 对象，包含 `id`、`value`、`hold`、`minimum_value`、`maximum_value` 等属性。

#### 头部

| 参数 ID | 作用 | 值域 |
|---------|------|------|
| `ParamAngleX` | 头部左右转 | -30 ~ 30 |
| `ParamAngleY` | 头部上下仰 | -30 ~ 30 |
| `ParamAngleZ` | 头部歪斜 | -30 ~ 30 |

#### 眼睛

| 参数 ID | 作用 | 值域 |
|---------|------|------|
| `ParamEyeLOpen` | 左眼开合 | 0(闭) ~ 1(开) |
| `ParamEyeROpen` | 右眼开合 | 0(闭) ~ 1(开) |
| `ParamEyeBallX` | 眼球水平 | -1(左) ~ 1(右) |
| `ParamEyeBallY` | 眼球垂直 | -1(下) ~ 1(上) |

#### 眉毛

| 参数 ID | 作用 | 值域 |
|---------|------|------|
| `ParamBrowLY` | 左眉上下 | -1 ~ 1 |
| `ParamBrowRY` | 右眉上下 | -1 ~ 1 |
| `ParamBrowLAngle` | 左眉角度 | -1 ~ 1 |
| `ParamBrowRAngle` | 右眉角度 | -1 ~ 1 |

#### 嘴巴

| 参数 ID | 作用 | 值域 |
|---------|------|------|
| `ParamMouthA` | 嘴巴张开 | 0(闭) ~ 1(全开) |
| `ParamMouthO` | 嘴型 O 口 | 0 ~ 1 |
| `ParamMouthForm` | 嘴型形状 | -1(下弯) ~ 1(上弯/笑) |

#### 身体

| 参数 ID | 作用 | 值域 |
|---------|------|------|
| `ParamBodyAngleX` | 身体左右倾 | -10 ~ 10 |
| `ParamBreath` | 呼吸起伏 | 0 ~ 1 |

### 4.2 hold 机制

`GDCubismParameter` 的 `hold` 属性是精细控制的关键：

- `hold = false`（默认）：每帧先写入用户值，再从底层读回（可能被 motion / expression 覆盖）
- `hold = true`：用户值强制保持，每帧只写不读回，覆盖 motion / expression 的效果

```gdscript
# 场景：播放说话动画的同时强制闭眼
param.hold = true
param.value = 0.0  # 闭眼，不受当前 motion 影响
```

### 4.3 控制层级

| 层级 | 粒度 | API | 适合场景 |
|------|------|-----|---------|
| Motion | 预设动作组 | `start_motion("idle", 0, FORCE)` | 走路、挥手、待机 |
| Expression | 预设表情 | `start_expression("happy")` | 整体表情切换 |
| Parameter | 单个参数逐帧 | `param.value = 0.5` | 眼球追踪、嘴型同步 |
| Parameter + hold | 强制覆盖 | `param.hold = true` | 动画中穿插手动控制 |

---

## 五、集成方案

### 5.1 推荐场景树结构

```
Vtuber (Node2D, VtuberCharacter.gd)
  +-- GDCubismUserModel            # 替换当前的 Sprite2D
  |   +-- GDCubismEffectBreath     # 自动呼吸
  |   +-- GDCubismEffectEyeBlink   # 自动眨眼
  |   +-- GDCubismEffectCustom     # 信号钩子，供 GDScript 扩展
  |   +-- GDCubismEffectTargetPoint # 视线追踪
  +-- LineEdit
  +-- Label
```

### 5.2 路径一：Function Calling（推荐，LLM 主动控制）

LLM 通过工具调用主动切换表情和动作，需要：

1. **启用 gd_cubism 插件** — `project.godot` 中设置 `gd_cubism=true`
2. **在 Vtuber 场景中添加 GDCubismUserModel 节点**
3. **创建 LLMTool 子类**，注册到角色的 `_tools` 中

#### 工具设计示例

```gdscript
## SetExpressionTool — 让 LLM 控制表情
class SetExpressionTool extends LLMTool:
    var _model: GDCubismUserModel

    func _init(model: GDCubismUserModel):
        name = "set_expression"
        description = "切换角色表情"
        parameters = {
            "type": "object",
            "properties": {
                "expression_id": {
                    "type": "string",
                    "description": "表情名称，如 happy、angry、sad"
                }
            },
            "required": ["expression_id"]
        }
        _model = model

    func execute(args: Dictionary) -> String:
        var id = args.get("expression_id", "")
        _model.start_expression(id)
        return "表情已切换为: %s" % id


## SetMotionTool — 让 LLM 控制动作
class SetMotionTool extends LLMTool:
    var _model: GDCubismUserModel

    func _init(model: GDCubismUserModel):
        name = "set_motion"
        description = "播放角色动作"
        parameters = {
            "type": "object",
            "properties": {
                "group": {"type": "string", "description": "动作组名"},
                "no": {"type": "integer", "description": "动作编号"},
                "priority": {"type": "integer", "description": "优先级 0-3"}
            },
            "required": ["group", "no"]
        }
        _model = model

    func execute(args: Dictionary) -> String:
        var group = args.get("group", "idle")
        var no = int(args.get("no", 0))
        var pri = int(args.get("priority", 2))
        _model.start_motion(group, no, pri)
        return "动作已播放: %s/%d" % [group, no]
```

#### system_prompt 配置

在 `vtuber.cfg` 的 system_prompt 中告知 LLM 可用的表情和动作：

```
你可以通过以下工具控制角色表现：
- set_expression: 切换表情。可用值：happy, angry, sad, surprised
- set_motion: 播放动作。可用组：idle(待机), tap_body(互动), wave(挥手)
  动作优先级：0=无, 1=空闲, 2=普通, 3=强制
请根据对话内容主动使用这些工具，让角色表现更生动。
```

### 5.3 路径二：文本解析（LLM 被动映射）

在回复中嵌入标签，由客户端解析：

```
LLM 回复: "你好呀~ [emotion:happy][motion:wave]"
客户端解析: _on_complete 中正则匹配 -> 触发表情/动作
```

实现简单但依赖 LLM 格式遵从，不如 Function Calling 可靠。

### 5.4 路径三：混合方案

- 高频控制（嘴型同步、呼吸）由本地逻辑处理
- 语义控制（表情切换、动作播放）由 LLM Function Calling 触发
- 视线追踪由 `GDCubismEffectTargetPoint` 自动处理

### 5.5 LipSync 方案

参考 `demo_effect_custom_01.gd`，通过音频频谱分析驱动嘴型：

```gdscript
func _on_cubism_process(model: GDCubismUserModel, delta: float):
    var m = spectrum.get_magnitude_for_frequency_range(0, 3200).length()
    var v = clamp((60.0 + linear_to_db(m)) / 60.0, 0.0, 1.0)
    param_mouth.value = max(param_mouth.value - 0.2, 0.0)
    if v > 0.1:
        param_mouth.value = 1.0
```

---

## 六、完整数据流设计（目标状态）

```
用户输入 (LineEdit)
    |
    v
VtuberCharacter.send_message()
    |
    v
BaseAICharacter -> LLMConnect.start_chat()
    |
    v
LLMRequest SSE 流式解析
    |
    +-- delta.content -> chunk_received signal
    |                       |
    |                       v
    |                  Label.text += delta (文本显示)
    |
    +-- delta.tool_calls -> execute()
                              |
                              +-- set_expression("happy")
                              |       |
                              |       v
                              |   model.start_expression("happy")
                              |
                              +-- set_motion("wave", 0, 3)
                                      |
                                      v
                                  model.start_motion("wave", 0, FORCE)

[独立运行]
GDCubismEffectBreath    -> 自动呼吸
GDCubismEffectEyeBlink  -> 自动眨眼
GDCubismEffectTargetPoint -> 视线追踪
GDCubismEffectCustom    -> LipSync (音频驱动嘴型)
```

---

## 七、待办事项

- [ ] 启用 gd_cubism 插件 (`project.godot` 中 `gd_cubism=true`)
- [ ] 在 Vtuber 场景中添加 GDCubismUserModel 节点，替换 Sprite2D
- [ ] 挂载 GDCubismEffectBreath / EyeBlink / Custom / TargetPoint
- [ ] 准备 Live2D 模型资源（`.model3.json` 及关联文件）
- [ ] 实现 SetExpressionTool / SetMotionTool LLMTool 子类
- [ ] 更新 vtuber.cfg 的 system_prompt，声明可用表情和动作
- [ ] 在 VtuberCharacter._ready() 中注册工具到 `_tools`
- [ ] 实现 LipSync（音频频谱驱动嘴型参数）
- [ ] 测试 LLM 自动调用工具的表现
