#!/bin/bash
# 配布物を案件PCのホームに配置する。既存のファイルは差分を見せ、確認を取り、退避してから置き換える。
#   ./install.sh            差分を表示し、確認してから配置する
#   ./install.sh --dry-run  差分を表示するだけ
set -euo pipefail

src=$(cd "$(dirname "$0")" && pwd)/home
state="$HOME/.local/state/client-pc"
manifest="$state/manifest"
backup="$state/backup/$(date +%Y%m%d-%H%M%S)-$$"

dry_run=0
case "${1:-}" in
  '') ;;
  --dry-run) dry_run=1 ;;
  *) echo "usage: ./install.sh [--dry-run]" >&2; exit 2 ;;
esac

exists() { [ -e "$1" ] || [ -L "$1" ]; }

list=$(cd "$src" && find . -type f | sort)
[ -n "$list" ] || { echo "配布物が壊れています: $src" >&2; exit 1; }

files=() added=() changed=() removed=()
while IFS= read -r f; do
  f=${f#./}
  files+=("$f")
  if ! exists "$HOME/$f"; then
    added+=("$f")
  elif [ -L "$HOME/$f" ] || ! cmp -s "$src/$f" "$HOME/$f" || { [ -x "$src/$f" ] && [ ! -x "$HOME/$f" ]; }; then
    [ ! -d "$HOME/$f" ] || [ -L "$HOME/$f" ] || { echo "ディレクトリがあるため配置できません: ~/$f" >&2; exit 1; }
    changed+=("$f")
  fi
done <<<"$list"

if [ -f "$manifest" ]; then
  while IFS= read -r f; do
    [ -f "$src/$f" ] || ! exists "$HOME/$f" || removed+=("$f")
  done <"$manifest"
fi

# macOS 標準の bash 3.2 では、set -u のもとで空の配列を展開するとエラーになるため ${a[@]+...} と書く
for f in ${added[@]+"${added[@]}"}; do echo "追加: ~/$f"; done
for f in ${changed[@]+"${changed[@]}"}; do
  echo
  echo "変更: ~/$f"
  [ ! -L "$HOME/$f" ] || echo "  (シンボリックリンク -> $(readlink "$HOME/$f")。リンクを退避し、通常のファイルに置き換えます)"
  diff -u "$HOME/$f" "$src/$f" || true
  [ ! -x "$src/$f" ] || [ -x "$HOME/$f" ] || echo "  (実行権限を付けます)"
done
for f in ${removed[@]+"${removed[@]}"}; do echo "削除 (配布物から外れたもの): ~/$f"; done

save_manifest() { # 途中で失敗しても前の記録が壊れないよう、書き終えてから置き換える
  mkdir -p "$state"
  printf '%s\n' "${files[@]}" >"$manifest.new"
  mv "$manifest.new" "$manifest"
}

if [ $((${#added[@]} + ${#changed[@]} + ${#removed[@]})) = 0 ]; then
  echo "変更はありません"
  [ "$dry_run" = 1 ] || save_manifest
elif [ "$dry_run" = 0 ]; then
  echo
  printf '追加 %d、変更 %d、削除 %d。反映しますか? [y/N] ' "${#added[@]}" "${#changed[@]}" "${#removed[@]}"
  read -r answer || answer=
  case "$answer" in y | Y) ;; *) echo "中止しました"; exit 1 ;; esac

  umask 077
  placed=() moved=()
  # 途中で失敗しても ~/.gitconfig などが消えたままにならないよう、元に戻す
  rollback() {
    trap - EXIT INT TERM
    set +e
    echo "失敗したため元に戻します" >&2
    for f in ${placed[@]+"${placed[@]}"}; do rm -f "$HOME/$f"; done
    local left=0
    for f in ${moved[@]+"${moved[@]}"}; do
      # 退避する直前に中断したものは、まだ元の場所にある
      ! exists "$backup/$f" || mv "$backup/$f" "$HOME/$f" || left=1
    done
    [ "$left" = 0 ] || echo "戻せなかったファイルが残っています: $backup" >&2
    exit 1
  }
  trap rollback EXIT INT TERM
  for f in ${changed[@]+"${changed[@]}"} ${removed[@]+"${removed[@]}"}; do
    mkdir -p "$backup/$(dirname "$f")"
    moved+=("$f")
    mv "$HOME/$f" "$backup/$f"
  done
  for f in ${added[@]+"${added[@]}"} ${changed[@]+"${changed[@]}"}; do
    mkdir -p "$HOME/$(dirname "$f")"
    if exists "$HOME/$f"; then
      echo "確認している間に作られたファイルがあります: ~/$f" >&2
      exit 1
    fi
    placed+=("$f")
    cp -p "$src/$f" "$HOME/$f"
  done
  save_manifest
  trap - EXIT INT TERM
  echo "反映しました"
  [ ! -d "$backup" ] || echo "元のファイル: $backup"
fi

command -v jq >/dev/null 2>&1 ||
  echo "jq がありません。入れるまで、Claude Code からの GitHub の操作は止まります" >&2
[ -s "$HOME/.config/client-pc/allowed-owners" ] ||
  echo "案件の GitHub owner が未設定です。~/.config/client-pc/allowed-owners に1行に1つずつ書くまで、Claude Code からの issue / PR の作成はすべて止まります" >&2
if ! git config --global --includes user.name >/dev/null 2>&1 || ! git config --global --includes user.email >/dev/null 2>&1; then
  echo "名前とメールが未設定です。~/.gitconfig.local に書いてください:" >&2
  printf '  [user]\n  \tname = ...\n  \temail = ...\n' >&2
fi
