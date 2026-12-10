#!/usr/bin/env bash
# Doc-budget gate: parse docs/BUDGET, enforce per-file and active-total ceilings,
# verify BUDGET/prune-rule hashes against HEAD, and reject growth above the
# registered ceiling without an equal deletion.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

fail() {
  echo "check_docs: FAIL: $*" >&2
  exit 1
}

for file in docs/BUDGET docs/BUDGET.sha256 docs/prune-rule.md docs/prune-rule.sha256; do
  [ -f "$file" ] || fail "missing $file"
  git ls-files --error-unmatch "$file" >/dev/null 2>&1 || fail "$file is not tracked"
done

BASELINE_BUDGET_SHA256="d3f465763de8894c156691cdf46bc26057ad5f33a49c410a7e74a782821174b8"

# Working-tree sidecars must verify.
sha256sum -c docs/BUDGET.sha256 >/dev/null || fail "docs/BUDGET.sha256 does not match the working tree"
sha256sum -c docs/prune-rule.sha256 >/dev/null || fail "docs/prune-rule.sha256 does not match the working tree"

# The sidecars must also pin the HEAD blobs, not a local edit.
for pair in "docs/BUDGET:docs/BUDGET.sha256" "docs/prune-rule.md:docs/prune-rule.sha256"; do
  doc="${pair%%:*}"
  sidecar="${pair##*:}"
  head_hash="$(git show "HEAD:$doc" | sha256sum | awk '{print $1}')"
  sidecar_hash="$(awk '{print $1; exit}' "$sidecar")"
  [ "$head_hash" = "$sidecar_hash" ] || fail "$sidecar does not pin HEAD:$doc ($head_hash != $sidecar_hash)"
done

# The registered Phase 0.2 BUDGET is immutable. Editing the file (and even
# updating its sha256 sidecar) must not be able to raise the ceilings.
if [ "$(git show HEAD:docs/BUDGET | sha256sum | awk '{print $1}')" != "$BASELINE_BUDGET_SHA256" ]; then
  fail "docs/BUDGET does not match the immutable Phase 0.2 baseline $BASELINE_BUDGET_SHA256"
fi
echo "check_docs: baseline=$BASELINE_BUDGET_SHA256 (Phase 0.2 immutable)"

python3 - <<'PY'
import glob
import os
import re
import sys

BUDGET = "docs/BUDGET"


def fail(message):
    print("check_docs: FAIL: " + message, file=sys.stderr)
    raise SystemExit(1)


per_file = {}
totals = {}
overflow_cap = None

for lineno, raw in enumerate(open(BUDGET, encoding="utf-8"), 1):
    line = raw.strip()
    if not line or line.startswith("#"):
        continue
    parts = line.split()
    if parts[0] in ("with_AGENTS", "without_AGENTS"):
        if len(parts) < 2:
            fail("%s:%d: totals row has no key=value fields" % (BUDGET, lineno))
        values = {}
        for item in parts[1:]:
            if "=" not in item:
                fail("%s:%d: expected key=value, got %r" % (BUDGET, lineno, item))
            key, value = item.split("=", 1)
            if not value.isdigit():
                fail("%s:%d: %s must be an integer" % (BUDGET, lineno, key))
            values[key] = int(value)
        totals[parts[0]] = values
        continue
    if len(parts) >= 2 and parts[1].isdigit():
        if parts[0] == "quality_overflow":
            overflow_cap = int(parts[1])
        else:
            per_file[parts[0]] = int(parts[1])
        continue
    fail("%s:%d: cannot parse budget row: %s" % (BUDGET, lineno, line))

if "with_AGENTS" not in totals or "without_AGENTS" not in totals:
    fail("docs/BUDGET must define both with_AGENTS and without_AGENTS totals")
if overflow_cap is None:
    fail("docs/BUDGET must define quality_overflow")

