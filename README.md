# tmux_cc_monitor

tmux で並行して動かしている Claude Code セッションを一覧表示し、選んだセッションの pane に移動するツールです。

```text
  tmux_cc_monitor v0.1.0   *Needs Input 1   Waiting 1   Working 1
──────────────────────────────────────────────────────────────────────────────
  REPOSITORY       BRANCH     TASK          STATUS        STARTED      UPDATED  TARGET    SUMMARY
  another-project  main       code-review   Waiting       11:00        11:05    work:2.1  この差分をレビューして
> game-project     ui-layout  UI layout     Working       12/10 10:20  11:42    work:0.0  レイアウトを調整して
  game-project     main       Unknown       *Needs Input  10:35        11:40    work:1.0  permission for WebFetch: https://partner.steamgames.com/doc

──────────────────────────────────────────────────────────────────────────────
  Title    UI のレイアウト調整
  Status   Working
  Branch   ui-layout
  Dir      /home/me/game-project
  ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄
  Prompt   ❯ レイアウトを調整して
  ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄
  Tool     Edit /home/me/game-project/ui.gd
  Reply    余白の指定を Container 側にまとめます。
  ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄
  Model    claude-sonnet-5-5, context 84k tokens, mode default
  Session  89d3cce2-..., pid 12345, pane work:0.0
  ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄
  Time     started 12/10 10:20 (1d), updated 11:42 (10s ago)
  ──────────────────────────────────────────────────────────────────────────
  Usage    5h 23% (reset 16:20)  Week 11% (reset 12/19 09:00)  as of 11:25
  j/k: select  enter: jump  p: reply  r: refresh  q: quit
```

Claude Code の hook がセッションの状態をファイルに記録し、`tmux-ccmon` がそれを読みます。常駐プロセスや DB はありません。

## 必要なもの

- Linux（プロセスの確認に `/proc` を使うため、macOS では Lima などの VM 内で使います）
- Bash 5、tmux、jq、flock、git、column（util-linux）
- fzf（`tmux-ccmon ui` で使います。0.75 で確認しています。`every()` と `--id-nth` がない版では動きません）

確認した環境は Claude Code 2.1.337、tmux 3.6、jq 1.8.2 です。

## 導入せずに試す

`--plugin-dir` を使うと、そのセッションだけ hook が有効になります。`~/.claude/settings.json` は変わりません。リポジトリのルートで、tmux 内から実行します。

```bash
claude --plugin-dir "$PWD"
```

別の window で一覧を開きます。

```bash
bin/tmux-ccmon ui
```

記録は `~/.local/state/agent-monitor/` に作られます。不要になったら、このディレクトリを削除してください。

## 導入

以下はリポジトリのルートで実行します。

1. 設定をバックアップします。

   ```bash
   cp ~/.claude/settings.json ~/.claude/settings.json.before-tmux-ccmon
   ```

2. plugin を導入します。

   ```bash
   claude plugin marketplace add "$PWD"
   claude plugin install tmux-ccmon@tmux-cc-monitor
   ```

3. `tmux-ccmon` コマンドを `PATH` の通った場所にリンクします。

   ```bash
   ln -s "$PWD/bin/tmux-ccmon" ~/.local/bin/tmux-ccmon
   ```

4. 設定の変化が想定どおりか確認します。

   ```bash
   diff <(jq -S . ~/.claude/settings.json.before-tmux-ccmon) <(jq -S . ~/.claude/settings.json)
   ```

   差分が `extraKnownMarketplaces.tmux-cc-monitor` と `enabledPlugins["tmux-ccmon@tmux-cc-monitor"]` の追加だけなら正常です。それ以外の変化があれば、バックアップから戻してください。

導入で変わるもの:

- `~/.claude/settings.json` に `extraKnownMarketplaces.tmux-cc-monitor` と `enabledPlugins["tmux-ccmon@tmux-cc-monitor"]` が追加されます。登録済みの hook は変更されず、tmux-ccmon の hook は並んで実行されます。
- `~/.claude/plugins/` に plugin の情報とリポジトリのコピーが作られます。コピーには gitignore 対象のファイル（`tmp/` など）も含まれます。
- すべてのプロジェクトのセッションが記録対象になります。
- plugin が有効な間は、Claude の Bash の `PATH` にも `tmux-ccmon` が入ります。

リポジトリを移動すると plugin とリンクが壊れます。移動する場合は、削除してから導入し直してください。

## 導入後の確認

