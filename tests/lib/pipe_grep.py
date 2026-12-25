#!/usr/bin/env python3
"""Find test checks that pipe into a quiet grep (#31; openspec/specs/tests, "Test checks do not pipe into a quiet
grep"). Usage: pipe_grep.py <repository root>. It reads every *.sh file under <root>/tests and prints
"<file>:<line>: <text of the line>" for each such pipe. Exit 0: none, 1: some, 2: a script was not read to its end.

It is a guard, not a shell parser. It follows quotes, comments, substitutions and here-documents far enough to know
which text is code, and it knows the forms in the table of that requirement. #43 lists forms it does not promise.
"""
import os
import re
import sys

ASSIGNMENT = re.compile(r"[A-Za-z_]\w*\+?=")
HEREDOC = re.compile(r"""<<(-?)[ \t]*((?:\\.|'[^']*'|"[^"]*"|[^\s;&|<>()'"\\])+)""")
REDIRECTION = re.compile(r"<<<|<>|&?>>|&>|>\||[<>]&?")
# Letters of the options that take a value: the rest of the word, or the next word when nothing is left.
GREP_VALUES = "efmABCdD"
GREP_LONG_VALUES = ("--after-context", "--before-context", "--binary-files", "--context", "--devices", "--directories",
                    "--exclude", "--exclude-dir", "--exclude-from", "--file", "--include", "--label", "--max-count",
                    "--regexp")
PREFIX_VALUES = {"command": "", "env": "CPSu", "nice": "n", "sudo": "CDghpRrTtUu", "time": "fo"}


class Unreadable(Exception):
    pass


class Command:
    """The simple command that the scan is in: its finished words, the open one, and the pipe that feeds it."""

    def __init__(self, arithmetic=False):
        self.words, self.word, self.pipe = [], None, None
        self.arithmetic = arithmetic  # inside $(( )) and (( )), where << is a shift

    def add(self, text):
        self.word = (self.word or "") + text

    def end_word(self):
        if self.word is not None:
            self.words.append(self.word)
            self.word = None


def takes_next_word(option, value_letters):
    """True for a cluster of short options such as -Eu whose last letter is the first one that takes a value."""
    values = [at for at, letter in enumerate(option) if at and letter in value_letters]
    return not option.startswith("--") and values[:1] == [len(option) - 1]


def is_quiet_grep(words):
    words = list(words)
    while words:
        word = words.pop(0)
        name = word.rsplit("/", 1)[-1]
        if ASSIGNMENT.match(word):
            continue
        if name in ("grep", "egrep", "fgrep"):
            break
        if name not in PREFIX_VALUES:
            return False
        while words and words[0].startswith("-"):
            option = words.pop(0)
            if name == "command" and re.search("[vV]", option):
                return False  # it looks grep up and does not run it
            if takes_next_word(option, PREFIX_VALUES[name]):
                del words[:1]
    while words:
        word = words.pop(0)
        if word == "--":
            return False
        if word in ("--quiet", "--silent"):
            return True
        if re.match("-[^-]", word) and "q" in re.split("[%s]" % GREP_VALUES, word)[0]:
            return True
        if word in GREP_LONG_VALUES or takes_next_word(word, GREP_VALUES):
            del words[:1]
    return False


