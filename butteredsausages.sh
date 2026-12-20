#!/usr/bin/env bash
# butteredsausages.sh — give a headless Linux machine a real web browser you can
# see and use from any other device's web browser (for logins, OAuth, captchas,
# admin pages, anything that needs a GUI).
#
# How it works:  Firefox  ->  virtual display (Xvfb + Openbox)  ->  x11vnc  ->  noVNC (web)
# Open the printed URL from your laptop/phone and you are looking at the server's browser.
#
# Usage:
#   ./butteredsausages.sh                 install (first run) + start + print the URL
#   ./butteredsausages.sh open <url>      open a URL in the remote browser
#   ./butteredsausages.sh stop            stop everything
#   ./butteredsausages.sh restart         stop then start
#   ./butteredsausages.sh status          show what is running
#   ./butteredsausages.sh password        show / reset the viewer password (reset: password --reset)
#   ./butteredsausages.sh enable          start automatically at boot (systemd user service)
#   ./butteredsausages.sh disable         remove the boot service
#   ./butteredsausages.sh install         (re)install dependencies only
#   ./butteredsausages.sh uninstall       stop and remove everything this script installed
#
# Environment overrides:
#   BS_PORT=6080          web port for the viewer
#   BS_BIND=0.0.0.0       address the viewer listens on (127.0.0.1 = SSH-tunnel only)
#   BS_RES=1600x900       virtual screen size
#   BS_DISPLAY=:77        X display number
#   BS_BROWSER=firefox    firefox | chromium
set -euo pipefail

BS_PORT="${BS_PORT:-6080}"
BS_BIND="${BS_BIND:-0.0.0.0}"
BS_RES="${BS_RES:-1600x900}"
BS_DISPLAY="${BS_DISPLAY:-:77}"
BS_BROWSER="${BS_BROWSER:-firefox}"
BS_VNC_PORT="${BS_VNC_PORT:-5977}"

BS_HOME="${XDG_DATA_HOME:-$HOME/.local/share}/butteredsausages"
BS_CONF="${XDG_CONFIG_HOME:-$HOME/.config}/butteredsausages"
BS_RUN="$BS_HOME/run"
BS_LOG="$BS_HOME/logs"
BS_PROFILE="$BS_HOME/browser-profile"
FIREFOX_DIR="$BS_HOME/firefox"
NOVNC_DIR="$BS_HOME/noVNC"
WEBSOCKIFY_DIR="$BS_HOME/websockify"
PASSFILE="$BS_CONF/vncpasswd"
PASSPLAIN="$BS_CONF/password.txt"
OPENER="$BS_HOME/bin/bs-open"

c_bold=$'\e[1m'; c_grn=$'\e[32m'; c_yel=$'\e[33m'; c_red=$'\e[31m'; c_off=$'\e[0m'
[[ -t 1 ]] || { c_bold=; c_grn=; c_yel=; c_red=; c_off=; }
say()  { printf '%s==>%s %s\n' "$c_grn" "$c_off" "$*"; }
warn() { printf '%s!!%s  %s\n' "$c_yel" "$c_off" "$*" >&2; }
die()  { printf '%sxx%s  %s\n' "$c_red" "$c_off" "$*" >&2; exit 1; }

need_root() {
  if [[ $EUID -eq 0 ]]; then SUDO=""; else
    command -v sudo >/dev/null || die "Need root or sudo to install packages."
    SUDO="sudo"
  fi
}

# --------------------------------------------------------------------- install

detect_pm() {
  for pm in apt-get dnf yum pacman zypper apk; do
    command -v "$pm" >/dev/null && { echo "$pm"; return; }
  done
  echo none
}

