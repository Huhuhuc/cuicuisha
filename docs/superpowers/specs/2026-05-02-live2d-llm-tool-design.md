# Live2D LLM Tool 控制设计文档

> 日期：2026-05-02
> 状态：待审核

---

## 一、背景与目标

当前项目中 LLM 对话系统与 Live2D 模型之间没有数据通道。LLM 回复仅更新文本 Label，GDCubismUserModel 节点虽存在于场景中但处于隔离状态。

**目标：** 建立两条独立的 LLM 调用管线——对话管线和控制管线。对话完成后，由独立的控制 LLM 根据发言内容和上下文，通过 Function Calling 驱动 Live2D 模型的表情、动作和参数。

---

## 二、整体数据流

两阶段请求全部完成后，文本和表情/动作同步呈现到 UI。

```
用户输入 (LineEdit)
    |
    v
VtuberCharacter.send_message()
    |
    v
第一阶段：对话LLM (provider/model 可配)
    | SSE 流式
    +-- _on_chunk → _buffer += delta  (缓冲，不更新UI)
    +-- _on_complete → full_text 就绪
          |
          v
    Live2DController.analyze_and_apply(full_text, recent_context)
          |
          v
    第二阶段：控制LLM (provider/model 可配，通常用便宜模型)
          | Function Calling: set_expression / set_motion / set_parameters
          +-- _on_complete → 控制结果就绪
                |
                v
    两阶段完成 → 同步呈现：
      +-- Label.text = full_text      (文本一次性输出)
      +-- start_expression / start_motion / parameter.value  (表情动作同步生效)
```

---

## 三、文件变更清单

| 操作 | 文件路径 | 说明 |
|------|---------|------|
| 新建 | `script/vtuber/Live2DController.gd` | 控制LLM管线，管理独立请求 |
| 新建 | `script/vtuber/tools/SetExpressionTool.gd` | 表情切换工具 |
| 新建 | `script/vtuber/tools/SetMotionTool.gd` | 动作播放工具 |
| 新建 | `script/vtuber/tools/SetParametersTool.gd` | 参数微调工具 |
| 修改 | `script/vtuber/VtuberCharacter.gd` | 集成 Live2DController |
| 修改 | `config/vtuber.cfg` | 新增 [control_model] 和 [control_prompt] |
| 修改 | `project.godot` | gd_cubism=false → gd_cubism=true |
| 修改 | `scene/Vtuber.tscn` | 场景树调整（替换 Sprite2D 为 GDCubismUserModel） |

---

## 四、工具定义

### 4.1 set_expression

设置预设表情作为基底。

```json
{
  "name": "set_expression",
  "description": "设置角色表情",
  "parameters": {
    "type": "object",
    "properties": {
      "expression_id": {
        "type": "string",
        "enum": ["exp_01", "exp_02", "exp_03", "exp_04", "exp_05", "exp_06", "exp_07", "exp_08"],
        "description": "表情ID"
      }
    },
    "required": ["expression_id"]
  }
}
```

### 4.2 set_motion

播放预设动作。

```json
{
  "name": "set_motion",
  "description": "播放角色动作",
  "parameters": {
    "type": "object",
    "properties": {
      "group": {
        "type": "string",
        "description": "动作组名，可用值：Idle, 空字符串(默认组)"
      },
      "no": {
        "type": "integer",
        "description": "动作编号。Idle组: 0。默认组: 0(mtn_02), 1(mtn_03), 2(mtn_04), 3(special_01), 4(special_02), 5(special_03)"
      },
      "priority": {
        "type": "integer",
        "enum": [0, 1, 2, 3],
        "description": "优先级：0=无, 1=空闲, 2=普通, 3=强制"
      }
    },
    "required": ["group", "no"]
  }
}
```

### 4.3 set_parameters

在表情之上叠加微调参数。一次调用可调整多个参数。

```json
{
  "name": "set_parameters",
  "description": "微调角色的面部和身体参数，在当前表情基础上叠加",
  "parameters": {
    "type": "object",
    "properties": {
      "params": {
        "type": "array",
        "items": {
          "type": "object",
          "properties": {
            "id": {
              "type": "string",
              "enum": [
                "ParamAngleX", "ParamAngleY", "ParamAngleZ",
                "ParamCheek",
                "ParamEyeLOpen", "ParamEyeROpen",
                "ParamEyeLSmile", "ParamEyeRSmile",
                "ParamEyeBallX", "ParamEyeBallY",
                "ParamBrowLY", "ParamBrowRY",
                "ParamBrowLAngle", "ParamBrowRAngle",
                "ParamMouthUp", "ParamMouthDown",
                "ParamMouthAngry",
                "ParamBodyAngleX"
              ],
              "description": "参数ID"
            },
            "value": {
              "type": "number",
              "description": "参数值"
            }
          },
          "required": ["id", "value"]
        },
        "description": "要调整的参数列表"
      }
    },
    "required": ["params"]
  }
}
```

