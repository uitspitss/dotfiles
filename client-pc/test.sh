#!/bin/bash
# dist/client-pc.tar.gz を仮のホームに配置して、案件PCでの動作を確かめる
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
tar -xzf "$root/dist/client-pc.tar.gz" -C "$work"
install="$work/client-pc/install.sh"
base_path=/usr/bin:/bin:/usr/sbin:/sbin

fail() { echo "NG: $1" >&2; exit 1; }
ok() { echo "ok: $1"; }
# 手元の設定や環境変数が混ざらないよう、環境を空にして実行する
run() { env -i HOME="$HOME_DIR" PATH="${TEST_PATH:-$base_path}" TERM=dumb LANG=en_US.UTF-8 "$@"; }

HOME_DIR="$work/home"
mkdir -p "$HOME_DIR/.config" "$HOME_DIR/elsewhere"
printf '[user]\n\tname = client\n' >"$HOME_DIR/.gitconfig"
echo original >"$HOME_DIR/elsewhere/ignore"
mkdir -p "$HOME_DIR/.config/git"
ln -s "$HOME_DIR/elsewhere/ignore" "$HOME_DIR/.config/git/ignore"

run "$install" --dry-run >/dev/null 2>&1
[ ! -e "$HOME_DIR/.claude" ] || fail "--dry-run でファイルが作られた"
if echo n | run "$install" >/dev/null 2>&1; then fail "拒否しても成功扱いになった"; fi
[ ! -e "$HOME_DIR/.claude" ] || fail "拒否したのに配置された"
ok "確認するまで何も変えない"

echo y | run "$install" >"$work/out" 2>&1 || { cat "$work/out"; fail "配置に失敗"; }
(cd "$work/client-pc/home" && find . -type f) | while IFS= read -r f; do
  cmp -s "$work/client-pc/home/$f" "$HOME_DIR/$f" || fail "配置されていない: $f"