install_packages() {
  need_root
  local pm; pm=$(detect_pm)
  say "Installing system packages with $pm"
  case "$pm" in
    apt-get)
      $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update -y
      $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        xvfb x11vnc openbox xterm python3 python3-numpy curl ca-certificates xz-utils bzip2 git \
        dbus-x11 xdotool x11-xserver-utils fonts-dejavu fonts-liberation fonts-noto-color-emoji \
        libgtk-3-0 libdbus-glib-1-2 libasound2 libx11-xcb1 libxtst6 libpci3 openssl \
        || $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        xvfb x11vnc openbox xterm python3 curl ca-certificates xz-utils bzip2 git dbus-x11 xdotool \
        x11-xserver-utils fonts-dejavu libgtk-3-0t64 libdbus-glib-1-2 libasound2t64 libx11-xcb1 libxtst6 openssl
      if [[ $BS_BROWSER == chromium ]]; then { $SUDO apt-get install -y chromium || $SUDO apt-get install -y chromium-browser; }; fi
      ;;
    dnf|yum)
      $SUDO "$pm" install -y epel-release 2>/dev/null || true
      $SUDO "$pm" install -y xorg-x11-server-Xvfb x11vnc openbox xterm python3 python3-numpy curl \
        ca-certificates xz bzip2 git dbus-x11 xdotool xorg-x11-server-utils dejavu-sans-fonts \
        liberation-fonts gtk3 dbus-glib alsa-lib libXtst openssl
      if [[ $BS_BROWSER == chromium ]]; then $SUDO "$pm" install -y chromium; fi
      ;;
    pacman)
      $SUDO pacman -Sy --needed --noconfirm xorg-server-xvfb x11vnc openbox xterm python python-numpy \
        curl ca-certificates xz bzip2 git xdotool xorg-xset ttf-dejavu ttf-liberation noto-fonts-emoji \
        gtk3 dbus-glib alsa-lib libxtst openssl
      if [[ $BS_BROWSER == chromium ]]; then $SUDO pacman -S --needed --noconfirm chromium; fi
      ;;
    zypper)
      $SUDO zypper --non-interactive install xvfb-run xorg-x11-server-Xvfb x11vnc openbox xterm python3 \
        python3-numpy curl ca-certificates xz bzip2 git xdotool dejavu-fonts liberation-fonts gtk3-tools \
        libgtk-3-0 dbus-1-glib alsa libXtst6 openssl
      if [[ $BS_BROWSER == chromium ]]; then $SUDO zypper --non-interactive install chromium; fi
      ;;
    apk)
      $SUDO apk add --no-cache xvfb x11vnc openbox xterm python3 py3-numpy curl ca-certificates xz bzip2 \
        git bash dbus-x11 xdotool font-dejavu gtk+3.0 dbus-glib alsa-lib libxtst openssl firefox
      ;;
    *) die "No supported package manager found (apt, dnf, yum, pacman, zypper, apk)." ;;
  esac
}

install_firefox() {
  [[ $BS_BROWSER == firefox ]] || return 0
  if [[ -x "$FIREFOX_DIR/firefox" ]]; then return 0; fi
  # Alpine's musl can't run Mozilla's glibc build; it got firefox from apk above.
  if command -v apk >/dev/null && [[ ! -e /lib/ld-linux-x86-64.so.2 && ! -e /lib/ld-linux-aarch64.so.1 ]]; then return 0; fi
  local arch os
  case "$(uname -m)" in
    x86_64) os=linux64 ;;
    aarch64|arm64) os=linux64-aarch64 ;;
    *) die "Unsupported CPU $(uname -m) for the Mozilla build. Try BS_BROWSER=chromium." ;;
  esac
  say "Downloading Firefox (official Mozilla build, no snap)"
  local tmp; tmp=$(mktemp -d)
  curl -fL --retry 3 -o "$tmp/firefox.tar" "https://download.mozilla.org/?product=firefox-latest-ssl&os=${os}&lang=en-US"
  mkdir -p "$BS_HOME"
  tar -xf "$tmp/firefox.tar" -C "$BS_HOME"
  rm -rf "$tmp"
  [[ -x "$FIREFOX_DIR/firefox" ]] || die "Firefox download did not unpack as expected."
}

