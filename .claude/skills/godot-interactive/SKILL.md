---
name: godot-interactive
description: 用于在 cuicuisha Godot 项目中通过 Godot MCP Native 处理场景/节点编辑、编辑器运行、调试日志、截图或 MCP 与 fallback 路径选择。每次执行前都要检查当前会话实际暴露的 MCP 工具面。
---

# Godot 交互工作流

本 skill 用于涉及场景、节点、编辑器状态、运行时检查、截图或调试输出的 Godot 工作。本项目默认使用 Godot MCP Native 处理 `.tscn` 与编辑器/运行时验证；headless Godot 只作为 fallback。

## Native MCP 设置

- 本仓库通过 `.mcp.json` 连接 `http://localhost:9080/mcp`；如果修改端口，必须同步插件 `http_port`、`.mcp.json` 和项目说明。
- Native 服务运行在 Godot 编辑器插件内，能力覆盖 scene/node/script/editor/debug/project。
- 使用前确认 Godot 编辑器已打开本项目，且 `res://addons/godot_mcp/plugin.cfg` 插件已启用。

## 当前工具面校准

执行任何 Godot 编辑器或运行时步骤前，先检查当前会话实际暴露的 `mcp__godot__*` 工具。不要因为 README、本地插件代码或其他客户端提到某工具，就假设当前 Codex 会话可直接调用。

Native MCP 工具在不同客户端里可能显示为 snake_case 或 kebab-case；只有当前工具面真实暴露后才把两者视为等价。

当前 Codex wrapper 已观察到的工具：

- 项目/编辑器：`get_godot_version`、`list_projects`、`get_project_info`、`launch_editor`
- 运行/调试：`run_project`、`stop_project`、`get_debug_output`
- 场景/资源辅助：`create_scene`、`save_scene`、`add_node`、`load_sprite`、`export_mesh_library`、`get_uid`、`update_project_uids`

通过 Native HTTP `tools/list` 在 `http://localhost:9080/mcp` 验证到 43 个工具：

- Project/resource：`get_project_info`、`get_project_settings`、`list_project_resources`、`create_resource`、`get_project_structure`
- Scene：`list_project_scenes`、`open_scene`、`get_current_scene`、`get_scene_structure`、`create_scene`、`save_scene`
- Node：`create_node`、`delete_node`、`update_node_property`、`get_node_properties`、`list_nodes`、`get_scene_tree`、`duplicate_node`、`move_node`、`rename_node`、`add_resource`、`set_anchor_preset`、`connect_signal`、`disconnect_signal`、`get_node_groups`、`set_node_groups`、`find_nodes_in_group`
- Script：`list_project_scripts`、`read_script`、`create_script`、`modify_script`、`analyze_script`、`get_current_script`
- Editor/debug：`get_editor_state`、`run_project`、`stop_project`、`get_selected_nodes`、`set_editor_setting`、`get_editor_logs`、`execute_script`、`get_performance_metrics`、`debug_print`、`execute_editor_script`

其他工具可能随 MCP 适配层或插件版本变化而出现；只有当前工具列表暴露时才使用。

## 优先级协议

1. 场景创建、场景保存、节点编辑、项目运行/停止、编辑器日志、截图、调试输出，优先使用 Godot MCP Native。
2. `.gd`、`.gdshader`、配置文件和小型文本资源，优先用常规文件编辑。
3. 场景层级和布局设计先用 `godot-scene-design`，实际落地交给 MCP。
4. headless Godot 仅用于 CI、无编辑器环境、MCP 不可用/缺少能力，或用户明确要求；结果中说明 fallback 原因。
5. 没有实际运行并拿到证据时，不得声称 MCP 或运行时验证已通过。

## 常见工作流

### 场景或节点变更

- 先读目标场景/文件，确认父节点路径、节点类型和脚本资源。
- 确认 Godot 编辑器已打开且 Native 插件启用。
- 优先使用当前暴露的 `create_scene`、`create_node`、`update_node_property`、`move_node`、`connect_signal`、`save_scene` 等能力。
- 如果 MCP 不能表达需要的操作，选择最窄 fallback：文件编辑、手动编辑器检查或 headless 解析检查，并说明原因。

### 运行或调试验证

- 优先用 Native `run_project` 运行项目或指定场景。
- 运行后优先用 `get_editor_logs`、`get_debug_output` 或当前暴露的调试输出工具收集证据。
- 视觉效果重要时，优先使用当前暴露的截图/编辑器工具；没有截图能力时说明视觉 QA 仍需人工确认。
- 如果 `run_project` 无法覆盖特定断言，使用项目内调试 hook 或记录 fallback。

### 脚本、Shader 和配置变更

- `.gd` 代码遵循 `godot-gdscript-guide`。
- `.gdshader` 代码遵循 `godot-shader`。
- 外部文件编辑后，如行为依赖编辑器/运行时，继续用 MCP 运行或日志验证。

## 决策表

| 操作 | 默认路径 | Fallback |
|---|---|---|
| `.tscn` 创建/保存/节点变更 | Godot MCP Native 场景/节点工具 | MCP 缺能力时才做窄范围文件编辑 |
| 运行/调试输出 | Native `run_project` + 日志/调试工具 | headless 或手动编辑器运行 |
| 视觉/布局证明 | 当前暴露的截图/编辑器工具 | 记录人工检查缺口 |
| `.gd` 代码 | 文件编辑 + `godot-gdscript-guide` | MCP 运行验证 |
| `.gdshader` 代码 | 文件编辑 + `godot-shader` | MCP 运行/视觉检查 |
| GUT 测试 | 仅用户明确要求时用 `godot-gut-test` | 按测试 skill 执行 |

## 收尾规则

- 说明使用了哪些证据：MCP 输出、静态搜索、文件检查、运行输出或人工缺口。
- 区分“已验证行为”和“基于文件/配置的推断”。
- 如果跳过 MCP，说明原因和使用的 fallback。
- 如果需要的 MCP 工具未暴露，不要编造工具名；记录缺口并使用最安全的可用路径。
