# tmux_cc_monitor

tmux で並行して動かしている Claude Code セッションを一覧表示し、選んだセッションの pane に移動するツールです。

```text
  tmux_cc_monitor v0.1.1   *Needs Input 1   Waiting 1   Working 1
──────────────────────────────────────────────────────────────────────────────
  REPOSITORY       BRANCH     TASK          STATUS        STARTED      UPDATED  TARGET    SUMMARY
  another-project  main       code-review   Waiting       11:00        11:05    work:2.1  この差分をレビューして
> game-project     ui-layout  UI layout     Working       12/10 10:20  11:42    work:0.0  レイアウトを調整して
  game-project     main       Unknown       *Needs Input  10:35        11:40    work:1.0  permission for WebFetch: https://partner.steamgames.com/doc

  （下側に、選択中のセッションの詳細を表示します）
  j/k: select  enter: jump  p: reply  r: refresh  q: quit
```

Claude Code の hook がセッションの状態をファイルに記録し、`tmux-ccmon` がそれを読みます。常駐プロセスや DB はありません。

## 必要なもの

- Linux か macOS
- Bash 5、tmux、jq、flock、git、column（macOS では `brew install bash tmux jq flock fzf`）
- fzf（`tmux-ccmon ui` で使います。0.75 で確認しています。`every()` と `--id-nth` がない版では動きません）

確認した環境は Linux の Claude Code 2.1.337、tmux 3.6、jq 1.8.2 です。macOS では導入後の動作を確認していません。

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

導入したあとは、Claude Code を起動し直してください。[導入後の確認](docs/setup.md#導入後の確認)の手順で、動作を確かめられます。

## 使い方

tmux の中で一覧を開きます。

```bash
tmux-ccmon ui
```

| キー | 操作 |
|---|---|
| ↑ / k、↓ / j | 選択 |
| Enter | 選んだセッションの pane に移動 |
| p | pane の画面を見て、回答や一行の入力（[返信モード](docs/usage.md#返信モード)） |
| q、Esc | 終了 |

常に表示せず、キー一つで呼び出すこともできます。`~/.tmux.conf` に次の行を書くと、`prefix` + `C-g` で開きます（[popup で呼び出す](docs/usage.md#popup-で呼び出す)）。

```tmux
bind C-g display-popup -EE -w 90% -h 90% '~/.local/bin/tmux-ccmon ui --popup'
```

## ドキュメント

| ドキュメント | 内容 |
|---|---|
| [使い方の詳細](docs/usage.md) | コマンド、画面の見方、STATUS、返信モード、popup、制限 |
| [試用、導入後の確認、更新、削除](docs/setup.md) | 導入せずに試す方法、うまくいかないときの確認 |
| [VM で使う](docs/vm.md) | Claude Code を VM で、tmux をホストで動かす構成。ホストの Claude Code との併用 |
| [保存する情報](docs/data.md) | ファイルに残る内容と、残らない内容 |
| [開発](docs/development.md) | テスト、CI、設計の記録 |
