#!/usr/bin/env python3
"""List the inline Python programs in shipped files that Python would start without -I -B (#53).

A program is inline when Python reads it from standard input (`python3 -`, or no program at all) or from the command
line (`python3 -c`, `python3 -m`). Python then looks for modules in the current directory first, which is the user's
project. -I leaves that directory and the PYTHON* variables out; -B writes no __pycache__. A script that is started by
its path is not inline: Python looks beside the script.

Usage: inline_python.py FILE...
Markdown files are read outside and inside their fenced blocks, except blocks marked as another language; every other
file is read as shell. A comment line is not read. Prints `FILE:LINE: COMMAND` for each program without both flags.
Exit codes: 0 none, 1 some, 2 a file cannot be read, 64 usage error.
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import md_fences  # noqa: E402  (-I leaves the folder of this file out)

SHELL = ("", "bash", "sh", "shell", "zsh", "console")
# python, python3, python3.13, /usr/bin/python3, "$bin/python3"; then the options up to the first other word. What
# follows them is only looked at, so that a second call on the same line is found too.
CALL = re.compile(r"""(?<![\w.-])python[0-9.]*["']?(?P<options>(?:[ \t]+-(?:[WX][ \t]+\S+|[^\s`'")|;&<>]*))*)(?=(?P<rest>[ \t]*[^\n]*))""")


def shell_lines(path, text):
    """(line number, text) of the lines to read, a line that ends in a backslash joined with the next one."""
    lines = text.split("\n")
    wanted = [True] * len(lines)
    if path.endswith(".md"):
        _lines, items = md_fences.parse(text)
        for kind, start, end, info, _body in items:
            if kind == "fence" and (info.split() or [""])[0].lower() not in SHELL:
                wanted[start:end] = [False] * (end - start)
    number = 0
    while number < len(lines):
        first, line = number, lines[number]
        while line.endswith("\\") and number + 1 < len(lines):
            number += 1
            line = line[:-1] + " " + lines[number].lstrip()
        number += 1
        if wanted[first] and not line.lstrip().startswith("#"):
            yield first + 1, line


def unsafe(line):
    """The inline Python calls in one line of shell that lack -I or -B."""
    for call in CALL.finditer(line):
        # -W and -X take a value, which may be the next word
        options = re.sub(r"-[WX][ \t]+\S+", "", call.group("options")).split()
        rest = call.group("rest").strip()
        letters = "".join(o[1:] for o in options if not o.startswith("--"))
        if any(o in ("-V", "-VV", "--version", "--help", "-h") for o in options):
            continue
        given = "-" in options or re.search(r"[cm]", letters)
        # Without a program Python reads its standard input: a here-document, a file or a pipe. The word alone at the
        # end of a command, with no option and nothing piped into it, is a mention (`command -v python3`) or a shell.
        piped = re.search(r"\|[ \t]*(?:[\w./$\"'{}-]*/)?$", line[:call.start()])
        ends = re.match(r"$|[)|;&]", rest)
        if not given and not rest.startswith("<") and not (ends and (options or piped)):
            continue
        if "I" not in letters or "B" not in letters:
            yield (call.group(0) + call.group("rest")).strip()


def main(argv):
    if len(argv) < 2:
        sys.stderr.write(__doc__)
        return 64
    found = 0
    for path in argv[1:]:
        try:
            with open(path, encoding="utf-8") as handle:
                text = handle.read()
        except (OSError, UnicodeDecodeError) as error:
            sys.stderr.write("%s: %s\n" % (path, error))
            return 2
        for number, line in shell_lines(path, text):
            for command in unsafe(line):
                print("%s:%d: %s" % (path, number, command))
                found += 1
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