`tmux-ccmon` は、確認用のセッションと同じ tmux サーバーで実行します。導入前から起動している Claude Code は一覧に出ないので、起動し直してください。

### 準備

tmux の window を 3 つ使います。

| window | 実行するもの |
|---|---|
| monitor | `tmux-ccmon ui` |
| A | 任意のリポジトリで `claude` |
| B | 別のリポジトリで `claude` |

手順 5 で権限確認を確実に出すため、A は次のコマンドで起動します。`touch` の実行前だけ、必ず確認するようになります。

```bash
claude --permission-mode default --settings '{"permissions":{"ask":["Bash(touch:*)"]}}'
```

monitor の window は次のコマンドでも作れます。

```bash
tmux new-window -n agent-monitor 'tmux-ccmon ui'
```

### 手順

各操作のあと、monitor の表示は数秒以内に変わります。

| # | 操作 | 期待する結果 |
|---|---|---|
| 1 | A と B を起動する | 2 行表示され、リポジトリ名と開始日時が正しい。STATUS は Idle |
| 2 | A でプロンプトを送る | A が Working になり、SUMMARY にプロンプトの先頭が出る |
| 3 | A の応答が終わるのを待つ | Waiting になる |
| 4 | A で `! tmux-ccmon name 確認用` を実行する | TASK が「確認用」になる |
| 5 | A に `Run exactly this bash command: touch tmp/tmux-ccmon-check` と送り、確認画面のままにする | `*Needs Input` になる |
| 6 | 承認する | Working に戻り、応答後に Waiting になる |
| 7 | A に長い文章を書かせ、途中で Esc を押す | Waiting（出力前に押した場合は Idle）になる |
| 8 | monitor で B の行を選び、Enter を押す | B の pane に移動する。monitor は動いたまま |
| 9 | B で `/exit` する | B の行が消える |
| 10 | A の window を閉じる | A の行が消える |

手順 6 で作られる `tmp/tmux-ccmon-check` は削除してかまいません。`tmp/` がないリポジトリでは `touch tmux-ccmon-check` にしてください。

### hook の実行元の確認

手順 1 のあとに実行します。

```bash
jq -r .hook_path ~/.local/state/agent-monitor/sessions/*.json
```