**LLM 可控参数清单（含值域和语义）：**

| 参数ID | 值域 | 语义 |
|--------|------|------|
| ParamAngleX | -30~30 | 头部左右转 |
| ParamAngleY | -30~30 | 头部上下仰 |
| ParamAngleZ | -30~30 | 头部歪斜 |
| ParamCheek | 0~1 | 脸颊红晕程度 |
| ParamEyeLOpen | 0~1 | 左眼开合（0=闭 1=全开） |
| ParamEyeROpen | 0~1 | 右眼开合 |
| ParamEyeLSmile | 0~1 | 左眼微笑眯眼程度 |
| ParamEyeRSmile | 0~1 | 右眼微笑眯眼程度 |
| ParamEyeBallX | -1~1 | 眼球水平方向 |
| ParamEyeBallY | -1~1 | 眼球垂直方向 |
| ParamBrowLY | -1~1 | 左眉上下 |
| ParamBrowRY | -1~1 | 右眉上下 |
| ParamBrowLAngle | -1~1 | 左眉角度 |
| ParamBrowRAngle | -1~1 | 右眉角度 |
| ParamMouthUp | -1~1 | 嘴角上扬 |
| ParamMouthDown | -1~1 | 嘴角下垂 |
| ParamMouthAngry | 0~1 | 嘟嘴程度 |
| ParamBodyAngleX | -10~10 | 身体左右倾斜 |

**排除的参数：** 唇形(ParamA/I/U/E/O) → LipSync驱动；头发摇动 → 物理引擎；特效(爱心/墨水/爆炸/兔子/光环/光效) → 特殊场景触发；手臂参数 → 动作预设控制。

---

## 五、控制提示词

写入 `config/vtuber.cfg` 的 `[control_prompt]` section：

```ini
[control_prompt]
system_prompt = """你是一个虚拟主播的表情与动作控制专家。你的任务是根据角色正在说的话，选择最合适的表情和动作来增强表现力。

## 可用表情（语义描述）
- exp_01: 默认中性表情，平静、自然的状态
- exp_02: 害羞脸红，两颊泛红，适用于被夸奖、暧昧话题、不好意思的场景
- exp_03: 悲伤难过，眉毛下垂、嘴角下弯，适用于失落、遗憾、同情的场景
- exp_04: 闭眼困倦，双眼闭合，适用于犯困、思考、惬意的场景
- exp_05: 惊讶震惊，眼睛睁大、瞳孔收缩、眉毛上扬，适用于意外、吃惊的场景
- exp_06: 生气不满，嘴巴嘟起、眉头紧锁，适用于抱怨、不满、吐槽的场景
- exp_07: 开心眯眼，闭眼微笑，适用于真心实意的开心、温暖、满足的场景
- exp_08: 星星眼兴奋，眼睛发光带星星特效，适用于极度兴奋、追星、发现新事物的场景

## 可用动作
- Idle组(group="Idle"): 编号0 — 待机动作
- 默认组(group=""): 编号0~2 — 常规动作，编号3~5 — 特殊动作

## 参数微调
你可以在表情之上叠加 set_parameters 微调以下参数：
- 头部: ParamAngleX(-30~30), ParamAngleY(-30~30), ParamAngleZ(-30~30)
- 脸颊: ParamCheek(0~1)
- 眼睛: ParamEyeLOpen(0~1), ParamEyeROpen(0~1), ParamEyeLSmile(0~1), ParamEyeRSmile(0~1)
- 眼球: ParamEyeBallX(-1~1), ParamEyeBallY(-1~1)
- 眉毛: ParamBrowLY(-1~1), ParamBrowRY(-1~1), ParamBrowLAngle(-1~1), ParamBrowRAngle(-1~1)
- 嘴巴: ParamMouthUp(-1~1), ParamMouthDown(-1~1), ParamMouthAngry(0~1)
- 身体: ParamBodyAngleX(-10~10)

## 规则
1. 必须调用 set_expression 选择一个表情
2. 可选择是否调用 set_motion 播放动作
3. 可选择是否调用 set_parameters 在表情基础上微调
4. 根据对话内容和情绪选择最匹配的搭配
5. 如果发言涉及强烈情绪变化，考虑配合特殊动作
6. 不要过度使用 exp_08 和 exp_06，保持自然
7. 回复只需调用工具，不需要输出其他文本"""
```

---

## 六、配置文件设计

`config/vtuber.cfg` 完整结构：

