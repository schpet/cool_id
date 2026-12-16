# Contributing to cool_id

## Format Ruby code

Install [mise](https://mise.jdx.dev/getting-started.html) and activate it in your shell.
From the repository root, install the versions of rubyfmt and just pinned in `mise.toml`.

```sh
mise trust
mise install
```

Run `just fmt` to format the Ruby files in place. Run `just fmt-check` to see
the same diff CI would report without changing any files.

## Run the tests and linter

Use the Ruby version in `.ruby-version`, then run the following commands to
install dependencies and run RSpec and Standard.

```sh
bundle install
bundle exec rake
```

## Skip bulk formatting in Git blame

GitHub uses `.git-blame-ignore-revs` automatically. To use the same file
with `git blame` in this clone, run this once from the repository root.

```sh
git config --local blame.ignoreRevsFile .git-blame-ignore-revs
```
