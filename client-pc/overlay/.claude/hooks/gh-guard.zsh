#!/bin/zsh -f
# 案件PCで、Claude Code が PR を draft 以外で作ることと、案件以外のリポジトリへ投稿することを止める。
# 投稿してよい owner は ~/.config/client-pc/allowed-owners に1行に1つずつ書く (# はコメント)。ファイルがなければすべて止める。
#
# コマンドを正規表現で探すと、引用符やコマンドのつなぎ方しだいで対象を取り違える。そのため zsh の字句解析 ${(Z+C+)...} で
# 単語に分けてから gh の引数を読み、対象を読み取れない書き込みは止める。
# スクリプトファイルや他の言語から実行される gh は見えない。確実に防ぐには gh の権限を絞る。
emulate -R zsh
setopt extended_glob typeset_silent

owners_file=$HOME/.config/client-pc/allowed-owners
draft_only='PR は draft で作ること: gh pr create --draft'

deny() { print -ru2 -- "案件PCの制限により止めた: $1"; exit 2 }

# ---- 投稿先の判定 ----

check_owner() {
  [[ -n $1 ]] || deny '投稿先の owner を判定できない'
  local line
  while IFS= read -r line || [[ -n $line ]]; do
    line=${${line%%\#*}//[[:space:]]/}
    [[ -n $line && ${(L)line} == ${(L)1} ]] && return
  done 2>/dev/null <$owners_file
  deny "案件以外のリポジトリへの投稿はしない。原因と回避策の報告だけにする（対象: $1。案件の owner なら、ユーザーが $owners_file に追加する）"
}

check_repo() { # OWNER/REPO、HOST/OWNER/REPO、URL のどれか
  [[ ${${1%%/#}%.git} =~ '(^|[:/])([A-Za-z0-9_-]+)/[A-Za-z0-9._-]+$' ]] ||
    deny "投稿先を読み取れない。変数を使わず OWNER/REPO と書くこと: $1"
  check_owner $match[2]
}

check_cwd() { # 投稿先を省略すると、gh は実行時のディレクトリの remote から決める
  (( ! moves )) || deny 'cd と組み合わせると投稿先を判定できない。-R OWNER/REPO を付けること'
  local r remotes=(${(f)"$(git -C $cwd remote 2>/dev/null)"})
  (( $#remotes )) || deny 'remote がなく投稿先を判定できない。-R OWNER/REPO を付けること'
  for r in $remotes; do check_repo "$(git -C $cwd remote get-url $r)"; done
}

# ---- 単語の読み取り ----

# 引用符の外と二重引用符の中を分けて調べ、次の変数に入れる
#   nested: コマンド置換がある、または引用符が閉じていない  expands: 変数を含む  splits: 展開されて複数の単語になりうる
inspect() {
  local rest=$1 part
  nested=0 expands=0 splits=0
  while [[ -n $rest ]]; do
    if [[ $rest =~ "^'[^']*'" || $rest =~ '^\\.' || $rest == '\'* ]]; then
      part=${MATCH:-$rest}
    elif [[ $rest =~ '^"([^"\\]|\\.)*"' ]]; then
      part=$MATCH
      local inner=${part//\\?/}
      [[ $inner == *('$('|'`')* ]] && nested=1
      [[ $inner == *'$'[A-Za-z0-9_{@*]* ]] && expands=1
      # "$@" と "${a[@]}" は引用符の中でも複数の単語になる
      [[ $inner == *('$@'|'${'[^}]#@)* ]] && splits=1
    elif [[ $rest == [\'\"]* ]]; then
      nested=1
      return
    else
      [[ $rest =~ "^[^'\"\\\\]+" ]]
      part=$MATCH
      [[ $part == *('$('|'`'|'<('|'>('|'=('*)* ]] && nested=1
      [[ $part == *'$'* ]] && expands=1 splits=1
      [[ $part == *\** || $part == *\{[^}]#(,|..)* ]] && splits=1
    fi
    rest=${rest[$#part+1,-1]}
    MATCH=
  done
}

# 引数を1つずつ取り出し、flag と value に入れる。位置引数なら flag は空。-dR x や -ftitle=x も分ける。
# args を消費する。$1: 値を取る長いフラグ (空白区切り), $2: 値を取る短いフラグの文字
next_arg() {
  flag= value= has_value=0
  if [[ -z $cluster ]]; then
    (( $#args )) || return 1
    local w=$args[1]
    shift args
    if (( only_positional )); then value=$w; return 0; fi
    case $w in
      --) only_positional=1; next_arg "$@"; return ;;
      --*=*) flag=${w%%=*} value=${w#*=} has_value=1; return 0 ;;
      --*)
        flag=$w
        if [[ " $1 " == *" $w "* ]]; then value=$args[1] has_value=1; (( $#args )) && shift args; fi
        return 0
        ;;
      -?*) cluster=${w#-} ;;
      *) value=$w; return 0 ;;
    esac
  fi
  flag=-$cluster[1] cluster=${cluster[2,-1]}
  if [[ $2 == *$flag[2]* || $cluster == '='* ]]; then
    has_value=1
    if [[ -n $cluster ]]; then
      value=${cluster#=} cluster=
    else
      value=$args[1]
      (( $#args )) && shift args
    fi
  fi
  return 0
}

# ---- gh の引数を読む ----

# リポジトリへの投稿ではないもの
ignored_groups=(auth config alias extension ext extensions completion version help search status browse codespace cs copilot
  attestation at preview ssh-key gpg-key org ruleset rs cache gist project licenses co)
repo_groups=(issue pr release label repo workflow run secret variable discussion agent-task)
reads=(view list ls status diff checks checkout co watch download verify verify-asset)
repo_ignored=(view list ls clone create new set-default gitignore license read-dir read-file)
# 本文や題名など、値が投稿先にならないフラグ。短いフラグはサブコマンドによって値を取るかどうかが違うので分ける。
# 載せ忘れると値を投稿先とみなして止めることがあるだけだが、余分に載せると投稿先を見落とす
typeset -A short_value_flags=(
  'issue create' abFlmpTt 'issue new' abFlmpTt 'issue edit' bFmt 'issue comment' bF 'issue close' cr 'issue reopen' c 'issue lock' r
  'pr create' aBbFHlmprTt 'pr new' aBbFHlmprTt 'pr edit' BbFmt 'pr comment' bF 'pr review' bF 'pr merge' AbFt 'pr close' c 'pr reopen' c 'pr lock' r
  'release create' Fnt 'release new' Fnt 'release edit' Fnt 'label create' cd 'label edit' cdn 'workflow run' fFr
  'secret set' abefo 'variable set' befo)
value_flags=(--add-assignee --add-label --add-project --add-reviewer --assignee
  --attach --author-email --base --body --body-file --color --comment --description --head --field --label
  --match-head-commit --milestone --name --notes --notes-file --notes-start-tag --org --parent --project --reason
  --recover --ref --remove-assignee --remove-label --remove-project --remove-reviewer --reviewer --subject --tag
  --target --template --title --type --fork-name --remote-name --duplicate-of)

check_draft() { # 引数: gh pr create の引数
  local args=("$@") cluster= flag value has_value only_positional=0 draft=0
  while next_arg '--assignee --attach --base --body --body-file --head --label --milestone --project --recover --repo
    --reviewer --template --title' aBbFHlmprRTt; do
    [[ $flag == (--draft|-d) ]] || continue
    draft=0
    [[ $has_value == 0 || ${(L)value} == (1|t|true) ]] && draft=1
  done
  (( draft )) || deny $draft_only
}

check_api() { # 引数: gh api の引数。any_expands と any_splits は呼び出し元が決める
  local args=("$@") cluster= flag value has_value only_positional=0 f
  local method= endpoint= has_input=0 fields=()
  while next_arg '--method --field --raw-field --input --header --jq --template --preview --cache --hostname' XfFHqtp; do
    case $flag in
      '') [[ -n $endpoint ]] || endpoint=$value ;;
      -X | --method) method=$value ;;
      -f | -F | --field | --raw-field) fields+=("$value") ;;
      --input) has_input=1 ;;
    esac
  done
  if [[ -n $method ]]; then
    [[ ${(U)method} == (GET|HEAD) ]] && return
  else
    (( $#fields || has_input )) || return
  fi
  if (( any_splits )) || [[ $endpoint$method == *'$'* ]]; then
    deny 'gh api の書き込みは、対象や引用符の外に変数を使わずに書くこと'
  fi
  if [[ $endpoint == ((/|)graphql|https://[^/]##/(api/|)graphql) ]]; then
    # 投稿先が ID で渡され owner が分からないので、読み取りだと確かめられるものだけ通す。
    # 単引用符で囲んだクエリの $n は GraphQL の変数なので、シェルの変数を含むかどうかは query_expands で見る
    for f in $fields; do
      [[ $f == *=@* || ${(L)f} == *mutation* ]] && has_input=1
    done
    (( ! has_input && ! query_expands )) || deny 'GraphQL の書き込みは投稿先を判定できない。gh issue / gh pr を使うこと'
    return
  fi
  endpoint=${endpoint#https://api.github.com/}
  if [[ $endpoint == *(..|%)* || ! $endpoint =~ '^/?repos/([^/]+)/[^/?]+([/?].*)?$' ]]; then
    deny "gh api の投稿先を判定できない: $endpoint"
  fi
  local owner=$match[1] rest=$match[2]
  if [[ $owner != ('{owner}'|:owner) ]]; then
    check_owner $owner
  elif [[ -n $env_repo ]]; then
    check_repo $env_repo
  else
    check_cwd
  fi
  [[ $rest == /pulls(/|)(\?*|) ]] && (( ! ${fields[(I)draft=true]} )) && deny $draft_only
  return 0
}

next_subcommand() { # サブコマンドを sub に入れる。その前に置けるのは -R だけとして読み、before に移す
  sub=
  while (( $#words )); do
    local w=$words[1]
    shift words
    case $w in
      -R | --repo) before+=("$w" "$words[1]"); (( $#words )) && shift words ;;
      -R* | --repo=*) before+=("$w") ;;
      --help | -h | --version) return ;;
      -* | *'$'* | *'*'*) deny 'gh のサブコマンドを読み取れない。gh の直後に書くこと' ;;
      *) sub=$w; return ;;
    esac
  done
}

check_gh() { # 引数: gh より後ろの単語。env_repo、appended、any_splits、target_expands は呼び出し元が決める
  local words=("$@") before=() positional=() sub group w prev i explicit=0 takes_value
  next_subcommand
  group=$sub
  if [[ $group == api ]]; then
    (( ! appended )) || deny 'gh api は xargs などで引数を足さずに実行すること'
    check_api "${words[@]}"
    return
  fi
  [[ -z $group ]] || (( ${ignored_groups[(Ie)$group]} )) && return
  (( ${repo_groups[(Ie)$group]} )) || deny "知らない gh のコマンドなので止めた: gh $group"
  next_subcommand
  [[ -z $sub ]] && return
  if [[ $group == repo ]]; then
    (( ${repo_ignored[(Ie)$sub]} )) && return
  else
    (( ${reads[(Ie)$sub]} )) && return
  fi
  # 後ろにある --help は、ほかのフラグの値かもしれない
  [[ $words[1] == --help ]] && return
  (( ! appended )) || deny 'gh の書き込みは xargs などで引数を足さずに実行すること'
  (( ! any_splits )) || deny 'gh の書き込みでは、引用符の外に変数やワイルドカードを書かないこと'

  local values=("${value_flags[@]}") key="$group $sub"
  values+=(-${(s::)^short_value_flags[$key]})
  # gh pr review の --comment は値を取らない
  [[ $key == 'pr review' ]] && values=("${(@)values:#--comment}")
  words=("${before[@]}" "${words[@]}")
  for (( i = 1; i <= $#words; i++ )); do
    w=$words[i] prev=
    (( i > 1 )) && prev=$words[i-1]
    takes_value=${values[(Ie)$prev]}
    # -R らしいものはすべて調べ、値の位置にあるものは、投稿先を指定したとはみなさない
    if [[ $w == (-[A-Za-z]#R|--repo) ]]; then
      check_repo "$words[i+1]"
    elif [[ $w == (-R?*|--repo=*) ]]; then
      check_repo "${${${w#--repo=}#-R}#=}"
    else
      if [[ $w != -* && $prev != (-[A-Za-z]#R|--repo) ]] && (( ! takes_value )); then
        [[ $w != *'$'* ]] || deny 'gh の対象を読み取れない。番号や URL は変数を使わずに書くこと'
        positional+=("$w")
      fi
      continue
    fi
    (( takes_value )) || explicit=1
  done

  [[ $group == pr && $sub == (create|new) ]] && check_draft "${words[@]}"
  if [[ $group == pr && $sub == ready ]] && (( ! ${words[(I)--undo(=true|)]} )); then
    deny 'draft の解除はユーザーが自分で行う'
  fi
  for w in "${positional[@]}"; do
    if [[ $w =~ '^https?://[^/]+/([^/]+)/[^/]+/(issues|pull|discussions|releases|actions)(/|$)' ]]; then
      check_owner $match[1]
      [[ $sub == (create|new) ]] || explicit=1
    elif [[ $w == */* && $group == issue && $sub == transfer ]]; then
      check_repo $w
    fi
  done
  if [[ $group == repo ]] && (( $#positional )); then check_repo $positional[1]; explicit=1; fi
  if [[ -n $env_repo ]]; then check_repo $env_repo; explicit=1; fi
  (( explicit )) || check_cwd
}

# ---- コマンド全体を調べる ----

separators=(';' ';;' ';&' ';|' '&' '&&' '&|' '&!' '|' '||' '|&' '(' ')' '{' '}' $'\n')
shells='(bash|sh|zsh|dash|ksh|fish)'
# 後ろに書かれた別のコマンドを実行するもの
wrappers='(env|command|builtin|exec|nohup|time|sudo|nice|timeout|gtimeout|caffeinate|stdbuf|xargs|parallel|noglob|nocorrect)'

# 単語に分けられない文字列に、読み取りだと言い切れない gh があるか。
# 引用符の対応を追えず、どこまでが gh の引数か分からないので、後ろをすべて引数とみなす
maybe_writes() {
  local rest=${1//[\\\"\']/} group sub words
  while [[ $rest =~ '(^|[^A-Za-z0-9_.-])gh[)}`]*[[:space:]]+(.*)$' ]]; do
    rest=$match[2] words=(${=match[2]})
    # コミットメッセージなどの文章。シェルの記号は ASCII なので、コマンドの続きではない
    [[ $words[1] == [^[:ascii:]]* ]] && continue
    group=${words[1]%%[^A-Za-z0-9-]*} sub=${words[2]%%[^A-Za-z0-9-]*}
    if [[ $group == api ]]; then
      [[ " $rest" == *[[:space:]](-[A-Za-z]#[XfF]|--method|--field|--raw-field|--input)* ]] && return 0
    elif [[ $group == repo ]]; then
      (( ${repo_ignored[(Ie)$sub]} )) || return 0
    elif (( ${repo_groups[(Ie)$group]} )); then
      (( ${reads[(Ie)$sub]} )) || return 0
    elif (( ! ${ignored_groups[(Ie)$group]} )); then
      return 0
    fi
  done
  return 1
}

# gh の引数の先頭に見えるか
starts_gh_args() { [[ $1 == (api|-R*|--repo|--repo=*) ]] || (( ${repo_groups[(Ie)$1]} )) }

check_command() {
  local text=$1 depth=${2:-0} raw nested expands splits
  local tokens=("${(@Z+C+)text}") raws=()
  (( depth < 5 )) || deny 'コマンドの入れ子が深すぎて読み取れない'
  # ヒアドキュメントやコマンド置換より後ろは、字句解析の結果が正しいとは限らない
  for raw in "${tokens[@]}"; do
    inspect "$raw"
    [[ $raw == [0-9]#'<<'* ]] && nested=1
    if (( nested )); then
      if maybe_writes $text; then
        deny 'GitHub への書き込みは、ヒアドキュメントや $(...) を使わずに単独で実行すること。本文はファイルに書いて --body-file で渡す'
      fi
      return
    fi
  done
  for raw in "${tokens[@]}" ';'; do
    if (( ${separators[(Ie)$raw]} )); then
      (( $#raws )) && check_simple $depth "${raws[@]}"
      raws=()
    else
      raws+=("$raw")
    fi
  done
}

check_simple() { # $1: 入れ子の深さ, 残り: 1つのコマンドの単語 (引用符が付いたまま)
  local depth=$1 raw w name i env_repo= appended=0 any_splits=0 query_expands=0 expands splits nested
  shift
  local raws=("$@") words=()
  for raw in "${raws[@]}"; do words+=("${(Q)raw}"); done
  while (( $#words )); do
    w=$words[1] name=${words[1]:t}
    if [[ $raws[1] == ([0-9]#|\&)[\<\>]* ]]; then
      # コマンドの前に書かれたリダイレクト。記号だけの単語なら、次の単語が行き先
      if [[ $raws[1] == ([0-9]#|\&)[\<\>\&\|]## ]] && (( $#words > 1 )); then shift words raws; fi
    elif [[ $w == GH_REPO=* ]]; then
      env_repo=${w#*=}
    elif [[ $w == [A-Za-z_][A-Za-z0-9_]#(+|)=* || $w == (if|then|elif|else|while|until|do|!) ]]; then
      :
    elif [[ $name == ${~wrappers} ]]; then
      [[ $name == (xargs|parallel) ]] && appended=1
      # オプションと、その値らしいもの (秒数など) を飛ばす
      while (( $#words > 1 )) && [[ $words[2] != [A-Za-z_][A-Za-z0-9_]#=* && ${words[2]:t} != (${~shells}|${~wrappers}|gh|eval|cd|pushd|popd|chdir) ]]; do
        [[ $name == env && $words[2] == (-[A-Za-z]#C*|--chdir*) ]] && moves=1
        shift words raws
      done
    else
      break
    fi
    shift words raws
  done
  if (( ! $#words )); then
    # コマンドのない代入は、export 済みの GH_REPO を書き換えることがある
    [[ -z $env_repo ]] || deny 'GH_REPO だけを先に設定せず、-R OWNER/REPO を付けること'
    return 0
  fi
  case $name in
    cd | pushd | popd | chdir) moves=1 ;;
    export | declare | typeset)
      (( ${words[(I)GH_REPO(=*|)]} )) && deny 'GH_REPO を export せず、-R OWNER/REPO を付けること'
      ;;
    eval) check_command "${words[2,-1]}" $((depth + 1)) ;;
    ${~shells})
      # -c のあとにほかのオプションが続くことがあるので、残りの単語をすべてコマンドとして調べる
      for (( i = 2; i <= $#words; i++ )); do
        [[ $words[i] == (-[A-Za-z]#c[A-Za-z]#|--command) ]] && break
        [[ $words[i] == --command=* ]] && check_command "${words[i]#*=}" $((depth + 1))
      done
      for w in "${(@)words[i+1,-1]}"; do check_command "$w" $((depth + 1)); done
      ;;
    gh)
      for raw in "${raws[@]}"; do
        inspect "$raw"
        (( splits )) && any_splits=1
        (( expands )) && [[ $raw == *query=* ]] && query_expands=1
      done
      check_gh "${(@)words[2,-1]}"
      ;;
    *)
      # find -exec のように、知らないコマンドが gh を実行することがある
      for (( i = 1; i < $#words; i++ )); do
        if [[ ${words[i]:t} == gh || ( $i == 1 && $w == *'$'* ) ]] && starts_gh_args "$words[i+1]"; then
          appended=1
          check_gh "${(@)words[i+1,-1]}"
        fi
      done
      ;;
  esac
  return 0
}

# ---- 入力を読む ----

# GUI から起動すると PATH に Homebrew が無いことがある
path+=(/opt/homebrew/bin)
input=$(cat)
if ! tool=$(jq -er '.tool_name' <<<$input 2>/dev/null); then
  # Bash をすべて止めると何もできなくなるので、GitHub への操作らしいものだけ止める
  [[ $input =~ '([^A-Za-z]|\\[nt])gh([[:space:]]|\\[nt])|github|create_pull_request' ]] &&
    deny 'jq でフックの入力を読めないため、GitHub への操作を止めた。jq が入っているか確かめること'
  exit 0
fi
cwd=$(jq -r '.cwd // "."' <<<$input)
moves=0
if [[ $tool == Bash ]]; then
  cmd=$(jq -r '.tool_input.command // ""' <<<$input)
  [[ ${cmd//[\\\"\']/} == *gh* ]] && check_command "$cmd"
elif [[ $tool == mcp__* ]]; then
  name=${tool##*__}
  draft=$(jq -r '.tool_input.draft' <<<$input)
  [[ $name == *create_pull_request && $draft != true ]] && deny 'PR は draft で作ること: draft: true を指定する'
  [[ $name == *update_pull_request && $draft == false ]] && deny 'draft の解除はユーザーが自分で行う'
  if [[ ${(L)tool} == *github* && $name != ((get|list|search)_*|*_read|authenticate|complete_authentication) ]]; then
    check_owner "$(jq -r '.tool_input.owner // ""' <<<$input)"
  fi
fi
exit 0
