# Livepoll

Livepoll runs live sessions for meetings, classes and talks: multiple-choice polls, 1 to 5 ratings, word clouds and audience Q&A. The presenter puts a six-letter code on the screen, people join from their phones, and every answer, upvote and reaction reaches every screen in milliseconds over Phoenix LiveView. No accounts, no app to install, no page refreshes.

- **Elixir and Phoenix 1.8** with **LiveView** for every page (server-rendered, live over a WebSocket)
- **PostgreSQL** through Ecto, with unique indexes and upserts that keep one answer per person
- **Phoenix PubSub and Presence** for live results and a "watching" count that work across a cluster
- A **GenServer** that plays a small made-up audience in the public demo
- No JavaScript build step: the browser loads the Phoenix and LiveView clients as ES modules straight from the packages

> Portfolio project, built with AI-assisted engineering.

## Demo

**[Open the live app](https://livepoll-demo.onrender.com/)**: runs on a free server that sleeps when idle, so the first visit can take about a minute. It opens on a made-up company all-hands; open the presenter screen, then join from your phone with code `TEAM24`. The data resets when the server restarts.

**[See Livepoll in action](https://csjony.github.io/livepoll/)**: screenshots taken on every push, with a phone answering and the presenter screen updating.

[![The presenter console with live results, audience Q&A and reactions](https://csjony.github.io/livepoll/shots/presenter.png)](https://csjony.github.io/livepoll/)

## What it does

| Page | Who | What happens |
|---|---|---|
| `/` | anyone | Join with a code, or start a session from a template (all-hands, team retro, workshop check-in, blank) |
| `/p/ABC234` | audience | Answer the question on screen, see the results (if the presenter allows), ask and upvote questions, send reactions |
| `/present/<secret>` | presenter | The deck of questions, live results, audience Q&A, close or reopen answers, hide results on phones, edit the deck, export CSV |
| `/present/<secret>/export.csv` | presenter | Every question's results and the Q&A as a spreadsheet |

**Question kinds**

- **Multiple choice**: two to six options, bars with percentages and the leading option highlighted.
- **Rating 1 to 5**: the average, and a column per rating.
- **Word cloud**: up to three short answers each, grouped regardless of case and sized by how often they come up.

**Running a session**

- The audience follows the presenter: move with Next and Previous, the arrow keys or a click on the deck, and every phone shows the new question.
- Close answers on a question, reopen it, or clear its answers (after a confirmation).
- Choose whether people see the results on their phones after answering.
- Add, edit, reorder and delete questions while presenting. Editing a question keeps its answers unless its kind or options change.
- Audience Q&A: people ask (named or anonymous) and upvote; the presenter marks questions answered or hides them. One person can ask three questions a minute.
- Reactions (👍 👏 ❤️ 😂 🎉 🤔) float up over the results on the big screen.
- Focus view hides the side panels for projecting.

## How it works

- **One answer per person.** Each browser gets a random voter id in its signed session cookie. A unique index on `(question_id, voter_id)` makes the database the referee, so double taps, two tabs or a reload still count once. Answering is an upsert: it changes the answer when the question allows that, and does nothing otherwise. A test has 40 people answering at once.
- **Live everywhere.** Every change broadcasts on the session's PubSub topic (`{:deck, poll}`, `{:results, id, results}`, `:asks`, `{:reaction, emoji}`), and every LiveView on it re-renders only what changed. Reactions use a LiveView stream capped at the last 16, so the presenter page never grows.
- **Who's watching.** Audience pages register with Phoenix Presence; the presenter sees the count change as people join and leave.
- **Codes people can read out.** Join codes leave out 0/O and 1/I/L. The presenter link holds a separate 32-character secret, so knowing the code doesn't let anyone run the session.
- **Safe defaults.** CSRF protection, a strict Content Security Policy, spreadsheet formulas defused in the CSV export, and `robots.txt` keeps presenter pages out of search engines.
- **A live demo that moves.** With `LIVEPOLL_DEMO=1` the server recreates the demo session at every start, and `Livepoll.Demo.Crowd` (a GenServer) answers the question on screen every few seconds, upvotes and reacts, so a visitor sees the screens move. It stops at 60 answers a question; `LIVEPOLL_CROWD=0` turns it off.

## Run it

Needs Elixir 1.18+ and PostgreSQL.

```bash
mix setup            # deps, database, a demo session
mix phx.server       # http://localhost:4000
```

## Tests

```bash
mix test
```

The suite covers the rules (templates, validation, one answer each, changing an answer, closed questions, options from another question, ratings and averages, word grouping and limits, Q&A ordering, upvotes and the rate limit, editing that keeps or clears answers, 40 people answering at once) and the LiveViews end to end: starting from a template, joining, an answer appearing on the presenter's screen, the audience following the deck by button and by arrow key, closing answers for everyone, hiding results on phones, adding and editing questions live, Q&A from ask to answered, reactions, and the CSV export. CI runs it against PostgreSQL, checks formatting and warnings, then builds the release image and checks it migrates and serves.

## Deploy

The Dockerfile builds an Elixir release. The server migrates on start, then serves:

```bash
docker build -t livepoll .
docker run -p 4000:4000 -e DATABASE_URL=ecto://… -e SECRET_KEY_BASE=… -e PHX_HOST=polls.example.com livepoll
```

On Render, `PORT` and `RENDER_EXTERNAL_HOSTNAME` are picked up automatically; with a Neon database, set `NEON_URL` (the project's connection string) and `DEMO_DB`, and the app connects over TLS. `SECRET_KEY_BASE` comes from `mix phx.gen.secret`. For several instances behind a load balancer, set `DNS_CLUSTER_QUERY` so the nodes find each other and share PubSub and Presence.

## Layout

```
lib/livepoll/polls.ex          sessions, questions, answers, results, Q&A, reactions, broadcasts
lib/livepoll/polls/            Ecto schemas: Poll (session), Question, Option, Vote, Answer, Ask
lib/livepoll/templates.ex      ready-made decks
lib/livepoll/demo.ex           the public demo's sample session
lib/livepoll/demo/crowd.ex     the demo's made-up audience
lib/livepoll_web/live/         HomeLive, VoteLive (audience), PresentLive (presenter)
lib/livepoll_web/controllers/  CSV export, health check
priv/repo/migrations/          tables, unique indexes, and the move from polls to sessions
test/                          context and LiveView tests
```

## License

MIT
