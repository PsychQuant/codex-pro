#!/usr/bin/env python3
"""List the inline Python programs in shipped files that are started without -I -B (#53).

A program is inline when Python reads it from standard input (`python3 -`, or no program at all) or from the command
line (`python3 -c`, `python3 -m`). Python then looks for modules in the current directory first, which is the user's
project. -I leaves that directory and the PYTHON* variables out; -B writes no __pycache__. A script that is started by
its path is not inline: Python looks beside the script. It does look in PYTHONPATH too, which can name the project (#70);
with --scripts such a call needs the two flags as well.

Usage: inline_python.py [--scripts] FILE...
A Markdown file is read outside its fenced blocks too, except blocks marked as another language than a shell; every
other file is read as shell. A comment line is not read. Prints `FILE:LINE: COMMAND` for each call that is none of
the safe forms below, so a form this script does not know is reported. It does not see an interpreter that is held in a
variable (`"$PYTHON" -`, `"${PYTHON:-python3}" -`).
Exit codes: 0 none, 1 some, 2 a file cannot be read, 64 usage error.
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import md_fences  # noqa: E402  (-I leaves the folder of this file out)

SHELL = ("", "bash", "sh", "shell", "zsh", "console")
# python, python3, python3.13, /usr/bin/python3, "$bin/python3"
CALL = re.compile(r"""(?<![\w.-])python[0-9.]*(?![\w.-])["']?""")
# what may follow the word: the two flags first (or after a -X or -W with its value); the path of a .py file, after any
# option that names no program; a version option
FLAGS = r"""(?:-[XW][ \t]+\S+[ \t]+)*(?:-I[ \t]+-B(?!\w)|-B[ \t]+-I(?!\w)|-(?:IB|BI)[cm]?(?!\w))"""
SCRIPT = (r"""(?:-(?:[bBdEIOqsSuvx]+|[XW][ \t]*\S+)[ \t]+)*"""
          r"""(?:"[^"-][^"]*\.py"|'[^'-][^']*\.py'|[^\s"'$`<>|;&()-][^\s"'`<>|;&()]*\.py)(?=[\s<>|;&)`]|$)""")
VERSION = r"""-(?:V|VV|h|-version|-help)(?!\w)"""
SAFE = re.compile(rf"""[ \t]+(?:{FLAGS}|{SCRIPT}|{VERSION})""")
SAFE_SCRIPTS = re.compile(rf"""[ \t]+(?:{FLAGS}|{VERSION})""")
# the word as text and not as a command: an argument of command -v or of uv, a test like [ -x .../python ], a message
# that echo prints, the name in backticks
LOOKUP = re.compile(r"""(?:(?:command[ \t]+-v|which|type(?:[ \t]+-\w+)?|uv)[ \t]+["']?|--python[ \t]+["']?[^\s"']*"""
                    r"""|\[[ \t]+(?:![ \t]+)?-\w[ \t]+["']?[^\s"']*|echo[ \t]+["'][^"'`(]*)$""")
QUOTED = re.compile(r"`[\w./-]*$")
# the result of the lookup is run after all: "$(command -v python3)" -c ...
RUN = re.compile(r"""[)`]["']?[ \t]+(?:["']?-|\$|\d*<)""")


def shell_lines(path, text):
    """(line number, text, is it shell) of the lines to read; a line that ends in a backslash is joined with the next."""
    lines = text.split("\n")
    markdown = path.endswith(".md")
    wanted, shell = [True] * len(lines), [not markdown] * len(lines)
    if markdown:
        _lines, items = md_fences.parse(text)
        for kind, start, end, info, _body in items:
            if kind == "fence":
                known = (info.split() or [""])[0].lower() in SHELL
                wanted[start:end], shell[start:end] = [known] * (end - start), [known] * (end - start)
    number = 0
    while number < len(lines):
        first, line = number, lines[number]
        if line.lstrip().startswith("#"):  # a comment does not go on to the next line
            number += 1
            continue
        while line.endswith("\\") and number + 1 < len(lines):
            number += 1
            line = line[:-1] + " " + lines[number].lstrip()
        number += 1
        if wanted[first]:
            yield first + 1, line, shell[first]


def unsafe(line, shell, safe=SAFE):
    """The Python calls in one line that may be inline and lack -I -B."""
    for call in CALL.finditer(line):
        rest = line[call.end():]
        before = line[:call.start()]
        if safe.match(rest) or (LOOKUP.search(before) and not RUN.match(rest)):
            continue
        if QUOTED.search(before) and rest.startswith("`"):
            continue
        # outside a shell block the bare word is only a name
        if shell or re.match(r"[ \t]+(?:-|\d*[<>])", rest):
            yield line[call.start():].strip()


def main(argv):
    safe = SAFE_SCRIPTS if argv[1:2] == ["--scripts"] else SAFE
    if safe is SAFE_SCRIPTS:
        argv = argv[1:]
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
        for number, line, shell in shell_lines(path, text):
            for command in unsafe(line, shell, safe):
                print("%s:%d: %s" % (path, number, command))
                found += 1
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
