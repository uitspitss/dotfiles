# 公開リポジトリ
- このリポジトリは公開する。push の前に、push するコミットすべての差分をユーザーに見せて、了承を得てから push する
- 非公開設定と秘密情報を入れない（用語は `GLOSSARY.md`）。gitleaks は案件名・客先名・org 名を検出できないので、差分を読んで確かめる
- 案件名・客先名・org 名のパターンは `~/.config/dotfiles/non-public-patterns`（公開しない）に書く。push 前に `client-pc/pre-push.sh` が照合する。止まったら `--no-verify` などで回避せず、ユーザーに報告する
- clone したら、push 前の検査を有効にする: `git config hook.non-public.event pre-push && git config hook.non-public.command client-pc/pre-push.sh`（Git 2.54 以降。古い Git では警告なしで無視される）
- commit メッセージと PR にも、案件名・客先名・org 名を書かない

# 案件PCへの配布物
- 案件PCに届けるファイルは `client-pc/targets.txt` で選ぶ。設定を足しても、ユーザーに頼まれない限りここには加えない
- `dot_gitconfig` の `# >>> personal` から `# <<< personal` までは配布物から取り除かれる。個人用の設定はこの中に書く
- 関係するファイルを変えたら `client-pc/build.sh && client-pc/test.sh && client-pc/test-check.sh && client-pc/test-guard.sh` を実行する