表示されたパスで、[更新](#更新) の方法が決まります。

### うまくいかないとき

| 症状 | 確認すること |
|---|---|
| 一覧に何も出ない | `claude plugin list` で tmux-ccmon が enabled か。Claude Code を導入後に起動したか |
| 状態ファイルが作られない | `ls ~/.local/state/agent-monitor/sessions/`。`jq` と `flock` が Claude Code の `PATH` にあるか |
| Enter で移動しない | monitor の下部に理由が出ます。monitor と対象が同じ tmux サーバーにあるか |
| TARGET が `-` | Claude Code を tmux の外で起動しています |

## VM で Claude Code、ホストで tmux を使う場合

Claude Code は Lima の VM で動かし、tmux は Mac で動かす構成です。状態の収集は VM で行い、一覧の表示と移動は Mac で行います。

```text
Mac (tmux)                                           VM
 pane %5: limactl shell ──TMUX_CCMON_HOST_PANE=%5──▶ claude → hook が %5 を記録
 pane monitor: tmux-ccmon ui --vm ──limactl shell──▶ tmux-ccmon rows
```

### 準備

1. VM で、上の[導入](#導入)を済ませます。Mac からは VM の `~/.local/bin/tmux-ccmon` を呼びます。

2. Mac に Bash 5、tmux、fzf があることを確認します（jq と flock は Mac には不要です）。

3. Mac の `~/.zshrc` に、VM に入る関数を追加します。`localdev` は VM のインスタンス名（`limactl list` で確認）に置き換えてください。

   ```bash
   vm() { limactl shell localdev env TMUX_CCMON_HOST_PANE="$TMUX_PANE" zsh -l; }
   ```

4. Mac で `tmux-ccmon` を `PATH` の通った場所にリンクします。リポジトリが VM と共有されていれば、同じものを使えます。

   ```bash
   ln -s <Mac から見たこのリポジトリのパス>/bin/tmux-ccmon ~/.local/bin/tmux-ccmon
   ```

5. Mac の tmux で、モニター用の window を開きます。

   ```bash
   tmux new-window -n agent-monitor 'tmux-ccmon ui --vm localdev || read'
   ```

   `|| read` は、起動に失敗したときに window が閉じず、エラーを読めるようにするためのものです。

Claude Code は `vm` で入ったシェルから起動してください。起動中のセッションは、`vm` で入り直して起動し直すと移動できるようになります。

### 確認

| # | 操作 | 期待する結果 |
|---|---|---|
| 1 | Mac の tmux の pane で `vm` を実行し、`echo $TMUX_CCMON_HOST_PANE` を実行する | `%5` のような値が出る |
| 2 | そのまま `claude` を起動する | monitor に行が増え、TARGET が手順 1 の値になる |
| 3 | monitor でその行を選び、Enter を押す | Claude の pane に移動する |
| 4 | Claude にプロンプトを送り、応答を待つ | Working、Waiting と変わる |
| 5 | 別の window で手順 1〜2 を行い、monitor から移動する | その window の pane に移動する |
| 6 | Claude を起動したまま、その Mac の pane を閉じる | 行が消える（未確認） |
| 7 | `limactl stop localdev` で VM を止める | monitor の下部に `cannot reach VM localdev` と出て、直前の一覧が残る。VM が応答しない場合も、約 5 秒で同じ表示になる |

### この構成の制限

- 応答が出る前に Esc を押した場合は、VM から画面を確認できないため、次の操作まで Working のままになります。
- TARGET は `%5` のような pane ID で表示します。
- `tmux-ccmon jump` は使えません。移動は `tmux-ccmon ui --vm` から行います。
- 1 つの VM と 1 つの Mac 側 tmux サーバーを想定しています。

## 使い方

| コマンド | 内容 |
|---|---|
| `tmux-ccmon ui` | 対話的な一覧。2 秒ごとに更新します |
| `tmux-ccmon ui --popup` | 同じ一覧で、pane に移動すると終了します（[popup で呼び出す](#popup-で呼び出す)） |
| `tmux-ccmon ui --vm 名前` | Lima の VM のセッションを一覧表示し、ホストの tmux の pane に移動します |
| `tmux-ccmon list` | 一覧を 1 回だけ表示します |
| `tmux-ccmon name 名前` | 実行元の Claude Code か、現在の pane のセッションに名前を付けます |
| `tmux-ccmon name -t %3 名前` | pane ID かセッション ID を指定して名前を付けます |
| `tmux-ccmon jump %3` | pane ID かセッション ID の pane に移動します |

`tmux-ccmon ui` のキー操作:

| キー | 操作 |
|---|---|
| ↑ / k、↓ / j | 選択 |
| Enter、ダブルクリック | 選んだセッションの pane に移動 |
| p | 選んだセッションの[返信モード](#返信モード)に入る |
| r | 一覧を更新 |
| q、Esc | 終了 |

一覧はリポジトリ名の順に並び、同じリポジトリ内は開始日時の古い順です。

BRANCH はセッションの作業ディレクトリで現在チェックアウトしているブランチです。30 文字を超える場合は末尾を省略します。git の管理外や detached HEAD の場合は `-` です。

SUMMARY は直近のプロンプトの先頭です。

`*Needs Input` の間は、SUMMARY にプロンプトの代わりに待っている内容を表示します。

権限確認を承認した瞬間に発火する hook はありません。そのため `tmux-ccmon` は pane（`--vm` の場合はホストの pane）の末尾 3 行を読み、`esc to interrupt` があれば承認済みとみなして Working を表示します。次の場合は、ツールが終わるまで `*Needs Input` のままです。

- 入力欄に文字がある（`esc to interrupt` が消えます）

| 待ち | 表示する内容 |
|---|---|
| 権限確認（Bash など） | ツール名と、Claude が書いた実行目的の説明（`description`）。説明がなければツール名だけ |
| 権限確認（ファイル、URL） | ツール名と、ファイルのパスか、クエリを除いた URL |
| 質問 | 最初の質問文 |
| プラン承認 | プランの最初の行 |
| MCP の入力 | サーバーからのメッセージ |

STARTED は開始日時、UPDATED はメインの agent の最後のイベント日時です。当日は時刻だけを表示します。

`tmux-ccmon ui` の下側（画面の約 6 割）には、選択中のセッションの詳細を表示します。取得できない項目は省略します。

| 項目 | 内容 |
|---|---|
| Title | Claude Code が付けた会話のタイトル |
| Status | 状態と、待っている内容（下記） |
| Branch、Dir | git のブランチと作業ディレクトリ |
| Prompt | 直近のプロンプトの先頭 |
| Tool | 最後に呼び出したツールと、その入力の先頭 |
| Reply | 直近の応答の末尾（最大 1000 文字、8 行） |
| Model | モデル、直近の応答時点のコンテキスト量、permission mode |
| Session | セッション ID、プロセス ID、pane |
| Time | 開始・更新日時と経過時間 |

Title、Tool、Reply、Model と全文に近い Prompt は、表示のたびに transcript の末尾 200 行から読みます。transcript の形式は Claude Code の内部仕様なので、更新で表示されなくなる可能性があります。項目が収まらない場合は、Reply 以外の長い値、Reply の順に行数を減らし、それでも収まらなければ下の項目から切り捨てます。

`tmux-ccmon ui` の上部にはツール名、`.claude-plugin/plugin.json` のバージョン、状態ごとのセッション数（0 件の状態は省略）を、下部には Plan の使用率（5 時間枠と 1 週間枠）とリセット日時を表示します。

- `tmux-ccmon ui` の表示中にキャッシュが 5 分以上古くなると、`claude -p /usage` を裏で実行して更新します（[使用率の自動更新](#使用率の自動更新)）。
- 値は Claude Code が `~/.claude.json`（`CLAUDE_CONFIG_DIR` を設定している場合はその中の `.claude.json`）にキャッシュしたものです。`as of` はキャッシュの取得日時で、現在の使用率とは差があることがあります。
- 取得後にリセット日時を過ぎた枠は `--` と表示します。
- キャッシュがない場合は、行ごと表示しません。
- 幅が狭い場合はバーを省きます。
- `--vm` の場合は VM の値を表示します。

### 返信モード

一覧で `p` を押すと、選んだセッションの pane の画面（末尾）に切り替わります。権限確認や質問に、pane へ移動せずに回答できます。画面は 1 秒ごとに読み直します。

| キー | 動作 |
|---|---|
| 1〜9、Enter、Space | pane に送る（選択の確定） |
| Esc、矢印、Tab | pane に送る |
| q | 一覧に戻る（送りません） |

文章の入力はできません。誤送信を防ぐため、次の場合はキーを送りません。

- 1〜9、Enter、Space を押した時点で、表示していた画面から pane の内容が変わっている（作業中で画面が書き換わり続ける場合も含みます。中断の Esc は送れます）
- 確定のキーがまとめて届いた（貼り付けなど）。確定のキーを送った直後の 0.3 秒間の入力も捨てます
- pane が copy mode になっている
- セッションの Claude が終了している（`--vm` の場合は確認できないため、表示された画面で確かめてください）

返信モードに入ったときの pane が、戻るまで送り先です。

### popup で呼び出す

tmux の popup（3.2 以降の `display-popup`）は、今の画面の上に重ねて表示する一時的な小窓です。`~/.tmux.conf` に次の行を書くと、`prefix` + `C-g` で一覧を開けます。

```tmux
bind C-g display-popup -EE -w 90% -h 90% '~/.local/bin/tmux-ccmon ui --popup'
```

pane を選んで Enter を押すと、移動して popup を閉じます。移動せずに閉じる場合は `q` です。起動に失敗した場合は、エラーを読めるように popup が残ります（`Esc` で閉じます）。`--vm` と併用する場合は `tmux-ccmon ui --popup --vm 名前` の順で指定します。

### 使用率の自動更新

通常の会話ではキャッシュが更新されないことがあるため、`tmux-ccmon` から更新します。

- モデルは呼び出しません。
- hook と MCP サーバーを無効にし、会話を保存せずに実行するので、一覧には表示されません。
- 間隔は環境変数 `TMUX_CCMON_USAGE_INTERVAL`（秒、既定は 300）で変えられます。`0` で無効になります。`--vm` の場合は VM 側の値が使われます。
- キャッシュがない場合（API キーで使っている場合など）は実行しません。
- `claude` は `PATH`、次に `~/.local/bin/claude` から探します。`--vm` で更新されない場合は、VM の `~/.local/bin/claude` にリンクしてください。

TASK は `tmux-ccmon name` で付けた名前、`claude --name` か `/rename` の名前、`Unknown` の順で表示します。

| STATUS | 意味 |
|---|---|
| Working | 作業中 |
| Background | 応答は終わったが、background task の終了を待っている |
| *Needs Input | 権限確認、質問、プラン承認などを待っている。黄色の太字で表示します（環境変数 `NO_COLOR` で色を消せます） |
| Waiting | 応答が終わり、次の指示を待っている |
| Idle | 起動しただけ、または状態を特定できない |

Background の間は、下側の Status に task の種類と説明を表示します。次の点に注意してください。

- 開発サーバーのように終了しない task があると、応答が終わっていても Background のままです。
- `/tasks` などで task を止めても hook が発火しない場合は、次の操作まで Background のままになります。
- `/loop` などの予約された実行は対象外で、次の実行までは Waiting です。

終了したセッションは一覧に出ません。記録は 24 時間後、次に一覧を表示したときに削除します。

## 保存する情報

`~/.local/state/agent-monitor/`（所有者だけが読めます）に、セッションごとの JSON を保存します。

- 直近のプロンプトの先頭 60 文字
- 入力待ちの間は、待っている内容の先頭 60 文字（[表示する内容](#使い方)）
- background task の種類と、説明の先頭 60 文字（説明がコマンドと同じ場合は種類だけ）
- セッション名と、`tmux-ccmon name` で付けた名前
- 作業ディレクトリ、リポジトリ名、transcript と hook のパス
- tmux の pane とソケット、Claude のプロセス ID

Plan の使用率は `.claude.json` から表示のたびに読み、状態ファイルには保存しません。

プロンプトの全文、実行するコマンド、ツールの出力は状態ファイルに保存しません。`tmux-ccmon ui` は詳細表示のために、transcript から読んだプロンプトとツール入力の先頭 300 文字、応答の末尾 1000 文字までを、終了するまで一時ディレクトリ（所有者だけが読めます）に置きます。`--vm` の場合は Mac の一時ディレクトリです。保存先は環境変数 `AGENT_MONITOR_STATE_DIR` で変えられます。この場合は、Claude Code と `tmux-ccmon` の両方に設定してください。

## 更新

[hook の実行元](#hook-の実行元の確認)によって方法が異なります。

| 実行元 | 更新方法 |
|---|---|
| このリポジトリ | `git pull` などで更新し、Claude Code を起動し直します。作業中の変更も、そのまま次のセッションに反映されます |
| `~/.claude/plugins/cache/` 配下 | `.claude-plugin/plugin.json` の `version` を上げ、`claude plugin update tmux-ccmon@tmux-cc-monitor` を実行して起動し直します |

`tmux-ccmon` コマンドはリンクなので、リポジトリの内容がすぐに反映されます。hook がキャッシュから実行される場合は、hook と `tmux-ccmon` の版がずれることがあります。状態ファイルの形式が変わる更新では、必ず `claude plugin update` も実行してください。

## 削除

```bash
claude plugin uninstall tmux-ccmon@tmux-cc-monitor
claude plugin marketplace remove tmux-cc-monitor
rm ~/.local/bin/tmux-ccmon
rm -r ~/.local/state/agent-monitor
```

使用率の自動更新を使った場合は、`~/.claude/projects/` に `agent-monitor` で終わる空のディレクトリが残ることがあります。

設定を戻しきれない場合は、`~/.claude/settings.json.before-tmux-ccmon` と見比べてください。バックアップを上書きで戻すと、導入後に加えた設定も失われます。

## 制限

- 中断や権限の拒否では hook が発火しないため、transcript の内容と画面の変化から判定しています。Claude Code の更新で判定が外れる可能性があります。
- 権限の承認は画面の文言から判定しています。Claude Code の更新で、承認後も `*Needs Input` が残る可能性があります。
- 画面に時計などが常に表示される設定では、出力前の中断が Working のままになります。次の操作で正しい状態に戻ります。
- 同じ tmux サーバーに複数のクライアントを attach した場合は、最後に操作したクライアントが移動する想定です（未確認）。
- hook の導入前から起動しているセッションは検出しません。
- Plan の使用率のキャッシュは Claude Code の内部仕様です。更新で表示されなくなる可能性があります。通常の会話では更新されないことがあり、`tmux-ccmon ui` は `/usage` の実行で更新します。

## 開発

テストには bats と shellcheck を使います。tmux を使うテストは専用のサーバーを立てるので、普段の tmux には影響しません。

```bash
bats tests
shellcheck bin/tmux-ccmon hooks/tmux-ccmon-hook
```

`main` への push と pull request では、GitHub Actions（`.github/workflows/test.yml`）が同じ 2 つを実行します。

設計の経緯と検証結果は [docs/implementation_plan.md](docs/implementation_plan.md) にあります。
