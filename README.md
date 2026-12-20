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

---

# chickenandstarburst

Opens a browser window so you can sign in or enter a code. On a machine with a screen it uses your normal browser. On a headless machine it starts butteredsausages for you and prints the viewer URL.

```
./chickenandstarburst.sh                          # asks which site, and for an optional code
./chickenandstarburst.sh github                   # open a sign-in page by shortcut
./chickenandstarburst.sh https://example.com/login
./chickenandstarburst.sh microsoft --code ABCD-1234   # open the page and type the code for you
./chickenandstarburst.sh --list                   # show all shortcuts
```

**Shortcuts:** github, github-login, microsoft/azure, google, youtube, tailscale, aws, gitlab, cloudflare, claude, netflix, hulu, plex, disney, max, twitch, amazon and spotify. Any URL works too.

**Device-code logins.** Pipe a login command's output in. The script prints the output as normal, opens the first link it sees, and types the code it finds (for example `WXYZ-9876`):

```
az login --use-device-code 2>&1 | ./chickenandstarburst.sh -
gh auth login --web 2>&1 | ./chickenandstarburst.sh -
```

| Option | Meaning |
|---|---|
| `--code CODE` | code to type into the page once it loads |
| `--no-type` | show the code but don't type it |
| `--remote` | use the headless browser even if this machine has a screen |
| `--wait SECS` | how long to let the page load before typing (default 6) |

When it types a code, it types into whichever box the page has selected. Check the code in the viewer before you press Continue.
