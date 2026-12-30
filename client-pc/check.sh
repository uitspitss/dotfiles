#!/bin/bash
# 公開するファイルに秘密情報や非公開設定が混ざっていないか調べる。
# 案件名や客先名は、一覧自体が非公開設定なのでここには書けない。環境変数 NON_PUBLIC_PATTERNS か
# ~/.config/dotfiles/non-public-patterns に、拡張正規表現を1行に1つずつ書く (# で始まる行はコメント。大文字と小文字は区別しない)。
# REQUIRE_PATTERNS=1 のときは、1つもなければ失敗する。
set -euo pipefail

dir=${1:?usage: check.sh <directory>}
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$dir"
failed=0

gitleaks dir --redact --no-banner --log-level warn --config "$root/dot_config/gitleaks/gitleaks.toml" . || failed=1

report() { # $1: 説明, $2: 該当箇所
  [ -z "$2" ] && return 0
  echo "$1:" >&2
  printf '%s\n' "$2" | sed 's/^/  /' >&2
  failed=1
}

if git rev-parse --show-toplevel >/dev/null 2>&1; then
  list() { git ls-files -z --cached --others --exclude-standard; }
else
  list() { find . -type f -print0; }
fi

# 一致した部分だけを出す。行ごとに除外すると、許可した値と同じ行にある別の値を見逃す
search() { list | xargs -0 grep -noHIE -e "$1" 2>/dev/null || true; }

# chezmoi は属性をファイル名の先頭に付けるので (private_dot_env など)、それも読み飛ばす
report "非公開のはずのファイル" "$(list | tr '\0' '\n' | grep -E '(^|/)((private|readonly|encrypted|executable|empty|exact|create|modify|symlink)_)*((dot_|\.)gitconfig\.|gh-dir-accounts|non-public-patterns|allowed-owners|(dot_|\.)?env($|\.)|.*\.pem($|\.)|id_(rsa|ed25519))' || true)"
report "メールアドレス" "$(search '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}' | grep -vE ':[0-9]+:([A-Za-z0-9._%+-]+@(users\.noreply\.github\.com|example\.invalid)|(git|noreply)@github\.com|noreply@anthropic\.com)$|^(\./)?((tree|client-pc)/)?licenses/' || true)"
report "ユーザー名入りのパス" "$(search '/(Users|home)/[A-Za-z][A-Za-z0-9._-]*' | grep -vE ':[0-9]+:/home/user$' || true)"

patterns_file="$HOME/.config/dotfiles/non-public-patterns"
if [ -z "${NON_PUBLIC_PATTERNS:-}" ] && [ -f "$patterns_file" ]; then
  NON_PUBLIC_PATTERNS=$(cat "$patterns_file")
fi
count=0
while IFS= read -r p; do
  # 末尾の空白や CR が残っていると、何にも一致しないパターンになる
  p=$(printf '%s' "$p" | tr -d '\r' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')
  case "$p" in '' | '#'*) continue ;; esac
  count=$((count + 1))
  # CI のログは公開されるので、パターンそのものは出さない
  code=0
  grep -qE -e "$p" </dev/null 2>/dev/null || code=$?
  if [ "$code" -gt 1 ]; then
    echo "非公開パターンの${count}個目が正規表現として正しくありません" >&2
    failed=1
    continue
  fi
  # バイナリとみなされるファイルは文字コードとして読めないことがあるので、バイト列としても探す
  files=$({ list | xargs -0 grep -liE -e "$p"; list | LC_ALL=C xargs -0 grep -laiE -e "$p"; } 2>/dev/null | sort -u || true)
  if [ -n "$files" ] && [ -n "${CI:-}" ]; then files="(CI では省略。手元で実行して確かめる)"; fi
  report "非公開パターンの${count}個目に一致したファイル" "$files"
  paths=$(list | tr '\0' '\n' | grep -iE -e "$p" || true)
  if [ -n "$paths" ] && [ -n "${CI:-}" ]; then paths="(CI では省略。手元で実行して確かめる)"; fi
  report "非公開パターンの${count}個目に一致したパス" "$paths"
done <<<"${NON_PUBLIC_PATTERNS:-}"
if [ "$count" = 0 ]; then
  echo "案件名などの非公開パターンが未設定なので、照合していません" >&2
  [ "${REQUIRE_PATTERNS:-0}" != 1 ] || failed=1
fi

[ "$failed" = 0 ] && echo "検査: 問題は見つかりませんでした"
exit "$failed"
