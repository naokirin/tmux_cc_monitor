# 保存する情報

`tmux-ccmon` がファイルに残す内容です。

[README に戻る](../README.md)

`~/.local/state/agent-monitor/`（所有者だけが読めます）に、セッションごとの JSON を保存します。

- 直近のプロンプトの先頭 60 文字
- 入力待ちの間は、待っている内容の先頭 60 文字（[表示する内容](usage.md#入力待ちの表示)）
- background task の種類と、説明の先頭 60 文字（説明がコマンドと同じ場合は種類だけ）
- セッション名と、`tmux-ccmon name` で付けた名前
- 作業ディレクトリ、リポジトリ名、transcript と hook のパス
- tmux の pane とソケット、Claude のプロセス ID

Plan の使用率は `.claude.json` から表示のたびに読み、状態ファイルには保存しません。

プロンプトの全文、実行するコマンド、ツールの出力は状態ファイルに保存しません。`tmux-ccmon ui` は詳細表示のために、transcript から読んだプロンプトとツール入力の先頭 300 文字、応答の末尾 1000 文字までを、終了するまで一時ディレクトリ（所有者だけが読めます）に置きます。`--vm` の場合は Mac の一時ディレクトリです。保存先は環境変数 `AGENT_MONITOR_STATE_DIR` で変えられます。この場合は、Claude Code と `tmux-ccmon` の両方に設定してください。
