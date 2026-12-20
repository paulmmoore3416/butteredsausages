# butteredsausages

Gives a headless Linux machine (no monitor, no desktop) a real web browser that you can see and control from any other device's browser. Use it for login screens, OAuth/SSO sign-ins, captchas, router and admin pages, and anything else that needs a GUI.

```
git clone https://github.com/paulmmoore3416/butteredsausages.git
cd butteredsausages
./butteredsausages.sh
```

On the first run it installs everything it needs, then prints a URL and a password:

```
  butteredsausages is running
  Open one of these in any browser on another device:
    http://192.168.1.50:6080/
  Password: Xk3vQ9pa
```

Open that URL from your laptop or phone, type the password, and you're looking at Firefox running on the server.

## How it works

| Piece | Job |
|---|---|
| **Xvfb** | a virtual screen in memory |
| **Openbox** | a lightweight window manager |
| **Firefox** | the official Mozilla build (no snap). Chromium is optional |
| **x11vnc** | shares the screen. It only listens on localhost and needs a password |
| **noVNC + websockify** | puts the screen in a web page on port 6080 |

## Commands

| Command | What it does |
|---|---|
| `./butteredsausages.sh` | install (first run only), start, print the URL |
| `./butteredsausages.sh open <url>` | open a page in the remote browser |
| `./butteredsausages.sh status` | show what's running, plus the URL and password |
| `./butteredsausages.sh stop` / `restart` | stop or restart everything |
| `./butteredsausages.sh password [--reset]` | show the password, or make a new one |
| `./butteredsausages.sh enable` / `disable` | start automatically at boot (systemd user service) |
| `./butteredsausages.sh uninstall` | remove everything except system packages |

### CLI logins that "open a browser"

Tools like `gh auth login`, `gcloud auth login` and `az login` try to open a browser. Point them at this one:

```
export BROWSER=~/.local/share/butteredsausages/bin/bs-open
gh auth login --web
```

The login page opens in the remote browser. Finish signing in there.

## Options

Set these as environment variables before running the script:

| Variable | Default | Meaning |
|---|---|---|
| `BS_PORT` | `6080` | web viewer port |
| `BS_BIND` | `0.0.0.0` | set it to `127.0.0.1` to allow access only through an SSH tunnel |
| `BS_RES` | `1600x900` | screen size (the viewer also resizes to fit your window) |
| `BS_BROWSER` | `firefox` | `firefox` or `chromium` |
| `BS_DISPLAY` | `:77` | X display number |

Example: `BS_BIND=127.0.0.1 ./butteredsausages.sh`, then on your laptop run `ssh -L 6080:localhost:6080 user@server` and open http://localhost:6080/.

## Security

- The viewer is protected by a random 8-character password, stored in `~/.config/butteredsausages/`. VNC passwords can't be longer than 8 characters.
- The viewer uses plain HTTP. Use it on your LAN, over Tailscale or WireGuard, or through an SSH tunnel (`BS_BIND=127.0.0.1`). **Don't** forward port 6080 to the internet.
- The browser profile (cookies and saved logins) is kept in `~/.local/share/butteredsausages/browser-profile/`.
- If UFW or firewalld is active, the script prints the exact command to open the port. It does not change your firewall itself.

## Supported systems

Debian/Ubuntu (apt), Fedora/RHEL/Rocky/Alma (dnf/yum + EPEL), Arch (pacman), openSUSE (zypper) and Alpine (apk), on x86_64 and aarch64. Installing packages needs root or sudo. Everything else runs as your user.
