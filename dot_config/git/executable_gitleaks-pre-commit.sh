#!/bin/sh
# 全リポジトリ共通の pre-commit / pre-merge-commit。ステージした変更に秘密情報が入っていないか gitleaks で確かめる。
# ~/.gitconfig の [hook "gitleaks"] から呼ばれる (Git 2.54 以降の設定ベースのフック)。
# core.hooksPath を使わないので、lefthook などリポジトリ側のフックはこのあと普通に動く。
#
# 誤検知で止まったとき:
#   - その行の末尾に `gitleaks:allow` とコメントを書く
#   - リポジトリ直下に .gitleaks.toml を置く (あればそちらを優先し、無ければ ~/.config/gitleaks/gitleaks.toml を使う)。
#     標準ルールは自動では引き継がれないので、次の 2 行を必ず入れる。無いと秘密情報があっても検出されない
#       [extend]
#       useDefault = true
#     共通設定の AWS シークレットキー用ルールも効かなくなるので、必要ならそのファイルにも書く
#   - 一度だけ飛ばす: SKIP_GITLEAKS=1 git commit ... (git merge も同じ)
#
# .gitattributes で -diff を付けたファイルは差分が出ないので検査されない。

[ -n "${SKIP_GITLEAKS:-}" ] && exit 0

# GUI やエディタから動く git は PATH に Homebrew が入っていないことがあるので、フルパスも探す
gitleaks=""
for c in gitleaks /opt/homebrew/bin/gitleaks /usr/local/bin/gitleaks; do
	if command -v "$c" >/dev/null 2>&1; then
		gitleaks="$c"
		break
	fi
done
if [ -z "$gitleaks" ]; then
	echo "gitleaks が見つからないので秘密情報のチェックを飛ばしました (brew install gitleaks)" >&2
	exit 0
fi

set -- git --pre-commit --staged --redact --verbose --no-banner
top=$(git rev-parse --show-toplevel)
global_config="$HOME/.config/gitleaks/gitleaks.toml"
if [ -f "$top/.gitleaks.toml" ]; then
	# 独自ルールだけを使うリポジトリもありうるので、止めずに警告だけ出す
	if ! grep -Eq '^[[:space:]]*useDefault[[:space:]]*=[[:space:]]*true' "$top/.gitleaks.toml"; then
		echo "警告: .gitleaks.toml が gitleaks の標準ルールを継承していないため、秘密情報を見逃すおそれがあります ([extend] に useDefault = true を追加してください)" >&2
	fi
elif [ -f "$global_config" ]; then
	set -- "$@" --config "$global_config"
fi

# gitleaks は内部で呼ぶ git diff に色が付くと差分を読めず、「検出なし」として通してしまう。
# color.ui=always などの設定に勝つよう、git -c と同じ仕組みで最後に上書きする
export GIT_CONFIG_PARAMETERS="${GIT_CONFIG_PARAMETERS:+$GIT_CONFIG_PARAMETERS }'color.ui'='false' 'color.diff'='false'"

# gitleaks は内部の git diff が失敗しても成功扱いにするので、先に同じ差分を取れるか確かめる
if ! git -C "$top" diff -U0 --no-ext-diff --staged . >/dev/null; then
	echo "git diff が失敗し、秘密情報のチェックができないためコミットを止めました" >&2
	exit 1
fi

exec "$gitleaks" "$@" "$top"
