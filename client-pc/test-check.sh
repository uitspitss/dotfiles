#!/bin/bash
# check.sh と pre-push.sh が問題を見つけられるか確かめる
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# 手元のパターンや CI の設定に左右されないようにする
export HOME="$work/home"
unset NON_PUBLIC_PATTERNS REQUIRE_PATTERNS CI
mkdir -p "$HOME"
fail() { echo "NG: $1" >&2; exit 1; }

n=0
check() { # $1: ok か ng, $2: 説明, $3: パス, $4: 中身。パターンは PATTERNS、必須かは REQUIRED で渡す
  n=$((n + 1))
  local dir="$work/case$n" result=ok
  mkdir -p "$(dirname "$dir/$3")"
  printf '%s\n' "$4" >"$dir/$3"
  NON_PUBLIC_PATTERNS="${PATTERNS:-}" REQUIRE_PATTERNS="${REQUIRED:-0}" "$root/client-pc/check.sh" "$dir" >"$work/out" 2>&1 || result=ng
  [ "$result" = "$1" ] || { cat "$work/out" >&2; fail "$2"; }
}

# このファイル自体が検査に掛からないよう、見本は分けて書く
at='@' users='/Users'
token="ghp_$(openssl rand -hex 18)"
check ok "問題のないファイルを止めた" a hello
check ng "トークンを見逃した" a "token = $token"
check ng "メールアドレスを見逃した" a "taro${at}example.co.jp"
check ng "許可したアドレスと同じ行のメールアドレスを見逃した" a "git${at}github.com taro${at}example.co.jp"
check ok "許可したアドレスを止めた" a "git${at}github.com 1+x${at}users.noreply.github.com"
check ng "ユーザー名入りのパスを見逃した" a "$users/taro/x"
check ng "許可したパスと同じ行のユーザー名入りのパスを見逃した" a "/home/user/x $users/taro/x"
check ng "非公開のファイル名を見逃した" .gitconfig.acme x
check ng "属性の付いた非公開のファイル名を見逃した" private_dot_gitconfig.local x
check ng "属性の付いた .env を見逃した" dir/private_readonly_dot_env x
check ng "伏せる名前の一覧を見逃した" non-public-patterns x
check ng ".ai のメールアドレスを見逃した" a "taro${at}example.ai"
check ng ".co.uk のメールアドレスを見逃した" a "taro${at}example.co.uk"
check ng "大文字で始まるユーザー名入りのパスを見逃した" a "$users/Taro/x"
PATTERNS=acme check ng "バイナリの案件名を見逃した" a $'\xff\xfe\x01 acme'
PATTERNS=acme check ng "中身の案件名を見逃した" a "see ACME-corp"
PATTERNS=acme check ng "ディレクトリ名の案件名を見逃した" acme-corp/a hello
PATTERNS=$'# comment\r\nacme \r\nfoo\r' check ng "改行コードが CRLF のとき見逃した" a "acme corp"
PATTERNS='acme(' check ng "壊れたパターンを見過ごした" a hello
PATTERNS=acme check ok "無関係なファイルを止めた" a hello
REQUIRED=1 check ng "パターンが未設定でも通した" a hello
REQUIRED=1 PATTERNS='# comment' check ng "コメントだけのパターンでも通した" a hello
REQUIRED=1 PATTERNS=acme check ok "パターンがあるのに止めた" a hello
CI=true PATTERNS=acme check ng "CI で案件名を見逃した" acme-corp/a "see acme"
if grep -qi acme "$work/out"; then fail "CI のログに案件名が出た"; fi
echo "ok: check.sh"

repo="$work/repo"
git init -q --bare "$work/remote.git"
git init -q -b main "$repo"
cd "$repo"
git config user.name t
git config user.email t@example.invalid
git remote add origin "$work/remote.git"
mkdir -p client-pc dot_config/gitleaks
cp "$root/client-pc/check.sh" "$root/client-pc/pre-push.sh" client-pc/
cp "$root/dot_config/gitleaks/gitleaks.toml" dot_config/gitleaks/
git config hook.non-public.event pre-push
git config hook.non-public.command client-pc/pre-push.sh
git add .
git commit -qm first
if git push -q origin main 2>/dev/null; then fail "パターンが未設定でも push できた"; fi
mkdir -p "$HOME/.config/dotfiles"
echo acme >"$HOME/.config/dotfiles/non-public-patterns"
git push -q origin main 2>"$work/out" || { cat "$work/out" >&2; fail "問題がないのに push できない"; }
echo acme >leak
git add leak
git commit -qm "add"
git rm -q leak
git commit -qm "remove"
if git push -q origin main 2>/dev/null; then fail "途中のコミットの案件名を見逃した"; fi
git reset -q --hard origin/main
git commit -q --allow-empty -m "for acme"
if git push -q origin main 2>/dev/null; then fail "commit メッセージの案件名を見逃した"; fi
git reset -q --hard origin/main
echo 'hidden export-ignore' >.gitattributes
echo acme >hidden
git add .
git commit -qm "add"
if git push -q origin main 2>/dev/null; then fail "export-ignore を付けたファイルの案件名を見逃した"; fi
git reset -q --hard origin/main
ln -s ../acme/x link
git add link
git commit -qm "add"
if git push -q origin main 2>/dev/null; then fail "シンボリックリンク先の案件名を見逃した"; fi
git reset -q --hard origin/main
if git push -q origin main:refs/heads/acme-fix 2>/dev/null; then fail "ブランチ名の案件名を見逃した"; fi
git tag -a v1 -m "for acme"
if git push -q origin v1 2>/dev/null; then fail "タグのメッセージの案件名を見逃した"; fi
git tag -a v2 -m "release"
git push -q origin v2 2>"$work/out" || { cat "$work/out" >&2; fail "問題のないタグを push できない"; }
git -c user.email="taro${at}example.co.jp" commit -q --allow-empty -m "add"
if git push -q origin main 2>/dev/null; then fail "作者のメールアドレスを見逃した"; fi
git reset -q --hard origin/main

# 検査を通さずに非公開の origin へ push した履歴を、URL を変えて公開先へ push する
echo acme >leak
git add leak
git commit -qm "add"
git rm -q leak
git commit -qm "remove"
git push -q --no-verify origin main
git init -q --bare "$work/public.git"
git remote set-url origin "$work/public.git"
if git push -q origin main 2>/dev/null; then fail "push 先を変えたとき、過去の履歴を検査しない"; fi
echo "ok: pre-push.sh"
