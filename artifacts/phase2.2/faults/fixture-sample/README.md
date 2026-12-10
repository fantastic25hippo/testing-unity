# Synthetic fixture sample (verbatim)

These files are copied verbatim from the generated fault fixture
(`scripts/fault_fixture.py`) used by `scripts/fault_accept.sh --selftest`.
They are **not** a game, not a Unity run, and not acceptance evidence.

The fixture is internally consistent: the build log says success, build.json +
provenance + artifact.json agree on the ELF stub hash/size, captures are six
PNGs decoded as 1920×1080 in checker order, the clip is 20 s, and smoke is
three externally-shaped RunProbe runs with hash-bound metas. That consistency
is what lets a seeded fault be attributed to one named checker instead of
failing on unrelated missing evidence.

The generated mini-repo is disposable; `/tmp/opencode/phase2.2-e/...` paths in
these samples are ephemeral run paths, not repo paths.