for name in ("with_AGENTS", "without_AGENTS"):
    row = totals[name]
    for key in ("always", "per_task", "total", "contract", "overflow"):
        if key not in row:
            fail("docs/BUDGET %s row is missing %s=" % (name, key))
    if row["total"] != row["per_task"] + row["always"]:
        fail("docs/BUDGET %s: total must equal per_task + always" % name)
    if row["contract"] != row["total"] + 600:
        fail("docs/BUDGET %s: contract must equal total + 600" % name)
    if row["overflow"] != row["contract"] + 500:
        fail("docs/BUDGET %s: overflow must equal contract + 500" % name)

# Registered Phase 0.2 ceilings are immutable. These values are checked before
# any measured-size comparison so an edited BUDGET cannot widen the gate.
registered = {
    "with_AGENTS": {"per_task": 3000, "total": 3450, "contract": 4050, "overflow": 4550},
    "without_AGENTS": {"per_task": 3000, "total": 3100, "contract": 3700, "overflow": 4200},
}
for name, expected in registered.items():
    row = totals[name]
    for key, value in expected.items():
        if row[key] != value:
            fail("docs/BUDGET %s %s=%d does not match the registered Phase 0.2 value %d" %
                 (name, key, row[key], value))

if totals["with_AGENTS"]["always"] != 450:
    fail("docs/BUDGET with_AGENTS always must be 450")
if totals["without_AGENTS"]["always"] != 100:
    fail("docs/BUDGET without_AGENTS always must be 100 (policy.json)")

required = {
    "unity/versions.env": "versions.env",
    "unity/templates/quality.json": "quality template",
}
for path in required:
    if not os.path.exists(path):
        # quality.json is optional until a game brief is authored; versions.env is not.
        if path == "unity/versions.env":
            fail("missing " + path)

sizes = {}
for path, label in required.items():
    if os.path.exists(path):
        sizes[path] = os.path.getsize(path)

# Per-task spec: each specs/*.json must fit, and the active task pays the largest.
spec_cap = per_file.get("specs/<slug>.json")
if spec_cap is None:
    fail("docs/BUDGET has no specs/<slug>.json cap")
specs = sorted(glob.glob("specs/*.json"))
if not specs:
    fail("no specs/*.json files exist")
for spec in specs:
    size = os.path.getsize(spec)
    if size > spec_cap:
        fail("%s is %d B, cap %d B" % (spec, size, spec_cap))
spec_size = max(os.path.getsize(spec) for spec in specs)

quality_path = "unity/templates/quality.json"
quality_cap = per_file.get("unity/templates/quality.json")
if quality_cap is None:
    fail("docs/BUDGET has no unity/templates/quality.json cap")
overflow_flag = os.path.exists("unity/templates/quality-overflow.flag")
overflow_used = 0
if os.path.exists(quality_path):
    qsize = os.path.getsize(quality_path)
    if qsize > quality_cap:
        if not overflow_flag:
            fail("%s is %d B, cap %d B (no quality-overflow flag)" % (quality_path, qsize, quality_cap))
        if qsize > quality_cap + overflow_cap:
            fail("%s is %d B, cap %d B including overflow" % (quality_path, qsize, quality_cap + overflow_cap))
        overflow_used = qsize - quality_cap
    sizes[quality_path] = qsize
else:
    qsize = 0

for schema in sorted(glob.glob("unity/schemas/*.json")):
    cap = per_file.get(schema)
    if cap is None:
        # The plan permits an optional evidence schema beyond the two budgeted
        # checker schemas. Keep the same 1,500 B schema ceiling rather than
        # failing a valid Phase 2.2 addition; an oversized file still fails.
        cap = per_file.get("unity/schemas/spec.schema.json", 1500)
        print("check_docs: note: %s is not a named BUDGET row; using schema cap %d B" % (schema, cap))
    size = os.path.getsize(schema)
    if size > cap:
        fail("%s is %d B, cap %d B" % (schema, size, cap))
    sizes[schema] = size

