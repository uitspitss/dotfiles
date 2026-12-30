#!/usr/bin/env bash
# ~/job/ 配下（案件リポジトリ）では、案件リポジトリ以外（外部 OSS など）への issue / PR / コメント / fork を作らせない
# 「案件リポジトリ」= 作業中リポジトリの origin と同じ owner のリポジトリ
input=$(cat)
cwd=$(jq -r '.cwd // ""' <<<"$input")
case "$cwd" in
  "$HOME"/job/*) ;;
  *) exit 0 ;;
esac

# OWNER/REPO や URL の末尾 2 要素から owner を取り出す
owner_of() { sed -E 's#^#/#; s#\.git$##; s#/+$##; s#.*[:/]([^/:]+)/[^/]+$#\1#' <<<"$1" | tr '[:upper:]' '[:lower:]'; }

allowed=$(owner_of "$(git -C "$cwd" remote get-url origin 2>/dev/null)")
msg="案件リポジトリ（~/job/ 配下）の作業中に外部リポジトリへ issue / PR を作らないこと。原因と回避策の報告だけにする"

check() { # $1: 対象 owner
  local target
  target=$(tr '[:upper:]' '[:lower:]' <<<"$1")
  [[ -z "$target" ]] && return 0
  if [[ -z "$allowed" ]]; then
    echo "$msg（origin が判定できないため $1 への書き込みを止めた。案件リポジトリ内で実行すること）" >&2
    exit 2
  fi
  if [[ "$target" != "$allowed" ]]; then
    echo "$msg（対象: $1、案件 owner: $allowed）" >&2
    exit 2
  fi
}

tool=$(jq -r '.tool_name // ""' <<<"$input")

if [[ "$tool" == "Bash" ]]; then
  cmd=$(jq -r '.tool_input.command // ""' <<<"$input")
  # 行頭・; & | ( の後の gh（環境変数代入や env/command/exec などの前置きも許容）
  seg='(^|[;&|(]|\b(then|do|else))[[:space:]]*(([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*|env|command|exec|time|sudo)[[:space:]]+)*gh[[:space:]]+'
  # gh の書き込み系サブコマンド
  if grep -Eq "$seg(issue|pr)[[:space:]]+(create|comment|edit|close|reopen|review|merge|lock|delete|transfer)|${seg}(repo[[:space:]]+fork|release[[:space:]]+create|label[[:space:]]+create)" <<<"$cmd"; then
    # -R / --repo / GH_REPO= の候補はすべて検査する（どれが効くかを推測しない）
    repos=$(grep -Eo '((-R|--repo)(=|[[:space:]]+)|-R|GH_REPO=)[^[:space:]]+' <<<"$cmd" | sed -E 's/^((-R|--repo)(=|[[:space:]]+)|-R|GH_REPO=)//; s/^["'"'"']//; s/["'"'"']$//')
    if [[ -n "$repos" ]]; then
      while read -r r; do check "$(owner_of "$r")"; done <<<"$repos"
    elif grep -Eq "${seg}repo[[:space:]]+fork" <<<"$cmd"; then
      fork_targets=$(grep -Eo 'gh[[:space:]]+repo[[:space:]]+fork[^;&|]*' <<<"$cmd" | tr -s '[:space:]' '\n' | tr -d "\"'" | grep -E '^[^-].*/')
      while read -r r; do [[ -n "$r" ]] && check "$(owner_of "$r")"; done <<<"$fork_targets"
    fi
    # issue/pr 番号の代わりに操作対象として URL を渡された場合（サブコマンド直後。値を取らないフラグは挟んでよい）
    # --body などの本文中の URL は参照リンクなので見ない
    while read -r u; do
      [[ -n "$u" ]] && check "$(sed -E 's#.*https://github\.com/([^/]+)/.*#\1#' <<<"$u")"
    done < <(grep -Eo 'gh[[:space:]]+(issue|pr)[[:space:]]+[a-z]+([[:space:]]+-[^[:space:]"'"'"']*)*[[:space:]]+["'"'"']?https://github\.com/[^/[:space:]]+/[^/[:space:]]+/(issues|pull)/[0-9]+' <<<"$cmd")
  fi
  # gh api で issues / pulls / forks に書き込む
  if grep -Eq "${seg}api" <<<"$cmd" &&
    grep -Eq '(-X|--method)[[:space:]=]*(POST|PATCH|PUT)|(^|[[:space:]])(-f|-F|--field|--raw-field|--input)([[:space:]=]|$)' <<<"$cmd"; then
    path_owner=$(grep -Eo 'repos/[^/[:space:]]+/[^/[:space:]]+/(issues|pulls|forks)' <<<"$cmd" | head -1 | cut -d/ -f2)
    [[ -n "$path_owner" ]] && check "$path_owner"
  fi
elif [[ "$tool" == mcp__*github* ]]; then
  # 読み取り系以外で owner を持つツールはすべて対象（deny by default）
  short=${tool##*__}
  case "$short" in
    get_* | list_* | search_* | *_read) ;;
    *) check "$(jq -r '.tool_input.owner // ""' <<<"$input")" ;;
  esac
fi
exit 0
