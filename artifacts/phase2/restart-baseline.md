# Phase 2 restart baseline

Generated: 2026-12-09T16:26:13Z (UTC), before any Phase 2.1 work.

## Restore point

- Tag: `pre-phase2` (annotated), object `07617cd`, local only, not pushed.
- Branch: `main`, at `07617cd4d0ffae00fd42ba6ff6f83d8b389ed95a`.
- Remote: `origin` = https://github.com/fantastic25hippo/testing-unity.git.

## State at restart

- `git status --porcelain=v1 -b`: only `## main...origin/main`, no file entries.
- `git worktree list --porcelain`: one worktree at the repo path on `main`; no sibling.
- Absent: `scaffold/`, `games/`, `artifacts/phase2/` (checked with a direct path test).
- Unity/build processes: `ps -eo args | grep -Ei 'Unity|bee_backend' | grep -v grep | wc -l` = 0.
- Disk free: 240 GiB on `/` (468 GiB total). CLI 1.3.0, Editor 6000.6.12f1 present,
  Unity Personal license active, CLI auth session state `stale`.

## Archived Phase 2 reference (provenance only)

The rolled-back Phase 2 code stays outside the repo. Only content hashes are recorded;
no patch content was read into this rebuild.

```
683a24d5a3804c55f4fc96d70284428ca44321d34629fc4bfafaa56f31f06f12  /tmp/opencode/phase2-abandoned.bundle
085a8c8c8e75a6b274e79ed0e900a43b1993be2f33317047e5e84a4441183106  /tmp/opencode/phase2-main.patch
b8f4d154dfa3195b035cba3c767cf6e49618c5dcd4e68cb529756ab5fc30ac11  /tmp/opencode/phase2-sibling.patch
```

Phase 2.1 is rebuilt from `../testing-unity-plan/{PLAN,PHASES,REBUILD,EVIDENCE}.md`,
not from these files.

## Rollback command

```bash
# stop all agents and Unity processes first
git reset --hard pre-phase2     # or 07617cd
rm -rf scaffold/ games/ Library/ Builds/
```

`artifacts/` is gitignored, but this baseline and the Phase 2.1 report were
force-added and are tracked: `git reset --hard` deletes them too. Ignored XML/JSON/log
evidence survives that reset only until the explicit `rm -rf artifacts/phase2/` above.
The tag is deleted with `git tag -d pre-phase2`.
