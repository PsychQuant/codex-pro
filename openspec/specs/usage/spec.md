# usage Specification

## Purpose

讓人查得到經 `codex-call` 送出的每一次 Codex 請求用了多少 token（`codex exec` 的不算）：讀 `codex-call` 在本機留下的紀錄，列出、加總、匯出，並把帳戶額度的變化列在旁邊，不分給任何一次請求。

## Requirements

### Requirement: Usage skill reads the journal and nothing else

The plugin SHALL expose a `/codex-pro:codex-usage` skill at `plugins/codex-pro/skills/codex-usage/SKILL.md` that runs `scripts/usage.swift` with `/usr/bin/swift`. The script SHALL read the records that `codex-call` leaves in `~/.codex-call-usage/<YYYY-MM>/` (`--journal` names another folder). It SHALL NOT send a request, sign in, start Codex, keep a database or change a record. `--view requests` (the default) SHALL print one row for each request with the work it was labelled with, the model, the effort, the speed, the status, the times and the counts that the server reported. `--format csv` and `json` SHALL also hold the identifiers of the request, the response and the attempt, and the kind of the backend and of the credential.

#### Scenario: A request is one row with what the server reported

- **WHEN** the journal holds the `start`, `terminal` and `end` records of one attempt
- **THEN** the report has one row with the labels of `start`, the counts of `terminal`, and the status and elapsed time of `end`
- **AND** `net_new_input_tokens` is the input without its cached part

##### Example: A completed request

- **GIVEN** a request with 90 input tokens (50 cached), 10 output tokens (6 reasoning) and 100 in total
- **WHEN** the report runs
- **THEN** the row has net new input 40, total 100 and coverage `complete`

#### Scenario: Every record of the vendored codex-call is read

- **WHEN** the bundled snapshot of `codex-call` records its requests
- **THEN** the report reads every file without a complaint and shows the labels, the counts and the limits as they were sent

##### Example: Four requests

- **GIVEN** a server on this computer that answers one labelled request, one with a renamed usage field, one with HTTP 429, and one more
- **WHEN** the vendored `codex-call` sends them and the report runs
- **THEN** it has four rows with the coverages `complete`, `partial`, `unknown` and `complete`, and the limits change by 2, 0 and 2 points

#### Scenario: Requests can be selected, grouped and sorted

- **WHEN** the user gives a field and a value, `--group`, or `--sort`
- **THEN** only the matching requests are shown, added up over the named fields, or put in that order with unknown values last
- **AND** a field, a view or a day that does not exist, an argument given twice, or a `--group` or `--sort` without a field ends with exit status 2 and a message, without a report

##### Example: Six seats of one task

- **GIVEN** six overlapping requests of the task `review`, each with 100 tokens in total
- **WHEN** the report runs with `--group day,task`
- **THEN** it has one row with 6 requests, 600 tokens and the sum of the six elapsed times

#### Scenario: Days and times are those of the reader

- **WHEN** a day is filtered, grouped or printed
- **THEN** it is the calendar day of the computer's time zone, and a printed time carries its offset

##### Example: Midnight in Taipei

- **GIVEN** a request that started at 16:00 UTC on 3 February
- **WHEN** the report runs in the time zone of Taipei
- **THEN** its day is 4 February

---
### Requirement: Producers label their requests

`codex-review`, `codex-adversarial-review` and `codex-rescue` SHALL pass `--usage-task` with the name of the producer, `--usage-project` with `repo:` and the name of the folder of the repository (or of the current folder outside one), and `--usage-call-id` with the name of the result file without its extension. The time in both names SHALL be UTC in the form `YYYYMMDDTHHMMSSZ`, because `codex-call` refuses a label with a `+` and then sends nothing. In the name of the folder, every byte that `codex-call` does not accept SHALL be replaced by `_`, and a name that was changed SHALL be followed by a dot and eight digits of its hash, so that two names stay two names; folders of the same name in different places share a label, and the skill SHALL say so. `codex-call` SHALL accept the label of any folder. `--usage-issue`, `--usage-round` and `--usage-seat` SHALL be passed only when the user named them, quoted, and only when the value has characters that `codex-call` accepts. `codex-visual-xval` SHALL pass `--usage-task visual-xval`, its round as `--usage-round`, and the same `--usage-project`. A `codex-call` whose `--help` does not list `--usage-task` SHALL NOT be given any argument that starts with `--usage-`.

#### Scenario: A producer labels its request

- **WHEN** a producer starts a request with the bundled `codex-call`
- **THEN** the request record can be matched with the result file of that run

##### Example: A review

- **GIVEN** a review whose result goes to `.codex-pro/review-20010203T040506Z.md`
- **WHEN** it starts `codex-call`
- **THEN** the arguments hold `--usage-task review --usage-call-id review-20010203T040506Z`

##### Example: A folder whose name looks like a credential

- **GIVEN** the folders `sk-learn-demo`, one of 32 digits and letters, and two with names in Chinese of the same length
- **WHEN** each producer makes the label, and the vendored `codex-call` gets it
- **THEN** all four requests are sent, and the report shows four projects