done
backup=$(echo "$HOME_DIR"/.local/state/client-pc/backup/*)
grep -q 'name = client' "$backup/.gitconfig" || fail "既存の .gitconfig が退避されていない"
[ "$(cat "$HOME_DIR/elsewhere/ignore")" = original ] || fail "シンボリックリンクの先を書き換えた"
[ -x "$HOME_DIR/.claude/hooks/gh-guard.zsh" ] || fail "フックに実行権限がない"
ok "配置と退避"

printf '[user]\n\tname = client\n' >"$HOME_DIR/.gitconfig"
rm "$HOME_DIR/.config/rex/init.lua"
chmod 555 "$HOME_DIR/.config/rex"
if echo y | run "$install" >"$work/out" 2>&1; then fail "配置できないのに成功扱いになった"; fi
chmod 755 "$HOME_DIR/.config/rex"
grep -q 'name = client' "$HOME_DIR/.gitconfig" || fail "失敗したのに元に戻らない"
grep -q '元に戻します' "$work/out" || fail "元に戻したことを知らせていない"
echo y | run "$install" >/dev/null 2>&1 || fail "失敗のあとに配置し直せない"
chmod -x "$HOME_DIR/.claude/hooks/gh-guard.zsh"
echo y | run "$install" >/dev/null 2>&1
[ -x "$HOME_DIR/.claude/hooks/gh-guard.zsh" ] || fail "失われた実行権限を直さない"
rm "$HOME_DIR/.config/rex/init.lua"
if { sleep 1; echo mine >"$HOME_DIR/.config/rex/init.lua"; echo y; } | run "$install" >/dev/null 2>&1; then fail "確認中に作られたファイルを上書きした"; fi
[ "$(cat "$HOME_DIR/.config/rex/init.lua")" = mine ] || fail "確認中に作られたファイルが失われた"
echo y | run "$install" >/dev/null 2>&1
ok "失敗したら元に戻す"

[[ "$(run "$install" </dev/null 2>/dev/null)" == *変更はありません* ]] || fail "2回目で変更が出た"
echo .config/obsolete >>"$HOME_DIR/.local/state/client-pc/manifest"
echo old >"$HOME_DIR/.config/obsolete"
echo y | run "$install" >/dev/null 2>&1
[ ! -e "$HOME_DIR/.config/obsolete" ] || fail "配布物から外れたファイルが残った"
rm "$HOME_DIR/.local/state/client-pc/manifest"
run "$install" </dev/null >/dev/null 2>&1
[ -s "$HOME_DIR/.local/state/client-pc/manifest" ] || fail "変更がないとき、配置済みファイルの記録を作らない"
mv "$work/client-pc/home" "$work/client-pc/home.bak"
mkdir "$work/client-pc/home"
if echo y | run "$install" >/dev/null 2>&1; then fail "壊れた配布物で成功扱いになった"; fi
[ -e "$HOME_DIR/.gitconfig" ] || fail "壊れた配布物で既存の設定を消した"
rmdir "$work/client-pc/home"
mv "$work/client-pc/home.bak" "$work/client-pc/home"
ok "更新"

repo="$HOME_DIR/src/repo"
run git init -q "$repo"
run git -C "$repo" remote add origin git@github.com:client/repo.git
[ "$(run git -C "$repo" remote get-url origin)" = git@github.com:client/repo.git ] || fail "SSH の URL が書き換えられた"
if run git -C "$repo" commit -q --allow-empty -m x >/dev/null 2>&1; then fail "名前が未設定でもコミットできた"; fi
printf '[user]\n\tname = t\n\temail = t@example.invalid\n' >"$HOME_DIR/.gitconfig.local"
run git -C "$repo" commit -q --allow-empty -m x 2>/dev/null || fail "名前を設定してもコミットできない"
ok "git"

# 判定の中身は test-guard.sh で確かめる。ここでは settings.json から呼ばれて効くことだけを見る
guard() { # $1: コマンド
  local cmd code=0
  cmd=$(jq -r '.hooks.PreToolUse[].hooks[].command | select(contains("gh-guard"))' "$HOME_DIR/.claude/settings.json")
  [ -n "$cmd" ] || fail "settings.json に gh-guard がない"
  jq -n --arg cwd "$repo" --arg c "$1" '{cwd: $cwd, tool_name: "Bash", tool_input: {command: $c}}' >"$work/in"
  TEST_PATH="${GUARD_PATH:+$GUARD_PATH:}$(dirname "$(command -v jq)"):$base_path" run sh -c "$cmd" <"$work/in" >/dev/null 2>&1 || code=$?
  echo "$code"
}
[ "$(guard 'gh issue create -R client/repo')" = 2 ] || fail "owner が未設定なのに投稿を通した"
mkdir -p "$HOME_DIR/.config/client-pc"
echo client >"$HOME_DIR/.config/client-pc/allowed-owners"
[ "$(guard 'gh pr create --draft')" = 0 ] || fail "案件リポジトリでの PR 作成を止めた"
[ "$(guard 'gh pr create')" = 2 ] || fail "draft でない PR を止めない"
[ "$(guard 'gh issue create -R other/oss')" = 2 ] || fail "外部 OSS への投稿を止めない"
mkdir "$work/broken"
printf '#!/bin/sh\nexit 1\n' >"$work/broken/jq"
chmod +x "$work/broken/jq"
[ "$(GUARD_PATH="$work/broken" guard 'gh issue create -R client/repo')" = 2 ] || fail "jq が使えないと投稿を通す"
[ "$(GUARD_PATH="$work/broken" guard ls)" = 0 ] || fail "jq が使えないと GitHub と関係のないコマンドも止める"
mv "$HOME_DIR/.claude/hooks/gh-guard.zsh" "$work/moved"
[ "$(guard ls)" = 2 ] || fail "フックが実行できないと素通りする"
mv "$work/moved" "$HOME_DIR/.claude/hooks/gh-guard.zsh"
ok "Claude Code のフック"

fish=$(command -v fish)
run "$fish" -ic 'fish_prompt >/dev/null; or exit 1; fish_right_prompt >/dev/null; exit 0' >/dev/null 2>"$work/fish" </dev/null || { cat "$work/fish"; fail "fish の起動に失敗"; }
[ ! -s "$work/fish" ] || { cat "$work/fish"; fail "fish の起動でエラーが出た"; }
features=$(TERM=xterm run env TERM=xterm "$fish" -ic 'functions -q z; and echo z; abbr -q gst; and echo abbr; bind | string match -q "*_pisces_*"; and echo pisces' </dev/null 2>/dev/null | tr '\n' ' ')
run "$fish" -c 'source ~/.config/fish/completions/gh.fish' 2>"$work/fish" || true
[ ! -s "$work/fish" ] || { cat "$work/fish"; fail "gh の補完でエラーが出た"; }
[ "$features" = "z abbr pisces " ] || fail "fish の機能が足りない: $features"
ok "fish"
