<div align="center">

# Livepoll

**Live audience polls, ratings, word clouds and Q&A in Elixir and Phoenix LiveView: every vote reaches every screen in milliseconds.**

<p><a href="https://csjony.github.io/livepoll/"><img alt="Demo: opens now" src="https://img.shields.io/badge/Demo-opens%20now-0f766e?style=for-the-badge"></a>
<a href="https://livepoll-demo.onrender.com/"><img alt="Live app: may take a minute to wake" src="https://img.shields.io/badge/Live%20app-may%20take%20a%20minute%20to%20wake-1e293b?style=for-the-badge"></a></p>

<p><a href="https://github.com/csjony/livepoll/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/csjony/livepoll/actions/workflows/ci.yml/badge.svg"></a>
<a href="https://github.com/csjony/livepoll/actions/workflows/pages.yml"><img alt="Demo site build" src="https://github.com/csjony/livepoll/actions/workflows/pages.yml/badge.svg"></a><br>
<img alt="Elixir" src="https://img.shields.io/badge/Elixir-4B275F?style=flat-square&logo=elixir&logoColor=white">
<img alt="Phoenix 1.8" src="https://img.shields.io/badge/Phoenix%201.8-FD4F00?style=flat-square&logo=phoenixframework&logoColor=white">
<img alt="LiveView" src="https://img.shields.io/badge/LiveView-FD4F00?style=flat-square">
<img alt="PostgreSQL" src="https://img.shields.io/badge/PostgreSQL-4169E1?style=flat-square&logo=postgresql&logoColor=white">
<img alt="license MIT" src="https://img.shields.io/badge/license%20MIT-64748b?style=flat-square"></p>

</div>

> Portfolio project, built with AI-assisted engineering.

![A hall with a big screen and a phone: a vote moves the bars, a word joins the cloud, a new question gets answers](docs/walkthrough.gif)

The demo opens at once: it plays the app's screens in your browser with a made-up audience of 40. The live app runs on a free server that sleeps when idle, so its first visit can take about a minute.

## For reviewers

**What it shows, in 30 seconds**

- Real-time without a JavaScript build: LiveView pages, PubSub broadcasts and Presence for the 'watching' count, all of which work across a cluster.
- Data integrity under load: unique indexes, upserts and row locks keep one answer per person, count every upvote and let nothing in after "close answers". Tests fire 200 answers and 60 upvotes at the same moment over real connections.
- OTP in practice: partitioned GenServers count answers for the whole room, so 200 votes in a second don't become 200 redraws on every phone.
- LiveView tests that drive the presenter and voter pages.

**Code worth reading**

| File | Why |
| --- | --- |
| [`lib/livepoll/polls.ex`](lib/livepoll/polls.ex) | The context: sessions, answers, upserts and PubSub broadcasts |
| [`lib/livepoll/polls/tally.ex`](lib/livepoll/polls/tally.ex) | Counting once for everyone, in order, on every node |
| [`lib/livepoll_web/live/present_live.ex`](lib/livepoll_web/live/present_live.ex) | The presenter screen and its live updates |
| [`lib/livepoll_web/live/vote_live.ex`](lib/livepoll_web/live/vote_live.ex) | The phone voting page |
| [`lib/livepoll/demo/crowd.ex`](lib/livepoll/demo/crowd.ex) | A GenServer that plays the demo audience |
| [`test/livepoll/together_test.exs`](test/livepoll/together_test.exs) | A room that taps at the same moment |
| [`test/livepoll/polls_test.exs`](test/livepoll/polls_test.exs) | Tests for the context |

## Demo