##### Example: An older codex-call on PATH

- **GIVEN** a `codex-call` whose `--help` does not list `--usage-task`
- **WHEN** `codex-visual-xval` asks for its first round
- **THEN** no argument starts with `--usage-`

---
### Requirement: Unknown is never zero

A count that the server did not report SHALL be shown as unknown. A count above 2^53, a percentage above a million and a time after the year 9999 SHALL be unknown, and so SHALL an elapsed time that a clock set back would make negative. A sum SHALL say how many requests it leaves out: `unknown` for the total, and `left_out` for every other sum that leaves out a different number. `coverage` SHALL be `complete` only for a completed request whose input, cached input, output, reasoning and total are all known and consistent and whose usage has no field that the recorder did not know; otherwise it is `unknown` when the record has neither a count nor an unknown field, `conflict` when copies of one response contradict each other, and `partial` in every other case.

#### Scenario: A missing count is unknown and never zero

- **WHEN** a request failed, was cut off, reported no usage, or has neither a terminal nor an end record
- **THEN** its missing counts are empty, and a request with neither record has the status `open`

##### Example: Failed, cut off and still open requests

- **GIVEN** one rate-limited, one timed-out, one incomplete request with only its input count, one without usage, and one without an end
- **WHEN** the report groups them
- **THEN** the row says 5 requests, 5 unknown, and no total

##### Example: A request without the details

- **GIVEN** a complete request, and one that reported only its input 90, output 10 and total 100
- **WHEN** the report groups them
- **THEN** the input is 180, the cached input is 50, `unknown` is 0, and `left_out` says 1 for the cached input

##### Example: A lost worker that was found days later

- **GIVEN** a request whose `end` record was written by another process three days after its start, without `elapsed_ms`
- **WHEN** the report runs
- **THEN** its status is `worker_lost`, and its end and its elapsed time are unknown

#### Scenario: A field the recorder does not know keeps a row from being complete

- **WHEN** the usage of a record has `unrecognized` fields
- **THEN** the row shows them and its coverage is `partial`

##### Example: A renamed field

- **GIVEN** a complete usage that also has `unrecognized: {audio_tokens: 3}`
- **WHEN** the report runs
- **THEN** the total is shown, the field is listed, and the coverage is `partial`

#### Scenario: What cannot be read is named and does not stop the report

- **WHEN** a file of the journal is damaged, has another schema, is a symbolic link or larger than 1 MB, a month of it cannot be listed, or `--events` holds an answer of the app server without its `method`
- **THEN** standard error names the file or the month, and the other records are reported
- **AND** a journal that cannot be listed at all ends with exit status 2

##### Example: A damaged file among good ones

- **GIVEN** one good request, one file that is cut off, one of schema 99, and one symbolic link
- **WHEN** the report runs
- **THEN** it has one row, and standard error names the three files

##### Example: A month without permission

- **GIVEN** one good request in February and a folder of March that cannot be listed
- **WHEN** the report runs
- **THEN** it has one row, and standard error names March

#### Scenario: No journal is told apart from an empty result

- **WHEN** nothing has been recorded yet, or `--journal` names a folder that does not exist
- **THEN** the first says so and ends with exit status 0, and the second ends with exit status 2

##### Example: First use and a mistyped folder

- **GIVEN** a home folder without a journal
- **WHEN** the report runs without `--journal`, and then with a folder that does not exist
- **THEN** the first prints an empty report and the second fails

---
### Requirement: A request is counted once

Every attempt SHALL be a request of its own, also when it repeats an earlier one. The same response ID in more than one attempt SHALL be one request: it goes to the attempt whose terminal record is the earliest, a label that attempt lacks is taken from a copy, and when counts of the copies contradict each other, all counts of that request become unknown.

#### Scenario: Every attempt counts once

- **WHEN** a request is tried again, or a response is recorded twice
- **THEN** each try is one row, and the response that came twice is one row with `copies` 2

##### Example: Two retries and a replayed response

- **GIVEN** a failed attempt, a second attempt, a third attempt, and a fourth with the response ID of the third
- **WHEN** the report groups them by task
- **THEN** it says 3 requests, 1 unknown and the tokens of two

#### Scenario: The speed of a request is told in one word

- **WHEN** the server reports the tier `priority`
- **THEN** the speed is `fast`, the word that the caller used, and `speed_source` says whether the server or only the caller named it
- **AND** `requested_speed` keeps what the caller asked for; a table shows it when a request got another speed, and shows `speed_source` when a speed was never confirmed
- **AND** `--group speed`, and any grouping of requests selected with `--speed`, adds these up apart, and a speed that neither side named is unknown

##### Example: A fast request

- **GIVEN** one fast request that the server answered with `priority`, and one fast request that timed out
- **WHEN** the report runs with `--speed fast`
- **THEN** it has both, one with the source `effective` and one with `requested`

##### Example: A speed that was not given

- **GIVEN** a request for `ultrafast` that the server answered with `default`
- **WHEN** the report runs with `--requested-speed ultrafast`
- **THEN** the row has the speed `default` and the requested speed `ultrafast`

