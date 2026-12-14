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

## 確認

| # | 操作 | 期待する結果 |
|---|---|---|
| 1 | Mac の tmux の pane で `vm` を実行し、`echo $TMUX_CCMON_HOST_PANE` を実行する | `%5` のような値が出る |
| 2 | そのまま `claude` を起動する | monitor に行が増え、TARGET が手順 1 の値になる |
| 3 | monitor でその行を選び、Enter を押す | Claude の pane に移動する |
| 4 | Claude にプロンプトを送り、応答を待つ | Working、Waiting と変わる |
| 5 | 別の window で手順 1〜2 を行い、monitor から移動する | その window の pane に移動する |
| 6 | Claude を起動したまま、その Mac の pane を閉じる | 行が消える（未確認） |
| 7 | `limactl stop localdev` で VM を止める | monitor の下部に `cannot reach VM localdev` と出て、直前の一覧が残る。VM が応答しない場合も、約 5 秒で同じ表示になる |

## この構成の制限

- 応答が出る前に Esc を押した場合は、VM から画面を確認できないため、次の操作まで Working のままになります。
- TARGET は `%5` のような pane ID で表示します。
- `tmux-ccmon jump` は使えません。移動は `tmux-ccmon ui --vm` から行います。
- 1 つの VM と 1 つの Mac 側 tmux サーバーを想定しています。
