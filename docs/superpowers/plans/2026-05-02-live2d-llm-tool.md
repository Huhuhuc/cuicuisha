# Live2D LLM Tool 控制系统 实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 实现两阶段 LLM 管线——对话完成后由独立控制 LLM 通过 Function Calling 驱动 Live2D 表情/动作/参数，两阶段均完成后同步呈现到 UI。

**Architecture:** VtuberCharacter 持有 Live2DController 纯逻辑对象，对话 _on_complete 时触发控制请求，控制完成后通过回调同步更新 Label 和 Live2D 模型。控制请求失败时最多重试 2 次。

**Tech Stack:** Godot 4.6 / GDScript / gd_cubism 插件 / OpenAI 兼容 Function Calling API

**Design Spec:** `docs/superpowers/specs/2026-05-02-live2d-llm-tool-design.md`

---

## File Structure

| 操作 | 文件 | 职责 |
|------|------|------|
| 修改 | `project.godot:30` | 启用 gd_cubism 插件 |
| 新建 | `script/vtuber/tools/SetExpressionTool.gd` | 表情切换工具，调用 start_expression |
| 新建 | `script/vtuber/tools/SetMotionTool.gd` | 动作播放工具，调用 start_motion |
| 新建 | `script/vtuber/tools/SetParametersTool.gd` | 参数微调工具，直接设置 parameter.value + hold |
| 修改 | `config/vtuber.cfg` | 新增 [control_model] 和 [control_prompt] section |
| 新建 | `script/vtuber/Live2DController.gd` | 控制管线核心：组装消息、发起请求、重试、执行工具 |
| 修改 | `script/vtuber/VtuberCharacter.gd` | 集成控制器、缓冲机制、两阶段同步呈现 |

场景文件 `scene/Vtuber.tscn` 已包含 GDCubismUserModel 及 Breath/EyeBlink 效果节点，无需修改。

---

### Task 1: 启用 gd_cubism 插件并验证模型加载

**Files:**
- Modify: `project.godot:30`

- [ ] **Step 1: 启用插件**

将 `project.godot` 第 30 行 `gd_cubism=false` 改为 `gd_cubism=true`。

- [ ] **Step 2: 运行项目验证**

在 Godot 编辑器中运行项目（F5）。预期结果：
- 控制台无 gd_cubism 相关错误
- 场景中 GDCubismUserModel 节点正确渲染 mao_pro 模型
- 呼吸效果和眨眼效果正常运行

- [ ] **Step 3: 提交**

```bash
git add project.godot
git commit -m "feat: 启用 gd_cubism 插件"
```

---

### Task 2: 创建 SetExpressionTool

**Files:**
- Create: `script/vtuber/tools/SetExpressionTool.gd`

- [ ] **Step 1: 创建 tools 目录**

```bash
mkdir -p script/vtuber/tools
```

- [ ] **Step 2: 编写 SetExpressionTool.gd**

```gdscript
## 表情切换工具，通过 Function Calling 让 LLM 控制 Live2D 表情。
class_name SetExpressionTool
extends LLMTool

var _model: GDCubismUserModel


## 初始化工具。
## [param model] Live2D 模型节点引用。
func _init(model: GDCubismUserModel) -> void:
	_model = model
	name = "set_expression"
	description = "设置角色表情"
	parameters = {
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


## 执行表情切换。
## [param args] LLM 传入的参数，需包含 expression_id。
## 返回执行结果文本。
func execute(args: Dictionary) -> String:
	var id: String = args.get("expression_id", "")
	if id == "":
		return "错误：缺少 expression_id 参数"
	_model.start_expression(id)
	return "表情已切换为: %s" % id
```

- [ ] **Step 3: 验证语法**

在 Godot 编辑器中确认无解析错误（编辑器底部面板无红色报错）。

- [ ] **Step 4: 提交**

```bash
git add script/vtuber/tools/SetExpressionTool.gd
git commit -m "feat: 创建 SetExpressionTool 表情切换工具"
```

