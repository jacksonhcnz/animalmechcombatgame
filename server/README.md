# Animal Mech Combat dedicated server (Linux)

A server that runs on a Linux machine (a home server, a VPS) and hosts matches without playing in them. It has no window and no sound, and players join it from the normal game.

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
| `PORT` | The UDP port players connect to | 7777 |
| `MAX_PLAYERS` | How many can join, 2 to 8 | 8 |
| `MAP` | `field`, `canyon`, `archipelago`, `mesa_basin` or `crater_town` | crater_town |
| `RULESET` | `standard`, `standard_match` (rounds), `arcade`, `hardcore` or `practice` | standard_match |

| `WEB_PORT` | The TCP port of the web page (0 turns it off) | 8080 |
| `WEB_BIND` | Which network the web page listens on: `*` for all, `127.0.0.1` for this machine only | * |
| `ADMIN_PASSWORD` | Password for the web page's admin controls (empty turns them off) | (empty) |

You can also give any of these as options, which win over `server.cfg`: `./run_server.sh --port=7800 --map=canyon`. The server program takes the same options on its own too (`--server-name=`, `--port=`, `--max-players=`, `--map=`, `--ruleset=`, `--web-port=`, `--web-bind=`; the admin password comes from the `AMC_ADMIN_PASSWORD` environment variable, which `run_server.sh` sets, so it never shows in the process list).

## The web page

Open `http://<server address>:8080` in any browser, on a computer or a phone. It shows, updating every 2 seconds:

- the server's name, version and how long it's been up
- the map, the rules, where the match is (waiting, in play, round over) and the time left
- who's playing: their mech, team, kills, deaths, health, ping and address
- team round wins, and the server log as it happens

Set `ADMIN_PASSWORD` in `server.cfg` to turn on the admin controls. Type the password into the page to unlock them: then you can **kick** a player (with a reason they see; they can rejoin) and **restart the match** (scores reset and everyone goes back to waiting). An address that gets the password wrong 5 times is locked out for a minute.

The page is plain HTTP, so the admin password crosses the network unencrypted. On a home network that's usually fine. On a VPS, either open the web port only to your own address, or keep it private and reach it through an SSH tunnel:

    # in server.cfg: WEB_BIND=127.0.0.1
    ssh -L 8080:127.0.0.1:8080 you@your-server     # then open http://localhost:8080

or put it behind an HTTPS reverse proxy (Caddy, nginx) with `WEB_BIND=127.0.0.1`.

## Let players in

Open the port for UDP (not TCP) in the machine's firewall, and in your cloud provider's firewall or security group if it has one. For example, with `ufw`:

    sudo ufw allow 7777/udp
    sudo ufw allow 8080/tcp      # the web page, if you want to see it from elsewhere

On a home network, also forward UDP 7777 on your router to the server machine.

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

To update, stop the service, copy the new version's files over `/opt/animalmech` (keep your `server.cfg`), and start it again. `run_server.sh` uses the newest `AnimalMechCombat-server-*.x86_64` in the folder.

## Troubleshooting

- **"Is UDP port 7777 already in use?"**: another server (or another copy of this one) is using the port. Stop it or pick another `PORT`.
- **Players can't connect**: check UDP 7777 is open all the way (the machine's firewall, the provider's firewall, and your router on a home network), and that they're typing the server's public address.
- **"Different game version" or "Balance version mismatch"**: the player's game and the server are different versions. Update whichever is older.
