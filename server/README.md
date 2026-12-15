# Animal Mech Combat dedicated server (Linux)

A server that runs on a Linux machine (a home server, a VPS) and hosts matches without playing in them. It has no window and no sound, and players join it from the normal game, or play in a web browser with nothing to install: the server serves the game itself.

It's one program, `AnimalMechCombat-server-<version>.x86_64`, for 64-bit Linux on x86 (any common distribution: Ubuntu, Debian, Fedora and so on). It needs no graphics card and nothing else installed. A small VPS with 1 CPU and 1 GB of memory is plenty for a few players.

The server and the players' games must be the same version. Update the server whenever you update the game.

## Try it

    tar xzf AnimalMechCombat-server-<version>-linux-x86_64.tar.gz
    cd AnimalMechCombat-server-<version>
    ./run_server.sh

It prints a line when it's running, and a line for each player joining or leaving and each round:

    [2026-11-24 06:33:10] Server 'Animal Mech Combat server' (version 0.8.0) running on UDP port 7777: ruleset standard_match, map crater_town, up to 8 players
    [2026-11-24 06:33:41] Jackson joined in a lion from 203.0.113.5 (1 of 8 players)

Stop it with Ctrl+C.

## Settings

Edit `server.cfg`:

| Setting | What it does | Default |
|---|---|---|
| `SERVER_NAME` | The name players see when they find it on their network | Animal Mech Combat server |
| `PORT` | The UDP port the desktop game connects to | 7777 |
| `BROWSER_PORT` | The TCP port the game in a browser connects to (empty: the same number as `PORT`) | (same as `PORT`) |
| `PASSWORD` | A password players type to join (empty: an open server) | (empty) |
| `MAX_PLAYERS` | How many can play at once, 2 to 8, computer pilots included | 8 |
| `MODE` | `teams` (two teams play rounds) or `ffa` (free-for-all, one timed match per map) | teams |
| `RULES` | `standard`, `hardcore` (no HUD, cockpit only, tougher damage) or `arcade` (no part damage or ammo limits) | standard |
| `MAPS` | The maps to rotate through, comma-separated (`mesa_basin,crater_town,cliff_falls`), or `all` | all |
| `ROTATION` | `in_order`, `shuffle`, or `vote` (pilots vote between 3 other maps at the end of each match) | in_order |
| `BEST_OF` | Team mode: rounds per map, 1, 3, 5, 7 or 9 | 5 |
| `ROUND_TIME` | Seconds per round (teams) or per match (free-for-all): 120, 180, 300, 480, 600 or 900 | 300 |
| `LIVES` | Team mode: `one` per round, or `respawn` (the round goes to the team with more kills on time) | one |
| `TEAMS` | Team mode: `auto` (kept level) or `choose` (pilots pick a team between rounds) | auto |
| `FRIENDLY_FIRE` | `on` or `off` | off |
| `BOTS` | `on`: computer pilots fill empty seats while at least one person plays, and leave as people join | off |
| `BOT_LEVEL` | `easy`, `normal` or `hard` | normal |
| `LAN` | `on`: answers LAN scans. `off`: found by address only | on |
| `IDLE_KICK` | Kicks a pilot who does nothing for this many seconds while their mech is in play: 0 (never), 120, 300 or 600 | 300 |
| `WEB_PORT` | The TCP port of the web site: the browser game and the status page (0 turns it off) | 7878 |
| `WEB_BIND` | Which network the web page listens on: `*` for all, `127.0.0.1` for this machine only | * |
| `ADMIN_PASSWORD` | Password for the web page's admin controls (empty turns them off) | (empty) |
| `WEAPON_UPGRADES` | `on`: pilots fight with the weapon upgrades they've earned on this server. `off`: everyone uses plain weapons (XP still counts) | on |
| `DATA_DIR` | Where the weapon XP is kept (empty: the `data` folder next to `run_server.sh`) | (empty) |

