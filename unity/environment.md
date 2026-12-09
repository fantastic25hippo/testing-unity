# Unity environment (verified 2026-12-09)

- CLI: `/home/sahil/.local/bin/unity`, version 1.3.0 (latest at check)
- Auth: signed in as Zain Zulu <zuluzain5@gmail.com>; Unity Personal license; credential in system keyring
- Editor: 6000.6.12f1 at `/home/sahil/Unity/Hub/Editor/6000.6.12f1` (the only installed Editor)
- No Editor running; no local Unity projects
- Skills installed: OpenCode (`unity-cli`, `unity-pipeline`, `unity-package-management`, feature skills); Grok Build (full set at `~/.grok/skills`)
- Not installed: Claude Code/Desktop, Antigravity, Qwen

Verify with:

```bash
unity --version
unity auth status
unity editors
unity skill install --list
```

Note: Unity projects carry a large `Library/` cache. It is regenerable and usually most of a project's disk size; `unity projects size` shows the breakdown.
