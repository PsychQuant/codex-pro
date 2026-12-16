## Problem

issue #29：三份 `codex-call` 仍是上游 `19564c1` 的快照，沒有 `--json-schema`，也沒有上游 2.25.1 的 SSE 位元組分幀修正。

## Root Cause

上一次 re-vendor（#23）之後上游又發了 2.25.0 與 2.25.1。

## Proposed Solution

- Modified capability：`codex-native-plugin`（requirement「Pinned runtime provenance」）：快照換成維護者選定的 `d6c6ceac3e8c56a98590a0683ec329868d711a64`，並要求快照支援 `--json-schema` 與背景模式的旗標。
- 同步更新指紋散佈的每一處：`runtime/codex-call`、`runtime/codex-pro-call` 的 `EXPECTED_SHA256`、provenance JSON、兩份 notices、`tests/codex-runtime.sh` 的已知問題清單與說明文字檢查；產生出的副本以 generator 重新產生。

## Non-Goals

- 不讓任何 skill 開始使用 `--json-schema`（#37）或背景模式（#26）；那是各自的 change。

## Success Criteria

- 檔案的位元組數（112476）、Git blob（`b16b2ef6a378fb42daa6f691482123bca53022ec`）與 SHA-256 與上游 tree 相符。
- `bash tests/codex-runtime.sh` 與 `bash tests/codex-plugin.sh` 通過。

## Impact

- Affected code:
  - Modified: plugins/codex-pro/runtime/codex-call, plugins/codex-pro/runtime/codex-pro-call, plugins/codex-pro/references/codex-call-provenance.json, plugins/codex-pro/THIRD_PARTY_NOTICES.md, THIRD_PARTY_NOTICES.md, README.md, tests/codex-runtime.sh, CHANGELOG.md，以及產生出的副本
  - New: (none)
  - Removed: (none)
- Affected specs: openspec/specs/codex-native-plugin/spec.md
