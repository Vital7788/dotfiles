#!/bin/bash

set -euo pipefail

config() { git --git-dir="$HOME/.cfg" --work-tree="$HOME" "$@"; }

if [[ ! -d $HOME/.cfg ]]; then
    git clone --bare git@github.com:Vital7788/dotfiles.git "$HOME/.cfg"
    fresh=true
fi

config config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
config config status.showUntrackedFiles no
config fetch origin
config branch -u origin/main main

if [[ ${fresh-} ]]; then
    config checkout
fi

config status
