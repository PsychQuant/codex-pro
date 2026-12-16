#!/usr/bin/env python3
"""Check that no stale model name is left in the tracked files (#22).

The role registry (plugins/codex-pro/references/roles.yaml) is the one place that names a model.
Every other model name in a tracked file is either

  mirror  a copy of the `default` role's model. It must equal that model, so a generation change
          of the default fails here until every copy is updated or removed;
  frozen  a name that is right to keep whatever the default is: the provenance-pinned runtime,
          a made-up value in a test, a record of a past run. A frozen entry is tied to one kind
          of line by an anchor text, so that a stale mirror with the same name in the same file
          cannot hide behind it.

The allow-list (tests/model-literals.allow.json) holds the two classes as two separate lists:
`mirror` lists the files that may hold model names, `frozen` lists the names that are not mirrors.

Rules, in order, for each model name found:
  1. the file is not in `mirror`                      -> reported
  2. a `frozen` entry has the same path and name, and
     its anchor is on the same line                   -> accepted
  3. otherwise the name must equal the default model  -> reported when it differs

Names are matched without regard to case and compared in lower case: the name this check was
written for was the only upper-case one in the tree, and a case-sensitive search had missed it.

Not scanned: CHANGELOG.md, changelog/, openspec/ (history), the registry and the allow-list
themselves, and the generated bundle files listed in the two ownership inventories (the parity
test holds those to their sources).

Usage: model_literals.py --root DIR [--allow FILE] < NUL-separated list of tracked paths
Exit status: 0 no problem, 1 problems (one per line on stdout), 2 an input could not be read.
"""
import argparse
import json
import os
import re
import sys

REGISTRY = "plugins/codex-pro/references/roles.yaml"
DEFAULT_ALLOW = "tests/model-literals.allow.json"
HISTORY_FILES = ("CHANGELOG.md",)
HISTORY_DIRS = ("changelog/", "openspec/")
INVENTORIES = ((".codex-bundle-files", ""), (".codex/.codex-bundle-files", ".codex/"))
# The family prefix, a digit, then the rest of the name. Trailing dots and hyphens are sentence
# punctuation, not part of a name.
NAME = re.compile(r"gpt-[0-9][0-9a-z.-]*", re.IGNORECASE)


class InputError(Exception):
    pass


def default_model(root):
    path = os.path.join(root, REGISTRY)
    try:
        with open(path, encoding="utf-8") as handle:
            lines = handle.read().split("\n")
    except (OSError, UnicodeDecodeError) as error:
        raise InputError("the role registry could not be read: %s" % type(error).__name__)
    in_default = False
    for line in lines:
        if re.fullmatch(r"[a-z][a-z-]*:\s*", line):
            in_default = line.strip() == "default:"
            continue
        found = re.fullmatch(r"  model: (\S+)\s*", line)
        if in_default and found:
            return found.group(1).lower()
    raise InputError("the role registry has no default.model")


def load_allow(path):
    try:
        with open(path, encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError) as error:
        raise InputError("the allow-list could not be read: %s" % type(error).__name__)
    if not isinstance(data, dict):
        raise InputError("the allow-list is not a JSON object")
    mirror, frozen = set(), []
    for entry in data.get("mirror", []):
        if not isinstance(entry, dict) or not all(
                isinstance(entry.get(key), str) and entry.get(key) for key in ("path", "reason")):
            raise InputError("a mirror entry needs a path and a reason: %s" % json.dumps(entry))
        mirror.add(entry["path"])
    for entry in data.get("frozen", []):
        if not isinstance(entry, dict) or not all(
                isinstance(entry.get(key), str) and entry.get(key)
                for key in ("path", "literal", "anchor", "reason")):
            raise InputError(
                "a frozen entry needs a path, a literal, an anchor and a reason: %s"
                % json.dumps(entry))
        frozen.append((entry["path"], entry["literal"].lower(), entry["anchor"]))
    return mirror, frozen


def generated_paths(root):
    paths = set()
    for inventory, prefix in INVENTORIES:
        try:
            with open(os.path.join(root, inventory), encoding="utf-8") as handle:
                paths.update(prefix + line for line in handle.read().splitlines() if line)
        except OSError:
            continue
    return paths


def scan(root, tracked, allow_rel, mirror, frozen, default):
    problems = []
    skipped = generated_paths(root) | {REGISTRY, allow_rel} | set(HISTORY_FILES)
    for rel in sorted(set(tracked)):
        if not rel or rel in skipped or rel.startswith(HISTORY_DIRS):
            continue
        try:
            with open(os.path.join(root, rel), encoding="utf-8") as handle:
                # split on "\n" only: splitlines() also breaks on form feeds and the like, and the
                # reported line numbers would then differ from an editor's
                lines = handle.read().split("\n")
        except (OSError, UnicodeDecodeError):
            continue  # deleted in the working tree, a directory entry, or not text
        for number, line in enumerate(lines, 1):
            for found in NAME.finditer(line):
                name = found.group(0).rstrip(".-").lower()
                if rel not in mirror:
                    problems.append(
                        "%s:%d: %s is in a file the allow-list does not list" % (rel, number, name))
                elif any(path == rel and literal == name and anchor in line
                         for path, literal, anchor in frozen):
                    continue
                elif name != default:
                    problems.append(
                        "%s:%d: %s differs from roles.default.model (%s) and no frozen entry "
                        "matches the line" % (rel, number, name, default))
    return problems


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", required=True)
    parser.add_argument("--allow")
    args = parser.parse_args(argv)
    root = os.path.abspath(args.root)
    allow = os.path.abspath(args.allow) if args.allow else os.path.join(root, DEFAULT_ALLOW)
    allow_rel = os.path.relpath(allow, root).replace(os.sep, "/")
    tracked = [os.fsdecode(raw) for raw in sys.stdin.buffer.read().split(b"\0") if raw]
    try:
        if not tracked:
            raise InputError("the list of tracked files is empty")
        problems = scan(root, tracked, allow_rel, *load_allow(allow), default_model(root))
    except InputError as error:
        print(error)
        return 2
    for problem in problems:
        print(problem)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