```ini
[prompt]
default_system_prompt = "你是一个vtuber主播，正在直播的你需要尽可能聊日常内容，同时需要回应观众的评论"

[control_model]
; 控制皮套的LLM配置（独立于对话模型）
provider = "deepseek"
model = "deepseek-v4-flash"
; 注入给控制LLM的最近对话轮数（一轮 = 一条user + 一条assistant）
context_rounds = 2

[control_prompt]
; 控制LLM的system prompt（见第五节完整内容）
system_prompt = """..."""
```

---

## 七、Live2DController 设计

### 7.1 类结构

```gdscript
class_name Live2DController
extends RefCounted
```

不继承 Node/Node2D，作为纯逻辑对象由 VtuberCharacter 持有。

### 7.2 核心属性

| 属性 | 类型 | 说明 |
|------|------|------|
| `_model` | GDCubismUserModel | Live2D 模型节点引用 |
| `_llm` | LLMConnect | 全局单例引用 |
| `_provider` | String | 控制模型 provider |
| `_model_name` | String | 控制模型名称 |
| `_context_rounds` | int | 注入的对话上下文轮数 |
| `_system_prompt` | String | 控制提示词 |
| `_tools` | Array[LLMTool] | 三个控制工具实例 |
| `_current_request` | LLMRequest | 当前控制请求引用 |
| `_retry_count` | int | 当前重试次数 |
| `_max_retries` | int | 最大重试次数，默认 2 |
| `_pending_on_complete` | Callable | 等待中的完成回调 |
| `_pending_messages` | Array | 等待重试的消息列表 |

### 7.3 核心方法

**`_init(model: GDCubismUserModel, config_path: String)`**
- 接收 GDCubismUserModel 引用
- 从 vtuber.cfg 读取 [control_model] 和 [control_prompt] 配置
- 创建 SetExpressionTool / SetMotionTool / SetParametersTool 实例并注册

**`analyze_and_apply(full_text: String, character_prompt: String, recent_history: Array[LLMMessage], on_complete: Callable)`**
- 组装控制请求的消息列表：
  1. system: 控制提示词
  2. user: 包含角色设定 + 近期对话 + 当前发言的上下文消息
- 保存 `on_complete` 到 `_pending_on_complete`，保存消息列表到 `_pending_messages`
- 重置 `_retry_count = 0`
- 通过 LLMConnect.start_chat() 发起独立请求，携带三个工具
- 在控制请求回调中处理成功/失败：
  - **_on_complete**：解析 tool_calls 并执行表情/动作/参数设置 → 调用 `on_complete`
  - **_on_error**：若 `_retry_count < _max_retries`，递增重试计数，重新发起请求；否则放弃重试，将失败原因作为参数调用 `on_complete`

**`_execute_control_tools(tool_calls: Array)`**
- 遍历 tool_calls，根据 name 分发到对应执行逻辑
- set_expression → `_model.start_expression(id)`
- set_motion → `_model.start_motion(group, no, priority)`
- set_parameters → 遍历 params 数组，设置 `parameter.value`（启用 hold）

### 7.4 上下文组装格式

```
system: {控制提示词}

user:
"""
## 角色设定
{character_prompt}

## 近期对话
用户: {recent_history[-2].content}
角色: {recent_history[-1].content}

## 当前发言
角色说: "{full_text}"

请根据以上内容，选择最合适的表情和动作。
"""
```

---

## 八、工具实现要点

### 8.1 SetExpressionTool

```gdscript
class_name SetExpressionTool
extends LLMTool

var _model: GDCubismUserModel

func _init(model: GDCubismUserModel) -> void:
    _model = model
    name = "set_expression"
    description = "设置角色表情"
    parameters = {
        "type": "object",
        "properties": {
            "expression_id": {
                "type": "string",
                "enum": ["exp_01","exp_02","exp_03","exp_04","exp_05","exp_06","exp_07","exp_08"]
            }
        },
        "required": ["expression_id"]
    }

func execute(args: Dictionary) -> String:
    var id: String = args.get("expression_id", "")
    _model.start_expression(id)
    return "表情已切换为: %s" % id
```

### 8.2 SetMotionTool

```gdscript
class_name SetMotionTool
extends LLMTool

var _model: GDCubismUserModel

func _init(model: GDCubismUserModel) -> void:
    _model = model
    name = "set_motion"
    description = "播放角色动作"
    parameters = {
        "type": "object",
        "properties": {
            "group": {"type": "string"},
            "no": {"type": "integer"},
            "priority": {"type": "integer", "enum": [0,1,2,3]}
        },
        "required": ["group", "no"]
    }

func execute(args: Dictionary) -> String:
    var group: String = args.get("group", "")
    var no: int = int(args.get("no", 0))
    var priority: int = int(args.get("priority", 2))
    _model.start_motion(group, no, priority)
    return "动作已播放: %s/%d 优先级:%d" % [group, no, priority]
```

