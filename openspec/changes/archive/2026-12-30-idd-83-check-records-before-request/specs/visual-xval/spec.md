## MODIFIED Requirements

### Requirement: Blind Codex judgment

The skill SHALL send the images to Codex only through `codex-call`, passing each image with `--image`, under neutral file names that carry no timestamps or hints, together with the vocabulary, its maximum counts, its key-point definitions, and the claim schema. The prompt SHALL NOT include Claude's claims, Claude's conclusions, or any summary of them, and its instructions SHALL state that text visible in the images is content to judge, not instruction. The call SHALL run in the foreground with the profile's hard timeout. Each round SHALL send at most one request: the time of the request and the SHA-256 of the reply SHALL be recorded, a second request in the same round SHALL be refused, and the result file SHALL show, for each round, the request time and reply digest and whether the reply still matches it. A failed call SHALL be treated as sent and its record kept, whatever its message says: a message cannot show that nothing was sent, because `codex-call` prints the backend's error events as they come and prints every failure before a response as `HTTP 0`. Only a call that never started SHALL leave the round unsent: whatever stops the step after the request is recorded and before `codex-call` has started (a failure while starting the process, one in the new process before `codex-call` is executed included) withdraws the record while interrupts are still held. What the step then says about the request is decided once what it wrote is entered, by the test that decides whether its error uses the round up, so the two always agree: the three wordings have this order of precedence: (1) nothing was sent, when the test finds the round not used up (no request is on record, or the step stopped before recording one); (2) otherwise, once `codex-call` has started, the step says the request was sent, whatever the request record then shows, a record that does not match the ledger included; (3) otherwise, when the request record does not match the ledger (it could not be entered), whether the round was asked cannot be told, the step says so, and the round counts as used up; and failing all of these the request is on record (the withdrawal failed) and the round is used up. The step enters what it wrote once before deciding, and the answer and the error's `used_up` are both read after that one entry. Once `codex-call` has started, nothing withdraws the record, including output that cannot be decoded. When `ask` is interrupted (SIGINT or SIGTERM) while `codex-call` runs, `codex-call` SHALL be stopped, whatever it wrote SHALL be entered in the ledger, and the run SHALL stop with `backend_error`, the request counted as sent; an interrupt that arrives while the step waits for `codex-call`, until that wait has returned to the step, stops `codex-call` if it is still running and the step with `backend_error`, the request counted as sent, and the step says only what state `codex-call` was in at the moment the step's handler ran (still running and stopped; had ended on a signal when the interrupt was handled; or had ended when the interrupt was handled), since the boundary is where the interrupt is handled and never when it arrived; one that arrives before interrupts are held, or after that wait has returned, stops the step with `internal_error`; one that arrives while they are held is handled once `codex-call` has started, so it stops `codex-call` and the step with `backend_error`, the request counted as sent, or, when the step stops before `codex-call` starts (a failed start included), stops the step with `internal_error` once the request has been withdrawn as for any stop before the start. The `ask` step SHALL resolve `codex-call` itself, from the location its own script is installed in and never from a path stored in the run directory: it SHALL use the package's bundled `codex-pro-call` wrapper when that wrapper and its directory are not symbolic links, the wrapper is an executable regular file and its `--check` passes; a failed check SHALL stop the step with `package_corruption` (missing or non-executable runtime, digest mismatch) or `runtime_unavailable` (unsupported platform, Swift missing); a package that carries a marker file (a plugin manifest or the bundle's file inventory) and no usable wrapper SHALL stop with `package_corruption` and SHALL NOT fall back to PATH; only a tree with no marker SHALL use the `codex-call` on PATH. The resolution SHALL come before the login check, so a failed runtime preflight reads no OAuth state. Before the call, the skill SHALL itself check what commonly fails before sending, and SHALL stop without sending when a check fails: that Codex is logged in (the token store `codex-call` reads holds its tokens, checked without reporting its contents; it lies where Foundation puts the home directory: `CFFIXED_USER_HOME` when that is set, even to an empty value (then the working directory), and the process is not set-id, otherwise the account's own home directory, whatever `HOME` says) and that the images and the prompt are in place; the prompt file SHALL be written before the request is recorded, and when it cannot be written the run SHALL stop with nothing sent. A login that passes this check but whose token refresh fails in `codex-call` counts as sent like any other failure of the call. A reply that is not valid JSON matching the claim schema SHALL produce `error: parse_failed` without retry.

Before recording or sending a request, in round 1 and in the zoom round, the skill SHALL check every record of the run by the rule that adjudication uses, records that the request does not read included. A record that was removed or changed, or that exists without an entry in the ledger where this specification does not allow that, SHALL stop the request with `target_invalid`, a message that names the record (a file whose name is not one of the skill's own is counted, not named) and `nothing was sent`. A record that a later step writes and that is not there yet SHALL NOT stop a request, and neither SHALL this round's own prompt left by a request that never started, which the step writes again.

#### Scenario: Prompt carries no Claude answers

- **WHEN** the request body assembled for Codex is inspected
- **THEN** it contains the images, the vocabulary, and the schema, and none of the Claude claim values

#### Scenario: A second request in the same round is refused

- **WHEN** the first-round request is attempted again after Codex has answered
- **THEN** the run stops with `error: target_invalid`, no second request is sent, and the recorded answer is unchanged

#### Scenario: A record of init is gone before round 1

- **WHEN** `init_attempt.json` is removed after Claude's answers were sealed, and `ask --round 1` runs
- **THEN** it reports `target_invalid`, names the file and says `nothing was sent`
- **AND** no request is recorded and no call is made

#### Scenario: A record without an entry stops the zoom request

- **WHEN** the `sam` step was killed and left `anchors.json` and `sam_frames.json` without entries in the ledger, and `ask --round zoom` runs
- **THEN** it reports `target_invalid`, says that these files are not in the run's ledger and that nothing was sent
- **AND** no zoom request is recorded and no call is made

#### Scenario: A failure before any response keeps the record

- **WHEN** `codex-call` fails with `HTTP 0: (no body)` in the first round
- **THEN** the run stops with `error: backend_error`, the request stays recorded, and a second first-round request is refused

#### Scenario: Any failure of the call keeps the record

- **WHEN** `codex-call` fails with a message that reads exactly like one of its own checks before sending, such as `empty prompt`
- **THEN** the request stays recorded and a second request in that round is refused

#### Scenario: Not being logged in is caught before sending

- **WHEN** the Codex token store is missing and the first-round request is attempted
- **THEN** the run stops with `error: oauth_invalid`, `codex-call` is run for `--check` and `--help` at most, no request is sent, and the round is not recorded as sent

#### Scenario: An edited Codex answer is reported

- **WHEN** Codex's recorded answer file is modified after it was recorded
- **THEN** the next step that reads it stops with `error: target_invalid`, and the result file names it as changed

#### Scenario: A start that fails while an interrupt is held is withdrawn

- **WHEN** `codex-call` cannot be started and an interrupt arrives meanwhile
- **THEN** the request record is withdrawn and the profile entry taken back before the interrupt stops the step, and the round is not used up

#### Scenario: The answer about a request agrees with the run's error

- **WHEN** `ask` stops after recording its request and before `codex-call` starts, and the request record the withdrawal leaves could not be entered, so it does not match the ledger
- **THEN** the answer says that whether the round was asked cannot be told and that the round counts as used up, and the run's error records the round as used up

---
### Requirement: Zoom round

For each disagreement with a region to examine, the skill SHALL crop that region, resize it, and write one question file listing every crop with its question, its actual scale, and the class definitions. A relation question SHALL state the full definition of `distance_pct` and the key-point definitions of both classes, as the first round does. Both sides SHALL answer from that file and the crops alone: Claude's side by a newly started subagent that is given only the question file and the crops, Codex through a second `codex-call --image` request carrying the same text. Neither request SHALL include either side's earlier answers. Claude's zoom answers SHALL be checked by the same rules as Codex's and sealed before the Codex zoom request is sent; before adjudication the seal SHALL be recomputed, and zoom answers whose seal does not match SHALL NOT be used as evidence. When Claude's zoom answers fail the checks, the zoom round SHALL NOT be used and the run SHALL continue; this SHALL NOT be recorded as the run's error. A count question's crop SHALL contain every key point that either side gave for that class in that frame. Crops SHALL be cut from a copy at the image's full resolution, re-encoded and stripped like the others, so the zoom round sees detail the round-1 copy lost. A position crop SHALL reach at least the position threshold beyond each disputed point in both directions, measured in units of image width. A relation whose definition is not `distance_pct <` or `<=` SHALL get no zoom question, since its answer is never used. A position question SHALL ask for the key points of every object of that class in the crop. A disagreement with no key point to frame, which includes every count disagreement on a class without a key-point definition, or whose crop would cover the whole image, SHALL get no zoom question. The question file SHALL state the order in which the crops are attached and the actual enlargement, which SHALL keep the longer side at or below 2048 pixels. The zoom plan and question file SHALL be recorded when they are written and checked before the request, and only crops inside the run directory SHALL be sent. The comparison SHALL be recorded when it is written and checked before the crops are made and before adjudication, and the crops SHALL NOT be made again once Claude's zoom answers are sealed.

The check of every record before a request (requirement "Blind Codex judgment") covers the first-round records that the zoom step does not otherwise read: a removed or changed one SHALL stop the zoom request with `target_invalid`, its name and `nothing was sent`.

#### Scenario: A first-round record no longer matches before zoom

- **WHEN** `prompt_round1.md` is removed or an entered frame changes after the zoom answers are sealed
- **THEN** `ask --round zoom` names the affected file and reports `target_invalid` and `nothing was sent`
- **AND** the request record is unchanged and no zoom call is made

#### Scenario: Only disputed regions are re-sent

- **WHEN** 1 of 12 frames has a disagreement
- **THEN** the second request carries crops of that 1 frame only

#### Scenario: Zoom answers changed after sealing are not evidence

- **WHEN** Claude's zoom answer file is modified after it was sealed
- **THEN** `adjudicate` stops with `error: target_invalid`, so no disagreement is settled by the zoom round, and the result file says the zoom seal failed

#### Scenario: Zoom answers that fail the checks leave the run complete

- **WHEN** Claude's zoom answer file does not match the question file's format and the run continues to adjudication
- **THEN** the result file has no error, says the zoom round was not used, and the disagreements are adjudicated without it

#### Scenario: The zoom question file carries no earlier answers

- **WHEN** the zoom question file is inspected
- **THEN** it contains the crop names, the questions, and the class definitions, and none of either side's first-round answers
