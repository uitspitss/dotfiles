# 案件PCに設定を入れる

Apple Silicon の Mac が対象。chezmoi は使わない（理由は [ADR 0002](adr/0002-deliver-to-client-pc-as-archive.md)）。

```sh
base=https://github.com/uitspitss/dotfiles/releases/download/client-pc
cd "$(mktemp -d)" &&
  curl -fsSL --fail-early --retry 5 --retry-all-errors \
    -O "$base/client-pc.tar.gz" -O "$base/client-pc.tar.gz.sha256" &&
  shasum -a 256 -c client-pc.tar.gz.sha256 &&
  tar -xzf client-pc.tar.gz &&
  ./client-pc/install.sh
```

差分が表示され、`y` と答えるまで何も変わらない。差分だけ見るなら `./client-pc/install.sh --dry-run` を使う。

更新するときも同じ手順を実行する。置き換えたファイルと、配布物から外れて削除したファイルは `~/.local/state/client-pc/backup/` に残る。

名前とメールは `~/.gitconfig.local` に書く。設定するまでコミットできない。

```gitconfig
[user]
	name = ...
	email = ...
```

案件の GitHub owner（org 名など）を `~/.config/client-pc/allowed-owners` に1行に1つずつ書く。Claude Code からの issue / PR の作成は、ここに書いた owner に対してだけ通る。ファイルがなければすべて止まる。

この制限はうっかり投稿するのを防ぐためのもので、スクリプトから実行された `gh` や、`gh` を変数に入れて実行した場合は見えない。確実に防ぐには、`gh` のログインに使うトークンの権限を案件のリポジトリだけに絞る。

ツール本体（fish、fzf、jq、worktrunk、Claude Code など）は入らない。客先のルールを確かめて、必要なものだけ入れる。Claude Code の利用にも客先の許可が要る。
