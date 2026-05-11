---
name: cuicuisha-plan-docs
description: Use when writing or revising implementation plans for the cuicuisha Godot project under docs/superpowers/plans or docs/superpowers/specs, especially Superpowers writing-plans, 中文plan, no-test constraints, MCP-first Godot validation, or doc-only plan workflow requests.
---

# Cuicuisha Plan Docs

Use this skill for implementation-plan work in `/Users/lagdadsli/Programming Project/cuicuisha`, especially requests like “使用superpower的writing plan写计划”, “中文plan”, “不用写test”, or Godot plan validation protocol updates.

## Defaults

- Write explanatory plan text in Chinese when the user asks for Chinese or when continuing existing Chinese plan workflows.
- Keep commands, paths, class names, signal names, function names, config keys, and code blocks executable in their original form.
- Use the Superpowers writing-plan structure for `docs/superpowers/plans/YYYY-MM-DD-<feature>.md`.
- Prefer `dev-lagsli` over direct `main` edits when a branch target is needed for plan-document work.
- Stage only the requested plan document in a dirty worktree.

## No-Test Constraint

- If the user says “不要写test”, “不用写test”, or “no tests”, do not add GUT/unit/integration test tasks.
- You may still include non-test validation such as MCP run output, static searches, manual editor checks, or fallback parse checks.
- Do not turn “验证” into “写测试” unless the user explicitly requests tests.

## Godot Validation Protocol

- For scene, node, runtime, screenshot, or debug-output steps, use `godot-interactive` and prefer currently available `mcp__godot__*` tools.
- Do not write headless Godot as the default validation path for scene work.
- Headless Godot is allowed only for CI, no-editor environments, MCP unavailable/missing capability, or explicit user request. State the fallback reason.
- For `.gd` script implementation steps, reference `godot-gdscript-guide`; for shader steps, reference `godot-shader`; for tests, reference `godot-gut-test` only when tests are requested.

## Plan Quality Checklist

- Include goal, architecture/approach, affected files or modules, ordered tasks, validation steps, and acceptance criteria.
- Use MCP-first wording for `.tscn` operations: design via plan, apply via MCP, save/run via MCP, fallback documented if needed.
- Avoid placeholder tokens in final plan prose.
- For doc-only Git completion, avoid broad staging and do not touch unrelated dirty files.
