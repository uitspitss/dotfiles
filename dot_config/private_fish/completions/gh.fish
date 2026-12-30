# gh は brew でリンクしていないため Homebrew の補完が入らない。本体から生成して読み込む
if test -x /opt/homebrew/opt/gh/bin/gh
    /opt/homebrew/opt/gh/bin/gh completion -s fish | source
else if command -q gh
    command gh completion -s fish | source
end