versions_cap = per_file.get("unity/versions.env")
if versions_cap is None:
    fail("docs/BUDGET has no unity/versions.env cap")
if "unity/versions.env" in sizes:
    line_count = len(open("unity/versions.env", encoding="utf-8").read().splitlines())
    if line_count > versions_cap:
        fail("unity/versions.env is %d lines, cap %d lines" % (line_count, versions_cap))

agents_path = "AGENTS.md"
policy_path = "policy.json"
agents_size = os.path.getsize(agents_path) if os.path.exists(agents_path) else 0
policy_size = os.path.getsize(policy_path) if os.path.exists(policy_path) else 0

if agents_size and policy_size:
    fail("AGENTS.md and policy.json cannot both be present; D3 selects exactly one always-set")

if agents_size:
    row = totals["with_AGENTS"]
    always_name = "AGENTS.md"
    always_size = agents_size
    always_cap = per_file.get("AGENTS.md")
    if always_cap is None:
        fail("docs/BUDGET has no AGENTS.md cap")
    if always_size > always_cap:
        fail("AGENTS.md is %d B, cap %d B" % (always_size, always_cap))
    contract_extra = row["contract"] - row["total"]
    ceiling_always = row["always"]
elif policy_size:
    row = totals["without_AGENTS"]
    always_name = "policy.json"
    always_size = policy_size
    always_cap = per_file.get("policy.json")
    if always_cap is None:
        fail("docs/BUDGET has no policy.json cap")
    if always_size > always_cap:
        fail("policy.json is %d B, cap %d B" % (always_size, always_cap))
    contract_extra = row["contract"] - row["total"]
    ceiling_always = row["always"]
else:
    # No always-loaded prose is registered yet (D3 has not run). The per-task
    # ceiling still applies, with no always allowance.
    row = totals["with_AGENTS"]
    always_name = "(none)"
    always_size = 0
    ceiling_always = 0
    contract_extra = row["contract"] - row["total"]

contract_path = "unity/cli-contract.md"
contract_size = 0
if os.path.exists(contract_path):
    cap = per_file.get("unity/cli-contract.md")
    if cap is None:
        fail("docs/BUDGET has no unity/cli-contract.md cap")
    contract_size = os.path.getsize(contract_path)
    if contract_size > cap:
        fail("%s is %d B, cap %d B" % (contract_path, contract_size, cap))
else:
    contract_extra = 0

overflow_extra = row["overflow"] - row["contract"] if overflow_flag and os.path.exists(quality_path) else 0

per_task_used = spec_size + qsize
per_task_ceiling = row["per_task"]
measured = per_task_used + always_size + contract_size + overflow_used
ceiling = per_task_ceiling + ceiling_always + contract_extra + overflow_extra

if per_task_used > per_task_ceiling:
    fail("per-task docs are %d B, cap %d B (spec %d + quality %d)" %
         (per_task_used, per_task_ceiling, spec_size, qsize))
if measured > ceiling:
    fail("active ceiling exceeded: %d B measured > %d B ceiling (%s); delete an equal number of bytes or register a new ceiling" %
         (measured, ceiling, always_name))

print("check_docs: BUDGET parsed: with_AGENTS total=%d contract=%d overflow=%d; without_AGENTS total=%d" %
      (totals["with_AGENTS"]["total"], totals["with_AGENTS"]["contract"],
       totals["with_AGENTS"]["overflow"], totals["without_AGENTS"]["total"]))
print("check_docs: per_task=%d/%d spec=%d quality=%d always=%s:%d contract=%d overflow=%d ceiling=%d measured=%d" %
      (per_task_used, per_task_ceiling, spec_size, qsize, always_name, always_size,
       contract_size, overflow_used, ceiling, measured))
PY

echo "check_docs: OK (docs/BUDGET + prune-rule pinned to HEAD, ceilings respected)"
