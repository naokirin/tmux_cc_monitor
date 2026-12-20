# 使い方の詳細

`tmux-ccmon` のコマンド、画面の見方、操作をまとめています。

[README に戻る](../README.md)

## 画面の例

```text
  tmux_cc_monitor v0.1.1   *Needs Input 1   Waiting 1   Working 1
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

## コマンド

| コマンド | 内容 |
|---|---|
| `tmux-ccmon ui` | 対話的な一覧。2 秒ごとに更新します |
| `tmux-ccmon ui --popup` | 同じ一覧で、pane に移動すると終了します（[popup で呼び出す](#popup-で呼び出す)） |
| `tmux-ccmon ui --vm 名前` | Lima の VM とホストのセッションをまとめて一覧表示し、ホストの tmux の pane に移動します（[VM で使う](vm.md)） |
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

## 一覧の見方

一覧はリポジトリ名の順に並び、同じリポジトリ内は開始日時の古い順です。

BRANCH はセッションの作業ディレクトリで現在チェックアウトしているブランチです。30 文字を超える場合は末尾を省略します。git の管理外や detached HEAD の場合は `-` です。

SUMMARY は直近のプロンプトの先頭です。

TASK は `tmux-ccmon name` で付けた名前、`claude --name` か `/rename` の名前、`Unknown` の順で表示します。

STARTED は開始日時、UPDATED はメインの agent の最後のイベント日時です。当日は時刻だけを表示します。

## STATUS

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

Cursor も Claude Code のプラグインの hook を実行しますが、Cursor のセッションは記録しません。

終了したセッションは一覧に出ません。記録は 24 時間後、次に一覧を表示したときに削除します。

### 入力待ちの表示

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

## 下側の詳細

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

## 上部と Plan の使用率

`tmux-ccmon ui` の上部にはツール名、`.claude-plugin/plugin.json` のバージョン、状態ごとのセッション数（0 件の状態は省略）を、下部には Plan の使用率（5 時間枠と 1 週間枠）とリセット日時を表示します。

- `tmux-ccmon ui` の表示中にキャッシュが 5 分以上古くなると、`claude -p /usage` を裏で実行して更新します（[使用率の自動更新](#使用率の自動更新)）。
- 値は Claude Code が `~/.claude.json`（`CLAUDE_CONFIG_DIR` を設定している場合はその中の `.claude.json`）にキャッシュしたものです。`as of` はキャッシュの取得日時で、現在の使用率とは差があることがあります。
- 取得後にリセット日時を過ぎた枠は `--` と表示します。
- キャッシュがない場合は、行ごと表示しません。
- 幅が狭い場合はバーを省きます。
- `--vm` の場合は VM の値を表示します。

## 返信モード

一覧で `p` を押すと、選んだセッションの pane の画面（末尾）に切り替わります。権限確認や質問への回答と、一行の入力が、pane へ移動せずにできます。画面は 1 秒ごとに読み直します。

| キー | 動作 |
|---|---|
| 1〜9、Enter、Space | pane に送る（選択の確定） |
| Esc、矢印、Tab | pane に送る |
| i | 一行の文章を入力して、pane の入力欄に貼り付ける |
| q | 一覧に戻る（送りません） |

`i` で文章を入力して Enter を押すと、pane の入力欄に貼り付けるだけで、送信はしません。画面で入力先を確かめて、もう一度 Enter を押すと送信します。空のまま Enter を押すと中止します。貼り付けなので、数字を含んでいても選択肢は選ばれません。

確認や質問の画面で送った場合は、次のようになります（Claude Code 2.1.346〜2.1.347 で確認）。

- 質問: 文章が自由入力の欄に入り、Enter で回答になります。
- 権限確認: 文章はメッセージとして送られます。承認も拒否もされず、確認の画面は残ります。

誤送信を防ぐため、次の場合はキーや文章を送りません。最初の 2 つは文章の貼り付けには当てはまりません。

- 1〜9、Enter、Space を押した時点で、表示していた画面から pane の内容が変わっている（作業中で画面が書き換わり続ける場合も含みます。中断の Esc は送れます）
- 確定のキーがまとめて届いた（貼り付けなど）。確定のキーを送った直後の 0.3 秒間の入力も捨てます
- pane が copy mode になっている
- セッションの Claude が終了している（`--vm` の場合は確認できないため、表示された画面で確かめてください）

返信モードに入ったときの pane が、戻るまで送り先です。

## popup で呼び出す

tmux の popup（3.2 以降の `display-popup`）は、今の画面の上に重ねて表示する一時的な小窓です。`~/.tmux.conf` に次の行を書くと、`prefix` + `C-g` で一覧を開けます。

```tmux
bind C-g display-popup -EE -w 90% -h 90% '~/.local/bin/tmux-ccmon ui --popup'
```

pane を選んで Enter を押すと、移動して popup を閉じます。移動せずに閉じる場合は `q` です。起動に失敗した場合は、エラーを読めるように popup が残ります（`Esc` で閉じます）。`--vm` と併用する場合は `tmux-ccmon ui --popup --vm 名前` の順で指定します。

## 使用率の自動更新

通常の会話ではキャッシュが更新されないことがあるため、`tmux-ccmon` から更新します。

- モデルは呼び出しません。
- hook と MCP サーバーを無効にし、会話を保存せずに実行するので、一覧には表示されません。
- 間隔は環境変数 `TMUX_CCMON_USAGE_INTERVAL`（秒、既定は 300）で変えられます。`0` で無効になります。`--vm` の場合は VM 側の値が使われます。
- キャッシュがない場合（API キーで使っている場合など）は実行しません。
- `claude` は `PATH`、次に `~/.local/bin/claude` から探します。`--vm` で更新されない場合は、VM の `~/.local/bin/claude` にリンクしてください。

## 制限

- 中断や権限の拒否では hook が発火しないため、transcript の内容と画面の変化から判定しています。Claude Code の更新で判定が外れる可能性があります。
- 権限の承認は画面の文言から判定しています。Claude Code の更新で、承認後も `*Needs Input` が残る可能性があります。
- 画面に時計などが常に表示される設定では、出力前の中断が Working のままになります。次の操作で正しい状態に戻ります。
- 同じ tmux サーバーに複数のクライアントを attach した場合は、最後に操作したクライアントが移動する想定です（未確認）。
- hook の導入前から起動しているセッションは検出しません。
- Plan の使用率のキャッシュは Claude Code の内部仕様です。更新で表示されなくなる可能性があります。通常の会話では更新されないことがあり、`tmux-ccmon ui` は `/usage` の実行で更新します。
