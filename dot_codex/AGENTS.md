- **ユーザーとの会話は日本語を使用して**

# GitHub PR への画像添付
- PR本文に画像を載せるときは `gh pr edit <n> --body-file body.md --attach './x.png#alt'` を使う（`gh pr comment` も同様）。本文中の `![alt](./x.png)` が user-attachments のURLに書き換えられる。
- 画像アップロードAPIが無いと思ってブラウザ操作で回避しようとしないこと（private リポジトリだとブラウザ側のアカウントでは404になる）。
- 本文の相対パス参照と合わせるため、画像と同じディレクトリで実行する。

# 秘密情報の検査（gitleaks）
- コミットが gitleaks で止まったら、`SKIP_GITLEAKS=1` や `--no-verify`、`gitleaks:allow`、許可設定の追加で勝手に回避しない。検出された箇所を報告し、誤検知かどうかはユーザーに判断してもらう
