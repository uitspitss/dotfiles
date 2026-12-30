#!/usr/bin/env bash
# worktrunk が無いPCでは代わりの手段がないので止めない。GUI から起動すると PATH に Homebrew が無いことがあるため、フルパスも見る
command -v wt >/dev/null 2>&1 || [[ -x /opt/homebrew/bin/wt ]] || exit 0
cmd=$(jq -r '.tool_input.command // ""')
# 行頭か ; & | ( の直後にある git だけを見る（コミットメッセージ等の文字列での誤検知を避ける）
if grep -Eq '(^|[;&|(])[[:space:]]*git( +-[Cc] +[^ ]+| +--?[^ ]+)* +(checkout +-[bB]|switch +(-[cC]|--create|--force-create)|worktree +add)' <<<"$cmd"; then
  echo "ブランチ作成は worktrunk を使うこと: /wt-switch-create <branch>、無ければ wt switch --create <branch>（統合は wt merge）" >&2
  exit 2
fi
exit 0
