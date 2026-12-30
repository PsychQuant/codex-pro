# Changelog

## Unreleased

Issue: [#83](https://github.com/PsychQuant/codex-pro/issues/83)

- `codex-visual-xval` 兩輪請求送出之前，都用 `adjudicate` 的規則核對 run 裡的每一筆紀錄。此前有兩種情況請求照樣送出，整個 run 接著才被拒絕：`sam` 執行到一半被強制結束，留下沒有登記的 `anchors.json` 與 `sam_frames.json`；第一輪之前 `init` 的紀錄不見了。SKILL.md 說明前一種怎麼復原。

Issue: [#84](https://github.com/PsychQuant/codex-pro/issues/84)

- `codex-setup` 的 Check 2 找不到自己的目錄時會直接說明，不再改用 `PATH` 上的 `codex-call`。此前 `SKILL_DIR` 是空的或寫錯時，報告會說 runtime 可用，其實沒有檢查到這個 plugin 的 runtime。

Issue: [#82](https://github.com/PsychQuant/codex-pro/issues/82)

- `codex-status` 也跳脫 `$`。Codex CLI 會把兩個 `$` 之間的文字當成數學式，所以 `file:app/$post/$id.tsx` 之類的值會少字，或多出反斜線。
- `codex-visual-xval` 的放大輪請求如果在程式啟動之前就失敗，下一次請求不再要求上一次留下的 `prompt_zoom.md` 還在：那個檔案本來就會重寫。
- `codex-visual-xval` 的 SKILL.md 說明怎麼看 `codex-call --help` 失敗的原因，以及紀錄檔要先復原，放大輪才能再用。
- `codex-setup` 的 Check 5 在 `python3` 不能執行時照實說明，不再說是 profile 有錯。
- 靜態測試也檢查以路徑啟動腳本的 `python3` 指令：少了 `-I -B` 就會從 `PYTHONPATH` 載入模組。

Issue: [#71](https://github.com/PsychQuant/codex-pro/issues/71)

- `codex-status` 的表格照原樣顯示檔名與欄位裡的 Markdown 符號。此前只跳脫反斜線與 `|`，`file:src/__init__.py` 會顯示成 `file:src/init.py`，`<b>` 與連結也會變成格式。

Issue: [#68](https://github.com/PsychQuant/codex-pro/issues/68)

- `codex-visual-xval` 送出放大輪請求之前，先核對帳本裡已登記的第一輪紀錄。此前紀錄壞掉時請求照樣送出，接著 `adjudicate` 才拒絕整個 run，那一次放大輪就浪費了。

Issues: [#64](https://github.com/PsychQuant/codex-pro/issues/64), [#67](https://github.com/PsychQuant/codex-pro/issues/67)

- `codex-setup` 的 Check 3 與 Check 4 遇到不能執行的 `python3` 時，說明是「找不到或無法執行」，並先請使用者看直譯器自己的訊息。
- `codex-visual-xval` 遇到不能啟動的 `codex-call` 時回報 `runtime_unavailable` 與結束碼，不再說它太舊。`codex-setup` 對 `PATH` 上的 `codex-call` 也這樣分。

Issue: [#70](https://github.com/PsychQuant/codex-pro/issues/70)

- 執行設定解析器、圖片驗證及自動驗收腳本時，Python 不再從 `PYTHONPATH` 載入專案的同名模組。背景驗收程序也沿用這項隔離，使用者指定的檢查指令仍保留原有環境。

Issues: [#55](https://github.com/PsychQuant/codex-pro/issues/55), [#69](https://github.com/PsychQuant/codex-pro/issues/69)

- 專案裡即使有 `re.py` 或 `json.py`，`codex-result --latest` 仍能選到最新檔案，`codex-visual-xval` 的 Step 4.1 也能正確寫出設定。兩者的內嵌 Python 都不會再載入目前目錄的模組或留下 `__pycache__`。
- 靜態測試會逐一檢查來源套件的 `SKILL.md` 和 `references/*.md`。內嵌 Python 缺少 `-I -B` 時會指出檔名、行號與指令。

Issue: [#53](https://github.com/PsychQuant/codex-pro/issues/53)

- `codex-setup` 的 Check 3（plugin manifest 自我檢查）改用 `plugin_root="${CLAUDE_PLUGIN_ROOT}"`。此前寫成帶預設值的 `${CLAUDE_PLUGIN_ROOT:-$(pwd)}`，Claude Code 載入 skill 時只替換一字不差的 `${CLAUDE_PLUGIN_ROOT}`，帶預設值的寫法原樣留下，執行時又沒有這個變數，所以檢查讀的是目前工作目錄：一般專案裡回報 `not_found`，在別的 plugin 的 repo 裡則回報那個 plugin。Codex 版本本來就不含這項檢查，產生的副本不變。
- `tests/setup.sh` 從來源 SKILL.md 取出 Check 3 的程式區塊，檢查 `${CLAUDE_PLUGIN_ROOT}` 後面沒有預設值之類的運算子，並照 Claude Code 的方式替換後，在變數未設定、目前目錄另有一份 manifest 的情況下執行，確認讀到的是 plugin 自己的 manifest。另一項檢查確認來源 SKILL.md 只在程式區塊裡寫出這個變數，因為 Claude Code 連說明文字裡的也會替換成路徑。
- Check 3 的 `python3` 改成 `python3 -I -B -`（PR #54 的審查第 1 項）。此前沒有這兩個旗標，Python 會先從目前工作目錄找模組，專案裡若有 `json.py`、`types.py` 或 `enum.py`，Check 3 就以結果表沒有涵蓋的 traceback 結束，還留下 `__pycache__`，違反 skill 不寫檔的承諾。這一行比 #53 早，但改成讀 plugin 自己的 manifest 之後，它在每個專案裡都會執行。`tests/setup.sh` 在放了這些檔案的專案目錄裡、並讓 `PYTHONPATH` 指向另一個放了同樣檔案的目錄，照 Claude Code 的方式執行 Check 3，確認讀到 plugin 的 manifest、沒有載入任何一個檔案、也沒有留下 `__pycache__` 或 `.pyc`。
- `tests/setup.sh` 檢查 Check 3 的每一個 bash 區塊，不再只看第一個（第 2 項）：每個區塊都要是合法的 bash，整節之中這個變數只能以一字不差的寫法出現，帶 `:-` 之類運算子、沒有大括號、從環境變數讀取的寫法都會被抓到。內嵌的 Python（程式從標準輸入或指令列讀進來）都要在程式之前帶 `-I -B`，由新的 `tests/lib/inline_python.py` 逐個呼叫檢查：只放行已知安全的寫法，其他一律回報，所以 `python3 <<'PY'`、`python3 2>/dev/null <<'PY'`、旗標放在 `-` 後面、加了引號的 `"-"`、放在變數裡的旗標、`"$(command -v python3)" -c`、同一行的第二個呼叫、`python3.12`、`sh` 區塊都會被抓到；直譯器放在變數裡的呼叫看不到。另有十四個變造過的 SKILL.md 副本，確認檢查會回報它們，而且只為了預期的那個原因。
- 程式區塊改由新的 `tests/lib/md_fences.py` 依 CommonMark 的規則讀取（第 3 項）：四個以上反引號的 fence 要遇到至少同樣長度、縮排不超過三格的結束行才結束，波浪號的 fence 也算 fence，區塊裡像標題的行（例如 shell 註解）不會結束一節。說明文字的檢查與 `skill_block` 都改用它，並以小型範例檔確認：四個反引號的 fence 裡包著三個反引號的區塊、後面再接一個區塊時，fence 之後的說明文字仍算說明文字；波浪號 fence 裡的變數不算說明文字。
- SKILL.md 的說明改正（第 4 項）：會被替換的條件是一字不差的寫法，也就是錢字號加大括號、大括號裡只有變數名稱；大括號裡多了任何東西，或是沒有大括號，都會原樣留下。先前的說法只提到「不帶預設值」，而沒有大括號的寫法同樣不帶預設值，卻不會被替換。沒有被替換時讀到哪裡也分開寫明：有預設值的讀預設值指的目錄，沒有預設值的從檔案系統的根目錄找起。
- `tests/setup.sh` 對 Check 3 的每一項測試都執行 SKILL.md 裡的那一份程式。此前測試裡另有一份複本，SKILL.md 改了什麼測試都看不到；唯讀檢查也沒有給 plugin 根目錄，每次都在找不到 manifest 時就結束。
- Check 3 以 `-X utf8` 執行，讀 manifest 與印出路徑都用 UTF-8。此前在 Big5 之類的 locale 下，正常的 manifest 會被回報成格式錯誤，plugin 所在目錄的名稱不能用該編碼表示時則以 traceback 結束；加上 `-I` 之後，`PYTHONUTF8=1` 也救不了。
- 沒有 `python3`，或它不能執行時（例如沒有安裝 Command Line Tools 的 macOS，`/usr/bin/python3` 只會要求安裝），Check 3 回報 `python_missing`（⚠），不再以結果表沒有涵蓋的訊息結束。

Issue: [#24](https://github.com/PsychQuant/codex-pro/issues/24)

- `tests/codex-plugin.sh` 不再呼叫 Codex 的 plugin-creator validator（Codex CLI 已不附帶，上游 `openai/skills` 的歷史裡也沒有這支腳本），改用 repo 自帶的 `tests/lib/codex_plugin_schema.py`。規則依上游 `skills/.system/plugin-creator/references/plugin-json-spec.md`，釘在 commit `e940b8a86138adf03972802b990a1dfc57fcbf09`，來源 commit 與檔案 sha256 記在檢查裡；文件沒描述的欄位一律失敗，檢查檔不存在時測試失敗、不跳過。67 個負向案例（58 個違規、9 個缺檔、讀不到或不是 JSON）與 2 個邊界正向案例（128 字的 prompt、含 prerelease 與 build 的版本）逐條釘住每一條規則；gate 的失敗是否計入結束碼由同一支測試直接檢查，spec 的案例表也由測試確認與案例清單一致。結束碼：0 通過、1 違規（非一般識別字的欄位名稱以 JSON 跳脫印出）、2 缺檔或不是嚴格的 UTF-8 JSON（含 NaN、Infinity、重複的 key、過深巢狀）、3 未預期的內部錯誤、64 用法錯誤。上游檔案所在的 skill 目錄是 Apache-2.0；這裡把規則寫成程式，不複製檔案。`openspec/specs/codex-native-plugin` 的 manifest requirement 也改成這個檢查，版本不再寫死。`bash tests/run.sh` 在乾淨的 `main` 上恢復全綠。

Issue: [#14](https://github.com/PsychQuant/codex-pro/issues/14)

- `scripts/generate-codex-skills.sh` 刪掉前一版 inventory 有、這一版沒有的檔案之後，會沿該檔的路徑往上收回因此變空的目錄。此前整個 skill 從 manifest 退休時，`skills/<退休的 skill>/` 會留成空目錄，之後每一次 parity 測試都因為 skill 目錄多出一個而失敗。只用 `rmdir`：目錄裡還有別的檔案（包含使用者自己放的）就保留；`skills/`、`references/`、`bin/` 本身不刪；路徑上有 symlink 就不動。

Issue: [#60](https://github.com/PsychQuant/codex-pro/issues/60)

- 新增 `.github/workflows/tests.yml`：每個 PR 與每次 push 到 `main`，在 GitHub 標準的 Linux runner 上跑 `bash tests/run.sh`；標準的 macOS runner 只跑非 Mac 不可的部分：使用者會在 macOS 上執行的那些 layer，以及各有一項檢查需要系統 bash 或 Python 的 `static` 與 `codex-plugin`（用系統內建的 bash 3.2 與 Python 3.9；`visual-xval` 需要 3.10，用 runner 自己的 Python），以及離線的 `bash tests/codex-runtime.sh --smoke`。為此 `bash tests/run.sh <layer>...` 可以只跑指定的 layer。token 只能讀 repo，沒有 secret，不呼叫 Codex；`tests/e2e.sh` 仍是每次發版的手動步驟。`tests/static.sh` 把 workflow 去掉註解後，與具備這些性質的文字逐行比對，並用改壞的副本確認檢查會抓到。
- `codex-setup` 的 OAuth 檢查先試 `stat -c '%a'`，再試 `stat -f '%OLp'`。原本的順序在 GNU `stat` 上會先印出幾行檔案系統資訊，權限接在後面，所以 `tests/setup.sh` 在 Linux 上有一項固定失敗。macOS 上的結果不變。
- `tests/verified.sh` 確認子程序在 process group 被殺掉後消失時，最多等 15 秒，不再只在 1 秒後看一次；此前在忙碌的機器上偶爾失敗。
- `tests/codex-plugin.sh`、`tests/codex-runtime.sh`、`tests/visual-xval.sh` 現在 macOS 內建的 bash 3.2 也讀得懂。此前 `$( )` 裡的 here-document 有落單的引號或反引號，bash 3.2 會在那裡以語法錯誤中止，後面的測試都沒有執行。macOS 的 job 也跑 `static`，用系統的 bash 對每一支腳本做 `bash -n`。
- `tests/codex-plugin.sh` 的「過深巢狀」案例在每個 Python 與每台機器上結果相同。Python 3.14 的 JSON 解析器依 stack 大小決定深度上限，GitHub 的 Linux runner 讀得完原本的十萬層；案例改成一百萬層，並把 stack 設成 8 MB；macOS 上有些 Python 固定用 16 MB，一百萬層同樣放不下。
- `tests/codex-runtime.sh` 的「啟動失敗時不編造 run id」檢查現在會執行。它呼叫的 `refute_contains` 此前只在 `tests/visual-xval.sh` 裡有定義，現在移到 `tests/lib/assert.sh`。

Issue: [#63](https://github.com/PsychQuant/codex-pro/issues/63)

- 測試裡沒有執行到的檢查不再算通過：呼叫不存在的檢查函式時，那個 layer 算失敗，並印出函式的名字與行號。此前只在畫面上留下一行 `command not found`，摘要仍是 0 失敗。macOS 內建的 bash 3.2 也適用，由 `tests/run.sh` 讀那一行判定。比較文字的三個檢查函式要收到三個引數，少了就算失敗。
- `tests/visual-xval.sh` 檢查 SKILL.md 契約的那一段，要收到完整的答案才算通過。此前它中途停止也算通過，75 項性質因此沒有一項在檢查；其中兩項的文字後來改過，現在照目前的 SKILL.md 檢查。`tests/verified.sh` 沒有記到子行程的編號時算失敗，不再說它「已經不在」。
- 做不出暫存目錄時，每個測試 layer 在第一項檢查之前就停下。此前它會把 fixture 寫進根目錄並繼續跑，留下的檔案還會影響下一次測試。
- 在 git hook 裡跑測試（`GIT_DIR` 一類的變數指向目前的 repository）時，fixture 不再 commit 到那個 repository，也不再改它的 `user.name`。
- `tests/static.sh` 的 `bash -n` 也讀 bundle 產生器、runtime wrapper 與每個 skill 附的腳本。CI workflow 只接受可列印的 ASCII 字元，因為有些字元在 YAML 裡會結束註解；跨行的指令不論用哪一種寫法都找得出來。
- 補上審查指出的測試缺口：`codex-status` 的 U+2029、連續控制字元、欄位只在行首讀取、不在檔案開頭的欄位區塊；`codex-visual-xval` 讀設定檔時的 `-X utf8`；`codex-setup` 原生套件雜湊不符與不能執行的 wrapper，以及 Check 3 不寫入任何檔案（比對內容，不只看時間）。
- `README.md` 與檢核表說明：0.8.0 以前的 commit 也裝得上，但裝到的是給 Claude Code 用的套件，所以不要選。
- `tests/e2e-checklist.md`：用 `main` 的檢核表測舊的 tag 時，要把指令裡的版本 tag 換成要測的那一個；N4 說明 `upgradedRoots` 何時會列出一筆。檢查檢核表版本 tag 的測試也接受 `0.12.0-rc.1` 這種 pre-release 版本；「不寫 skill 數量」的檢查也找得到「11 skills」這種寫法。
- `tests/e2e.sh` 在沒有 `timeout` 的 Mac 上先說明缺了什麼，不再把它當成測試結果。

Issue: [#34](https://github.com/PsychQuant/codex-pro/issues/34)

- 契約第 5 節寫明：一個角色名稱在 `references/roles.yaml` 裡只出現一次，一個欄位在一個角色裡只出現一次。契約版本升到 1.2.1；目前的角色表本來就符合這條規則，既有 consumer 不受影響。
- `tests/static.sh` 的角色表檢查遇到重複的角色或欄位會失敗並指名（`role <name> appears twice`、`<role>.<field> appears twice`）；讀不到角色表或 `defaults.json` 時印出 `roles.yaml: the registry could not be read`，不再是冒號後空白的訊息。第二項檢查（`proof-hard-ultrafast`）沒有跑到時，訊息分別寫明是讀不到角色表，或是第一項檢查已提早停下。

Issue: [#12](https://github.com/PsychQuant/codex-pro/issues/12)

- README 新增「更新、切換版本與移除」：說明怎麼換到指定的版本、怎麼回到前一版，不再只有整個移除。已經加入 marketplace 時，Codex CLI 會拒絕另一個 `--ref`，所以步驟是先移除 plugin 與 marketplace，再用新的 `--ref` 加入並重裝。用版本 tag 加入時，`marketplace upgrade` 不會換到新版。`main` 與最近一版常寫著同一個版本號，所以換完之後以 marketplace 目錄的 commit 為準。
- README 寫明選 `main` 的後果：Codex 每次啟動都會取回設定過的 Git marketplace，commit 變了就重裝 plugin，所以不做任何事也會拿到還沒發版的 commit。
- README 寫明只有推過 tag 的版本才能用 `--ref 'v<version>'` 安裝，並附上列出 tag 的指令。0.8.0 到 0.11.0 發版時沒有推 tag；沒有 tag 的版本可以用完整的 commit SHA 固定。`--ref` 的 placeholder 都加上引號，原樣貼進 shell 時不會被當成重新導向。
- 有哪些 skill 由安裝的 commit 決定：0.11.0 有十個，`main` 有十一個。README 與 `AGENTS.md` 的安裝說明不再寫總數。`tests/e2e-checklist.md` 寫明測哪個 tag 就用那個 tag 的 commit 裡的檢核表，另外 clone 一份來做，不動日常的 clone，總數也全部拿掉，只由 N2 列出名稱，並補上漏列的 `$codex-verified`。檢核表 A 段（Claude Code 的安裝）原本只寫兩個 skill，現在改看 N2 的清單。
- `tests/e2e-checklist.md` 的 N1 確認 tag 在 `main` 上，而且不是 annotated tag：Codex 會在每次啟動時重裝那種 tag。N4 加上回到前一版、再換回來的步驟；沒有更早的 tag 時，用較早的 commit 的完整 SHA。新增測試紀錄欄位：`--ref`、解析到的 commit、manifest 版本、runtime SHA-256。原本寫「從 `marketplace add` 的 JSON 輸出讀 ref 與 commit」是錯的，那份輸出沒有這兩項；現在改用 `git rev-parse` 讀。紀錄只抄值本身，不貼整行輸出或 JSON，因為裡面有絕對路徑。
- 發版規則（`CLAUDE.md` 第 8 項）：用 lightweight tag；推上去的 `v*` tag 永遠不移動，發錯了就發下一版。
- `tests/codex-plugin.sh` 檢查 README 與檢核表都有切換版本的完整步驟而且順序正確、`--ref` 的 placeholder 有引號、N2 列出的名稱與出貨的 skill 完全相同、安裝說明沒有寫 skill 總數、測試紀錄的每一列都有步驟會填。規格裡的「ten skills」改成「每一個出貨的 skill」。
- **已實測**：切換版本、回到前一版、用 SHA 固定的指令，以及啟動時自動更新，在 Linux 與 macOS 上用 Codex CLI 0.180.0 跑過；版本 tag 用的是本機的 marketplace 來源。**尚未實測**：開新 task 載入 skill、Codex App，以及 GitHub 上真的 tag。這些由檢核表人工驗收。

Issue: [#22](https://github.com/PsychQuant/codex-pro/issues/22)

- `codex-batch` 的 skill 說明（frontmatter `description`）不再寫模型名稱：上一次換代時漏改的舊名稱留在這一行，來源與兩份產生的副本都是。現在寫「model and reasoning effort chosen per run」，與這個 skill 實際做法一致（每次執行時詢問，並給預設值）。
- 新增模型名稱檢查（`tests/lib/model_literals.py`，由 `tests/static.sh` 執行）：`roles.yaml` 以外，已追蹤檔案裡的每個模型名稱都要列在 `tests/model-literals.allow.json`。清單分兩類，各自一份：`mirror` 是可以出現模型名稱的檔案，裡面的名稱必須等於 `roles.default.model`；`frozen` 是不跟著預設值走的名稱（釘住來源的 runtime、測試裡虛構的值、過去執行的紀錄），每一筆要有同一行上的錨點文字與理由，沒有錨點的同名字串仍然照 `mirror` 檢查。比對不分大小寫。`CHANGELOG.md`、`changelog/`、`openspec/` 與兩份 inventory 列出的產生檔不掃。之後 `default` 換代時，這個檢查會失敗到每一處都更新為止。

Issue: [#56](https://github.com/PsychQuant/codex-pro/issues/56)

- `codex-status` 的表格恢復有列。此前建表的程式把檔案清單當成引數收下，卻從標準輸入讀；`python3 -` 的標準輸入就是程式本身，已經讀完，所以不論有哪些結果檔，表格都只有表頭。
- 整個 skill 現在是一個 Bash 區塊，由它掃描、套用 `--skill`、讀 frontmatter 並印出全部的回答，不再由模型組合片段。區塊用 `python3 -I -B -X utf8` 執行，不載入專案裡與模組同名的檔案，也不留下 `__pycache__`。
- 只列 `.codex-pro/` 裡的一般檔案，每個檔案一列，依檔名排序；`.codex-pro` 本身可以是 symlink。檔案裡的值與檔名不會改變表格：控制字元、Unicode 換行字元與不是 UTF-8 的位元組換成空白，反斜線與 `|` 會跳脫（其他 Markdown 符號見上面的 #71）。空的欄位顯示 `—`。
- `--skill` 沒有符合的檔案時印出一行說明，結束碼是 0。
- `tests/status.sh` 執行出貨的 SKILL.md 裡的那個區塊，並比對全部輸出。此前測試跑的是另抄的一份邏輯，所以看不出出貨的那一份沒有輸出。

Issue: [#42](https://github.com/PsychQuant/codex-pro/issues/42)

- 釘選 schema 檢查的九項低優先修正：案例表讀取器嚴格化（沒有外側 `|` 的列、被空行切開的表、欄數不對的表頭或分隔線都會失敗）；空的 repo-root 引數回 64；gate 計數表與測試的 stub 清單比對；gate 以真的檢查對壞掉的副本驗證它確實檢查收到的目錄；補上 marketplace entry 缺 `name`／`source`／`policy` 三個案例，並由檢查自己的欄位表為每個欄位產生一個型別錯誤案例（43 個）；兩份 manifest 不得含 `[TODO` placeholder（上游文件沒有這條規則，所以放在 `tests/codex-plugin.sh`，不放進 schema 檢查）；import 探測不再留下 `__pycache__`；重複 key 的訊息改用 JSON 跳脫。上一筆 #24 的「逐條釘住每一條規則」到這裡才成立。

Issue: [#11](https://github.com/PsychQuant/codex-pro/issues/11)、[#38](https://github.com/PsychQuant/codex-pro/issues/38)

- **安全性修正（`codex-batch`）**：產生出的 batch script 不再把使用者提供的值當成 shell 原始碼。此前輸出檔名 pattern 經 `eval echo` 展開、prompt 放在未加引號的 heredoc 裡，pattern 或 prompt 裡的 `$(...)` 會在執行 script 時被執行，pattern 也能把輸出寫到輸出目錄之外；LaTeX prompt 裡的 `$x$` 與反斜線則會被 shell 改寫後才送給 Codex。現在每個值都以單引號填入，prompt 改放在 script 旁的 `prompt-template.txt`，只有 `${ch}` 與 `${chunk_name}` 兩個字面 token 會被替換；輸出檔名必須是不含 `/` 的檔名，chunk id 只接受字母、數字、點、底線、連字號，兩者都在任何 chunk 開始前檢查。
- **使用上的改變**：skill 現在在輸出目錄寫兩個檔（`generate.sh` 與 `prompt-template.txt`）。輸出檔名 pattern 不能再帶子目錄（要放子目錄就把輸出目錄設成那個子目錄）。舊版產生的 `generate.sh` 不受影響，但仍帶有上述問題，建議重新產生。
- template 不再用 `declare -A`，產生出的 script 可以在 macOS 內建的 bash 3.2 執行。「與上游 byte-identical」的條文改寫為「由本 repo 維護、以 sha256 釘住」。

Issue: [#29](https://github.com/PsychQuant/codex-pro/issues/29)

- 自帶的 `codex-call` 換成上游 `PsychQuant/parallel-ai-agents` commit `d6c6ceac3e8c56a98590a0683ec329868d711a64`（2.25.1）的逐位元快照。新增 `--json-schema FILE`（回覆格式鎖在 API 層），並帶進 SSE 以位元組分幀、最後一個未結束的事件也會送出的修正（上游 #28，CJK 內容在 chunk 邊界被切壞的問題）。provenance、三份 wrapper 的 `EXPECTED_SHA256`、兩份 `THIRD_PARTY_NOTICES.md` 與 README 的已知限制一併更新：上游 #28 移除，新增 #93、#94（`--json-schema` 的拒答與 schema 大小限制），#35 保留。
- `tests/codex-runtime.sh` 的已知問題清單改為 `35,93,94`，並檢查每一份快照的說明文字列出 `--json-schema FILE`、`--detach`、`--poll`、`--abort`。
- 這次在 Linux 容器裡換檔，只做了靜態檢查（位元組數、Git blob、SHA-256 與上游 tree 相符）；`tests/codex-runtime.sh --smoke`（需要 macOS 與 Swift）沒有跑。

Issue: [#15](https://github.com/PsychQuant/codex-pro/issues/15)、[#8](https://github.com/PsychQuant/codex-pro/issues/8)

- **Claude Code 版不再需要 `parallel-ai-agents`**：`codex-review`、`codex-rescue`、`codex-adversarial-review` 改用 plugin 自帶的 `runtime/codex-pro-call`（先驗雜湊，再執行釘選的 `codex-call`），從 skill 自己的目錄往上找 plugin 根目錄。plugin 帶有 manifest 卻沒有可用的 wrapper 時回報 `package_corruption`，不退回 PATH；只有不帶 manifest 的舊式鏡像才用 PATH 上的 `codex-call`。三個 skill 的結果檔 `error` 多了 `runtime_unavailable`、`package_corruption` 兩類。
- `/codex-pro:codex-setup` 的第二項檢查改為自帶 runtime 的 `--check`（平台、Swift、權限、雜湊；不連網、不讀 OAuth），不再要求安裝 `parallel-ai-agents`。
- 原生 Codex 版的三個 producer skill 現在由來源檔的 resolver 改寫而成（只換宿主說明、runtime 目錄與套件標記三處），產生結果與上一版逐位元相同；產生後若還留有 Claude 套件的字樣，生成會失敗。
- 契約第 4 節（`references/profile-contract.md`）寫明：`codex-call` 沒有穩定性保證（PsychQuant/parallel-ai-agents#35 追蹤），自己呼叫它的 external consumer 要釘選（commit 或 SHA-256）、啟動時先做不連網的 smoke check、失敗時分類並停下。codex-pro 不依賴 PATH 上的 `codex-call`，所以不宣告 `parallel-ai-agents` 的最低版本。
- 這次在 Linux 容器裡實作：resolver 以 fixture 測過，自帶 runtime 的實際執行（需要 macOS 與 Swift）沒有跑。

Issue: [#57](https://github.com/PsychQuant/codex-pro/issues/57)

- `openspec/specs/setup/spec.md` 寫明 `/codex-pro:codex-setup` 的 plugin manifest 自我檢查讀哪一份檔案：正在執行的 plugin 自己的 `.claude-plugin/plugin.json`，目前工作目錄是哪裡都一樣。檢查不從目前工作目錄或 `PYTHONPATH` 載入模組，也不在那裡寫入任何東西。此前規格只要求有這項檢查，把 #53 的修正改回去也不算違反規格。
- 同一份規格改正一句過時的話。Claude Code 版不再保留原本的 PATH 查找：它從自己的目錄找自帶的 `runtime/codex-pro-call`，只有舊式鏡像（沒有可以執行的 wrapper 檔，也沒有 plugin manifest）才用 PATH 上的 `codex-call`。
- `tests/setup.sh` 裡檢查這些 scenario 的測試加上 `spectra-scenario` 標記。「不寫入任何東西」改成比對執行前後的檔案清單，此前只找 `__pycache__` 與 `.pyc`；`$codex-setup` 的 runtime 檢查改成執行產生的 SKILL.md 裡那一段，此前測的是測試檔裡的一份複本。規格的「passing environment」例子原本沒有測試，現在三項檢查的出貨區塊會在全部就緒的環境裡執行，SKILL.md 的全綠範例的檢查項目、狀態、處理方式與總結句也要與規格的例子一致。`codex-setup` 的行為沒有改變。

Issue: [#25](https://github.com/PsychQuant/codex-pro/issues/25)

- `/codex-pro:codex-setup` 另外回報 visual-xval 的前置需求：`python3` 3.10 以上、`sips` 與 sRGB 色彩描述檔、runtime 是否支援 `--image`（自帶 runtime 已涵蓋，只有舊式 PATH 退路才探測 `--help`），以及 SAM 2.1 環境是否已安裝（只看檔案在不在，不執行）。這幾行不計入「N 項檢查」，也不改變總結句：缺項時只有 visual-xval 不可用，其他 skill 不受影響。

Issue: [#27](https://github.com/PsychQuant/codex-pro/issues/27)

- **安全性修正（`codex-visual-xval`）**：`ask` 不再執行 run 目錄裡 `runtime.txt` 指定的路徑。runtime 由 `xval.py` 從自己的安裝位置解析（自帶的 `codex-pro-call`，檢查通過才用；套件有標記檔卻沒有 wrapper 是 `package_corruption`；只有沒有標記檔的舊式鏡像才用 PATH，而且只看 PATH 裡的絕對路徑）。skill 不再寫 `runtime.txt`、`runtime_error.txt`，run 目錄裡沒有任何檔決定要執行哪個程式；原生 Codex 版因此不需要另外注入 resolver。
- **run 目錄必須是使用者自己的**：已存在的 run 目錄不屬於目前帳號，或 group／others 可寫，每一步（含 `init`、`confirm-privacy`、`result`）都拒絕、什麼都不寫，所以別的帳號預先建好的目錄不會被接管。放 run 的那一層目錄以系統實際到達的位置判斷（指到別處的 `.codex-pro` symlink 看目標）：不屬於目前帳號或 root，或 others 可寫又沒有 sticky bit，也拒絕；訊息說明怎麼處理（`chmod go-w` 或換目錄）。`init` 新建的 run 目錄是 0700、途中建的上層目錄是 0755，不受 umask 影響。
- **使用上的改變**：umask 是 002 時，先前由其他 skill 建出的 `.codex-pro`（775）會讓 visual-xval 拒絕，照訊息 `chmod go-w .codex-pro` 即可。結果檔不再有「跳過 `ask` 時從 `runtime_error.txt` 取錯誤類別」這條路徑：runtime 檢查失敗一律由 `ask` 回報並記在 `error.json`。
- 測試不再經 `runtime.txt` 注入 stub，改為在 fixture 套件裡執行 scripts 的副本（wrapper 交給 stub）；產品程式沒有任何測試用的設定。這些 orchestrator 測試需要 macOS 的 `sips`，這次是在 Linux 上以本機替身跑過（955 項中 6 項因替身與真 `sips` 的差異未過，與修改前相同），沒有在 macOS 上跑。

Issue: [#12](https://github.com/PsychQuant/codex-pro/issues/12)

- 安裝文件的穩定通道改為版本 tag：README、`AGENTS.md` 與 `tests/e2e-checklist.md` 的穩定安裝指令寫 `--ref v<version>`，最新開發版寫 `--ref main`。e2e checklist 多了三步：確認 tag 已推、記下實際解析到的 ref 與 manifest 版本並核對、另外驗一次 `--ref main`。
- `tests/codex-plugin.sh` 檢查這些文件裡的 `--ref v<version>` 都是這一版的版本號，所以發版時漏改會失敗。
- `CLAUDE.md` 的開發流程加上「每次發版推 `v<version>` tag」。**這次沒有推任何 tag**（tag 是公開面，要維護者確認）：`v0.11.0` 目前還不存在，在它推上去之前，文件裡的穩定安裝指令會失敗，請先用 `--ref main`。

Issue: [#28](https://github.com/PsychQuant/codex-pro/issues/28)

- `codex-visual-xval` 的十項低優先修正。程式：一步停下時，它寫出的檔只登記一次，對請求的說法與錯誤的 `used_up` 都在那一次登記之後判定（此前登記兩次、判斷兩次，第一次失敗第二次成功時兩者可能不一致）；`uses_up()` 不再把參數重新指派成別的東西。
- **行為改變**：主路徑（Python 3.10 以上）的 `result` 讀紀錄時可以被 SIGINT／SIGTERM 中斷（此前整段擋住，讀紀錄卡住時只能 SIGKILL），中斷時以 `internal_error` 回答、不留結果檔與暫存檔；只從把結果檔換上去的那一步起擋住中斷到結束。3.9 的路徑不變，全程擋住。
- 訊息：codex-call 已因訊號結束時，說法改為 `codex-call had ended on a signal when the interrupt was handled`（界線是中斷在哪裡被處理，不是何時到）。
- 兩份固定內容的結果檔（無法呈現紀錄時、Python 3.9 時）補上「詞彙表有關係時」那條 Limitations，寫成對任何 run 都成立的條件句。
- spec 與 SKILL 的措辭與程式對齊：三種「是否已送出」說法的優先序、SIGINT 結束時父程序看到的是 return code -2（shell 顯示 130）、處理函式只在主路徑安裝、已問過的那一輪的錯誤留到別的步驟的錯誤取代它為止、`result` 自己的失敗清單。上一版在 0.11.0 段落裡「各步驟…裝好處理函式」那一句補上「主路徑」的限定。
- 新測試是在行為改好之後補的回歸保護（`status < 0` 的訊息、一次登記、`result` 的遮罩範圍與中斷）；這些測試需要 macOS 的 `sips`，這次在 Linux 上以本機替身跑過，沒有在 macOS 上跑。

Issue: [#26](https://github.com/PsychQuant/codex-pro/issues/26)

- **`codex-review`、`codex-rescue`、`codex-adversarial-review` 不再讓一個前景指令等到 Codex 回完**。Step 4.3 改成兩段：先用 `codex-call --detach` 啟動（幾秒內回來，印出 run id），再用 `--poll <run id> --wait 100` 反覆查詢，每次查詢都在 harness 的 120 秒前景上限之內。`--max-time` 照舊由 worker 自己守，所以 xhigh 的長時間呼叫不會再被 harness 砍掉，也不會留下沒人看的呼叫。
- 查詢結果逐一對應：`RUNNING` 繼續查；`DONE` 讀回覆檔；`FAILED <code>` 依 code 歸到既有的失敗類別；`TIMEOUT` 是 `codex_call_timeout`；沒有任何回答（exit 1、沒有狀態行）不當成成功，也不重送。查詢次數有上限（依 `--max-time` 算），超過就 `--abort` 並寫失敗結果檔。harness 自己結束某次查詢時，不重新啟動呼叫，只繼續查同一個 run id。
- 只有沒有套件標記檔的舊式鏡像、而且 PATH 上的 `codex-call` 沒有 `--detach` 時，才退回原本的同步呼叫。
- `codex-visual-xval` 維持同步：`--image` 只支援同步呼叫，SKILL 的限制一節寫明原因與影響。
- `codex-cancel` 的說明改寫：現在有 run id 可以 abort，但那個 id 只在啟動它的那個 session 手上，`codex-cancel` 本身仍然不保存狀態、不殺任何行程。
- `tests/codex-runtime.sh` 新增一節，從三份 SKILL 取出啟動與查詢兩段指令，對 stub 實際執行，檢查每一種查詢結果的輸出。沒有對真的 Codex 後端跑過。

Issue: [#18](https://github.com/PsychQuant/codex-pro/issues/18)、[#19](https://github.com/PsychQuant/codex-pro/issues/19)、[#35](https://github.com/PsychQuant/codex-pro/issues/35)

- **破壞性變更：profile 契約 2.0.0**（`references/defaults.json` 的 `contract_version`）。升級前請先看 `references/profile-contract.md` 第 6 節。
- **一個解析器（#18）**：新增 `references/resolve_profile.py`，`codex-review`、`codex-rescue`、`codex-adversarial-review`、`codex-visual-xval`、`codex-config` 都呼叫它，五份各自的 inline 解析全部移除。解析是嚴格的：一行只能是空行、以 `#` 開頭的整行註解，或 `key: value`。值加引號、值後面接註解、不認得的 key、重複的 key、不合格式的值，都會停下並印出 `error=profile_invalid layer=… file=… line=… reason=…`，不修正、不改用預設值。producer 以新的失敗類別 `profile_invalid` 停下、不送出請求（visual-xval 是 `target_invalid`，訊息指出哪一層的第幾行）。**原本能用的 `focus_default: ""` 現在會被拒絕**，請改成 `focus_default:`；值後面的註解請移到自己的一行。解析結果每個值各印一行，值裡的 `|` 不再讓後面的欄位錯位。不支援 per-role 覆寫。
- **project profile 往上找（#19）**：project 層是從目前工作目錄往上到 repo 根（第一個含 `.git` 的目錄）之間最近的 `.codex-pro/profile.yaml`，所以從子目錄執行不再安靜地掉回預設值。不在 repo 裡時只看目前目錄。`codex-config` 的 `Project profile:` 那一行印出實際找到的檔，或找到哪個目錄為止。**結果檔的位置沒有變**：仍寫在目前目錄的 `.codex-pro/`，`codex-status`／`codex-result` 也只看那裡；從子目錄執行時 profile 取自上層、結果寫在子目錄。這是本次實作時定的，issue 的決定只說「在同一個變更裡決定」，請維護者確認。
- **登入方式的設定（#35，政策部分）**：新增 `auth`（`chatgpt` 預設／`api-key`）與 `api_key_helper`，只從 global profile 讀；project profile 寫了會被忽略並印出一行說明。三個 prose producer 接受 `--auth`，優先於 profile。兩種登入方式並存、不自動切換；環境裡有 `OPENAI_API_KEY`／`CODEX_API_KEY` 不會讓 skill 改走 API key；沒有任何 skill 儲存或印出 key，也不執行 `api_key_helper`。結果檔 frontmatter 多一個 `auth`。`codex-setup` 多一項登入方式檢查（不讀 key、不執行 helper）；`codex-config` 維持唯讀，只印出要加進 global profile 的行。
- **`api-key` 這條路還不能用**：自帶的 `codex-call` 沒有 API key 傳輸（等上游 parallel-ai-agents#112）。在那之前選了 `api-key`，producer 以 `auth_unsupported` 停下、不送出請求，也不會退回 ChatGPT 登入。`api_key_missing`、`api_key_invalid`、`api_billing` 三個類別只是保留。#35 的其餘部分沒有做：`codex-visual-xval` 與 `codex-batch` 沒有 `--auth` 旗標、`codex-status` 沒有顯示登入方式、rate limit 訊息沒有提到 `--auth api-key`、結果檔沒有 token 數與 served tier。
- `references/profile-contract.md` 第 4 節關於 `codex-call` 外部契約的說法改寫：上游在釘選的 commit 已有一份 `codex-call-contract.md`（v1），但上游 #35 仍未結案，codex-pro 不把它當成已凍結的契約引用。
- 測試：`tests/config.sh` 改為執行 SKILL 裡的那一段指令，涵蓋每一種被拒絕的寫法、子目錄、repo 之外、家目錄、global-only 的 `auth`、匯出的 key 不被印出；三個 producer 的測試執行各自的 Step 4.1；`tests/setup.sh` 檢查登入方式那一段不執行 helper。

Issue: [#13](https://github.com/PsychQuant/codex-pro/issues/13)

- **Codex 原生版的 skill 不再帶 Claude Code 專屬的字樣**。來源（`plugins/codex-pro/skills/`）維持 Claude Code 的寫法，差異全部由 `scripts/generate-codex-skills.sh` 轉換：`codex-batch` 的 `run_in_background` 與 `allowed-tools` 裡的 Agent、`codex-cancel` 省略前綴的 skill 名稱與「ask Claude」、`codex-status`／`codex-result`／`codex-config` 的宿主字樣、`codex-visual-xval` 的 `AskUserQuestion`、Agent tool、Bash 工具逾時說明與 `allowed-tools`，以及三個 producer 的 Read tool、Bash 工具與 `run_in_background`。
- **殘留檢查**：轉換之後，產生器逐行掃描每一份原生 skill，遇到沒被轉換的 Claude 專屬字樣就停下，訊息指出是哪一類、第幾行、規則該加在哪裡。允許出現 Claude Code 的只有明列的相容性與歷史說明。`codex-visual-xval` 裡以「Claude」稱呼協定的第一方（檔名、結果欄位、裁決名稱）不算宿主字樣，維持原樣。
- `allowed-tools` 在原生版只移除 Claude Code 專屬的項目；沒有查證 Codex 是否讀這個欄位。轉換後的文字沒有在 Codex 裡實際執行過。
- 測試：`tests/codex-skills-parity.sh` 對六種殘留各加一行到來源副本，確認產生器停下並指出類別。

Issue: [#21](https://github.com/PsychQuant/codex-pro/issues/21)

- **新 skill `/codex-pro:codex-verified`（`$codex-verified`）：verified delegation**。把有客觀檢查的工作（證明、測試、build）連同 check 指令與 pass token 交給 Codex，在工作目錄的副本裡用 `codex exec -s workspace-write` 執行，Codex 自己反覆跑 check。結束後 harness（`scripts/verified.py`）不看 Codex 的回覆，用原始檔加上 spec 允許修改的部分重建一個驗證目錄，自己再跑一次 check；exit 0 而且印出一行等於 pass token 才接受。使用者的目錄不會被改；Codex 改掉 check 腳本、改掉可編輯區段以外的內容、或新增檔案，都進不了驗證目錄。
- **Design constraint #1 的第二個有界例外**，寫在 `CLAUDE.md` 的 constraint 旁邊：stdin 關閉、輸出寫檔不經 pipe、獨立 process group、到時間上限殺掉整個 group、不 retry、每種結局（含 timeout、abort、harness 自己出錯）都寫 `.codex-pro/verified-<ts>.md`。以 `start` 啟動、`poll --wait 100` 輪詢，所以長時間的 run 不會被 harness 的前景上限砍掉。
- `codex-status`、`codex-result` 認得 `verified` 的結果檔（`--skill verified`、`--latest verified`）。skill 總數從十個變成十一個。
- **限制**：harness 是用替身（stub）測過流程，**沒有對真的 Codex CLI 跑過**；`codex exec` 的旗標沿用 `codex-batch` 既有的寫法。harness 那一次 check 不在沙盒裡，會以使用者的權限執行 Codex 改過的內容，check 的強度與安全由使用它的一方負責。下游的證明流程要改用這個 skill，是它自己那邊的改動。
- 測試：新增 `tests/verified.sh`（61 項）：解出來的被接受、只宣稱成功的被拒絕、改掉 check 的被拒絕、區段以外的修改被丟棄、symlink 不被讀取、abort 與時間上限殺掉整個 process group、三種 Codex 失敗各自分類且不重跑、九種不合法的 spec 在啟動前被拒絕。

Issue: [#58](https://github.com/PsychQuant/codex-pro/issues/58)

- `tests/visual-xval.sh` 最後一項測試改用整份測試在用的那個 `python3`（以完整路徑執行），`PATH` 仍然縮短到 `/usr/bin:/bin`，只用來藏起 `codex-call`。此前縮短的 `PATH` 也換掉了 Python：macOS 的 `/usr/bin/python3` 可能是 3.9，`xval.py` 需要 3.10，還沒開始找 runtime 就停下，所以 `bash tests/run.sh` 在這種機器上一定失敗。那一段在 Linux 上跳過，因此沒有顯出來。訊息的檢查改成比對整句「PATH 上沒有、沒有送出任何東西」，停在別的原因時不會誤判成通過。

## 0.11.0 — 2026-11-12

Issue: [#32](https://github.com/PsychQuant/codex-pro/issues/32)

- 角色表新增 `proof-hard-ultrafast`：和 `proof-hard` 同一個模型與 effort，`service_tier` 是 `ultrafast`。要 consumer 自己的設定指名才會用到；Ultrafast 依帳號的方案開放，用量倍率也比 Fast 高。測試檢查它的 `model` 與 `effort` 和 `proof-hard` 相同。契約版本升到 1.2.0，既有 consumer 不受影響。

## 0.10.0 — 2026-11-03

Issue: [#20](https://github.com/PsychQuant/codex-pro/issues/20)

- 新增角色表 `references/roles.yaml`：一種工作一個角色，是唯一決定該角色用哪個模型的地方。`proof-hard` 給 Lean 證明，`default` 與 `defaults.json` 的頂層欄位一致，由測試檢查。契約版本升到 1.1.0，既有 consumer 不受影響。

## 0.9.0 — 2026-10-07

Issue: [#23](https://github.com/PsychQuant/codex-pro/issues/23)

- 新增 `/codex-pro:codex-visual-xval`（原生版 `$codex-visual-xval`）：Claude 與 Codex 對同一批圖片各自判讀、
  用程式比對、只用第三種證據裁決分歧。Claude 的答案在呼叫 Codex 前封存（SHA-256＋時間）；Codex 透過
  `codex-call --image` 盲答，請求只含圖片（中性檔名）、詞彙表與 schema。分歧分數量、位置、關係三類，
  只由放大輪、SAM 2.1 量測或物理約束裁決，不用多數決；結果寫入 `.codex-pro/visual-xval-<ts>.md`。
- 內建 SAM 2.1 追蹤：`sam_env.sh` 在使用者同意後安裝到 `~/.codex-pro/sam-env/`（約 1 GB，版本鎖定），
  每段一致影格各自錨定，兩物件遮罩 IoU > 0.5 的格不當證據，量測值離門檻在 SAM margin 以內（含剛好等於；預設 1%，詞彙表的 `sam_margin_pct` 可改）不算證據。
- 重新 vendor `codex-call`（parallel-ai-agents `19564c1`，PR #88）：支援 `--image`，並拒絕不認得的旗標。
  provenance 改以 `references/codex-call-provenance.json` 為唯一來源，測試從它讀取，不再寫死指紋。
- `/codex-pro:codex-status` 的 `--skill` 與 `/codex-pro:codex-result` 的 `--latest` 接受 `visual-xval`；
  status 以一致率顯示該列。
- 產生器新增 run 目錄型 producer 的原生改寫；skill 數由九個增為十個。

### 已知限制

- SAM 追蹤只用在同一支影片依時間排序的影格（`--sequence`），只量 `distance_pct`。
- 放大輪 Claude 一側由全新的 subagent 作答；它是否真的全新啟動、答案是否在被讀之前就封存，靠 skill 的流程，
  程式無法檢查。Codex 的放大輪請求不帶任何一方的答案。
- 只比數量的類別（詞彙表沒有給關鍵點）沒有放大題、SAM 也不追蹤，它們的數量分歧無法裁決。
- 放大輪的關係題只用來證明「距離小於門檻」；SAM 的位置與關係證據要詞彙表宣告 `track_point: tip` 才採用。
- 第一輪的影格複本由 sips 重新編碼（sRGB、長邊 ≤ 2048；放大輪用的原解析度複本不縮）後才清除 metadata；JPEG 原圖以品質 95
  重新壓縮一次（有損），PNG、WebP、GIF 寫成 PNG（壓縮無損，但色彩轉換與縮圖會改動像素）。
- `codex-call` 的任何失敗都當成已送出（錯誤字樣證明不了什麼都沒送出）；是否登入改在呼叫前自己檢查，看的是
  `codex-call` 讀的那一份 token 檔（帳號家目錄，或 `CFFIXED_USER_HOME`）。離線、refresh token 已失效，或 `codex-call` 自己的送出前檢查失敗時，
  這一輪也會用掉，要另開一個 run。上游改進：PsychQuant/parallel-ai-agents#89 要求「主請求的 body（圖片）一個位元組都沒送出」時
  用專屬的 exit status，後端的文字偽造不了；做到之前不採用任何字樣。
- 第一輪的複本長邊不超過 2048；放大輪從原解析度、同樣清除 metadata 的複本裁切。
- 結構顯示資料損毀或截斷的圖、超過 2.5 億像素的圖都拒收（PNG 的壓縮串流要結束並通過自己的 checksum，超出表頭
  承諾的資料最多 1 MB）；結構完整但壓縮資料本身壞掉的 JPEG、GIF、WebP 看不出來。
- 結果檔不帶 xval 以外的文字：codex-call 印出的訊息、runtime 檢查的 detail、Python 例外的文字與 SAM 的輸出只留在
  run 目錄（`error.json` 記下來源，SAM 的輸出在 `sam.json`），結果檔寫出錯誤類別並說明保存在哪裡。其餘錯誤細節是 xval
  自己的字句，只寫檔名；結果檔的路徑過濾只是後備，相對路徑無法從文字裡認出來。
- 會建立目錄或寫進非 run 目錄的只有六處；`confirm-privacy` 要求 run 目錄已經存在。
- 每一步寫下的紀錄都連同 SHA-256 登記在 run 目錄的 `ledger.json`；之後的步驟讀到內容不同、被刪掉或沒有登記的紀錄
  就停在 `target_invalid`。可以存在而沒有登記的只有兩種：尚未封存的那一輪 Claude 答案，以及還沒記下請求之前的 profile。
  Claude 的答案在封存後被改，下一個讀它的步驟就停下。帳本也在 run 目錄裡，防的是誤改與事後的手動修改，不是能寫入 run
  目錄的人。
- 登記與寫入各只有一個入口：每一步經同一個 `Step` 登記它自己寫的檔（含 codex-call、SAM 為它寫的那一個），中途停下或被
  中斷時也一樣；帳本已經發現不符的紀錄不會被登記、重新登記或移除條目，帳本不見時不重建；`result` 不登記任何東西，也不把
  結果檔寫進 `--run` 指的目錄，不論它是不是 run（路徑照作業系統的方式解析，先跟隨 symlink 再處理 `..`，作業系統到不了的目錄
  不算目錄，判斷與寫入用同一個結果，回報的也是它）。`--run` 在每一步開始時只定一次，兩個直譯器同一條規則：含 `..` 的名字拒絕，結尾的 `/`、`/.` 去掉之後
  是 symlink 也拒絕，兩者都什麼都不寫（`result` 也一樣）；空的 `--out` 不算檔名。所有寫入
  （含影格複本、裁切圖、封存檔）先寫到實際目錄下的暫存檔再以 `os.replace` 換上，名字上的 symlink、硬連結與 FIFO 都會被換掉
  而不會被寫穿；run 自己的目錄是 symlink 時不寫進去；`--out` 是使用者的路徑，那裡是 symlink 或 FIFO
  時改為拒絕。
- 結果檔只用帳本核對過的紀錄產生，沒通過的只列名一次，frontmatter 記為 `target_invalid`（run 已因別的錯誤停下時保留
  那個錯誤）；frontmatter 每個欄位只寫自己的格式，否則寫 `invalid`；`seal_broken` 只有 true／false。核對過的紀錄仍無法
  呈現時，結果檔只寫固定內容與 run 自己的錯誤類別；result 自己失敗不取代 run 原本的錯誤。
- 只有 codex-call 根本沒能啟動時才撤回這一輪的紀錄（連同為它登記的 profile）；啟動之後的任何事（含輸出無法解碼）都不
  撤回。`ask` 在 codex-call 執行中被 SIGINT 或 SIGTERM 中斷時，codex-call 跟著終止，記為 `backend_error`（算作已送出）；
  從記下請求之前到 codex-call 啟動之間的中斷先被擋住，等啟動之後才處理（啟動成功就算已送出，記為 `backend_error`）；
  這段期間因其他原因停下（含啟動失敗）時，在擋住的狀態下撤回；訊息在登記之後才決定，與 `error.json` 的 `used_up` 用同一個
  判斷：請求不在紀錄上寫 nothing was sent，還在紀錄上或請求紀錄與帳本不符時說這一輪已用掉，codex-call 啟動之後說已經送出；`ask` 的 `internal_error` 也一樣。請求紀錄與帳本不符只在這一步自己記過這一輪的請求時才算用掉，送出前的檢查發現它被改過而停下時不算。一步停下或完成之後，記錄期間的中斷一律忽略，剛進入處理時收到的中斷
  也會被回答並記下。其他時候被中斷記為 `internal_error`，已寫出的檔照樣登記（`result` 不登記，而且在兩個直譯器都擋住中斷到結束）。主路徑（Python 3.10 以上）的各步驟在兩個訊號都擋住時裝好處理函式（3.9 的路徑不裝處理函式，從第一個敘述起擋住兩個訊號）；Python 啟動、載入模組時到的訊號在寫任何東西之前結束程序（那個訊號在程序啟動時就被忽略的除外）。回覆不是 UTF-8 時為 `parse_failed`。工具的輸出一律以 UTF-8 解碼，Big5、Shift-JIS 的 locale 下
  檔名含中日文的圖也量得到尺寸。
- `--vocab` 可以是管線或程序替換（`--vocab <(...)`）；run 的紀錄仍只讀一般檔案。`.gitignore` 第一行讀不成 UTF-8 的目錄不是 run 目錄。
- 結果檔沒顯示出核對過的有效 first side 模型或詞彙表時（固定內容、不是 run、沒通過核對、值無效），對應的 Limitations 寫成對任何 run 都成立的條件句，不說「沒有記錄」。
- 「已經做過」以帳本為準，不讀沒核對過的內容：封存、被拒的放大輪答案與隱私確認看帳本條目（有紀錄沒條目時停下，說它不在
  帳本上，也不換掉；FIFO、dangling symlink、指向目錄的 symlink、目錄都不是紀錄；要寫這個名字的步驟遇到目錄本身停下、其餘換掉，只檢查名字的步驟把它當成沒有東西），這一輪的請求看核對過的請求紀錄，init 的嘗試看那些名字上有沒有東西或
  條目；移開再放回不會讓一步重來。「還不能做」的判斷（init 是否嘗試過除外，那看名字上有沒有任何東西）、封存與比對結果在不在，也用同一個紀錄判斷。除了 `init`、`confirm-privacy`、`adjudicate` 與 `result`，每一步都要求 init 完成。
- 被拒絕而不取代 run 錯誤的指令列成四組的封閉清單：已經做過、還不能做或沒有事可做、Claude 的放大輪答案沒通過檢查、
  指令沒有指到一步。
- run 的錯誤若與帳本不符，或永遠解不開（init 嘗試記下之後的 init 錯誤、請求記下之後那一輪的錯誤），不會被其他步驟取代或
  清除；用掉與否在寫下錯誤的當下判定、記在錯誤裡。`ask` 送出前停下的錯誤，在重跑時請求一記下就清除，所以這一輪之後
  即使被 SIGKILL，結果檔也照紀錄推出這個失敗。
- Python 3.9 等舊版先套用同一條 `--run` 進入點規則（含 `..` 或是 symlink 時回答 `target_invalid`、什麼都不寫），其餘步驟只回答
  `runtime_unavailable`，`--run` 是 run 目錄時記進錯誤歷史；`result` 寫自己的結果檔（`result` 自己失敗的情況除外；固定內容，不讀 run 的任何紀錄，設定與張數
  都留空，直譯器只寫版本號），不記歷史；從第一個敘述起到結束都擋住 SIGINT 與 SIGTERM，不會被中途打斷，意外失敗時回答 `internal_error`，`--run` 是 run 目錄時記進歷史，不留暫存檔；兩者都不改 run 的
  錯誤與帳本；run 照原樣，改用 3.10 以上重跑那一步即可，之後寫的結果檔照紀錄呈現 run，`result` 以外的舊版停下只留在歷史。
- 外來文字的封閉清單是六種（含 Claude 答案裡的文字與 Codex 的回覆），不進結果檔；推導出來的紀錄（比對結果、裁決）要連
  來源一起核對過才呈現；訊息以位置稱呼使用者給的圖，`--run`、`--vocab`、`--out` 以角色稱呼。
- 原生 bundle 的 preflight 失敗在登入檢查之前回報；沒有送過請求時，結果檔從 `runtime_error.txt` 取錯誤類別。
- 結果檔的路徑過濾只是後備，它在反引號、全形標點等邊界上的殘留是接受的風險。
- 在 Claude Code 裡呼叫 `ask` 時 Bash 工具的 timeout 要設成 600000；它的上限等於預設的 `max_time`，所以 `max_time` 用預設值或更大時 harness 先到期、`timeout` 類別出不來；
  `max_time` 加上送出前的檢查時間明顯小於 600 時 codex-call 先逾時：回應標頭已到時記為 `timeout`，還沒到時它印 `HTTP 0`，記為 `backend_error`（PsychQuant/parallel-ai-agents#89）。
  harness 以 SIGKILL 結束時結果檔仍顯示這一輪失敗：沒有其他紀錄不符時從請求紀錄推出 `backend_error`，否則是
  `target_invalid`（#26 追蹤）。
- 結果檔的路徑過濾只保留 http、https 網址；`file://`、`smb://` 等其他網址與本機路徑一樣縮成最後一段。
- 兩個模型一致不代表正確；準度要靠人工標準答案。
- `tests/codex-plugin.sh` 的 plugin-creator validator 檢查在 Codex CLI 0.160.1 下必定失敗（#24），與本版無關。

## 0.8.0 — 2026-08-10

Issue: [#10](https://github.com/PsychQuant/codex-pro/issues/10)

- 新增可由 Codex CLI／App 安裝的原生 plugin manifest 與 self-hosted repository marketplace。
- 從 Claude Code skill 來源單向生成 repo 根層與 `.codex/` 兩個完整 bundle；兩份均含九個 skills、nested resources、shared references、runtime 與 ownership inventory。
- 分發具 commit／blob／SHA-256 provenance 的 `codex-call` snapshot，以及在任何 OAuth 或網路動作前驗證平台、Swift、mode 與雜湊的 `codex-pro-call` wrapper。
- Codex producer 改由 active `SKILL.md` 位置解析 bundled wrapper，native bundle 損壞時 fail-closed；Claude Code 版維持 PATH 相容性。
- 同步 Codex manifest、Claude plugin 與 Claude marketplace 版本為 0.8.0，並新增 plugin、runtime、resolver、bundle parity 與安裝 smoke release gates。
- README 明載 macOS＋Swift、OAuth refresh side effect、private backend、上游已知限制、consumer availability、官方 directory 外部步驟與 rollback。
- Producer skill 的 runtime 前置檢查失敗不再 `exit 1` 中止，改為設定 `CODEX_RUNTIME_ERROR` 後跳過 `codex-call`、OAuth 與網路存取，並照既有 result schema 寫入結構化 failure result；失敗分 `package_corruption` 與 `runtime_unavailable` 兩類，皆不 retry。此前 runtime 損壞會在不產生 result file 的情況下中止，屬 silent failure。
- `codex-pro-call` 改用固定路徑 `/usr/bin/swift`（不再經 `command -v` 受 `PATH` 影響），並拒絕 symlink 形式的 runtime。
- Bundle 完整性邊界收斂：各 SKILL.md 的 runtime 解析、generator 的 wrapper 解析與 bundle subtree 檢查一律拒絕 symlink，subtree 必須為實際目錄；generator 的產出路徑檢查改為偵測 parent 目錄含 symlink 即報錯（原先先 `resolve()` 再比對 common path，可被 symlink 繞過）。
- Test dispatcher 改為 fail-closed：assertion layer 缺少可解析的 summary 時直接計為失敗，不再回退到 exit code 判定。此前空的或被截斷的 test script 可以 `exit 0`，讓缺席的 release gate 顯示為 passing layer。

### 已知限制

- Producer runtime 目前只支援 macOS；Linux／Windows producer 不在本版範圍。
- Vendored snapshot 保留 `parallel-ai-agents` [#28](https://github.com/PsychQuant/parallel-ai-agents/issues/28) 的 SSE UTF-8／CJK 問題與 [#35](https://github.com/PsychQuant/parallel-ai-agents/issues/35) 的外部契約限制。
- `$codex-batch` 仍是 `codex exec --full-auto` subprocess 例外，未改寫為 bundled runtime。
- 尚未宣稱已通過 OpenAI 官方 plugin directory 審核；0.8.0 先提供 self-hosted marketplace。

## Earlier changes

0.7.0 與更早版本的詳細變更紀錄保留在 [`changelog/`](./changelog/)。
