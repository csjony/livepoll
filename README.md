# Livepoll

Livepoll runs live audience polls. A presenter types a question, puts the six-letter code on a slide, and watches the bars move as people vote from their phones. No accounts, no app to install, and no page refreshes: every vote reaches every screen in milliseconds over Phoenix LiveView.

- **Elixir and Phoenix 1.8** with **LiveView** for every page (server-rendered, live over a WebSocket)
- **PostgreSQL** through Ecto, with constraints that keep one vote per person
- **Phoenix PubSub and Presence** for live results and a "watching now" count that work across a cluster
- No JavaScript build step: the browser loads the Phoenix and LiveView clients as ES modules straight from the packages

> Portfolio project, built with AI-assisted engineering.

## Demo

**[Open the live app](https://livepoll-demo.onrender.com/)**: runs on a free server that sleeps when idle, so the first visit can take about a minute. The data is made up and resets when it restarts.

**[See Livepoll in action](https://csjony.github.io/livepoll/)**: screenshots taken on every push (a vote from a phone landing on the presenter screen), and a link to the live app once it is hosted.

[![The presenter screen with live results](https://csjony.github.io/livepoll/shots/presenter.png)](https://csjony.github.io/livepoll/)

## How it works

| Page | Who | What happens |
|---|---|---|
| `/` | anyone | Write a question and 2 to 6 options, or join with a code |
| `/p/ABC234` | audience | Tap an option; results appear after you vote and keep moving |
| `/present/<secret>` | presenter | Join code, live results, people watching, close, reopen or clear |

- **One vote per person.** Each browser gets a random voter id in its signed session cookie. A unique index on `(poll_id, voter_id)` makes the database the referee, so double taps, two tabs or a reload still count once. Voting is an upsert: it changes the vote when the poll allows changes, and does nothing otherwise.
- **Live everywhere.** A vote, close, reopen or reset broadcasts on the poll's PubSub topic, and every LiveView on it re-renders only what changed. Because PubSub and Presence are distributed, this keeps working when the app runs on several nodes (`DNS_CLUSTER_QUERY` joins them).
- **Who's watching.** Audience pages register with Phoenix Presence; the presenter sees the count update as people join and leave.
- **Codes people can read out.** Join codes leave out 0/O and 1/I/L. The presenter link holds a separate 32-character secret, so knowing the code doesn't let anyone close the poll.
- **Safe defaults.** CSRF protection, a strict Content Security Policy, and `robots.txt` keeps presenter pages out of search engines.

## Run it

Needs Elixir 1.18+ and PostgreSQL.

```bash
mix setup            # deps, database, a demo poll
mix phx.server       # http://localhost:4000
```

## Tests

```bash
mix test
```

The suite covers the poll rules (validation, one vote each, changing a vote, closed polls, options from another poll, 40 people voting at once), and the LiveViews end to end: creating and joining a poll, a vote appearing on the presenter's screen, the presence count, closing and reopening for everyone watching, and keeping one vote across reloads of the same browser. CI runs it against PostgreSQL, checks formatting and warnings, then builds the release image and checks it migrates and serves.

## Deploy

The Dockerfile builds an Elixir release. The server migrates on start, then serves:

```bash
docker build -t livepoll .
docker run -p 4000:4000 -e DATABASE_URL=ecto://… -e SECRET_KEY_BASE=… -e PHX_HOST=polls.example.com livepoll
```

With `LIVEPOLL_DEMO=1` it also recreates a demo poll (code `TEAM24`) at every start, and the home page links to it. On Render, `PORT` and `RENDER_EXTERNAL_HOSTNAME` are picked up automatically; with a Neon database, set `NEON_URL` (the project's connection string) and `DEMO_DB`, and the app connects over TLS.

`SECRET_KEY_BASE` comes from `mix phx.gen.secret`. For several instances behind a load balancer, set `DNS_CLUSTER_QUERY` so the nodes find each other and share PubSub and Presence.

## Layout

```
lib/livepoll/polls.ex          polls, votes, results, broadcasts
lib/livepoll/polls/            Ecto schemas
lib/livepoll/demo.ex           the public demo's sample poll
lib/livepoll_web/live/         HomeLive, VoteLive, PresentLive
lib/livepoll_web/voter_id.ex   voter id in the session and on the socket
priv/repo/migrations/          tables and unique indexes
test/                          context and LiveView tests
```

## License

MIT