`official.cfg` holds the settings the official server runs with: copy it over `server.cfg` to run the same.

An older `server.cfg` with `MAP` and `RULESET` (and none of the settings above) still works as before: one map, that ruleset.

You can also give any of these as options, which win over `server.cfg`: `./run_server.sh --port=7800 --maps=mesa_basin`. The server program takes the same options on its own too (`--server-name=`, `--port=`, `--max-players=`, `--mode=`, `--rules=`, `--maps=`, `--rotation=`, `--best-of=`, `--round-time=`, `--lives=`, `--teams=`, `--friendly-fire=`, `--guns=loot|standard`, `--bots=`, `--bot-level=`, `--lan=`, `--idle-kick=`, the older `--map=` and `--ruleset=`, `--web-port=`, `--web-bind=`, `--browser-port=`, `--weapon-upgrades=on|off`, `--data-dir=`, and `--web-root=` for a browser game kept somewhere other than `play/`; the admin password comes from the `AMC_ADMIN_PASSWORD` environment variable and the game password from `AMC_GAME_PASSWORD`, which `run_server.sh` sets, so they never show in the process list).

## Play in a web browser

The package has the game built for web browsers in `play/`, and the server serves it: players open `http://<server address>:7878` in Chrome, Edge or Firefox on a computer, and play. The main menu's **Join** button joins this server. Practice against computer pilots and the test range work in the browser too; hosting a match and searching the local network don't (a browser can't do either).

The first visit downloads about 12 MB. The browser keeps it, so later visits only check it hasn't changed and start straight away. After you update the server, players get the new version the next time they open the page.

Browser players join over TCP on the game port's number (7777), or on `BROWSER_PORT` if you set it: browsers can't use UDP. The page finds out the port from the server by itself. They play alongside players in the desktop game. The status page marks them "(browser)".

### HTTPS (recommended): controllers, and no "Not secure"

Browsers only give a page served over HTTPS everything the game uses. Over plain HTTP the game still runs, plays and has sound, but game controllers don't work, and the browser marks the page "Not secure". If you have Caddy (or nginx) on the machine with a domain name, put the game behind it.

With Caddy, add a site to the Caddyfile (usually `/etc/caddy/Caddyfile`) that sends `/ws` to the browser port and everything else to the web port. With the ports set to `WEB_PORT=19001`, `BROWSER_PORT=19002`:

    mech.example.com {
        reverse_proxy /ws 127.0.0.1:19002
        reverse_proxy 127.0.0.1:19001
    }

then `sudo systemctl reload caddy`. Players open `https://mech.example.com`. `mech.example.com` needs a DNS record pointing at your address, like your other sites. If you'd rather not add one, use your existing domain on a port of its own, `example.com:19443 { ... }` (the same two lines inside), forward TCP 19443 on the router, and players open `https://example.com:19443`.

The game sees it was loaded over HTTPS and joins through the same address at `/ws`, so browsers no longer need TCP 19001 or 19002 forwarded on the router (Caddy reaches them on the machine itself); you can close those. Desktop players still need the UDP port.

## The status page

Open `http://<server address>:7878/admin` in any browser, on a computer or a phone. It shows, updating every 2 seconds:

- the server's name, version and how long it's been up
- the map, the rules, where the match is (waiting, in play, round over) and the time left
- who's playing: their mech, team, kills, deaths, health, ping and address (and whether they're in a browser)
- team round wins, and the server log as it happens

Set `ADMIN_PASSWORD` in `server.cfg` to turn on the admin controls. Type the password into the page to unlock them: then you can **kick** a player (with a reason they see; they can rejoin) and **restart the match** (scores reset and everyone goes back to waiting). An address that gets the password wrong 5 times is locked out for a minute. **Download XP backup** saves a copy of everyone's weapon XP.

