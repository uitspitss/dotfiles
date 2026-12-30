#!/bin/bash
# 案件PC用セットから配布物 dist/client-pc.tar.gz を作る
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
stage="$work/client-pc"
home="$stage/home"
mkdir -p "$home" "$work/dest"

targets=()
while IFS= read -r t || [ -n "$t" ]; do
  case "$t" in '' | '#'*) continue ;; esac
  targets+=("$work/dest/$t")
done <"$root/client-pc/targets.txt"

# 手元の chezmoi 設定やホームの状態で中身が変わらないよう、空の設定と空のホームを使う
: >"$work/chezmoi.toml"
chezmoi archive --config "$work/chezmoi.toml" --persistent-state "$work/state.boltdb" --cache "$work/cache" \
  --source "$root" --destination "$work/dest" --exclude=scripts --recursive=false --parent-dirs \
  --format=tar "${targets[@]}" | tar -xf - -C "$home"

for t in "${targets[@]}"; do
  f="$home/${t#"$work/dest/"}"
  [ -f "$f" ] || { echo "ファイルではないか、見つかりません: ${t#"$work/dest/"}" >&2; exit 1; }
done

# 数が合っていても、順序や入れ子が崩れていると個人用の設定が残る
awk '/^# >>> personal$/ { if (open) exit bad = 1; open = 1; n++ }
  /^# <<< personal$/ { if (!open) exit bad = 1; open = 0 }
  END { exit bad || open || !n }' "$home/.gitconfig" || { echo ".gitconfig の personal 区間の印が対応していません" >&2; exit 1; }
sed '/^# >>> personal$/,/^# <<< personal$/d' "$home/.gitconfig" >"$work/gitconfig"
cat "$work/gitconfig" >"$home/.gitconfig"

cp -R "$root/client-pc/overlay/." "$home/"
chmod 600 "$home/.claude/settings.json"
cp "$root/client-pc/install.sh" "$stage/install.sh"
chmod 755 "$stage/install.sh"
cp -R "$root/licenses" "$stage/licenses"
git -C "$root" rev-parse HEAD >"$stage/VERSION"

"$root/client-pc/check.sh" "$stage"
[ -z "$(git config -f "$home/.gitconfig" --get-regexp '^(user\.(name|email)|credential\.|url\.)' || true)" ] ||
  { echo ".gitconfig に個人用の設定が残っています" >&2; exit 1; }

mkdir -p "$root/dist"
# macOS の tar が付ける ._* ファイルを防ぐ
COPYFILE_DISABLE=1 tar -czf "$root/dist/client-pc.tar.gz" -C "$work" client-pc
(cd "$root/dist" && shasum -a 256 client-pc.tar.gz >client-pc.tar.gz.sha256)
echo "dist/client-pc.tar.gz を作りました"