def quiet_pipes(text):
    """The lines of the pipes into a quiet grep, one entry for each pipe, and the comment of every line that has one."""
    found, comments, heredocs = [], {}, []
    closers, commands = [], [Command()]  # what ends each open construct; the command at each level of code
    at = 0

    def line():
        return text.count("\n", 0, at) + 1

    def here(start):
        return text.startswith(start, at)

    def end_command(pipe=None):
        command = commands[-1]
        command.end_word()
        if command.pipe and is_quiet_grep(command.words):
            found.append(command.pipe)
        command.words, command.pipe = [], pipe

    def close_code():
        end_command()
        closers.pop()
        commands.pop()

    while at < len(text):
        command, closer, char = commands[-1], closers[-1] if closers else "", text[at]
        if char == "\\":
            escaped = text[at + 1:at + 2]
            if escaped != "\n":
                command.add(escaped if closer != '"' or escaped in '$`"\\' else char + escaped)
            at += 2
        elif closer != '"' and (char == "'" or here("$'")):
            quoted = re.compile(r"'([^']*)'|\$'((?:\\.|[^'\\])*)'", re.S).match(text, at)
            if not quoted:
                raise Unreadable("ends inside a quote")
            command.add(quoted.group(1) or quoted.group(2) or "")
            at = quoted.end()
        elif char == '"':
            command.add("")
            if closer == '"':
                closers.pop()
            else:
                closers.append('"')
            at += 1
        elif here("${"):
            command.add("${")
            closers.append("}")
            at += 2
        elif here("$(") or (char == "`" and closer != "`"):
            command.add("$")
            closers.append(")" if char == "$" else "`")
            commands.append(Command(here("$((")))
            at += 2 if char == "$" else 1
        elif char == closer and char in "}`":
            if char == "`":
                close_code()
            else:
                closers.pop()
                command.add(char)
            at += 1
        elif closer in ('"', "}"):
            command.add(char)
            at += 1
        # From here on the scan is in code.
        elif char == "\n":
            command.end_word()
            if command.words:  # a line may end between a pipe and the command that reads it
                end_command()
            at += 1
            for tabs, end in heredocs:
                body = re.compile(r"(?:.*\n)*?%s%s(?=\n|\Z)" % (r"\t*" if tabs else "", re.escape(end))).match(text, at)
                if not body:
                    raise Unreadable("ends inside a here-document")
                at = body.end()
            heredocs = []
        elif char in " \t":
            command.end_word()
            at += 1
        elif char == "#" and command.word is None:
            comment = re.compile(".*").match(text, at).group()
            comments[line()] = comment
            at += len(comment)
        elif here("(") or here("<(") or here(">("):
            commands.append(Command(command.arithmetic or (here("((") and command.word is None)))
            command.add("(")
            closers.append(")")
            at += 1 if char == "(" else 2
        elif char == ")":
            if closer == ")":
                close_code()
            else:  # the end of a pattern in a case
                end_command()
            at += 1
        elif char in "<>" or here("&>"):
            command.end_word()
            heredoc = None if command.arithmetic or here("<<<") else HEREDOC.match(text, at)
            if heredoc:
                heredocs.append((heredoc.group(1), re.sub(r"""\\(.)|['"]""", r"\1", heredoc.group(2))))
                at = heredoc.end()
            else:
                at = REDIRECTION.match(text, at).end()
        elif char == "|":
            if here("||"):
                end_command()
                at += 2
            else:
                end_command(pipe=line())
                at += 2 if here("|&") else 1
        elif char in ";&":
            end_command()
            at += 1
        else:
            command.add(char)
            at += 1
    if closers or heredocs:
        raise Unreadable("ends inside a quote, a substitution or a here-document")
    end_command()
    return found, comments


def is_allowed(comment):
    marker = re.fullmatch(r"#\s*pipe-grep: allowed \((.*\S.*)\)\s*", comment)
    if not marker:
        return False
    depth = 0
    for char in marker.group(1):
        depth += (char == "(") - (char == ")")
        if depth < 0:
            return False
    return depth == 0


def main(root):
    sites, refused = [], []

    def refuse(path, why):
        refused.append("%s: %s" % (os.path.relpath(path, root), why))

    for directory, subdirectories, files in os.walk(os.path.join(root, "tests"),
                                                    onerror=lambda error: refuse(error.filename, type(error).__name__)):
        subdirectories.sort()
        links = [name for name in subdirectories if os.path.islink(os.path.join(directory, name))]
        for name in sorted(links + [name for name in files if name.endswith(".sh")]):
            path = os.path.join(directory, name)
            if os.path.islink(path) or not os.path.isfile(path):
                refuse(path, "not a regular file")
                continue
            try:
                with open(path, encoding="utf-8") as handle:
                    text = handle.read()
                found, comments = quiet_pipes(text)
            except (OSError, UnicodeDecodeError) as error:
                refuse(path, type(error).__name__)
            except Unreadable as error:
                refuse(path, error)
            else:
                lines = text.split("\n")
                sites.extend("%s:%d: %s" % (os.path.relpath(path, root), number, lines[number - 1].strip())
                             for number in sorted(found) if not is_allowed(comments.get(number, "")))
    for entry in sites + refused:
        print(entry)
    return 2 if refused else 1 if sites else 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("usage: pipe_grep.py <repository root>", file=sys.stderr)
        sys.exit(64)
    sys.exit(main(sys.argv[1]))
