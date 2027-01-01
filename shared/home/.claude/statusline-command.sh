#!/bin/sh
# Status line modeled on the Starship prompt: directory, git branch, git status, model, context.
# Gruvbox colors (truecolor), matching the Starship palette.
input=$(cat)
cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd')
model=$(echo "$input" | jq -r '.model.display_name // empty')
used=$(echo "$input" | jq -r '.context_window.used_percentage // empty')

dir="$cwd"
case "$dir" in
  "$HOME") dir="~" ;;
  "$HOME"/*) dir="~${dir#"$HOME"}" ;;
esac

aqua='\033[1;38;2;142;192;124m'
purple='\033[1;38;2;211;134;155m'
red='\033[38;2;251;73;52m'
green='\033[38;2;184;187;38m'
grey='\033[38;2;146;131;116m'
reset='\033[0m'

printf "${aqua}%s${reset}" "$dir"

if git -C "$cwd" --no-optional-locks rev-parse --git-dir >/dev/null 2>&1; then
  branch=$(git -C "$cwd" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null \
    || git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null)
  printf " ${purple}%s${reset}" "$branch"
  status=$(git -C "$cwd" --no-optional-locks status --porcelain 2>/dev/null)
  if [ -n "$status" ]; then
    staged=$(echo "$status" | grep -c '^[MADRC]')
    modified=$(echo "$status" | grep -c '^.[MD]')
    untracked=$(echo "$status" | grep -c '^??')
    [ "$staged" -gt 0 ] && printf " ${green}+%s${reset}" "$staged"
    [ "$modified" -gt 0 ] && printf " ${red}!%s${reset}" "$modified"
    [ "$untracked" -gt 0 ] && printf " ${red}?%s${reset}" "$untracked"
  fi
fi

[ -n "$model" ] && printf " ${grey}%s${reset}" "$model"
[ -n "$used" ] && printf " ${grey}ctx %.0f%%${reset}" "$used"
printf "\n"