---

### Task 3: 创建 SetMotionTool

**Files:**
- Create: `script/vtuber/tools/SetMotionTool.gd`

- [ ] **Step 1: 编写 SetMotionTool.gd**

```gdscript
## 动作播放工具，通过 Function Calling 让 LLM 控制 Live2D 动作。
class_name SetMotionTool
extends LLMTool

var _model: GDCubismUserModel


## 初始化工具。
## [param model] Live2D 模型节点引用。
func _init(model: GDCubismUserModel) -> void:
	_model = model
	name = "set_motion"
	description = "播放角色动作"
	parameters = {
		"type": "object",
		"properties": {
			"group": {
				"type": "string",
				"description": "动作组名。Idle组='Idle'，默认组=''（空字符串）"
			},
			"no": {
				"type": "integer",
				"description": "动作编号。Idle组: 0。默认组: 0~2常规, 3~5特殊"
			},
			"priority": {
				"type": "integer",
				"description": "优先级：0=无, 1=空闲, 2=普通, 3=强制",
				"enum": [0, 1, 2, 3]
			}
		},
		"required": ["group", "no"]
	}


## 执行动作播放。
## [param args] LLM 传入的参数，需包含 group 和 no。
## 返回执行结果文本。
func execute(args: Dictionary) -> String:
	var group: String = args.get("group", "")
	var no: int = int(args.get("no", 0))
	var priority: int = int(args.get("priority", 2))
	_model.start_motion(group, no, priority)
	return "动作已播放: group='%s' no=%d priority=%d" % [group, no, priority]
```

- [ ] **Step 2: 验证语法**

Godot 编辑器确认无解析错误。

- [ ] **Step 3: 提交**

```bash
git add script/vtuber/tools/SetMotionTool.gd
git commit -m "feat: 创建 SetMotionTool 动作播放工具"
```

---

### Task 4: 创建 SetParametersTool

**Files:**
- Create: `script/vtuber/tools/SetParametersTool.gd`

- [ ] **Step 1: 编写 SetParametersTool.gd**

```gdscript
## 参数微调工具，通过 Function Calling 让 LLM 在表情之上叠加精细参数控制。
class_name SetParametersTool
extends LLMTool

var _model: GDCubismUserModel


## 初始化工具。
## [param model] Live2D 模型节点引用。
func _init(model: GDCubismUserModel) -> void:
	_model = model
	name = "set_parameters"
	description = "微调角色的面部和身体参数，在当前表情基础上叠加"
	parameters = {
		"type": "object",
		"properties": {
			"params": {
				"type": "array",
				"description": "要调整的参数列表",
				"items": {
					"type": "object",
					"properties": {
						"id": {
							"type": "string",
							"description": "参数ID",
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
							]
						},
						"value": {
							"type": "number",
							"description": "参数值（需在参数值域内）"
						}
					},
					"required": ["id", "value"]
				}
			}
		},
		"required": ["params"]
	}


## 执行参数微调。
## [param args] LLM 传入的参数，需包含 params 数组。
## 对每个参数启用 hold 并 clamp 到合法值域。
## 返回执行结果文本。
func execute(args: Dictionary) -> String:
	var params: Array = args.get("params", [])
	if params.is_empty():
		return "警告：params 数组为空，未做任何调整"
	var all_params: Array = _model.get_parameters()
	var applied_count: int = 0
	for p: Dictionary in params:
		var target_id: String = str(p.get("id", ""))
		var target_value: float = float(p.get("value", 0.0))
		for param in all_params:
			if param.id == target_id:
				param.hold = true
				param.value = clampf(target_value, param.minimum_value, param.maximum_value)
				applied_count += 1
				break
	return "已设置 %d/%d 个参数" % [applied_count, params.size()]
```

- [ ] **Step 2: 验证语法**

Godot 编辑器确认无解析错误。

- [ ] **Step 3: 提交**

