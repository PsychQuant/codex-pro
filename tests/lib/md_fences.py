#!/usr/bin/env python3
"""Read the fenced code blocks of a Markdown file the way CommonMark does (#53).

A fence opens with three or more backticks or tildes (an info string may follow; after
backticks it may not hold a backtick) and closes with a line of the same character, at least
as long as the opening run, followed by nothing but spaces or tabs. A shorter run, a run of
the other character, or a line indented four or more spaces deeper than the opening fence is
content of the open block. A block that is never closed runs to the end of the file. Leading
spaces before an opening fence are accepted, as the tests did before, so that a fence inside
a list item counts. This helper does not know lists, so it also takes a fence line in a block
of indented code for an opening fence. The content keeps its own indentation except for the
spaces the opening fence was indented by.

A heading line inside a fenced block (for instance a shell comment such as `# note`) is not a
heading, so it does not end a section.

Usage:
  md_fences.py prose   FILE                    text outside every fenced block
  md_fences.py section FILE HEADING            the section under HEADING, fences included,
                                               up to the next heading of the same or a
                                               higher level
  md_fences.py count   FILE HEADING LANG       number of blocks in that section whose info
                                               string starts with the word LANG
  md_fences.py block   FILE HEADING LANG N     the N-th such block (1-based), content only

Exit codes: 0 done, 1 heading or block not found, 64 usage error.
"""

import re
import sys

FENCE_OPEN = re.compile(r"^( *)(`{3,}|~{3,})(.*)$")
HEADING = re.compile(r"^ {0,3}(#{1,6})(?:[ \t]|$)")


def parse(text):
    """Return a list of (kind, start, end, info, body) items over the lines of text.

    kind is "text" for one line outside any fence, "fence" for a whole fenced block.
    start and end are line indexes (end exclusive).
    """
    lines = text.split("\n")
    items = []
    i = 0
    while i < len(lines):
        match = FENCE_OPEN.match(lines[i])
        if match and not (match.group(2)[0] == "`" and "`" in match.group(3)):
            indent, run, info = len(match.group(1)), match.group(2), match.group(3).strip()
            close = re.compile(r"^ {0,%d}%s{%d,}[ \t]*$" % (indent + 3, re.escape(run[0]), len(run)))
            j = i + 1
            while j < len(lines) and not close.match(lines[j]):
                j += 1
            body_lines = []
            for line in lines[i + 1:j]:
                strip = len(line) - len(line.lstrip(" "))
                body_lines.append(line[min(strip, indent):])
            body = "\n".join(body_lines) + ("\n" if body_lines else "")
            end = min(j + 1, len(lines))
            items.append(("fence", i, end, info, body))
            i = end
        else:
            items.append(("text", i, i + 1, "", lines[i]))
            i += 1
    return lines, items


def section(lines, items, heading):
    level = len(heading) - len(heading.lstrip("#"))
    start = None
    for kind, first, _end, _info, body in items:
        if kind != "text":
            continue
        if start is None:
            if body == heading:
                start = first
            continue
        match = HEADING.match(body)
        if match and len(match.group(1)) <= level:
            return start, first
    if start is None:
        return None
    return start, len(lines)


def main(argv):
    if len(argv) < 3:
        sys.stderr.write(__doc__)
        return 64
    mode, path = argv[1], argv[2]
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    lines, items = parse(text)

    if mode == "prose":
        if len(argv) != 3:
            return 64
        sys.stdout.write("\n".join(body for kind, _s, _e, _i, body in items if kind == "text"))
        return 0

    if mode not in ("section", "count", "block") or len(argv) < 4:
        sys.stderr.write(__doc__)
        return 64
    bounds = section(lines, items, argv[3])
    if bounds is None:
        sys.stderr.write("heading not found: %s\n" % argv[3])
        return 1
    first, last = bounds

    if mode == "section":
        if len(argv) != 4:
            return 64
        sys.stdout.write("\n".join(lines[first:last]) + "\n")
        return 0

    if len(argv) < 5:
        return 64
    lang = argv[4]
    blocks = [
        body
        for kind, start, _end, info, body in items
        if kind == "fence" and first <= start < last and (info.split() or [""])[0] == lang
    ]
    if mode == "count":
        if len(argv) != 5:
            return 64
        print(len(blocks))
        return 0

    if len(argv) != 6:
        return 64
    try:
        index = int(argv[5])
    except ValueError:
        return 64
    if not 1 <= index <= len(blocks):
        sys.stderr.write("no block %d of %s under %s\n" % (index, lang, argv[3]))
        return 1
    sys.stdout.write(blocks[index - 1])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
