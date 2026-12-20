# 実装計画

要件は tmux Agent Monitor の初期設計書に基づく。構成は Bash + jq + tmux + fzf。

## 構成

```text
bin/tmux-ccmon          # list / ui / jump / name
hooks/tmux-ccmon-hook   # stdin の JSON を状態ファイルに反映
tests/             # bats テスト（fixture JSON を入力にする）
```

状態は `~/.local/state/agent-monitor/sessions/<session-id>.json` に保存する。テストでは環境変数で保存先を差し替える。

## 状態遷移

状態ファイルには、本体の状態と、権限待ちの一覧を別々に持つ。
権限待ちは `agent_id`（本体は空文字）とツール名の組で管理し、待っている内容の短い説明を添える。
権限待ちが 1 件でもあれば Needs Input、なければ本体の状態を表示する。

| イベント | 本体の状態 | 権限待ち |
|---|---|---|
| `SessionStart` | Idle（`source=compact` では変えない） | 全消去（`compact` を除く） |
| `UserPromptSubmit` | Working | 本体分を消す |
| `PreToolUse`（本体） | Working | `AskUserQuestion` / `ExitPlanMode` なら追加 |
| `PermissionRequest` | 変えない | 追加 |
| `PostToolUse`、`PostToolUseFailure` | 本体分なら Working | 同じエージェント・ツール名を消す |
| `Notification`（`elicitation_dialog`） | 変えない | 本体分として追加 |
| `Notification`（`idle_prompt`） | background task が残っていれば Background、なければ Waiting | 本体分を消す |
| `Stop` | `background_tasks` が空でなければ Background、空なら Waiting | 本体分を消す |
| `StopFailure` | Waiting | 本体分を消す |
| `SubagentStop` | 変えない | そのエージェント分を消す |
| `SessionEnd` | Ended | 全消去 |

`Notification(permission_prompt)` は無視する。直前に必ず `PermissionRequest` が来ており、`agent_id` も付かない。

## 中断と拒否の検出

応答の中断と権限の拒否では、どの Hook も発火しない。
一覧の更新時に、次の順で補正する。

1. `transcript_path` の末尾の user / assistant エントリが `[Request interrupted by user` で始まり、`last_event_at` より新しければ、本体を Waiting にして本体分の権限待ちを消す。
2. 応答が出る前の中断はマーカーも残らない。本体が Working で最後のイベントから 5 秒以上たち、pane の画面に `esc to interrupt` がなく、1.2 秒の間をおいても画面が変化しなければ Idle にする。
   入力欄に文字があると `esc to interrupt` は消えるため、文言だけでは判定しない。作業中の画面は経過秒の表示が変化し続ける。入力欄の直上の行は、待機中も通知が切り替わるので比較から除く。
   フォーカスのない pane でも、作業中の画面は `focus-events` の設定にかかわらず変化し続ける。
   未検証: 同じ tmux サーバーに複数のクライアントを attach した場合の移動（最後に操作したクライアントが動く想定）。

どちらも公開仕様ではないので、読めない場合は状態を変えない。

権限の承認でも Hook は発火しない（次は完了後の `PostToolUse`）。Needs Input のセッションは、画面の末尾 3 行に `esc to interrupt` があれば Working と表示する。確認ダイアログの末尾は `esc to cancel`。状態ファイルは変えず、読み違いが次の更新で直るようにする。VM 構成では画面がホストにしかないため、ホストが作業中と読んだ pane を `TMUX_CCMON_WORKING_PANES` で VM に伝える。
transcript の時刻は小数秒付きで、jq の `fromdateiso8601` に渡す前に小数部を落とす。`last_event_at` は小数付きの epoch 秒で保存する。

## Task Name と Summary

- Task Name: `tmux-ccmon name` で付けた名前、次に `session_title`（`--name` / `/rename`）、どちらもなければ Unknown。
- Summary: 直近プロンプトの先頭 60 文字程度だけを保存する。システムが自動で送る通知は除く。Needs Input の間の一覧では、待っている内容を代わりに表示する。

## Hook の制約

- stdout に何も出さない（一部の Hook では Claude のコンテキストに混入する）。
- 失敗しても常に `exit 0`、timeout は短くする。
- 順序の入れ替わりを避けるため同期実行にする。
- 書き込みは `flock` と一時ファイル + `mv` で行う。

## 終了検知と削除

