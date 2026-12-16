#!/usr/bin/env python3
"""The one profile resolver of codex-pro (#18, #19, #35). Python 3.9 compatible, standard library only.
It reads files and prints; it writes nothing and runs nothing.

    resolve_profile.py --format lines --relevant model,effort,max_time
    resolve_profile.py --format json
    resolve_profile.py --format table

Layers, per field, first one that sets it: project, global, defaults.

  project   the nearest `.codex-pro/profile.yaml` on the way up from the working directory to the
            repository root (the first directory that holds `.git`). Outside a repository only the
            working directory itself is looked at, so a profile in some unrelated parent is not taken.
  global    `~/.codex-pro/profile.yaml`
  defaults  `defaults.json` next to this script (`focus_default` and `api_key_helper` default to empty)

`auth` and `api_key_helper` are read from the global profile only: which account pays for a call is the
user's choice, not a repository's. A project profile that sets either is still parsed strictly, the
value is not used, and a one-line notice says so.

A profile is flat and strict. A line is blank, a comment that starts the line with `#`, or
`key: value`. Anything else stops the resolution: quotes around a value, a comment after a value,
an unknown key, a key given twice, a value outside its field's shape. Nothing is repaired and no
default is put in the place of a bad value. The message names the layer, the file as the user knows
it, and the line.

Exit status: 0 resolved; 3 a profile is invalid (`error=profile_invalid ...` on stderr, nothing on
stdout); 2 the defaults file is missing or invalid; 64 usage.

`--format lines` prints one value per line in this fixed order, so no value can shift another:
model, effort, max_time, focus_default, auth, profile_source, notice (empty when there is none).
The helper command is never printed by `lines`.
"""
import json
import os
import re
import sys

FIELDS = ("model", "effort", "max_time", "focus_default", "auth", "api_key_helper")
GLOBAL_ONLY = ("auth", "api_key_helper")
SHAPES = {
    "model": (re.compile(r"[A-Za-z0-9][A-Za-z0-9._:-]{0,63}"), "a model identifier (letters, digits, . _ : -; at most 64)"),
    "effort": (re.compile(r"[a-z]{1,20}"), "a lowercase word"),
    "max_time": (re.compile(r"[1-9][0-9]{0,5}"), "a positive whole number of seconds"),
    "focus_default": (re.compile(r"[^\x00-\x1f\x7f]{0,200}"), "one line of at most 200 characters"),
    "auth": (re.compile(r"chatgpt|api-key"), "`chatgpt` or `api-key`"),
    "api_key_helper": (re.compile(r"[^\x00-\x1f\x7f]{0,500}"), "one line of at most 500 characters"),
}
EMPTY_OK = ("focus_default", "api_key_helper")
FIXED_DEFAULTS = {"focus_default": "", "api_key_helper": ""}
LINE = re.compile(r"([A-Za-z_][A-Za-z0-9_]*):(?: (.*))?")


class Invalid(Exception):
    def __init__(self, layer, shown, line, reason):
        super().__init__(reason)
        self.layer, self.shown, self.line, self.reason = layer, shown, line, reason


def parse(path, layer, shown):
    """The fields a profile sets. A missing file sets none; a file that cannot be read is an error."""
    if not os.path.lexists(path):
        return {}
    if not os.path.isfile(path):
        raise Invalid(layer, shown, 0, "it is not a regular file")
    try:
        with open(path, "rb") as fh:
            raw = fh.read(65537)
    except OSError as exc:
        raise Invalid(layer, shown, 0, "it cannot be read (%s)" % (exc.strerror or type(exc).__name__))
    if len(raw) > 65536:
        raise Invalid(layer, shown, 0, "it is larger than 64 KiB")
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        raise Invalid(layer, shown, 0, "it is not UTF-8 text")
    out = {}
    for number, line in enumerate(text.split("\n"), 1):
        line = line[:-1] if line.endswith("\r") else line
        if not line.strip() or line.startswith("#"):
            continue
        match = LINE.fullmatch(line)
        if not match:
            raise Invalid(layer, shown, number, "the line is not `key: value` (no indentation, one space after the colon)")
        key, value = match.group(1), (match.group(2) or "")
        if key not in FIELDS:
            raise Invalid(layer, shown, number, "unknown key `%s` (known: %s)" % (key, ", ".join(FIELDS)))
        if key in out:
            raise Invalid(layer, shown, number, "`%s` is set twice in this file" % key)
        if value != value.strip():
            raise Invalid(layer, shown, number, "`%s` has spaces around its value" % key)
        if value[:1] in ("\"", "'"):
            raise Invalid(layer, shown, number, "`%s` is quoted; write the value without quotes" % key)
        if value.startswith("#") or " #" in value:
            raise Invalid(layer, shown, number, "`%s` has a comment after its value; put comments on their own line" % key)
        if value[:1] in ("|", ">", "[", "{", "&", "*", "!"):
            raise Invalid(layer, shown, number, "`%s` uses YAML syntax this flat format does not have" % key)
        shape, said = SHAPES[key]
        if not shape.fullmatch(value) or (key not in EMPTY_OK and not value):
            raise Invalid(layer, shown, number, "`%s` must be %s" % (key, said))
        out[key] = int(value) if key == "max_time" else value
    return out


