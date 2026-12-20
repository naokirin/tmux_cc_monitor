# VM で Claude Code、ホストで tmux を使う場合

Lima の VM で Claude Code を動かす場合の手順と制限です。

[README に戻る](../README.md)

Claude Code は Lima の VM で動かし、tmux は Mac で動かす構成です。状態の収集は VM で行い、一覧の表示と移動は Mac で行います。

```text
Mac (tmux)                                           VM
 pane %5: limactl shell ──TMUX_CCMON_HOST_PANE=%5──▶ claude → hook が %5 を記録
 pane monitor: tmux-ccmon ui --vm ──limactl shell──▶ tmux-ccmon rows
```

## 準備

1. VM で、[導入](../README.md#導入)を済ませます。Mac からは VM の `~/.local/bin/tmux-ccmon` を呼びます。

2. Mac に Bash 5、tmux、fzf があることを確認します。Mac でも Claude Code を動かす場合は、jq と flock も必要です（[Mac の Claude Code も一覧に出す](#mac-の-claude-code-も一覧に出す)）。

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

## Mac の Claude Code も一覧に出す

`ui --vm` の一覧には、Mac で動かす Claude Code のセッションも並びます。ENV 列が `Mac` か `VM` かを示します。

1. Mac に必要なコマンドを入れます。

   ```bash
   brew install bash jq flock
   ```

2. Mac で、リポジトリのルートから plugin を導入します（[導入](../README.md#導入)の手順 1、2、4）。コマンドのリンクは、準備の手順 4 で済んでいます。

Mac のセッションは `vm` を使わず、Mac の tmux の pane で `claude` を起動します。

- Mac のセッションの移動と返信モードは、`ui` だけで使う場合と同じです。
- 下部の Plan の使用率は、VM の値です。
- VM に接続できない間も、Mac のセッションは更新されます。VM のセッションは直前の内容を表示します。
- Mac の `jq` か `flock` がない場合は、VM のセッションだけを表示します。

VM と Mac の `tmux-ccmon` は、同じ版にしてください。版が違うと `cannot reach VM` と表示されることがあります。

## 確認

| # | 操作 | 期待する結果 |
|---|---|---|
| 1 | Mac の tmux の pane で `vm` を実行し、`echo $TMUX_CCMON_HOST_PANE` を実行する | `%5` のような値が出る |
| 2 | そのまま `claude` を起動する | monitor に行が増え、TARGET が手順 1 の値になる |
| 3 | monitor でその行を選び、Enter を押す | Claude の pane に移動する |
| 4 | Claude にプロンプトを送り、応答を待つ | Working、Waiting と変わる |
| 5 | 別の window で手順 1〜2 を行い、monitor から移動する | その window の pane に移動する |
| 6 | Claude を起動したまま、その Mac の pane を閉じる | 行が消える（未確認） |
| 7 | `limactl stop localdev` で VM を止める | monitor の下部に `cannot reach VM localdev` と出て、VM の行は直前の内容が残る。VM が応答しない場合も、約 5 秒で同じ表示になる |
| 8 | Mac の pane で `claude` を起動する | ENV が `Mac` の行が増え、30 秒以上たっても消えない（未確認） |
| 9 | monitor でその行を選び、Enter を押す | Mac の Claude の pane に移動する（未確認） |
| 10 | その Claude を `/exit` で終了する | 行が消える（未確認） |

手順 8 のあとに Mac で次を実行し、2 つの値がどちらも `null` でないことを確かめます（未確認）。

```bash
jq '.claude_pid, .claude_start' ~/.local/state/agent-monitor/sessions/*.json
```

## この構成の制限

- 応答が出る前に Esc を押した場合は、VM から画面を確認できないため、次の操作まで Working のままになります。
- VM のセッションの TARGET は `%5` のような pane ID で表示します。
- `tmux-ccmon jump` は使えません。移動は `tmux-ccmon ui --vm` から行います。
- 1 つの VM と 1 つの Mac 側 tmux サーバーを想定しています。