**[Open the hall](https://csjony.github.io/livepoll/)**: a big screen, a phone and forty seats. Vote on the phone and the screen moves; write your own question and the room answers it. It opens on a made-up company all-hands, and you can switch to a team retro or a workshop.

This page needs no server. [`demo/room.js`](demo/room.js) plays the same rules and the same markup in the browser, and [a check in CI](.github/scripts/hall.mjs) opens it next to the real server and compares the deck, the results and the Q&A word for word.

**[Open the live app](https://livepoll-demo.onrender.com/)**: the Elixir server itself, between real phones. Open the presenter screen, then join from your phone with code `TEAM24`. The data resets when the server restarts.

[![The hall: a vote from the phone lands on the big screen](https://csjony.github.io/livepoll/shots/hall.png)](https://csjony.github.io/livepoll/)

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
- **Word cloud**: up to three short answers each, grouped regardless of case and sized by how often they come up. The presenter can press a word to take it off the screen, and bring it back.

**Running a session**

- The audience follows the presenter: move with Next and Previous, the arrow keys or a click on the deck, and every phone shows the new question.
- Close answers on a question, reopen it, or clear its answers (after a confirmation).
- Choose whether people see the results on their phones after answering.
- Add, edit, reorder and delete questions while presenting. Editing a question keeps its answers, and an option keeps its votes wherever it moves; rewording an option clears only its own.
- Audience Q&A: people ask (named or anonymous) and upvote; the presenter marks questions answered or hides them. One person can ask three questions a minute.
- Reactions (👍 👏 ❤️ 😂 🎉 🤔) float up over the results on the big screen.
- Focus view hides the side panels for projecting.

## How it works

- **One answer per person.** Each browser gets a random voter id in its signed session cookie. A unique index on `(question_id, voter_id)` makes the database the referee, so double taps, two tabs or a reload still count once. Answering is an upsert: it changes the answer when the question allows that, and does nothing otherwise. Adding an answer holds a shared lock on the question, so the room answers side by side, but "close answers" waits for the ones on their way in and nothing is added after it.
- **Live everywhere.** Every change is broadcast on the session's PubSub topic, and every LiveView on it re-renders only what changed. Reactions and the watching count go on a second topic that only the presenter hears.
- **Counted once, in order.** An answer only announces "this question changed". A [tally process](lib/livepoll/polls/tally.ex) waits 100 ms for more, counts once and sends the result to everyone on its node, so a burst of votes costs a few queries instead of one per person, and the last number every screen shows is the final one. Reactions use a LiveView stream capped at the last 16, so the presenter page never grows.
- **Who's watching.** Audience pages register with Phoenix Presence; the presenter sees the count change as people join and leave.
- **Codes people can read out.** Join codes leave out 0/O and 1/I/L. The presenter link holds a separate 32-character secret, so knowing the code doesn't let anyone run the session, and that link is kept out of the request log.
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

The suite covers the rules (templates, validation, one answer each, changing an answer, closed questions, options from another question, ratings and averages, word grouping and limits, Q&A ordering, upvotes and the rate limit, editing that keeps or clears answers, taking words off the cloud), the same rules when a whole room taps at once over separate connections, and the LiveViews end to end: starting from a template, joining, an answer appearing on the presenter's screen, the audience following the deck by button and by arrow key, closing answers for everyone, hiding results on phones, adding and editing questions live, Q&A from ask to answered, reactions, and the CSV export. CI runs it against PostgreSQL, checks formatting and warnings, then builds the release image and checks it migrates and serves.

## Deploy

The Dockerfile builds an Elixir release. The server migrates on start, then serves:

```bash
docker build -t livepoll .
docker run -p 4000:4000 -e DATABASE_URL=ecto://… -e SECRET_KEY_BASE=… -e PHX_HOST=polls.example.com livepoll
```

On Render, `PORT` and `RENDER_EXTERNAL_HOSTNAME` are picked up automatically; with a Neon database, set `NEON_URL` (the project's connection string) and `DEMO_DB`, and the app connects over TLS. `SECRET_KEY_BASE` comes from `mix phx.gen.secret`. For several instances behind a load balancer, set `DNS_CLUSTER_QUERY` so the nodes find each other and share PubSub and Presence.

## Known limits

- One answer per person means one per browser. A private window counts as someone new, which is fine for a show of hands in a meeting and not for a vote that decides something; that needs an invitation or a sign-in per person.
- Anyone who can open the site can start a session. Before opening it to the internet for real use, I would put a limit on that per address at the load balancer, and delete sessions after a set time.

## Layout

```
lib/livepoll/polls.ex          sessions, questions, answers, results, Q&A, reactions, broadcasts
lib/livepoll/polls/tally.ex    counts answers once for the whole room
lib/livepoll/polls/            Ecto schemas: Poll (session), Question, Option, Vote, Answer, Ask
lib/livepoll/templates.ex      ready-made decks
lib/livepoll/demo.ex           the public demo's sample session
lib/livepoll/demo/crowd.ex     the demo's made-up audience
lib/livepoll_web/live/         HomeLive, VoteLive (audience), PresentLive (presenter)
lib/livepoll_web/controllers/  CSV export, health check
priv/repo/migrations/          tables, unique indexes, and the move from polls to sessions
demo/                          the page that opens without the server
test/                          context and LiveView tests
```

## License

MIT
