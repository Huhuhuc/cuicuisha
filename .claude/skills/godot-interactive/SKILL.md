---
name: godot-interactive
description: Use when working with Godot through MCP — scene/node edits, running the project, debugging output, screenshots, editor coordination, or deciding between MCP and file-based fallback. Always inspect the current MCP tool surface first because available godot-mcp tools vary by client/session.
---

# Godot Interactive

Use this skill for Godot work that touches scenes, nodes, editor state, runtime checks, screenshots, or debug output. In this project, MCP is the default path for `.tscn` work and runtime validation; headless Godot is a fallback, not the primary loop.

## Current-Session Tool Calibration

Before planning or executing a Godot editor/runtime step, check the actual `mcp__godot__*` tools exposed in this session. Do not assume a tool exists because older notes mention it.

Known current tools in Codex may include:

- `mcp__godot__launch_editor`
- `mcp__godot__run_project`
- `mcp__godot__create_scene`
- `mcp__godot__save_scene`
- `mcp__godot__add_node`
- `mcp__godot__export_mesh_library`

Older or alternate MCP surfaces may expose names such as `godot_editor_*`, `godot_runtime_*`, `godot_validate_*`, `godot_read_scene`, or `godot_help`. Treat those names as optional/legacy references unless they are present in the active tool list.

## Priority Protocol

1. Use MCP for scene creation, scene save, node additions, project launch/run, screenshots, and debug-output collection whenever the needed tool exists.
2. Use file editing for `.gd`, `.gdshader`, config files, and small resource files that are safer as text.
3. Use `godot-scene-design` for hierarchy/layout decisions, then apply those decisions through MCP.
4. Use headless Godot only for CI, no-editor environments, MCP outages, missing MCP capabilities, or explicit user requests. Record the fallback reason in the final response or plan.
5. Never claim MCP/runtime validation succeeded unless it was actually run and produced evidence.

## Common Workflows

### Scene Or Node Changes

- Inspect the target scene/file enough to know the intended parent path and node types.
- Prefer `mcp__godot__launch_editor` if the editor is not already open and a live editor is needed.
- Use available MCP scene/node tools such as `create_scene`, `add_node`, and `save_scene`.
- If the MCP surface cannot express a required operation, choose the narrowest fallback: file edit, manual editor step, or headless parse check, and state why.

### Runtime Or Debug Validation

- Prefer `mcp__godot__run_project` for project or scene runs.
- Capture and summarize tool output/errors as validation evidence.
- If visuals matter and no screenshot tool is available, state that visual QA remains manual.
- If `run_project` cannot cover a specific assertion, use project-specific debug hooks or a documented fallback.

### Script/Shader/Config Changes

- Edit text files directly using the normal repository editing tools.
- After external edits, use MCP run/launch validation when runtime behavior or editor synchronization matters.
- Do not use MCP as the primary editor for GDScript or shaders.

## Decision Table

| Operation | Default | Fallback |
|---|---|---|
| `.tscn` create/save/node changes | MCP | Narrow file edit only if MCP lacks capability |
| Runtime run/debug output | MCP `run_project` | Headless or manual editor run |
| Visual/layout proof | MCP screenshot if available | Manual in-engine check noted as a gap |
| `.gd` code | File edit + `godot-gdscript-guide` | MCP run for validation |
| `.gdshader` code | File edit + `godot-shader` | MCP run/visual check |
| GUT tests | `godot-gut-test` only on explicit test request | Headless/CLI GUT when requested |

## Signoff Rules

- Name the evidence used: MCP tool output, static search, file inspection, runtime run, or manual gap.
- Distinguish validated behavior from assumptions.
- If MCP was skipped, say why and identify the fallback used.
- If a required MCP tool was not exposed, do not invent it; record the missing capability and continue with the safest available path.