The page is plain HTTP, so the admin password crosses the network unencrypted. On a home network that's usually fine. On a VPS, either open the web port only to your own address, or keep it private and reach it through an SSH tunnel:

    # in server.cfg: WEB_BIND=127.0.0.1
    ssh -L 7878:127.0.0.1:7878 you@your-server     # then open http://localhost:7878/admin

or put it behind an HTTPS reverse proxy (see "HTTPS" above).

## Let players in

Open the ports in the machine's firewall, and in your cloud provider's firewall or security group if it has one. For example, with `ufw`:

    sudo ufw allow 7777/udp      # the desktop game
    sudo ufw allow 7777/tcp      # the game in a web browser
    sudo ufw allow 7878/tcp      # the web site: the browser game and the status page

On a home network, also forward these on your router to the server machine: UDP 7777, TCP 7777 and TCP 7878.

All three can be other numbers. For example, to use TCP 9001 for the web site, TCP 9002 for browsers joining and UDP 9003 for the desktop game, set in `server.cfg`:

    WEB_PORT=9001
    BROWSER_PORT=9002
    PORT=9003

Players then open `http://<server address>:9001`, and desktop players join `<server address>:9003`.

Players join from the main menu with **Join by address**: the server's address, or `address:port` if you changed the port. Players on the same network as the server also find it in the menu's server list without typing anything (that uses UDP port 7778).

## Keep it running (systemd)

To start the server when the machine boots and restart it if it ever stops:

    sudo useradd --system --home /opt/animalmech --shell /usr/sbin/nologin animalmech
    sudo mkdir -p /opt/animalmech
    sudo cp -r ./* /opt/animalmech/
    sudo chown -R animalmech:animalmech /opt/animalmech
    sudo cp animalmech-server.service /etc/systemd/system/
    sudo systemctl daemon-reload
    sudo systemctl enable --now animalmech-server

Then:

- Logs: `journalctl -u animalmech-server -f`
- After changing `server.cfg`: `sudo systemctl restart animalmech-server`
- Stop it: `sudo systemctl stop animalmech-server`

To update, stop the service, copy the new version's files over `/opt/animalmech` (keep your `server.cfg` and the `data` folder), and start it again. `run_server.sh` uses the newest `AnimalMechCombat-server-*.x86_64` in the folder.

## Weapon XP

Guns earn XP on the server for kills and assists, and each level lets a pilot pick an upgrade. The server keeps everyone's XP in `data/xp.json` (or `DATA_DIR`), filed under a hash of each player's key, never the key itself. The first save each day also puts a copy in `data/backups/xp-<date>.json`; copies older than 14 days are deleted. The status page's **Download XP backup** button gives you the current file at any time.

The server must be able to write to that folder. If the log says **"Could not save weapon XP"**, give the service's user the folder: `sudo mkdir -p /opt/animalmech/data && sudo chown -R animalmech /opt/animalmech/data` (use your own user name if you run it yourself in `screen`).

To restore a backup, stop the server, copy the backup over `data/xp.json`, and start it again.

## Gun lockers

With `GUNS=loot` (the default), pilots find guns after each match and keep them in a locker on this server. `GUNS=standard` turns that off: everyone picks from the same guns. The lockers are in `data/locker.json` (or `DATA_DIR`) with a copy in `data/backups/locker-<date>.json` each day, kept for 14 days. Back it up and restore it the same way as `xp.json`.

## Troubleshooting

- **"Is UDP port 7777 already in use?"**: another server (or another copy of this one) is using the port. Stop it or pick another `PORT`.
- **The browser game loads but can't join**: TCP 7777 (or your `BROWSER_PORT`) isn't open all the way (the web page uses 7878, but joining uses the other port).
- **Players can't connect**: check UDP 7777 is open all the way (the machine's firewall, the provider's firewall, and your router on a home network), and that they're typing the server's public address.
- **"Different game version" or "Balance version mismatch"**: the player's game and the server are different versions. Update whichever is older.
