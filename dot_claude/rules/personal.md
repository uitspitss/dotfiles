# ブランチ運用
- 新しいブランチで作業するときは `git checkout -b` / `git switch -c` / `git worktree add` を使わず、`/wt-switch-create <branch>` で worktrunk のワークツリーを作ってそこで作業する
- 作業を破棄するときは `wt remove` を使う

# graphify
- **graphify** (`~/.claude/skills/graphify/SKILL.md`) - any input to knowledge graph. Trigger: `/graphify`
When the user types `/graphify`, use the installed graphify skill or instructions before doing anything else.

# 案件リポジトリ（`~/job/` 配下）
- `~/job/` 配下のリポジトリ（ワークツリー含む）では PR を draft で作る（`gh pr create --draft`）。それ以外のリポジトリは通常どおり
- 作業中に依存ライブラリなど外部 OSS の不具合・改善点を見つけても、その OSS への issue / PR の起票を提案しない（業務時間・業務アカウントでの外部活動になるため）。原因と回避策の報告だけにする