install_novnc() {
  if [[ ! -f "$NOVNC_DIR/vnc.html" ]]; then
    say "Fetching noVNC (web viewer)"
    git clone --quiet --depth 1 https://github.com/novnc/noVNC.git "$NOVNC_DIR"
  fi
  if [[ ! -f "$WEBSOCKIFY_DIR/run" ]]; then
    say "Fetching websockify"
    git clone --quiet --depth 1 https://github.com/novnc/websockify.git "$WEBSOCKIFY_DIR"
  fi
  # Make the bare URL land on the viewer with sensible defaults.
  cat > "$NOVNC_DIR/index.html" <<'EOF'
<!doctype html><meta http-equiv="refresh" content="0; url=vnc.html?autoconnect=1&resize=remote&reconnect=1&show_dot=1">
EOF
}

make_password() {
  mkdir -p "$BS_CONF"; chmod 700 "$BS_CONF"
  if [[ ! -f "$PASSFILE" || "${1:-}" == reset ]]; then
    local pw; pw=$(head -c 64 /dev/urandom | tr -dc 'A-Za-z0-9' | head -c 8)   # VNC uses max 8 chars
    printf '%s\n' "$pw" > "$PASSPLAIN"; chmod 600 "$PASSPLAIN"
    x11vnc -storepasswd "$pw" "$PASSFILE" >/dev/null 2>&1
    chmod 600 "$PASSFILE"
  fi
}

make_opener() {
  mkdir -p "$(dirname "$OPENER")"
  cat > "$OPENER" <<EOF
#!/usr/bin/env bash
# Opens a URL in the butteredsausages browser. Use as \$BROWSER for CLI logins:
#   export BROWSER=$OPENER
exec "$(readlink -f "$0")" open "\$@"
EOF
  chmod +x "$OPENER"
}

do_install() {
  install_packages
  install_firefox
  install_novnc
  make_password
  make_opener
  mkdir -p "$BS_RUN" "$BS_LOG" "$BS_PROFILE"
  touch "$BS_HOME/.installed"
  say "Install complete."
}

installed() {
  [[ -f "$BS_HOME/.installed" && -f "$NOVNC_DIR/vnc.html" ]] && command -v Xvfb >/dev/null && command -v x11vnc >/dev/null
}

# ----------------------------------------------------------------------- run

pid_alive() { [[ -f "$BS_RUN/$1.pid" ]] && kill -0 "$(cat "$BS_RUN/$1.pid")" 2>/dev/null; }

spawn() {  # name, command...
  local name=$1; shift
  pid_alive "$name" && return 0
  nohup "$@" >"$BS_LOG/$name.log" 2>&1 &
  echo $! > "$BS_RUN/$name.pid"
}

browser_cmd() {
  if [[ $BS_BROWSER == chromium ]]; then
    local c; c=$(command -v chromium || command -v chromium-browser || command -v google-chrome || true)
    [[ -n $c ]] || die "Chromium not found."
    echo "$c --no-first-run --no-default-browser-check --user-data-dir=$BS_PROFILE/chromium --start-maximized"
  elif [[ -x "$FIREFOX_DIR/firefox" ]]; then
    echo "$FIREFOX_DIR/firefox --profile $BS_PROFILE/firefox"
  else
    echo "$(command -v firefox) --profile $BS_PROFILE/firefox"
  fi
}

