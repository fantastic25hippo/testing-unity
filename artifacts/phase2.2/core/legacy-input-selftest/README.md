# SYNTHETIC legacy input-mode self-test

A temporary copy of `scaffold/ProjectSettings` and `scaffold/Packages` was made
outside the repo and `activeInputHandler` was changed from `1` to `0`.
`scripts/check_toolchain.sh` rejected it with exit 1:

    GATE S4 FAIL: check_toolchain: ProjectSettings activeInputHandler must be 1
    (Input System only); legacy input mode rejected, got ['0']

The unmodified scaffold and fixture both pass. This is the synthetic
`legacy_input_mode` fault path for E's 8/8 mapping, not a game run.
