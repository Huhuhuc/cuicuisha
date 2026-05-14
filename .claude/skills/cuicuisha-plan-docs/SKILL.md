---
name: cuicuisha-plan-docs
description: 用于在 cuicuisha Godot 项目的 docs/superpowers/plans 或 docs/superpowers/specs 下编写或修订实施计划，尤其适用于 Superpowers writing-plans、中文 plan、无测试约束、Godot MCP Native 验证或文档型计划流程。
---

# Cuicuisha 计划文档

本 skill 用于 `/Users/lagdadsli/Programming Project/cuicuisha` 的实施计划工作，常见请求包括“使用 superpower 的 writing plan 写计划”“中文 plan”“不用写 test”或 Godot 验证协议更新。

## 默认约定

- 用户要求中文或延续中文计划流程时，说明性文字使用中文。
- 命令、路径、类名、信号名、函数名、配置键和代码块保持可执行原文。
- `docs/superpowers/plans/YYYY-MM-DD-<feature>.md` 使用 Superpowers writing-plans 结构。
- 计划文档需要分支选择时，优先 `dev-lagsli`，不要直接改 `main`。
- dirty worktree 中只 stage 用户要求的计划文档，除非用户明确要求提交全部本地更改。

## 无测试约束

- 用户说“不要写test”“不用写test”或“no tests”时，不得添加 GUT、单元测试、集成测试任务或测试验收项。
- 可以包含非测试验证，例如 MCP 运行输出、静态搜索、手动编辑器检查或 fallback 解析检查。
- 不要把“验证”扩展成“写测试”，除非用户明确要求测试。

## Godot 验证协议

- 场景、节点、运行时、截图或调试输出步骤使用 `godot-interactive`，优先当前可用的 Godot MCP Native `mcp__godot__*` 工具。
- 新计划只写当前已验证的 MCP 连接细节和能力。
- 计划中提到 MCP 操作时，优先写能力名称，不要硬编码未验证的工具名。Native 客户端可能显示 `create_node` 或 `create-node`。
- 场景工作不要把 headless Godot 写成默认验证路径。
- headless Godot 仅用于 CI、无编辑器环境、MCP 不可用/缺少能力或用户明确要求；必须说明 fallback 原因。
- `.gd` 脚本实现步骤引用 `godot-gdscript-guide`；Shader 步骤引用 `godot-shader`；测试仅在用户要求测试时引用 `godot-gut-test`。

## 计划质量清单

- 包含目标、架构/方案、影响文件或模块、有序任务、验证步骤和验收标准。
- `.tscn` 操作使用 Godot MCP Native 优先表述：先设计，再用 MCP 应用、保存、运行和收集日志；必要 fallback 要记录。
- 最终计划正文不得留下占位符。
- 文档型 Git 收尾避免 broad staging，除非用户明确要求提交所有本地更改。