start_browser() {
  mkdir -p "$BS_PROFILE/firefox" "$BS_PROFILE/chromium"
  # Firefox: skip first-run pages, keep sessions/logins, no "default browser" nags.
  cat > "$BS_PROFILE/firefox/user.js" <<'EOF'
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.aboutwelcome.enabled", false);
user_pref("trailhead.firstrun.didSeeAboutWelcome", true);
user_pref("datareporting.policy.dataSubmissionPolicyBypassNotification", true);
user_pref("browser.startup.page", 3);
user_pref("signon.rememberSignons", true);
user_pref("browser.tabs.warnOnClose", false);
EOF
  # shellcheck disable=SC2046
  DISPLAY=$BS_DISPLAY MOZ_ENABLE_WAYLAND=0 spawn browser $(browser_cmd) "${1:-about:blank}"
}

lan_ips() {
  { hostname -I 2>/dev/null || ip -4 -o addr show 2>/dev/null | awk '{print $4}' | cut -d/ -f1; } \
    | tr ' ' '\n' | grep -E '^[0-9]+\.' | grep -v '^127\.' | grep -v '^172\.1[7-9]\.' || true
}

print_access() {
  local pw; pw=$(cat "$PASSPLAIN" 2>/dev/null || echo "?")
  echo
  printf '%s  butteredsausages is running%s\n' "$c_bold" "$c_off"
  echo   "  Open one of these in any browser on another device:"
  if [[ $BS_BIND == 127.0.0.1 || $BS_BIND == localhost ]]; then
    echo "    (listening on localhost only — tunnel first:)"
    echo "    ssh -L ${BS_PORT}:localhost:${BS_PORT} $(whoami)@$(hostname)"
    echo "    http://localhost:${BS_PORT}/"
  else
    local ip; for ip in $(lan_ips); do echo "    http://${ip}:${BS_PORT}/"; done
  fi
  echo   "  Password: ${c_bold}${pw}${c_off}"
  echo
  echo   "  Open a page on it from this shell:   ./butteredsausages.sh open https://example.com"
  echo   "  Make CLI logins pop up there:         export BROWSER=$OPENER"
  echo
}

open_firewall() {
  [[ $BS_BIND == 127.0.0.1 || $BS_BIND == localhost ]] && return 0
  if command -v ufw >/dev/null && ${SUDO:-sudo} -n ufw status 2>/dev/null | grep -q "Status: active"; then
    ${SUDO:-sudo} -n ufw status | grep -q "^${BS_PORT}/tcp" || warn "UFW is active. To reach the viewer from other devices run:  sudo ufw allow ${BS_PORT}/tcp"
  elif command -v firewall-cmd >/dev/null && firewall-cmd --state >/dev/null 2>&1; then
    warn "firewalld is active. To reach the viewer run:  sudo firewall-cmd --add-port=${BS_PORT}/tcp --permanent && sudo firewall-cmd --reload"
  fi
}