---
### Requirement: Account limits are shown beside the requests and never divided among them

`--view limits` SHALL list each reading of a limit. A change SHALL be given only between two readings of the same account, limit and window length that have the same reset time, where the second is not lower and is not past that reset time. The first of the two SHALL be the latest reading before it, except after a reading that was lower: then it is the highest reading of that window, also when another window or a gap lies between, so that a way down and back up is not taken for use. Two different answers at one moment SHALL make both, and the interval after them, incomparable. A reading without a name SHALL NOT be taken for the main limit. The limits in a session file of the Codex CLI are the last ones that session knew: they SHALL be listed as `repeated` and never compared. A table with more than one account SHALL name the account of each row. A change SHALL come with the number of recorded requests that ran in that interval and the number of those that may have, because their end is not known and they started less than a day before, and SHALL NOT be attributed to one of them.

#### Scenario: A limit changes only between two comparable readings

- **WHEN** the reset time changes, the percentage falls, or two answers arrive at one moment
- **THEN** the row says so and gives no change

##### Example: A window that comes back

- **GIVEN** the readings 41 %, 3 % (new reset time), 41 % (the first reset time), 3 % and 5 % (a third reset time)
- **WHEN** the limits are reported
- **THEN** only the last reading has a change, of 2 points

##### Example: A reading that falls and comes back

- **GIVEN** the readings 48 %, 30 %, 48 % and 50 % of one window
- **WHEN** the limits are reported
- **THEN** the second row says that it fell, the third has a change of 0 points and the fourth of 2 points

##### Example: Two answers at one moment

- **GIVEN** the readings 1 %, then 2 % and 80 % at one moment, then 81 % and 82 %
- **WHEN** the limits are reported
- **THEN** only the last reading has a change, of 1 point

#### Scenario: A change of a limit is never given to one request

- **WHEN** requests overlap the interval between two readings
- **THEN** the row counts them, and counts apart those that may have run in it but have no known end
- **AND** a request that ended as the interval began, or started as it ended, is not counted, and a response that came in several attempts counts in the time of the first

##### Example: Two requests in one interval

- **GIVEN** two finished requests and one open request of the account between the readings 10 % and 19 %
- **WHEN** the limits are reported
- **THEN** the second row says a change of 9 points, 2 requests in the interval and 1 open request

#### Scenario: A running total is a difference and not a request

- **WHEN** `--events` gives notifications of the Codex app server or a session file of the Codex CLI
- **THEN** `--view threads` shows the increase between two totals of one thread, and no request is added

##### Example: A recount between two responses

- **GIVEN** the totals 700, 700 and 1410 of one thread, whose second notification is a local recount
- **WHEN** the threads are reported
- **THEN** the increases are 0 and 710, and `--view requests` stays empty

##### Example: A forked session

- **GIVEN** a session file with its own `session_meta`, then that of its parent, and the totals 150 and 550
- **WHEN** the threads are reported
- **THEN** both rows belong to the forked session, with an increase of 400

---
### Requirement: An exported report is private

`--output` SHALL create a file that only its owner can read, and SHALL refuse a path where something already is. Control characters other than a tab and a line break, and characters that reorder text, SHALL NOT reach a report or standard error. In CSV, text that a spreadsheet would run as a formula SHALL get an apostrophe in front, and a line break inside a value SHALL NOT start a new row. The skill SHALL tell the user not to commit the file.

#### Scenario: A report file is private and replaces nothing

- **WHEN** the report is written to a file
- **THEN** the file has mode 0600, and a second run to the same path fails and leaves it as it was

##### Example: A CSV file

- **GIVEN** a request whose task holds a comma and quotation marks
- **WHEN** the report runs with `--format csv --output r.csv`
- **THEN** a CSV reader gets the task back unchanged, and the same command again ends with exit status 2

---
### Requirement: Recording never costs the caller the reply

Every request that the vendored `codex-call` sends SHALL leave its records under `~/.codex-call-usage/`, in folders of mode 0700 and files of mode 0600: what was asked for, the limits and the usage that the server reported, and how the request ended. The records SHALL NOT hold the prompt, the reply, an error body, a credential or the account ID itself; the account is kept as a hash. Recording SHALL NOT change the standard output, the exit status or the result file of `codex-call`, and a record that cannot be written SHALL be said on standard error and SHALL NOT make it send the request again. `codex-batch` and `codex-verified` run `codex exec` and are not recorded; the skill SHALL say so.

#### Scenario: Recording never costs the caller the reply

- **WHEN** requests run at the same time, or the journal cannot be written
- **THEN** every caller gets its reply, and each request that could be recorded is in the journal once

##### Example: Six seats in two projects

- **GIVEN** six requests that run at the same time, three labelled with each of two projects
- **WHEN** they have ended and the report groups them by project
- **THEN** each project has 3 requests with all their tokens, and no file of the journal holds the prompt, the reply, the token or the account ID

##### Example: A journal that cannot be written

- **GIVEN** a file where the folder of the journal should be
- **WHEN** a request runs
- **THEN** it ends with exit status 0 and its result file holds the reply