- この生存確認で Ended にしたセッションは、本体のイベントが届けば復帰する。
- pane か Claude のプロセスがなくなったセッションは Ended にする。PID の再利用に備え、`/proc/<pid>/stat` の起動時刻も保存する。PID を記録できなかったセッションは、pane の配下に `claude` プロセスがなければ Ended にする（起動から 30 秒は猶予）。
- Ended は一覧から隠し、24 時間後にファイルを削除する。
- `events.jsonl` は MVP では作らない。

## 実装順

| Phase | 内容 | 完了条件 |
|---|---|---|
| 0. 検証 | 入力を記録するだけの hook をこのリポジトリに限定して入れる | `TMUX_PANE`、イベントの実際の順序、Claude のプロセスの特定方法を確認できる |
| 1. 収集 | `tmux-ccmon-hook` と状態遷移 | fixture と並行書き込みのテストが通る |
| 2. 一覧 | `tmux-ccmon list`、生存確認、削除 | 複数セッションが正しく表示される |
| 3. 移動 | `tmux-ccmon jump` | 別の session・window・pane へ移動できる |
| 4. TUI | fzf で ↑↓/j/k、Enter、r、q と自動更新 | 状態変化が数秒で反映され、選択位置が保たれる |
| 5. 導入 | 全プロジェクトへの hook 登録と README | 初期設計書の受け入れ条件を満たす |

- TUI の自動更新は fzf の `every(2)` を使う。一覧の生成はバックグラウンドで行い、`--track` が操作を止めないように、再読み込みは生成済みのファイルを読むだけにする。
- 導入は Claude Code plugin 形式を第一候補にする。難しければ `~/.claude/settings.json` をバックアップして `jq` で追記する。どちらも実行前に確認する。
- tmux のテストは専用サーバー（`tmux -L`）で行う。
- 既存セッションの検出は MVP に含めない。

## VM で Claude Code、ホストで tmux の構成

- ホストの pane ID は `limactl shell <vm> env TMUX_CCMON_HOST_PANE="$TMUX_PANE" ...` で渡す。`limactl shell` は `~/.ssh/config` を読まないため、`SendEnv` は使えない。
- hook は `host_pane` に記録する。`tmux_pane` に入れると、VM 側の生存確認が pane なしと判定して Ended にする。
- `tmux-ccmon ui --vm` は `limactl shell` で `tmux-ccmon raw` を取得し、ホストの tmux で移動する。VM からホストへの接続経路は作らない。
- ホストのセッションも同じ一覧に並べる。列幅がそろうように、VM は整形前の行を送り、ホストがまとめて並べ替えて整形する。
- ホストの行は host pane の欄を `local` にして区別する。VM の行の `local` は消し、VM の行がホストの pane を操作できないようにする。
- VM の出力はホストの端末に表示されるので、制御文字を取り除く。

## Phase 0 の検証結果（Claude Code 2.1.337、tmux 3.6）

- Hook で `TMUX_PANE` と `session_id` を取得できる。
- Claude のプロセスは、Hook の親（`sh`）をたどって最初の `claude` で特定できる。
- 権限確認は `PreToolUse` → `PermissionRequest` → 約 6 秒後に `Notification(permission_prompt)` の順。承認すると `PostToolUse` が来る。
- 通常の応答では、`Stop` の後に `agent_type` が空の `SubagentStop` が来る。状態には反映しない。
- `/clear` は `SessionEnd(clear)` の後に、新しい `session_id` の `SessionStart(clear)` が来る。
- `session_title` は `--name` / `/rename` を使ったときだけ付く。
- pane のタイトルは作業中も変化しないため、状態の判定には使えない。
- サブエージェントの `PreToolUse` / `PermissionRequest` / `PostToolUse` には `agent_id` が付く。
- サブエージェントはバックグラウンドで動くことがあり、権限待ちのまま本体の `Stop` が来る。他のサブエージェントのツール実行も権限待ちの間に続く。
- 本体の並列ツール呼び出しは、権限確認中は後続が実行されない。
- 約 0.3 秒で承認した場合、`Notification(permission_prompt)` は来ない。
- サブエージェントの権限確認を拒否すると、そのエージェントの `SubagentStop` が来て権限待ちが解除される。
- バックグラウンドタスクの通知は、`<task-notification>` で始まる `UserPromptSubmit` として届く。

## macOS

- `/proc` がないので、プロセスは `ps` で調べる（`lib/proc.bash`）。Claude のプロセスは `ucomm` が `claude` になる（macOS で確認）。
- 開始時刻は `lstart` の文字列を保存する。ロケールとタイムゾーンで形式が変わるので、固定して取得する。
- ロックは Linux と同じく `flock` を使う（Homebrew で導入する）。
- `setsid` と `timeout` がないので、使用率の更新は内蔵のタイムアウトで実行する。
