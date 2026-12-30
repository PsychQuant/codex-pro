## ADDED Requirements

### Requirement: Test checks do not pipe into a quiet grep

A check in a shell script under `tests/` SHALL NOT pipe text into a `grep` that has a quiet flag. It SHALL hand the text to `grep` as a here-string (`grep -q PATTERN <<<"$text"`). Under `pipefail` a quiet `grep` ends at its first match, the writer that is still writing gets SIGPIPE, and the pipeline fails although the text matches: a positive check fails without a reason, and a check for absence passes although the forbidden text is there. When a check reads the output of a command that is meant to succeed, a failure of the command SHALL fail that check or another check of the same file, for example with `if out=$(command) && grep -q PATTERN <<<"$out"`. `pipefail` SHALL stay on.

`tests/static.sh` SHALL scan every `*.sh` file under `tests/` and SHALL name the file and the line of every pipe into a quiet `grep`, one report for each pipe. The scan is a guard, not a shell parser: it SHALL report every row of the table below that is marked "caught", and SHALL report no row that is marked "not caught". For a form that is not in the table there is no promise in either direction.

A line is exempt only when it ends with the comment `# pipe-grep: allowed (<reason>)`, where the reason is not empty, its parentheses are balanced, and the outer parenthesis closes at the end of the line. A script that is a symbolic link, that is not readable as UTF-8 text, or that the scan leaves inside an open quote, substitution or here-document SHALL fail the static layer with its name, because a part of it was not looked at.

#### Scenario: A pipe into a quiet grep fails the static layer

- **WHEN** a script under `tests/` holds a pipe into a quiet `grep`
- **THEN** `tests/static.sh` fails and names the file, the line and the text of the line

##### Example: forms the scan knows

| Line of a test script | Result |
| --------------------- | ------ |
| `echo a \| grep -q b` | caught |
| `echo a \|grep -q b` | caught |
| `echo a \|& grep -q b` | caught |
| `(echo a)\|grep -q b` | caught |
| `if ! echo a \| grep -q b; then :; fi` | caught |
| `echo a \| grep -Fq b` | caught |
| `echo a \| grep -Eq b` | caught |
| `echo a \| grep -Fxq b` | caught |
| `echo a \| grep -qE b` | caught |
| `echo a \| grep -qm1 b` | caught |
| `echo a \| grep -q -- b` | caught |
| `echo a \| grep -i -q b` | caught |
| `echo a \| grep "-q" b` | caught |
| `echo a \| grep -q>/dev/null b` | caught |
| `echo a \| grep b -q` | caught |
| `echo a \| grep -e "b c" -q` | caught |
| `echo a \| grep -e "" -q` | caught |
| `echo a \| grep --quiet b` | caught |
| `echo a \| grep --silent b` | caught |
| `echo a \| grep --max-count 1 -q b` | caught |
| `echo a \| grep --color -q b` | caught |
| `echo a \| egrep -q b` | caught |
| `echo a \| fgrep -q b` | caught |
| `echo a \| /usr/bin/grep -q b` | caught |
| `echo a \| \grep -q b` | caught |
| `echo a \| LC_ALL=C grep -q b` | caught |
| `echo a \| command grep -q b` | caught |
| `echo a \| command -p grep -q b` | caught |
| `echo a \| env -i LC_ALL=C grep -q b` | caught |
| `echo a \| sudo -u root grep -q b` | caught |
| `echo a \| nice -n 5 grep -q b` | caught |
| `echo a \| time grep -q b` | caught |
| `(echo a \| grep -q b)` | caught |
| `x=$(echo a \| grep -q b)` | caught |
| `echo $# \| grep -q b` | caught |
| `echo ${x#a} \| grep -q b` | caught |
| `echo a#b \| grep -q b` | caught |
| `echo $((16#ff)) \| grep -q b` | caught |
| `echo $((1<<2)) \| grep -q b` | caught |
| `echo a \| grep -q b # pipe-grep: allowed` | caught |
| `echo a \| grep -q b # pipe-grep: allowed ()` | caught |
| `echo a \| grep -q b # pipe-grep: allowed (reason` | caught |
| `echo a \| grep -q b # pipe-grep: allowed (reason))` | caught |
| `echo a \| grep -q b # pipe-grep: allowed (reason (open)` | caught |
| `echo a \| grep -q b # pipe-grep: allowed (one) or (two)` | caught |
| `echo "# pipe-grep: allowed (reason)" \| grep -q b` | caught |
| `echo a \| grep -q b # pipe-grep: allowed (reason)` | not caught |
| `echo a \| grep -q b # pipe-grep: allowed (reason (in detail))` | not caught |
| `grep -q b <<<"$a"` | not caught |
| `grep -q b file` | not caught |
| `echo a \| grep b` | not caught |
| `echo a \| grep -c b` | not caught |
| `echo a \|\| grep -q b file` | not caught |
| `echo a \| sort; grep -q b file` | not caught |
| `echo a \| grep b; grep -q c file` | not caught |
| `echo a \| grep b && grep -q c file` | not caught |
| `case $x in egrep\|grep) grep -q b file ;; esac` | not caught |
| `echo a \| grep -e -q` | not caught |
| `echo a \| grep --regexp -q` | not caught |
| `echo a \| grep -- -q` | not caught |
| `echo a \| grep "b -q"` | not caught |
| `echo a \| command -v grep -q b` | not caught |
| `echo a \\| grep -q b` | not caught |
| `echo "a \| grep -q b"` | not caught |
| `echo 'a \| grep -q b'` | not caught |
| `echo a # \| grep -q b` | not caught |

##### Example: two pipes on one line

- **GIVEN** a script whose second line is `echo a | grep -q b && echo c | grep -q d`
- **WHEN** the scan reads it
- **THEN** it reports line 2 twice, and its exit code is 1

##### Example: a pipe over two lines

- **GIVEN** a script whose lines 2 and 3 are `echo a | \` and `grep -q b`, and whose lines 4 and 5 are `echo c |` and `grep -q d`
- **WHEN** the scan reads it
- **THEN** it reports line 2 and line 4, and its exit code is 1

##### Example: text that is not code

- **GIVEN** a script that holds `| grep -q b` in the second line of a quoted string, behind nested quotes and substitutions, and in the body of a here-document, and a pipe into a quiet `grep` after all of them
- **WHEN** the scan reads it
- **THEN** it reports the last pipe and nothing else

#### Scenario: A script that was not looked at fails the static layer

- **WHEN** the scan cannot read a script under `tests/` to its end
- **THEN** it names the script and why, and its exit code is 2

##### Example: scripts the scan refuses

| `*.sh` entry under `tests/` | The scan names |
| --------------------------- | -------------- |
| a symbolic link to a script | `not a regular file` |
| a symbolic link to a directory | `not a regular file` |
| a script with a byte that is not UTF-8 | `UnicodeDecodeError` |
| a script that ends inside a quoted string | `ends inside a quote` |
| a script that ends inside a here-document | `ends inside a here-document` |

#### Scenario: The size of a text does not change a check

- **WHEN** a check under `pipefail` matches a text that is larger than a pipe holds
- **THEN** a here-string check gives the right answer every time, for a text that must match and for a text that must not

##### Example: 256 KB behind the match

- **GIVEN** `pipefail` is on and a text has the match on its first line and 256 KB after it
- **WHEN** a positive check and a check for absence each run 20 times with a here-string
- **THEN** all 40 results are right
