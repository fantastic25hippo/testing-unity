# SYNTHETIC evidence fixture - checker self-test only

`build_fixture.py` generates the fixture under
`/tmp/opencode/phase2.2-checkers-synthetic/game/` (override with `--out`). No
generated game, `Builds`, `Library`, `Logs` or `__pycache__` tree is committed.
The fixture is **not** acceptance evidence, **not** a real game, and must never
be copied into `games/<slug>/evidence` as proof.

All generated JSON documents carry `"synthetic": true`; PNGs are solid colors;
`clip.mp4` is a header-only 21 s `mvhd`; the artifact is an ELF-magic text
placeholder that exists only under `/tmp`. Shapes mirror the A/B/C producer
evidence so the pass path proves compatibility.

`run_selftest.py` rebuilds this fixture in its own temp directory and passes
`--allow-synthetic` explicitly.

play nonce: `SYNTHETIC-PLAY-NONCE-0001`

smoke run1 nonce: `SYNTHETIC-SMOKE-NONCE-R1`
smoke run2 nonce: `SYNTHETIC-SMOKE-NONCE-R2`
smoke run3 nonce: `SYNTHETIC-SMOKE-NONCE-R3`
