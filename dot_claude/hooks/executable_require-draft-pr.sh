#!/usr/bin/env bash
# ~/job/ 配下（案件リポジトリ）では PR を draft でしか作らせない
input=$(cat)
cwd=$(jq -r '.cwd // ""' <<<"$input")
case "$cwd" in
  "$HOME"/job/*) ;;
  *) exit 0 ;;
esac

tool=$(jq -r '.tool_name // ""' <<<"$input")
msg="案件リポジトリ（~/job/ 配下）では PR は draft で作ること"

if [[ "$tool" == "Bash" ]]; then
  cmd=$(jq -r '.tool_input.command // ""' <<<"$input")
  if grep -Eq '(^|[;&|(])[[:space:]]*gh +pr +create' <<<"$cmd" &&
    ! grep -Eq '(^|[[:space:]])(--draft|-d)([[:space:]=]|$)' <<<"$cmd"; then
    echo "$msg: gh pr create --draft" >&2
    exit 2
  fi
elif [[ "$tool" == *create_pull_request ]]; then
  if [[ "$(jq -r '.tool_input.draft // false' <<<"$input")" != "true" ]]; then
    echo "$msg: draft: true を指定" >&2
    exit 2
  fi
fi
exit 0
