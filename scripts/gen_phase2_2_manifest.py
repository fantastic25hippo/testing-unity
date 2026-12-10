#!/usr/bin/env python3
"""Generate the top-level artifacts/phase2.2/MANIFEST.sha256 after the merge.

The orchestrator runs this once all five implementer branches and their evidence
are final. It is intentionally not committed with a pre-merge manifest: a
manifest is only as trustworthy as a fully present evidence tree. Every listed
file must already be tracked (git add first); the manifest itself is excluded.

Usage:
    python3 scripts/gen_phase2_2_manifest.py [--repo <repo>] [--dir artifacts/phase2.2]
"""
import argparse
import hashlib
import os
import pathlib
import subprocess
import sys


def fail(message):
    print("gen_phase2_2_manifest: " + message, file=sys.stderr)
    return 1


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", default=str(pathlib.Path(__file__).resolve().parents[1]))
    parser.add_argument("--dir", default="artifacts/phase2.2")
    args = parser.parse_args()

    repo = pathlib.Path(args.repo).resolve()
    out_dir = (repo / args.dir).resolve()
    rel_dir = pathlib.Path(args.dir).as_posix().rstrip("/")
    manifest = out_dir / "MANIFEST.sha256"
    if not out_dir.is_dir():
        return fail("evidence directory does not exist: {}".format(out_dir))
    if out_dir.is_symlink():
        return fail("evidence directory is a symlink: {}".format(out_dir))
    if manifest.is_symlink():
        return fail("refusing symlinked output manifest: {}".format(manifest))

    # Walk without following symlinks so a linked directory cannot smuggle
    # outside files in, and a dangling symlink cannot be skipped silently.
    # Only the exact output path is excluded; any .tmp/temporary residue and
    # any non-regular file fails instead of being hidden.
    files = []
    for dirpath, dirnames, filenames in os.walk(out_dir, followlinks=False):
        for name in list(dirnames):
            candidate = pathlib.Path(dirpath) / name
            if candidate.is_symlink():
                return fail("refusing symlinked evidence directory: {}".format(candidate))
        for name in filenames:
            candidate = pathlib.Path(dirpath) / name
            if candidate.is_symlink():
                return fail("refusing symlinked evidence: {}".format(candidate))
            if name.endswith(".tmp"):
                return fail("temporary evidence residue: {}".format(candidate))
            if not candidate.is_file():
                return fail("non-regular evidence file: {}".format(candidate))
            if candidate == manifest:
                continue
            files.append(candidate)
    files.sort(key=lambda path: path.relative_to(out_dir).as_posix())
    if not files:
        return fail("no evidence files under {}".format(out_dir))

    untracked = []
    for path in files:
        rel = path.relative_to(repo).as_posix()
        result = subprocess.run(
            ["git", "-C", str(repo), "ls-files", "--error-unmatch", "--", rel],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if result.returncode != 0:
            untracked.append(rel)
    if untracked:
        print("gen_phase2_2_manifest: untracked evidence (git add first):", file=sys.stderr)
        for rel in untracked[:20]:
            print("  " + rel, file=sys.stderr)
        if len(untracked) > 20:
            print("  ... {} more".format(len(untracked) - 20), file=sys.stderr)
        return 1

    lines = []
    for path in files:
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        rel = path.relative_to(out_dir).as_posix()
        lines.append("{}  {}".format(digest, rel))
    manifest.write_text("\n".join(lines) + "\n")
    print("gen_phase2_2_manifest: {} entries -> {}/MANIFEST.sha256".format(
        len(lines), rel_dir))
    print("gen_phase2_2_manifest: git add {} then run make check-hashes".format(
        manifest.relative_to(repo).as_posix()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