```bash
git add script/vtuber/tools/SetParametersTool.gd
git commit -m "feat: 创建 SetParametersTool 参数微调工具"
```

---

### Task 5: 更新 vtuber.cfg 配置

**Files:**
- Modify: `config/vtuber.cfg`

- [ ] **Step 1: 追加控制模型和控制提示词配置**

在 `config/vtuber.cfg` 末尾追加以下内容：

```ini
[control_model]
; 控制皮套的LLM配置（独立于对话模型）
provider = "deepseek"
model = "deepseek-v4-flash"
; 注入给控制LLM的最近对话轮数（一轮 = 一条user + 一条assistant）
context_rounds = 2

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

- [ ] **Step 2: 验证配置加载**

运行项目，确认控制台无 ConfigFile 解析错误。

- [ ] **Step 3: 提交**

```bash
git add config/vtuber.cfg
git commit -m "feat: 新增 control_model 和 control_prompt 配置"
```

---

### Task 6: 创建 Live2DController

**Files:**
- Create: `script/vtuber/Live2DController.gd`

**依赖：** Task 2, 3, 4（三个工具类）, Task 5（配置文件）

- [ ] **Step 1: 编写 Live2DController.gd**

```gdscript
## Live2D 控制器，管理独立的控制 LLM 管线。
##
## 对话完成后由 VtuberCharacter 调用 analyze_and_apply()，发起独立的 Function Calling 请求，
## 解析工具调用结果并驱动 GDCubismUserModel。失败时最多重试 2 次。
class_name Live2DController
extends RefCounted

var _model: GDCubismUserModel
var _llm: LLMConnect
var _provider: String
var _model_name: String
var _context_rounds: int
var _system_prompt: String
var _tools: Array[LLMTool] = []
var _current_request = null
var _retry_count: int = 0
var _max_retries: int = 2
var _pending_on_complete: Callable
var _pending_messages: Array = []


## 初始化控制器。
## [param model] GDCubismUserModel 节点引用。
## [param config_path] 配置文件路径（vtuber.cfg）。
func _init(model: GDCubismUserModel, config_path: String) -> void:
	_model = model
	_llm = Engine.get_main_loop().root.get_node("/root/LLM")

	# 读取控制模型配置
	var config := ConfigFile.new()
	config.load(config_path)
	_provider = config.get_value("control_model", "provider", "")
	_model_name = config.get_value("control_model", "model", "")
	_context_rounds = int(config.get_value("control_model", "context_rounds", 2))
	_system_prompt = config.get_value("control_prompt", "system_prompt", "")

	# 注册工具
	_tools.append(SetExpressionTool.new(model))
	_tools.append(SetMotionTool.new(model))
	_tools.append(SetParametersTool.new(model))


## 分析对话文本并应用控制。
## [param full_text] 第一阶段对话 LLM 的完整回复。
## [param character_prompt] 角色的 system_prompt，注入上下文。
## [param recent_history] 最近的对话历史（由 VtuberCharacter 筛选传入）。
## [param on_complete] 两阶段完成回调，签名为 (error_msg: String) -> void。
func analyze_and_apply(full_text: String, character_prompt: String, recent_history: Array, on_complete: Callable) -> void:
	# 组装上下文消息
	var context_text: String = "## 角色设定\n%s\n\n" % character_prompt

	if not recent_history.is_empty():
		context_text += "## 近期对话\n"
		for msg in recent_history:
			if msg is LLMMessage:
				var role_label: String = "用户" if msg.role == "user" else "角色"
				context_text += "%s: %s\n" % [role_label, msg.content]
		context_text += "\n"

	context_text += "## 当前发言\n角色说: \"%s\"\n\n请根据以上内容，选择最合适的表情和动作。" % full_text

	var messages: Array = [
		{"role": "system", "content": _system_prompt},
		{"role": "user", "content": context_text}
	]

	# 保存状态以供重试
	_pending_on_complete = on_complete
	_pending_messages = messages
	_retry_count = 0

	_send_control_request()


