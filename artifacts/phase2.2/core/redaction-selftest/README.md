# SYNTHETIC redaction self-tests

This directory is a checker self-test, not a game log. It uses fake
`SYNTHETIC_TOKEN_*` values only.

- `redacted.log` is the post-redaction output for the patterns in
  `input.patterns.txt`; it contains only `[REDACTED]` markers.
- `redact.out` records exit 0, `synthetic_token_matches=0`, and five markers.
- `failclosed.out` records `redact_or_fail` returning 1 with `GATE S1 FAIL` for
  an unwritable source file; no value is printed.
- `sibling-failure/selftest.out` makes the CLI sibling unreadable (mode 200), so
  `redact_or_fail` returns 1; the shared `sibling_redaction_failure` path then
  removes the CLI and both `Editor.log` and `Editor-prev.log`. It asserts
  `source_editor_log_family_absent=true` and `sibling_cli_absent=true`.