do_start() {
  installed || do_install
  mkdir -p "$BS_RUN" "$BS_LOG"
  [[ -f "$PASSFILE" ]] || make_password
  local n=${BS_DISPLAY#:}

  if ! pid_alive xvfb; then
    rm -f "/tmp/.X${n}-lock" 2>/dev/null || true
    spawn xvfb Xvfb "$BS_DISPLAY" -screen 0 "${BS_RES}x24" -nolisten tcp -ac +extension RANDR
    for _ in $(seq 1 50); do [[ -e "/tmp/.X11-unix/X${n}" ]] && break; sleep 0.1; done
    [[ -e "/tmp/.X11-unix/X${n}" ]] || die "Virtual display failed to start; see $BS_LOG/xvfb.log"
  fi
  DISPLAY=$BS_DISPLAY xset s off -dpms 2>/dev/null || true
  DISPLAY=$BS_DISPLAY spawn wm openbox
  spawn vnc x11vnc -display "$BS_DISPLAY" -rfbport "$BS_VNC_PORT" -localhost -rfbauth "$PASSFILE" \
    -forever -shared -noxdamage -xrandr newfbsize -quiet
  sleep 0.5
  PYTHONPATH="$WEBSOCKIFY_DIR" spawn web python3 -m websockify --web "$NOVNC_DIR" "${BS_BIND}:${BS_PORT}" "localhost:${BS_VNC_PORT}"
  pid_alive browser || start_browser
  sleep 1
  for s in xvfb vnc web; do pid_alive $s || die "$s failed to start; see $BS_LOG/$s.log"; done
  open_firewall
  print_access
}

do_stop() {
  local s
  for s in browser web vnc wm xvfb; do
    if pid_alive "$s"; then kill "$(cat "$BS_RUN/$s.pid")" 2>/dev/null || true; fi
    rm -f "$BS_RUN/$s.pid"
  done
  say "Stopped."
}

do_status() {
  local s
  for s in xvfb wm vnc web browser; do
    if pid_alive "$s"; then printf '  %-8s %srunning%s (pid %s)\n' "$s" "$c_grn" "$c_off" "$(cat "$BS_RUN/$s.pid")"
    else printf '  %-8s %sstopped%s\n' "$s" "$c_red" "$c_off"; fi
  done
  pid_alive web && print_access || true
}

do_open() {
  [[ $# -ge 1 ]] || die "Usage: $0 open <url>"
  pid_alive xvfb || do_start >/dev/null
  if pid_alive browser; then
    if [[ $BS_BROWSER == chromium ]]; then
      # shellcheck disable=SC2046
      DISPLAY=$BS_DISPLAY $(browser_cmd) "$@" >/dev/null 2>&1 &
    else
      local ff; ff=$(browser_cmd | awk '{print $1}')
      DISPLAY=$BS_DISPLAY "$ff" --profile "$BS_PROFILE/firefox" --new-tab "$@" >/dev/null 2>&1 &
    fi
  else
    start_browser "$1"
  fi
  say "Opened $* — view it at port ${BS_PORT}."
}

do_enable() {
  command -v systemctl >/dev/null || die "systemd not available."
  local unit="$HOME/.config/systemd/user/butteredsausages.service"
  mkdir -p "$(dirname "$unit")"
  cat > "$unit" <<EOF
[Unit]
Description=butteredsausages headless browser viewer
After=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
Environment=BS_PORT=$BS_PORT BS_BIND=$BS_BIND BS_RES=$BS_RES BS_DISPLAY=$BS_DISPLAY BS_BROWSER=$BS_BROWSER
ExecStart=$(readlink -f "$0") start
ExecStop=$(readlink -f "$0") stop

[Install]
WantedBy=default.target
EOF
  systemctl --user daemon-reload
  systemctl --user enable butteredsausages.service
  if command -v loginctl >/dev/null; then ${SUDO:-sudo} loginctl enable-linger "$(whoami)" 2>/dev/null || warn "Run 'sudo loginctl enable-linger $(whoami)' so it starts without you logging in."; fi
  say "Enabled at boot."
}

do_disable() {
  systemctl --user disable --now butteredsausages.service 2>/dev/null || true
  rm -f "$HOME/.config/systemd/user/butteredsausages.service"
  systemctl --user daemon-reload 2>/dev/null || true
  say "Boot service removed."
}

do_uninstall() {
  do_stop || true
  do_disable || true
  rm -rf "$BS_HOME" "$BS_CONF"
  say "Removed $BS_HOME and $BS_CONF (system packages were left installed)."
}

cmd="${1:-start}"; shift || true
case "$cmd" in
  start|"")   do_start ;;
  stop)       do_stop ;;
  restart)    do_stop; do_start ;;
  status)     do_status ;;
  open)       do_open "$@" ;;
  install)    do_install ;;
  password)   if [[ "${1:-}" == --reset ]]; then make_password reset; pid_alive vnc && { do_stop; do_start; }; fi
              echo "Password: $(cat "$PASSPLAIN")" ;;
  enable)     do_enable ;;
  disable)    do_disable ;;
  uninstall)  do_uninstall ;;
  -h|--help|help) sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) die "Unknown command '$cmd'. Try: $0 help" ;;
esac