## 发送控制请求。首次调用和重试均使用此方法。
func _send_control_request() -> void:
	# 取消当前进行中的请求
	if _current_request != null and not _current_request.is_done():
		_current_request.cancel()
	_current_request = null

	_current_request = _llm.start_chat(
		_pending_messages,
		_on_control_chunk,
		_on_control_complete,
		_on_control_error,
		0,
		_tools,
		_provider,
		_model_name
	)


## 控制请求的流式回调（控制阶段不需要流式文本，忽略）。
func _on_control_chunk(_delta: Dictionary) -> void:
	pass


## 控制请求完成回调。
## 解析并执行 tool_calls（由 LLMConnect 自动处理 Function Calling 重入），
## 最终完成后通知 VtuberCharacter。
func _on_control_complete(_full_text: String, _finish_reason: String, _usage: Dictionary) -> void:
	_current_request = null
	_pending_on_complete.call("")


## 控制请求错误回调。失败时重试，最多 _max_retries 次。
func _on_control_error(msg: String) -> void:
	_current_request = null
	_retry_count += 1
	if _retry_count <= _max_retries:
		print("[Live2DController] 控制请求失败(第%d次)，正在重试: %s" % [_retry_count, msg])
		_send_control_request()
	else:
		push_warning("[Live2DController] 控制请求重试 %d 次后仍失败: %s" % [_max_retries, msg])
		_pending_on_complete.call("控制请求失败(重试%d次): %s" % [_max_retries, msg])
```

- [ ] **Step 2: 验证语法**

Godot 编辑器确认无解析错误。重点检查：
- `class_name Live2DController` 无冲突
- `SetExpressionTool` / `SetMotionTool` / `SetParametersTool` 类名可解析
- `LLMMessage` 类型引用正确

- [ ] **Step 3: 提交**

```bash
git add script/vtuber/Live2DController.gd
git commit -m "feat: 创建 Live2DController 控制管线（含重试机制）"
```

---

### Task 7: 修改 VtuberCharacter 集成控制器

**Files:**
- Modify: `script/vtuber/VtuberCharacter.gd`

**依赖：** Task 6（Live2DController）

当前 `VtuberCharacter.gd` 完整内容（39行）：

```gdscript
@tool
extends "res://script/vtuber/BaseCharacterLLM.gd"

@export_file_path("*.cfg")
var config_path: String = "res://config/vtuber_config.cfg"

@export var label: Label

func _ready() -> void:
	if Engine.is_editor_hint():
		return
	var config: ConfigFile = ConfigFile.new()
	config.load(config_path)
	self.system_prompt = config.get_value("prompt", "default_system_prompt")
	super._ready()

func _on_line_edit_text_submitted(new_text: String) -> void:
	print("玩家输入: %s" % new_text)
	send_message(new_text)
	label.text = "响应中...."

func _on_chunk_received(delta: String) -> void:
	label.text += delta
```

- [ ] **Step 1: 重写 VtuberCharacter.gd**

```gdscript
## 虚拟主播类，挂载到 vtuber 场景下。
##
## 管理两阶段 LLM 管线：对话完成后触发控制 LLM，
## 两阶段均完成后同步呈现文本和 Live2D 表情/动作。
@tool
extends "res://script/vtuber/BaseCharacterLLM.gd"

@export_file_path("*.cfg")
var config_path: String = "res://config/vtuber_config.cfg"

@export var label: Label

## Live2D 控制器实例，无模型节点时为 null。
var _live2d_controller: Live2DController = null

## 第一阶段流式文本缓冲，两阶段完成后统一输出到 UI。
var _response_buffer: String = ""


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	# 从配置文件加载对话提示词
	var config: ConfigFile = ConfigFile.new()
	config.load(config_path)
	self.system_prompt = config.get_value("prompt", "default_system_prompt")
	super._ready()

	# 初始化 Live2D 控制器（场景中存在 GDCubismUserModel 时）
	var cubism_model = get_node_or_null("GDCubismUserModel")
	if cubism_model != null:
		_live2d_controller = Live2DController.new(cubism_model, config_path)


