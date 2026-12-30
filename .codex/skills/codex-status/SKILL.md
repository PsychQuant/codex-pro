---
name: codex-status
description: |
  列出 .codex-pro/ 內所有 producer skill（review / rescue / adversarial-review）的 result file 並輸出 markdown table summary。Read-only consumer category — 純掃目錄 + parse frontmatter、無 Codex HTTP wrapper 呼叫、無 subprocess、無 file mutation。
  與 review / rescue / adversarial-review 的 mutating producer 對比、與 setup（read-only environment check）同屬 read-only category。Triple skill set 之一（status + result + cancel）對應上游 codex-plugin-cc /codex:status drop-in surface。
  支援 --skill <review|rescue|adversarial-review|visual-xval|verified> filter 看單一 producer。Missing / empty .codex-pro/ 為 informational case（exit 0 不算 error）。
  Trigger keywords: list codex result files, codex review history, 過去 codex 結果列表, codex-pro status, list .codex-pro
allowed-tools:
  - Bash
  - Read
---
<!-- GENERATED FILE — DO NOT EDIT.
     Source: plugins/codex-pro/skills/codex-status/SKILL.md
     Regenerate: scripts/generate-codex-skills.sh
     Drift is caught by tests/codex-skills-parity.sh -->

# $codex-status — List `.codex-pro/` Result Files (v0.1 read-only consumer)

掃 `.codex-pro/*.md` producer output、parse YAML frontmatter、輸出 markdown table summary。本 skill 是 codex-pro 第 7 個 user-facing capability、屬 **read-only consumer category**（與 setup 同類）— 純檔案讀取、無 Codex HTTP wrapper / 無 subprocess for Codex / 無 disk mutation。

## 行為原則

本 skill 嚴守 codex-pro **read-only category** 紀律：

- **無 Codex HTTP wrapper 呼叫**：不送 HTTPS request、不耗 Codex quota
- **無 Codex CLI subprocess**：與 batch 的 mutating exception 對比、status 完全不 spawn 任何 codex 相關 subprocess
- **無 file mutation**：不建立 `.codex-pro/` 目錄、不寫任何 file、stdout-only
- **無外網 call**：純本機 file ops、純 Bash + python3 parse

與 review / rescue / adversarial-review 的 mutating producer category 對比、與 batch 的 mutating exception 對比、status 屬 read-only consumer category — 與 setup（read-only environment check）並列。Future skill design：read-only / mutating-producer / mutating-exception 三軸區隔對 user 表達「我跑這 skill 會不會動 disk / 燒 quota」是 mental model 必備 affordance。

## 執行

在 user 的工作目錄執行下面這一個區塊。它掃 `.codex-pro/`、套用 filter、讀每個結果檔的 frontmatter，並印出全部的回答。

- user 有給 `--skill <name>` 時，把 `<name>` 原樣填進第一行的單引號裡，值裡的單引號寫成 `'\''`；沒有給就留空。
- user 給了其他參數時不執行，說明只接受 `--skill <name>`。

