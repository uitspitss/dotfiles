#!/bin/bash
# 案件PC用のフック gh-guard.zsh が、止めるべきものを止め、普段の操作を通すか確かめる
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
guard="$root/client-pc/overlay/.claude/hooks/gh-guard.zsh"
zsh -n "$guard"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/home"
unset GH_REPO
for d in client oss; do
  mkdir -p "$HOME/$d"
  git init -q "$HOME/$d"
done
git -C "$HOME/client" remote add origin git@github.com:client/repo.git
git -C "$HOME/oss" remote add origin https://github.com/other/oss.git

n=0
bash_tool() { jq -n --arg d "$HOME/$1" --arg c "$2" '{cwd: $d, tool_name: "Bash", tool_input: {command: $c}}'; }
expect() { # $1: 期待する終了コード, $2: 説明。標準入力: フックの入力
  local code=0 in
  n=$((n + 1))
  in=$(cat)
  {
    err=$("$guard" <<<"$in" 2>&1 >/dev/null) || code=$?
    [ "$code" = "$1" ] || echo "NG: $1 のはずが $code: $2 $err" >>"$work/ng"
  } &
  [ $((n % 8)) != 0 ] || wait
}
cases() { # $1: 作業ディレクトリ。標準入力: 期待する終了コード|コマンド (\n は改行)
  local want c
  while IFS='|' read -r want c; do
    c=${c//'\n'/$'\n'}
    expect "$want" "[$1] $c" < <(bash_tool "$1" "$c")
  done
}

expect 2 "owner が未設定" < <(bash_tool client 'gh issue create -t x')
wait
mkdir -p "$HOME/.config/client-pc"
printf '# 案件\nClient\n' >"$HOME/.config/client-pc/allowed-owners"

cases client <<'CASES'
0|ls; echo "gh issue create -R other/oss"
0|gh issue create -t x -b "see https://github.com/other/oss/issues/1"
0|gh issue comment 1 -b 'gh pr create; -R other/oss'
0|gh issue list -R other/oss
0|gh pr view "$N" --json title | jq .title
0|gh pr checkout $N
0|gh run watch
0|gh auth status && gh search issues foo
0|git push && gh pr create --draft --title "x" --body-file /tmp/body.md
2|git push && gh pr create --draft --title "x" --body "$(cat <<'EOF'\nit's "quoted" -R text (a) `b`\nEOF\n)"
0|gh pr create \\n  --draft --title "a; b" --body "$BODY" 2>&1 | tail -1
0|gh pr create -d -t x -F body.md
0|gh pr create -fd
0|gh pr create --draft=true
2|gh pr comment 12 --body-file - <<'EOF'\ntext $(x)\nEOF
0|git commit -m "$(cat <<'EOF'\nit's done\nEOF\n)" && gh pr view
0|gh issue view "$(cat n)" && gh api "repos/$(cat r)/issues"
0|git commit -m "$(cat <<'EOF'\ngh の設定を直す\nEOF\n)"
2|gh secret set X -R other/oss -b "$(cat s)"
2|gh run rerun "$(cat id)" -R other/oss
2|gh workflow run "$(cat w)"
2|$(which gh) issue create -R other/oss
2|G=gh; $G issue create -R other/oss
2|G=gh; $G -R other/oss issue create
2|gh 2>&1 issue create -R other/oss -b "$(cat s)"
2|gh &>/tmp/o issue create -R other/oss -b "$(cat s)"
2|gh `echo issue` create -R other/oss
2|gh api "repos/other/oss/issues?a=1&b=2" -f body="$(cat s)"
2|gh api repos/other/oss/issues --jq '.a | .b' -f body="$(cat s)"
2|gh api repos/other/oss/issues --jq '.a; .b' -f body="$(cat s)"
2|gh pr view "$(gh issue create -R other/oss)"
0|gh api "repos/$(cat r)/issues?a=1&b=2" --jq '.[] | .title'
0|echo "$(gh pr view 1 --json title)" && gh status
2|find . -exec gh -R other/oss issue close 1 ;
2|find . -exec gh issue close 1 -R other/oss ; -exec echo gh ;
2|gh issue create -R other/oss -t --help
2|gh pr create -t --help
0|gh pr create --help
2|gh pr review -a https://github.com/other/oss/pull/1
2|gh pr review --comment https://github.com/other/oss/pull/1 -b x
2|gh pr merge -m https://github.com/other/oss/pull/1
2|gh pr merge -r https://github.com/other/oss/pull/1
0|gh pr review 1 --comment -b "$BODY"
0|gh pr review 1 -r -b x
0|gh issue close 1 -r "not planned" -c "$MSG"
0|gh release create v1 -t x -n "$NOTES"
2|gh agent-task create -R other/oss x
2|GH_REPO=other/oss gh api 'repos/{owner}/{repo}/issues' -f title=x
0|GH_REPO=client/repo gh api 'repos/{owner}/{repo}/issues' -f title=x
2|export GH_REPO; gh issue create -t x
2|GH_REPO=other/oss; gh issue create -t x
2|bash -ce "gh issue create -R other/oss"
2|bash -c -e "gh issue create -R other/oss"
2|fish --command "gh issue create -R other/oss"
2|fish --command="gh issue create -R other/oss"
2|command cd ../oss && gh issue create -t x
2|env -C ../oss gh issue create -t x
2|>/tmp/o gh issue create -R other/oss
2|2>&1 gh issue create -R other/oss
0|>/tmp/o gh issue create -t x
2|find . -name x -exec gh issue close 1 ;
0|which gh; brew install gh jq; grep -rn gh src
0|gh issue comment 1 -b 'use `x` and $(y)'
0|GH_REPO=client/repo gh pr create --draft
0|if true; then gh issue close 3; fi
0|for i in 1 2; do gh issue view $i; done
0|gh pr ready --undo 1
2|gh pr ready 1
2|gh pr create
2|gh pr new
2|gh pr create --draft=false
2|gh pr create --draft --draft=false
2|gh pr create -t x -b "not --draft yet"
2|gh pr create -t --draft
2|gh pr create -b -d
2|GH_REPO=client/repo gh pr create
2|gh pr create $FLAGS --draft
2|gh pr create --draft "${args[@]}"
2|gh -R other/oss pr create --draft
2|gh --repo=other/oss pr create --draft
2|gh pr new --draft -R other/oss
2|gh pr create -dR other/oss
2|gh pr -R other/oss comment 1 -b x
2|gh issue create -Rother/oss
2|gh issue create -R "$R"
2|GH_REPO=other/oss gh issue create -t x
2|export GH_REPO=other/oss; gh issue create -t x
2|cd ../oss && gh issue create -t x
0|cd ../oss && gh issue create -t x -R client/repo
2|echo "$(gh issue create -R other/oss)"
2|echo `gh issue create -R other/oss`
2|bash -c "gh issue create -R other/oss"
2|bash -lc 'cd x; gh issue create -R other/oss'
2|sh <<'EOF'\ngh issue create -R other/oss\nEOF
2|eval "gh issue create -R other/oss"
2|(gh issue create -R other/oss)
2|{ gh issue create -R other/oss; }
2|true && env A=1 gh issue create -R other/oss
2|timeout 10 gh issue create -R other/oss
2|/opt/homebrew/bin/gh issue create -R other/oss
2|\gh issue create -R other/oss
2|"g"h issue create -R other/oss
2|echo 1 | xargs gh issue close
0|echo 1 | xargs gh issue view
2|gh pr comment https://github.com/other/oss/pull/1 -b x
2|gh pr comment -b x https://github.com/other/oss/pull/1
2|gh issue transfer 1 other/oss
2|gh $SUB create
2|gh unknown create
2|gh issue create -t "unterminated
2|gh repo fork other/oss
2|gh repo fork --clone other/oss
2|gh repo fork --org client other/oss
2|gh repo fork $TARGET
2|gh repo fork "$(cat target)"
0|gh repo fork client/repo --clone
0|gh repo clone other/oss
0|gh api repos/other/oss/issues
0|gh api -X GET search/issues -f q=x | jq .
0|gh api "repos/$O/$R/issues" --jq '.[].title'
0|gh api repos/client/repo/issues -f title=x | jq .number
0|gh api 'repos/{owner}/{repo}/issues' -f title='a; b' -f body="c | d"
0|gh api repos/client/repo/pulls -f title=x -f head=a -f base=main -F draft=true
2|gh api repos/client/repo/pulls -f title=x -f head=a -f base=main
2|gh api repos/other/oss/issues -f title=x
2|gh api repos/other/oss/issues -if title=x
2|gh api repos/other/oss/issues -ftitle=x
2|gh api -XPOST repos/other/oss/issues
2|gh api -X DELETE repos/other/oss/issues/1
2|gh api -X "$M" repos/client/repo/issues
2|gh api "repos/$O/oss/issues" -f title=x
2|gh api repos/client/../other/oss/issues -f title=x
2|gh api repositories/1/issues -f body=repos/client/repo
2|gh api -f body=repos/client/repo/issues repos/other/oss/issues
2|gh api https://api.github.com/repos/other/oss/issues -f title=x
2|gh api -X GET repos/client/repo; gh api repos/other/oss/issues -f title=x
2|gh api graphql -f query='{ viewer { login } }' && gh api repos/other/oss/issues -f title=x
0|gh api graphql -F n=1 -F owner="$O" -f query='query($n: Int) { viewer { login } }'
2|gh api graphql -f query="mutation { addComment }"
2|gh api graphql -f query="$Q"
2|gh api graphql -F query=@q.graphql
2|gh api graphql --input q.json
CASES

cases oss <<'CASES'
0|gh pr view 1
0|gh issue create -t "a b" -R "client/repo"
2|gh issue create -R client/repo -b "$(cat <<'EOF'\ntext\nEOF\n)"
0|gh pr comment https://github.com/client/repo/pull/1 -b x
2|gh issue create -t x
2|gh pr create --draft
2|gh issue create -t x -b "client は -R client/repo"
2|gh issue create -t x -b -R client/repo
2|gh issue view 1 -R client/repo; gh issue create -t x
2|gh issue create -t x; echo -R client/repo
2|gh issue create -t x # -R client/repo
0|gh issue create -t \" -R client/repo
2|gh issue create -t https://github.com/client/repo/issues/1
2|gh repo fork
CASES

mcp() { jq -n --arg t "$1" --argjson i "$2" '{cwd: "/", tool_name: $t, tool_input: $i}'; }
expect 0 "MCP: 読み取り" < <(mcp mcp__github__issue_read '{"owner": "other"}')
expect 2 "MCP: 案件以外" < <(mcp mcp__github__add_issue_comment '{"owner": "other"}')
expect 2 "MCP: owner なし" < <(mcp mcp__github__add_issue_comment '{}')
expect 0 "MCP: 案件" < <(mcp mcp__github__add_issue_comment '{"owner": "client"}')
expect 2 "MCP: draft でない PR" < <(mcp mcp__github__create_pull_request '{"owner": "client"}')
expect 0 "MCP: draft の PR" < <(mcp mcp__github__create_pull_request '{"owner": "client", "draft": true}')
expect 2 "読めない入力の gh" <<<'{"command": "gh issue create"'
expect 0 "読めない入力の gh 以外" <<<'{"command": "ls"'

wait
[ ! -e "$work/ng" ] || { cat "$work/ng" >&2; exit 1; }
echo "ok: gh-guard.zsh ($n 件)"