func _on_line_edit_text_submitted(new_text: String) -> void:
	print("玩家输入: %s" % new_text)
	_response_buffer = ""
	label.text = "响应中...."
	send_message(new_text)


func _on_chunk_received(delta: String) -> void:
	# 流式缓冲，两阶段完成后统一呈现
	_response_buffer += delta


func _on_complete(full_text: String, _finish_reason: String, usage: Dictionary) -> void:
	# 调用父类完成逻辑（追加历史、记录 token）
	super._on_complete(full_text, _finish_reason, usage)

	# 触发 Live2D 控制分析
	if _live2d_controller != null:
		var recent: Array = []
		var rounds: int = _live2d_controller._context_rounds
		var start_idx: int = maxi(1, history.size() - rounds * 2)
		for i: int in range(start_idx, history.size()):
			recent.append(history[i])
		_live2d_controller.analyze_and_apply(full_text, system_prompt, recent, _on_control_complete)
	else:
		# 无控制器时直接输出文本
		label.text = _response_buffer
		_response_buffer = ""


## 控制阶段完成回调。两阶段均完成，文本和表情同步呈现。
## [param error_msg] 错误信息，空字符串表示成功。
func _on_control_complete(error_msg: String = "") -> void:
	if error_msg != "":
		push_warning("Live2D控制失败: %s，仅输出文本" % error_msg)
	label.text = _response_buffer
	_response_buffer = ""
```

- [ ] **Step 2: 验证编译和运行**

在 Godot 编辑器中：
1. 确认无解析错误
2. 运行项目（F5）
3. 输入测试文本（如"你好"）
4. 观察：
   - 输入后 Label 显示"响应中..."
   - 第一阶段对话完成后 Label 仍显示"响应中..."（缓冲中）
   - 控制阶段完成后 Label 一次性显示完整回复文本
   - Live2D 模型切换到对应表情

- [ ] **Step 3: 提交**

```bash
git add script/vtuber/VtuberCharacter.gd
git commit -m "feat: VtuberCharacter 集成两阶段管线和缓冲机制"
```

---

### Task 8: 端到端验证

**依赖：** Task 1~7 全部完成

- [ ] **Step 1: 表情切换验证**

运行项目，输入不同情绪的文本，观察表情变化：

| 输入文本 | 预期表情 |
|---------|---------|
| "今天天气真好，好开心啊" | exp_07 或 exp_08 |
| "啊？你居然这样做？" | exp_05（惊讶） |
| "哎...好失望啊" | exp_03（悲伤） |
| "你好" | exp_01（中性） |

- [ ] **Step 2: 动作播放验证**

输入包含强烈情绪的文本（如"哇！！太棒了吧！！"），观察是否触发了特殊动作（special_01~03）。

- [ ] **Step 3: 参数微调验证**

输入"好害羞啊不要这样夸我"，观察是否出现腮红（ParamCheek 叠加）。

- [ ] **Step 4: 重试验证**

临时将 `config/vtuber.cfg` 中 control_model 的 provider 改为不存在的值（如"fake_provider"），运行项目确认：
- 控制台输出 2 次重试日志
- 最终 push_warning "控制请求失败"
- Label 仍正常显示对话文本

验证完毕后恢复 provider 配置。

- [ ] **Step 5: 退化验证**

临时删除场景中的 GDCubismUserModel 节点，运行项目确认：
- 对话文本正常流式显示（退化为原有行为）
- 无报错

验证完毕后通过 git 恢复场景文件。

- [ ] **Step 6: 最终提交**

确认所有功能正常后：
```bash
git add -A
git commit -m "feat: 完成 Live2D LLM Tool 控制系统集成"
```
