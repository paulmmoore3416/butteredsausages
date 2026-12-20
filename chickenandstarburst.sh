#!/usr/bin/env bash
# chickenandstarburst.sh — pop open a browser window to sign in or enter a code.
#
# On a machine with a screen it opens your normal browser. On a headless machine it
# uses butteredsausages (started automatically) and prints the URL to view it from.
#
# Usage:
#   ./chickenandstarburst.sh                          ask which site to open
#   ./chickenandstarburst.sh <url | shortcut>         open a sign-in page
#   ./chickenandstarburst.sh github --code ABCD-1234  open GitHub's device page and type the code
#   some-login-cmd 2>&1 | ./chickenandstarburst.sh -  watch a CLI's output; open the link it prints
#                                                     and type the code it shows
#   ./chickenandstarburst.sh --list                   show the shortcuts
#
# Options:
#   --code CODE    code to enter on the page (typed into the focused box after it loads)
#   --no-type      show the code but don't type it
#   --remote       always use the headless browser, even if this machine has a screen
#   --wait SECS    seconds to let the page load before typing (default 6)
set -euo pipefail

HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
BS="$HERE/butteredsausages.sh"
BS_DISPLAY="${BS_DISPLAY:-:77}"

c_bold=$'\e[1m'; c_grn=$'\e[32m'; c_yel=$'\e[33m'; c_red=$'\e[31m'; c_off=$'\e[0m'
[[ -t 1 ]] || { c_bold=; c_grn=; c_yel=; c_red=; c_off=; }
say()  { printf '%s==>%s %s\n' "$c_grn" "$c_off" "$*"; }
warn() { printf '%s!!%s  %s\n' "$c_yel" "$c_off" "$*" >&2; }
die()  { printf '%sxx%s  %s\n' "$c_red" "$c_off" "$*" >&2; exit 1; }

declare -A SHORTCUTS=(
  [github]="https://github.com/login/device"
  [github-login]="https://github.com/login"
  [microsoft]="https://microsoft.com/devicelogin"
  [azure]="https://microsoft.com/devicelogin"
  [google]="https://www.google.com/device"
  [youtube]="https://www.youtube.com/activate"
  [tailscale]="https://login.tailscale.com/admin"
  [aws]="https://device.sso.us-east-1.amazonaws.com/"
  [gitlab]="https://gitlab.com/users/sign_in"
  [netflix]="https://www.netflix.com/tv8"
  [hulu]="https://www.hulu.com/activate"
  [plex]="https://plex.tv/link"
  [disney]="https://www.disneyplus.com/begin"
  [max]="https://auth.max.com/link"
  [twitch]="https://www.twitch.tv/activate"
  [amazon]="https://www.amazon.com/code"
  [spotify]="https://accounts.spotify.com/login"
  [cloudflare]="https://dash.cloudflare.com/login"
  [claude]="https://claude.ai/login"
)

usage() { sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; }

list_shortcuts() {
  echo "Shortcuts:"
  for k in $(printf '%s\n' "${!SHORTCUTS[@]}" | sort); do printf '  %-14s %s\n' "$k" "${SHORTCUTS[$k]}"; done
}