def project_file(cwd):
    """(path or None, levels up, the directory looked in last). The nearest profile from `cwd` up to the
    repository root; outside a repository, `cwd` only."""
    chain, at = [], cwd
    while True:
        chain.append(at)
        if os.path.lexists(os.path.join(at, ".git")):
            break
        parent = os.path.dirname(at)
        if parent == at:   # no repository: the working directory alone
            chain = [cwd]
            break
        at = parent
    for levels, folder in enumerate(chain):
        candidate = os.path.join(folder, ".codex-pro", "profile.yaml")
        if os.path.lexists(candidate):
            return candidate, levels, chain[-1]
    return None, 0, chain[-1]


def defaults(path):
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
        out = {"model": data["model"], "effort": data["effort"], "max_time": data["max_time"],
               "auth": data.get("auth", "chatgpt")}
    except (OSError, ValueError, KeyError, TypeError) as exc:
        print("error=defaults_invalid reason=%s" % type(exc).__name__, file=sys.stderr)
        sys.exit(2)
    out.update(FIXED_DEFAULTS)
    return out


def resolve(cwd, home, defaults_path):
    base = defaults(defaults_path)
    global_path = os.path.join(home, ".codex-pro", "profile.yaml")
    found, levels, anchor = project_file(cwd)
    if found and os.path.exists(global_path) and os.path.samefile(found, global_path):
        found = None   # the working directory is the home directory: one file, the global layer
    shown = (".codex-pro/profile.yaml" if levels == 0 else "../" * levels + ".codex-pro/profile.yaml")
    layers = {"global": parse(global_path, "global", "~/.codex-pro/profile.yaml"),
              "project": parse(found, "project", shown) if found else {}}
    values, sources = {}, {}
    ignored = [f for f in GLOBAL_ONLY if f in layers["project"]]
    notice = ("%s in the project profile (%s) is not used: it is read from ~/.codex-pro/profile.yaml only"
              % (" and ".join("`%s`" % f for f in ignored), shown)) if ignored else ""
    for field in FIELDS:
        for layer in (("global",) if field in GLOBAL_ONLY else ("project", "global")):
            if field in layers[layer]:
                values[field], sources[field] = layers[layer][field], layer
                break
        else:
            values[field], sources[field] = base[field], "default"
    return {"values": values, "sources": sources, "notice": notice,
            "global": {"path": "~/.codex-pro/profile.yaml", "exists": os.path.isfile(global_path)},
            "project": {"path": found, "shown": shown if found else None, "levels_up": levels if found else None,
                        "searched_up_to": anchor, "exists": bool(found)}}


def aggregate(sources, relevant):
    used = {sources[f] for f in relevant}
    if "project" in used:
        return "mixed" if "global" in used else "project"
    return "global" if "global" in used else "default"


def main(argv):
    opts = {"--format": "lines", "--relevant": "model,effort,max_time", "--cwd": None, "--home": None, "--defaults": None}
    it = iter(argv)
    for flag in it:
        if flag not in opts:
            print(__doc__, file=sys.stderr)
            return 64
        opts[flag] = next(it, None)
        if opts[flag] is None:
            print(__doc__, file=sys.stderr)
            return 64
    relevant = [f for f in opts["--relevant"].split(",") if f]
    if opts["--format"] not in ("lines", "json", "table") or not relevant or any(f not in FIELDS for f in relevant):
        print(__doc__, file=sys.stderr)
        return 64
    cwd = os.path.realpath(opts["--cwd"] or os.getcwd())
    home = opts["--home"] or os.path.expanduser("~")
    here = os.path.dirname(os.path.realpath(__file__))
    try:
        result = resolve(cwd, home, opts["--defaults"] or os.path.join(here, "defaults.json"))
    except Invalid as bad:
        where = " line=%d" % bad.line if bad.line else ""
        print("error=profile_invalid layer=%s file=%s%s reason=%s" % (bad.layer, bad.shown, where, bad.reason),
              file=sys.stderr)
        return 3
    values, sources = result["values"], result["sources"]
    source = aggregate(sources, relevant)
    if opts["--format"] == "lines":
        for field in FIELDS[:5]:
            print(values[field])
        print(source)
        print(result["notice"])
    elif opts["--format"] == "json":
        print(json.dumps({**values, "profile_source": source, "sources": sources, "notice": result["notice"], "global": result["global"],
                          "project": result["project"]}, ensure_ascii=False))
    else:
        print("| field          | resolved value          | source              |")
        print("| -------------- | ----------------------- | ------------------- |")
        for field in FIELDS:
            shown = "(default)" if sources[field] == "default" else sources[field]
            print("| %-14s | %-23s | %-19s |" % (field, values[field], shown))
        print()
        print("Global profile:  ~/.codex-pro/profile.yaml (%s)" % ("exists" if result["global"]["exists"] else "does not exist"))
        project = result["project"]
        if project["exists"]:
            print("Project profile: %s (exists)" % project["shown"])
        else:
            print("Project profile: .codex-pro/profile.yaml (does not exist; looked from the working directory up to %s)"
                  % project["searched_up_to"])
        if result["notice"]:
            print("Notice: %s" % result["notice"])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