```bash
SKILL_FILTER=''
python3 -I -B -X utf8 - "$SKILL_FILTER" <<'PY'
import os, re, sys

SKILLS = ("review", "rescue", "adversarial-review", "visual-xval", "verified")
wanted = sys.argv[1]
if wanted and wanted not in SKILLS:
    sys.stderr.write("Error: --skill must be one of: " + ", ".join(SKILLS) + "\n")
    sys.exit(2)
if not os.path.isdir(".codex-pro"):
    print(".codex-pro/ not yet created — any producer skill ($codex-review, $codex-rescue, "
          "$codex-adversarial-review) creates it on first run.")
    sys.exit()
# a result file is a regular file: no symbolic link, no directory, no FIFO
names = sorted(entry.name for entry in os.scandir(".codex-pro") if entry.is_file(follow_symlinks=False)
               and entry.name.endswith(".md") and not entry.name.startswith("."))
if not names:
    print("No result files found in .codex-pro/.\n"
          "Run $codex-review, $codex-rescue, or $codex-adversarial-review to produce one.")
    sys.exit()
if wanted:
    names = [name for name in names if name.startswith(wanted + "-")]
    if not names:
        print(f"No {wanted} result files in .codex-pro/. Run $codex-{wanted} to produce one.")
        sys.exit()

def field(front, key, pattern=".*"):   # [ \t]* and not \s*: an empty field does not take the next line
    found = re.search(rf"^{key}:[ \t]*({pattern})", front, re.MULTILINE)
    return found.group(1).strip() if found else ""

def cells(name):
    skill = next((s for s in SKILLS if name.startswith(s + "-")), "")
    time = re.search(r"-(\d{4})(\d\d)(\d\d)T(\d\d)(\d\d)\d\d", name)
    summary = ""
    try:
        with open(os.path.join(".codex-pro", name), errors="surrogateescape") as file:
            front = re.match(r"---\n(.*?)\n---\n", file.read(), re.DOTALL).group(1)
        count, rate = field(front, "findings_count", r"\d+"), field(front, "agreement_rate", "[0-9.]+")
        if skill == "review" and count:
            summary = count + " findings"
        elif skill in ("rescue", "verified"):
            summary = field(front, "outcome", r"\w+")
        elif skill == "adversarial-review":
            summary = "4/4 sections"
        elif skill == "visual-xval" and rate:
            summary = f"{float(rate):.1%} agreement"
    except Exception:
        return name, skill, "", "(unparseable frontmatter)", "", ""
    return (name, skill, field(front, "target") or field(front, "task_description")[:50], summary,
            "{}-{}-{} {}:{}".format(*time.groups()) if time else "", field(front, "error", r"\w+"))

def escaped(text):   # no text adds a cell or a line: control characters, line separators, bytes that are not UTF-8
    text = re.sub(r"[\x00-\x1f\x7f-\x9f\u2028\u2029\ud800-\udfff]+", " ", text or "—")
    # Markup shows as written. Most renderers also stop linking a bare address; one that still does
    # (cmark-gfm, an email address) links the text it shows, so no link hides where it leads.
    return re.sub(r"[\\|_*`<\[~&@$]|:(?=//)|(?<=www)\.", r"\\\g<0>", text, flags=re.IGNORECASE)

print("| filename | skill type | target / task | outcome summary | timestamp | error |")
print("| --- | --- | --- | --- | --- | --- |")
for name in names:
    print("| " + " | ".join(map(escaped, cells(name))) + " |")
PY
```

把區塊印出的內容原樣當作回答，不放進 code fence。

- 每個結果檔一列，依檔名排序。缺少的欄位是 `—`；讀不出 frontmatter 的檔案顯示 `(unparseable frontmatter)`，不影響其他列。
- 沒有 `.codex-pro/`、裡面沒有結果檔、filter 沒有符合的檔案，都是說明，不是錯誤（exit 0）。
- 不認得的 `--skill` 值是錯誤（exit 2），訊息會列出可用的值。

## 與 setup 的對比 + read-only category 定位

| 面向 | `$codex-setup` | `$codex-status` |
|---|---|---|
| Category | read-only environment | read-only consumer |
| 看什麼 | `~/.codex/auth.json` + 自帶的 producer runtime | `.codex-pro/*.md` producer output |
| Argument | 無 | optional `--skill <name>` filter |
| Output | env check result（OK / fail） | markdown table summary |
| Mutating | 無 | 無 |
| Codex HTTP wrapper invocation | 無 | 無 |

兩 skill 同屬 codex-pro **read-only category** — 與 review / rescue / adversarial-review 的 mutating producer 對比、與 batch 的 mutating exception 對比。read-only category 為 v0.3 起的 mental model 轉軸：user 一眼看出「我跑這 skill 會不會動 disk / 燒 quota」。
