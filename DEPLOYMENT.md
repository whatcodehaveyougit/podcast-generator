# Deployment: echo-dash

Daily SEO News is made on **echo-dash**, the always-on Ubuntu server on the tailnet, so it no longer needs the Mac to be awake. The Mac still makes the podcasts that need it, such as the Echo3 Weekly Report (made by the site analytics job), and any podcast run by hand.

echo-dash also builds the combined feed (`all/feed.xml`) and `status.json` for every podcast, from its own podcasts and from what the Mac sends it. So the phone feed and AdminApp's Podcasts page stay up to date whichever machine made an episode.

## What runs where

| | Mac | echo-dash |
| --- | --- | --- |
| Makes | Every podcast not listed under `audio.cloud.hub.podcasts` in the Mac's `settings.json` (Echo3 Weekly Report, google-search, search-updates) | The podcasts listed there (`daily-seo-news`) |
| Schedule | launchd agents in `~/Library/LaunchAgents/` | systemd user timers of the `podcast` user |
| Builds | Its own podcasts' feeds | The combined feed and `status.json` for every podcast |
| Claude | Your normal Claude Code login | Claude Code 2.1 in `~podcast/.local/bin/claude`, logged in with a token from `claude setup-token` |
| Gemini key | macOS keychain, service `podcast-digest-gemini` | `GEMINI_API_KEY` in `~podcast/.config/podcast-digest.env` |
| Backup voices | macOS `say` | None: if Gemini fails, the digest and news page are still made, but there is no audio that day |

## The server

- **Machine:** Ubuntu 24.04, 1 CPU, 2 GB memory plus a 2 GB swap file (`/swapfile`), reached as `echo-dash` on the tailnet.
- **User:** `podcast`, a normal user with no sudo. Everything runs as this user. Lingering is on (`loginctl enable-linger podcast`), so its timers run without anyone logged in. The Mac connects as `podcast@echo-dash` with the same SSH keys as root.
- **Packages:** `ffmpeg`, `poppler-utils` (for `pdftotext`) and `librsvg2-bin` (for the cover art), from apt. Claude Code came from the official installer (`curl -fsSL https://claude.ai/install.sh | bash`, run as `podcast`) and updates itself.

### Folders

```
/opt/podcast-tool/                     the project, owned by podcast
  USER.md                              copied from the Mac
  context/                             copies of any context_files in the Mac's settings.json (none at present: each podcast reads its own mission-statement.md)
  sources/daily-seo-news/              copied from the Mac (podcast.md, config.json, resources.md, mission-statement.md)
  podcast-digest/
    podcast                            the script, copied from the Mac
    artwork.svg
    settings.json                      the server's own settings (not copied from the Mac)
    public -> /srv/podcast-digest      the feed folder
    podcasts/daily-seo-news/           state, notes, digests and scripts: made here, the server's own
    podcasts/<Mac podcast>/            config.json, state.json and hub.json, sent by the Mac for status.json
    logs/run-daily-seo-news.log        each scheduled run's output
/srv/podcast-digest/                   the feeds, episodes, news pages and status.json, owned by podcast
~podcast/.config/podcast-digest.env    CLAUDE_CODE_OAUTH_TOKEN and GEMINI_API_KEY (mode 600)
~podcast/.config/systemd/user/         podcast-run-<name>.service and .timer
~podcast/backup/                       a copy of /srv/podcast-digest from before the move
```

`tailscale serve --bg --https=8445 /srv/podcast-digest` publishes the feed folder on the tailnet only, at `https://echo-dash.tail88e80f.ts.net:8445`. That was set up before the move and is unchanged.

## How the two machines share the feed

The Mac's `settings.json` has `audio.cloud.hub`:

```json
"hub": {
  "ssh": "podcast@echo-dash",
  "root": "/opt/podcast-tool/podcast-digest",
  "podcasts": ["daily-seo-news"]
}
```

With `hub` set, whenever the Mac updates its feeds it:

1. sends each of **its own** podcasts (every podcast not in `hub.podcasts`) to echo-dash: the feed, `titles.json`, episodes and news pages to `/srv/podcast-digest/<name>/`, and `config.json`, `state.json` and `hub.json` to `/opt/podcast-tool/podcast-digest/podcasts/<name>/`. `hub.json` holds what only the Mac knows: the podcast's schedule, its mission and any run in progress;
2. runs `podcast status` on echo-dash, which rebuilds `all/feed.xml` and `status.json` from everything it has.

The Mac never sends a podcast listed in `hub.podcasts`, and echo-dash never touches the Mac's podcasts except to read them. Each copy only deletes files inside its own podcast's folder, so neither machine can remove the other's episodes.

