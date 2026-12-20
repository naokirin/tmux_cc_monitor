# 開発

テストと CI、設計の記録です。

[README に戻る](../README.md)

テストには bats と shellcheck を使います。tmux を使うテストは専用のサーバーを立てるので、普段の tmux には影響しません。

```bash
bats tests
shellcheck bin/tmux-ccmon hooks/tmux-ccmon-hook lib/proc.bash
```

`main` への push と pull request では、GitHub Actions（`.github/workflows/test.yml`）が同じ 2 つを実行します。

設計の経緯と検証結果は [implementation_plan.md](implementation_plan.md) にあります。
