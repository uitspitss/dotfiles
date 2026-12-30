# history
function history-merge --on-event fish_preexec
    history --save
    history --merge
end

# fish fzf
set -gx FZF_LEGACY_KEYBINDINGS 0
set -gx FZF_DISABLE_KEYBINDINGS 1
set -gx FZF_TMUX 1

# homebrew
if test -x /opt/homebrew/bin/brew
    /opt/homebrew/bin/brew shellenv fish | source
end

# $EDITOR (code は Homebrew で入ることがあるので、PATH を通したあとで探す)
if type -q code
    set -Ux EDITOR "code --wait"
end

# alias
alias pwdc='pwd | tr -d "\n" | pbcopy'
alias C='pbcopy'
alias G='grep'

# pnpm
alias pn='pnpm'
alias px='pnpm dlx'

# terraform
alias tf='terraform'

# python
set -gx PIPENV_VENV_IN_PROJECT true

# worktrunk
function wsw --wraps='wt switch'
    wt switch $argv; or return
    # 移動しない呼び出しでは、今いるブランチ名が切り替え先と一致しない
    string match -qr '^(-h|--help|--no-cd)$' -- $argv; and return
    # 値を取るオプションの値（--base pr:N など）を切り替え先と取り違えないよう、最初の位置引数だけを見る
    set -l target
    set -l skip 0
    for a in $argv
        if test $skip -eq 1
            set skip 0
        else if test "$a" = --
            break
        else if contains -- $a -b --base --path -x --execute
            set skip 1
        else if not string match -q -- '-*' $a
            set target $a
            break
        end
    end
    set -l pr (string match -rg '^(?:pr:|https://github\.com/[^/]+/[^/]+/pull/)(\d+)' -- $target)
    if test -n "$pr"
        wt tab "PR #$pr"
        return
    end
    set -l branch (git branch --show-current)
    set -l issue (git config --get "branch.$branch.wt-issue")
    if test -n "$issue"
        wt tab "Issue #$issue"
    else
        wt tab $branch
    end
end
alias wsc='wt new'
alias wsi='wt issue'

# terminal-browser
alias tb='terminal-browser'
function tbpr --wraps='gh pr view'
    set -l url (gh pr view $argv --json url --jq .url); or return
    terminal-browser $url
end

# adb
set -gx ANDROID_HOME $HOME/Library/Android/sdk
fish_add_path $ANDROID_HOME/platform-tools

# # buildpacks
# source (pack completion --shell fish)

# # extra config
# source ~/.profile

# Added by OrbStack: command-line tools and integration
# This won't be added again if you remove it.
source ~/.orbstack/shell/init.fish 2>/dev/null || :

# fzf-git
source ~/.config/fish/functions/fzf-git.fish

# path
fish_add_path $HOME/.local/bin

# >>> grok installer >>>
fish_add_path $HOME/.grok/bin
# <<< grok installer <<<

if test -x ~/.local/bin/mise
    ~/.local/bin/mise activate fish | source
end