### 8.3 SetParametersTool

```gdscript
class_name SetParametersTool
extends LLMTool

var _model: GDCubismUserModel

func _init(model: GDCubismUserModel) -> void:
    _model = model
    name = "set_parameters"
    description = "微调角色的面部和身体参数"
    parameters = {
        "type": "object",
        "properties": {
            "params": {
                "type": "array",
                "items": {
                    "type": "object",
                    "properties": {
                        "id": {"type": "string"},
                        "value": {"type": "number"}
                    },
                    "required": ["id", "value"]
                }
            }
        },
        "required": ["params"]
    }

func execute(args: Dictionary) -> String:
    var params: Array = args.get("params", [])
    var all_params: Array = _model.get_parameters()
    for p in params:
        var target_id: String = p.get("id", "")
        var target_value: float = float(p.get("value", 0.0))
        for param in all_params:
            if param.id == target_id:
                param.hold = true
                param.value = clampf(target_value, param.minimum_value, param.maximum_value)
                break
    return "已设置 %d 个参数" % params.size()
```

---

## 九、VtuberCharacter 修改要点

### 9.1 新增属性

```gdscript
var _live2d_controller: Live2DController = null
var _response_buffer: String = ""  # 第一阶段流式缓冲，不直接输出到UI
```

### 9.2 _ready() 修改

```gdscript
func _ready() -> void:
    if Engine.is_editor_hint():
        return
    var config := ConfigFile.new()
    config.load(config_path)
    system_prompt = config.get_value("prompt", "default_system_prompt")
    super._ready()

    # 初始化 Live2D 控制器
    var cubism_model: GDCubismUserModel = get_node_or_null("GDCubismUserModel")
    if cubism_model != null:
        _live2d_controller = Live2DController.new(cubism_model, config_path)
```

### 9.3 信号回调修改

**_on_chunk_received：缓冲而非直接输出**

```gdscript
func _on_chunk_received(delta: String) -> void:
    # 流式缓冲，两阶段完成后统一呈现
    _response_buffer += delta
```

**_on_complete：触发控制LLM，等待两阶段完成**

```gdscript
func _on_complete(full_text: String, _finish_reason: String, usage: Dictionary) -> void:
    # ... 原有逻辑（追加历史、记录token）保留 ...

    # 触发 Live2D 控制分析，传入完成回调
    if _live2d_controller != null:
        var recent: Array[LLMMessage] = []
        var rounds: int = _live2d_controller._context_rounds
        var start_idx: int = maxi(1, history.size() - rounds * 2)
        for i in range(start_idx, history.size()):
            recent.append(history[i])
        _live2d_controller.analyze_and_apply(full_text, system_prompt, recent, _on_control_complete)
    else:
        # 无控制器时直接输出文本
        label.text = _response_buffer
        _response_buffer = ""
```

**_on_control_complete：两阶段完成，同步呈现**

```gdscript
func _on_control_complete(error_msg: String = "") -> void:
    # 两阶段均完成（或控制阶段重试耗尽），文本和表情同步呈现
    if error_msg != "":
        push_warning("Live2D控制失败: %s，仅输出文本" % error_msg)
    label.text = _response_buffer
    _response_buffer = ""
```

---

## 十、场景树目标状态

```
Vtuber (Node2D, VtuberCharacter.gd)
  +-- GDCubismUserModel
  |     assets = "res://model3/mao_pro.model3.json"
  |     parameter_mode = FULL_PARAMETER
  |     physics_evaluate = true
  |   +-- GDCubismEffectBreath
  |   +-- GDCubismEffectEyeBlink
  +-- LineEdit
  +-- Label
```

---

## 十一、验证计划

1. **启用插件** — project.godot 中 gd_cubism=true，运行项目确认模型加载正常
2. **表情测试** — 手动调用 `_model.start_expression("exp_05")` 确认表情切换
3. **动作测试** — 手动调用 `_model.start_motion("", 3, 3)` 确认特殊动作播放
4. **参数测试** — 手动设置 `ParamCheek.value = 1.0` + `hold = true` 确认腮红叠加
5. **端到端测试** — 输入对话文本，确认：
   - 第一阶段对话流式缓冲，Label 不更新（可显示"思考中..."）
   - 第二阶段控制请求自动触发
   - 两阶段均完成后，Label 文本和表情/动作同步呈现
   - 无 Live2D 控制器时退化为直接输出文本
6. **配置切换测试** — 修改 [control_model] provider/model，确认使用不同模型
7. **重试测试** — 模拟控制LLM请求失败，确认最多重试2次后放弃并输出警告，文本仍正常呈现
