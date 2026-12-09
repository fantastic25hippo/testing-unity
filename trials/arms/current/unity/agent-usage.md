# Unity for AI agents

Unity's official guidance: agents with shell access use the Unity CLI directly, not MCP. Install Unity's skills so the agent knows the command surface.

## Skills

- Official plugin (Claude Code, Codex, Grok Build, Antigravity, Copilot CLI): <https://github.com/Unity-Technologies/unity-agent-plugin>
- Standalone skills for any agent: <https://github.com/Unity-Technologies/skills>
- Manage: `unity skill install --list`, `unity skill install <client>`, `unity skill refresh`
- `unity pipeline install` also installs the `unity-pipeline` skill.

## Workflow: observe -> act -> verify

1. `unity status` — must report `ready`. Exit code 12 means no Editor is answering.
2. `unity command` with no args — list what the Editor exposes. `--help` works at any command level.
3. Act with deterministic commands (`unity command editor.playmode start`, `unity test --mode EditMode`) or one-off C# (`unity command eval --code '...'`).
4. Verify: save the console cursor, read errors since it, run tests, screenshot, re-enter Play mode.
5. Promote repeated `eval` patterns into a `[CliCommand]` C# method.

## Rules

- Prefer the CLI over MCP when the agent can run shell commands: faster, fewer tokens.
- Edit C# and docs directly; use Editor APIs or the CLI for scenes, prefabs, and serialized assets.
- Give the agent a game design brief and a concrete "done when" check. Skills alone do not make a coherent game.
- Git branch or checkpoint before agentic sessions; review diffs.
- An agent-connected Editor is privileged (`eval` is arbitrary C#). Keep it local-dev, review actions, and limit MCP tools with `--tools` / `--exclude-tools`.

Commands: [commands.md](commands.md). Sources: [reference-links.md](reference-links.md).
