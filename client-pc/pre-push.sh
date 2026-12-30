#!/bin/bash
# これから push するすべてのコミットを検査する。途中のコミットで消した内容も公開されるため、最新の状態だけでは足りない。
# 有効にするには (Git 2.54 以降。古い Git では警告なしで無視される):
#   git config hook.non-public.event pre-push
#   git config hook.non-public.command client-pc/pre-push.sh
set -euo pipefail

url=${2:-${1:-origin}}
root=$(git rev-parse --show-toplevel)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# フックに渡される GIT_DIR が残っていると、展開先でも元のリポジトリを見てしまう
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

inspect() { # $1: 調べるディレクトリ, $2: 止めたときに示す名前
  if ! REQUIRE_PATTERNS=1 "$root/client-pc/check.sh" "$1" >"$work/out" 2>&1; then
    cat "$work/out" >&2
    echo "push を止めました: $2" >&2
    exit 1
  fi
}

# 手元の origin/* は、push 先の URL を変えると実際の push 先と食い違う。push 先に直接聞き、分からなければすべて調べる
published=()
while read -r sha _; do
  if git -C "$root" cat-file -e "$sha^{commit}" 2>/dev/null; then published+=("^$sha"); fi
done < <(git -C "$root" ls-remote "$url" 2>/dev/null)

while read -r _ local_sha remote_ref _; do
  case "$local_sha" in *[!0]*) ;; *) continue ;; esac
  # ブランチ名、タグ名、タグのメッセージも公開される
  mkdir -p "$work/ref"
  printf '%s\n' "$remote_ref" >"$work/ref/REF_NAME"
  if [ "$(git -C "$root" cat-file -t "$local_sha")" = tag ]; then
    git -C "$root" cat-file tag "$local_sha" >"$work/ref/TAG"
  fi
  inspect "$work/ref" "$remote_ref"
  rm -rf "$work/ref"

  commits=$(git -C "$root" rev-list "$local_sha" ${published[@]+"${published[@]}"})
  for c in $commits; do
    mkdir -p "$work/$c/tree"
    # git archive は export-ignore を付けたファイルを含めないので使わない。
    # core.symlinks=false にすると、リンク先のパスも中身として調べられる
    GIT_INDEX_FILE="$work/index" git -C "$root" read-tree "$c"
    GIT_INDEX_FILE="$work/index" git -C "$root" -c core.symlinks=false checkout-index -a --prefix="$work/$c/tree/"
    # 客先のアドレスのままコミットしていないか、作者の欄も調べる
    git -C "$root" log -1 --format='%an <%ae>%n%cn <%ce>%n%B' "$c" >"$work/$c/COMMIT"
    inspect "$work/$c" "$(git -C "$root" log -1 --format='%h %s' "$c")"
    rm -rf "${work:?}/$c"
  done
done
