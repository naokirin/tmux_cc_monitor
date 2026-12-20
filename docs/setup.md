# 試用、導入後の確認、更新、削除

導入の前後に使う手順です。導入そのものは [README](../README.md#導入) にあります。

[README に戻る](../README.md)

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
| 状態ファイルが作られない | `ls ~/.local/state/agent-monitor/sessions/`。`jq` と `flock` が Claude Code の `PATH` にあるか。どちらかがないと、hook はエラーを出さずに終わります |
| Enter で移動しない | monitor の下部に理由が出ます。monitor と対象が同じ tmux サーバーにあるか |
| TARGET が `-` | Claude Code を tmux の外で起動しています |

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