## The schedule

Each server podcast's `sources/<name>/config.json` sets when it is made and what each episode covers (see "Scheduled podcasts" in the README). Daily SEO News is made Monday to Friday at 09:00 UK time and covers the previous day, with Monday's episode covering Friday to Sunday.

`podcast schedule <name>` turns that into a systemd timer on echo-dash (`OnCalendar=Mon,Tue,Wed,Thu,Fri *-*-* 09:00:00 Europe/London`, `Persistent=true`, so a run missed while the server was down happens when it comes back). On the Mac, the same command writes a launchd agent instead.

## Everyday tasks

All from the Mac, in this folder.

**Change a server podcast's sources, schedule or the script:** edit the files here, then

```
deploy/push-to-echo-dash.sh
```

It copies the script, `USER.md`, the context files, and each server podcast's sources folder, `config.json` and `profile.md`, then re-runs `podcast schedule` on the server. It never touches the server's state, notes, digests or episodes. Run `/generate-podcast` here first if you changed `resources.md` or `podcast.md`, so `config.json` matches.

**Check the next run:**

```
ssh podcast@echo-dash 'systemctl --user list-timers'
```

**Read the log of the last run:**

```
ssh podcast@echo-dash 'tail -50 /opt/podcast-tool/podcast-digest/logs/run-daily-seo-news.log'
```

**Make an episode now:**

```
ssh podcast@echo-dash 'systemctl --user start --no-block podcast-run-daily-seo-news.service'
```

**Run any other command on the server**, such as `voice` or `rescreen`:

```
ssh podcast@echo-dash 'cd /opt/podcast-tool && set -a && . ~/.config/podcast-digest.env && set +a && PATH=~/.local/bin:$PATH podcast-digest/podcast voice daily-seo-news'
```

## Keys

Both live in `~podcast/.config/podcast-digest.env` (mode 600), never in the repo or in `settings.json`.

- **Claude:** `CLAUDE_CODE_OAUTH_TOKEN`, made by `claude setup-token` on the Mac. It uses your Max plan and lasts about a year. To renew or replace it, run `claude setup-token`, then `deploy/set-claude-token.sh` and paste the new token: it stores it and checks Claude answers. When it expires, runs stop at the canary step and the log says Claude did not answer. If the server is ever compromised, revoke the token in your Claude account settings.
- **Gemini:** `GEMINI_API_KEY`, copied from the Mac's keychain. To replace it:

  ```
  security find-generic-password -s podcast-digest-gemini -w | ssh podcast@echo-dash 'f=~/.config/podcast-digest.env; k=$(cat); grep -v "^GEMINI_API_KEY=" $f > $f.new; printf "GEMINI_API_KEY=%s\n" "$k" >> $f.new; mv $f.new $f; chmod 600 $f'
  ```

## Moving another podcast to echo-dash

Daily SEO News was moved this way on 3 Dec 2026. The Mac's old launchd agent is kept at `podcast-digest/logs/local.podcast-digest.run.daily-seo-news.plist.retired-2026-12-03`, and the Mac's `podcast-digest/podcasts/daily-seo-news/` is now an old copy: the server's is the live one. The Mac refuses to run a podcast listed in `hub.podcasts`.


1. Give it a `sources/<name>/` folder with a `config.json` that has a `schedule` (template: `sources/_config.example.json`).
2. On the Mac, unload its launchd agent: `launchctl bootout gui/$(id -u)/local.podcast-digest.run.<name>` and delete the plist.
3. Copy its data: `rsync -a podcast-digest/podcasts/<name>/ podcast@echo-dash:/opt/podcast-tool/podcast-digest/podcasts/<name>/`.
4. Add `<name>` to `audio.cloud.hub.podcasts` in the Mac's `settings.json`.
5. Run `deploy/push-to-echo-dash.sh`, then `podcast-digest/podcast status`.

To move one back, reverse it: copy `podcasts/<name>/` and `/srv/podcast-digest/<name>/` back to the Mac, disable the timer (`systemctl --user disable --now podcast-run-<name>.timer` on the server), remove it from `hub.podcasts`, and run `podcast schedule <name>` on the Mac.

## Known limits

- **No backup voices on the server.** If Gemini voicing fails there is no audio that day. The digest and the news page are still saved, and `podcast voice daily-seo-news` re-voices it later.
- **Blocked sources stay blocked.** Search Engine Land refuses the server (403), as it does the Mac. Every other source was tested from echo-dash on 3 Dec 2026 and gave the same text as on the Mac.
- **The Mac's progress is only as fresh as its last copy.** echo-dash shows a Mac podcast's run in progress as of the Mac's last step, which it sends each time it starts one.