resolve() {
  local t=$1
  if [[ -n "${SHORTCUTS[${t,,}]:-}" ]]; then echo "${SHORTCUTS[${t,,}]}"
  elif [[ $t =~ ^https?:// ]]; then echo "$t"
  elif [[ $t =~ ^[A-Za-z0-9.-]+\.[A-Za-z]{2,}(/.*)?$ ]]; then echo "https://$t"
  else die "Don't know '$t'. Give a URL or one of: $(printf '%s ' $(printf '%s\n' "${!SHORTCUTS[@]}" | sort))"
  fi
}

has_local_screen() {
  [[ -n "${WAYLAND_DISPLAY:-}" || ( -n "${DISPLAY:-}" && "${DISPLAY}" != "$BS_DISPLAY" ) ]] && command -v xdg-open >/dev/null
}

MODE=""   # local | remote

open_url() {
  local url=$1
  if [[ $REMOTE -eq 0 ]] && has_local_screen; then
    MODE=local
    say "Opening in your browser: $url"
    xdg-open "$url" >/dev/null 2>&1 &
  else
    MODE=remote
    [[ -x "$BS" ]] || die "butteredsausages.sh not found next to this script."
    "$BS" open "$url" >/dev/null
    say "Opened $url in the headless browser."
    "$BS" status | sed -n '/Open one of these/,/Password/p'
  fi
}

type_code() {
  local code=$1
  echo
  printf '  %sYour code:%s  %s%s%s\n\n' "$c_bold" "$c_off" "$c_bold" "$code" "$c_off"
  [[ $TYPE -eq 1 ]] || return 0
  if [[ $MODE == remote ]]; then
    command -v xdotool >/dev/null || { warn "xdotool missing; enter the code by hand."; return 0; }
    sleep "$WAIT"
    # Focus the browser window, then type into whatever box the page focused.
    local win; win=$(DISPLAY=$BS_DISPLAY xdotool search --onlyvisible --class 'firefox|chromium|Chromium' 2>/dev/null | tail -1 || true)
    [[ -n $win ]] && DISPLAY=$BS_DISPLAY xdotool windowactivate --sync "$win" 2>/dev/null || true
    DISPLAY=$BS_DISPLAY xdotool type --delay 60 -- "$code"
    say "Typed the code into the page. Check it in the viewer, then press Continue/Submit."
  elif [[ -n "${DISPLAY:-}" ]] && command -v xdotool >/dev/null && [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
    sleep "$WAIT"; xdotool type --delay 60 -- "$code"
    say "Typed the code into the focused box."
  else
    if command -v wl-copy >/dev/null; then printf '%s' "$code" | wl-copy; say "Code copied to the clipboard — paste it."
    elif command -v xclip >/dev/null; then printf '%s' "$code" | xclip -selection clipboard; say "Code copied to the clipboard — paste it."
    else say "Type the code above into the page."; fi
  fi
}

# Watch another program's output for a login link + code (device-code flows).
watch_stdin() {
  local url="" code="" line
  local url_re='https://[^[:space:]"<>)]+'
  # Typical device codes: ABCD-1234, ABCD-EFGH, 1234-5678, WDJB-MJHT, or 8-9 char tokens after "code".
  local code_re='\b[A-Z0-9]{4}-[A-Z0-9]{4}\b'
  say "Watching for a sign-in link… (output passes through below)"
  while IFS= read -r line; do
    printf '%s\n' "$line"
    if [[ -z $url && $line =~ $url_re ]]; then
      url=${BASH_REMATCH[0]}; url=${url%.}
      open_url "$url"
      [[ -n $code ]] && type_code "$code"
    fi
    if [[ -z $code ]]; then
      if [[ $line =~ $code_re ]]; then code=${BASH_REMATCH[0]}
      elif [[ $line =~ [Cc]ode[^A-Za-z0-9]*[:=]?[[:space:]]+([A-Za-z0-9-]{6,12})\b ]]; then code=${BASH_REMATCH[1]}
      fi
      [[ -n $code && -n $url ]] && type_code "$code"
    fi
  done
  [[ -n $url ]] || warn "No link appeared in the output."
}

# ------------------------------------------------------------------ args
TARGET="" CODE="" TYPE=1 REMOTE=0 WAIT=6
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --list) list_shortcuts; exit 0 ;;
    --code) CODE="${2:?--code needs a value}"; shift ;;
    --no-type) TYPE=0 ;;
    --remote) REMOTE=1 ;;
    --wait) WAIT="${2:?--wait needs seconds}"; shift ;;
    -) TARGET="-" ;;
    -*) die "Unknown option $1 (try --help)" ;;
    *) [[ -z $TARGET ]] && TARGET="$1" || die "Only one site at a time." ;;
  esac
  shift
done

if [[ $TARGET == "-" ]]; then watch_stdin; exit 0; fi

if [[ -z $TARGET ]]; then
  [[ -t 0 ]] || die "Give a URL or shortcut (try --list)."
  list_shortcuts; echo
  read -rp "Site or URL to open: " TARGET
  [[ -n $TARGET ]] || exit 0
  if [[ -z $CODE ]]; then read -rp "Code to enter (blank for none): " CODE; fi
fi

URL=$(resolve "$TARGET") || exit 1
open_url "$URL"
[[ -n $CODE ]] && type_code "$CODE"
exit 0
