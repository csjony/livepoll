defmodule LivepollWeb.PollLiveTest do
  use LivepollWeb.ConnCase

  alias Livepoll.Polls

  # Presence and PubSub updates arrive a moment after the action.
  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> true
      tries == 0 -> false
      true -> Process.sleep(20) && eventually(fun, tries - 1)
    end
  end

  test "starting a session from a template takes the presenter to their console", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert view
           |> form("#session-form", session: %{title: "x"})
           |> render_change() =~ "should be at least 3 character"

    {:error, {:live_redirect, %{to: "/present/" <> token}}} =
      view
      |> form("#session-form", session: %{title: "Friday sync"}, template: "retro")
      |> render_submit()

    poll = Polls.get_by_token(token)
    assert poll.title == "Friday sync"
    assert length(poll.questions) == 3

    {:ok, _presenter, html} = live(conn, ~p"/present/#{token}")
    assert html =~ "How did this sprint feel?"
    assert html =~ poll.code
  end

  test "joining with a code", %{conn: conn} do
    poll = session_fixture()
    {:ok, view, _html} = live(conn, ~p"/")

    assert {:error, {:live_redirect, %{to: path}}} =
             view |> form("#join-form", code: poll.code) |> render_submit()

    assert path == "/p/#{poll.code}"

    {:ok, view, _html} = live(conn, ~p"/")

    assert view |> form("#join-form", code: "ZZZZZZ") |> render_submit() =~
             "No session has that code"
  end

  test "a vote shows up on the presenter's screen at once", %{conn: conn} do
    poll = session_fixture()
    [lunch, _] = hd(poll.questions).options

    {:ok, presenter, html} = live(conn, ~p"/present/#{poll.presenter_token}")
    assert html =~ "0 votes"

    {:ok, audience, html} = live(build_conn(), ~p"/p/#{poll.code}")
    refute html =~ ~s(id="total")
    assert eventually(fn -> render(presenter) =~ "1 watching" end)

    html = audience |> element("#option-#{lunch.id}") |> render_click()
    assert html =~ "Your answer is in"
    assert html =~ "1 vote"

    settle()
    assert render(presenter) =~ "1 vote"
    assert presenter |> element("#result-#{lunch.id} .count") |> render() =~ "100%"
  end

  test "the same browser keeps one vote across reloads", %{conn: conn} do
    poll = session_fixture()
    [q] = poll.questions
    [lunch, dinner] = q.options
    conn = get(conn, ~p"/p/#{poll.code}")

    {:ok, view, _} = live(conn)
    view |> element("#option-#{lunch.id}") |> render_click()

    {:ok, again, html} = live(recycle(conn), ~p"/p/#{poll.code}")
    assert html =~ "Your answer is in"
    again |> element("#option-#{dinner.id}") |> render_click()

    assert %{total: 1} = Polls.results(q)
  end

  test "the audience follows the presenter through the deck", %{conn: conn} do
    poll =
      session_fixture([
        %{kind: :choice, prompt: "Lunch or dinner?", options: ["Lunch", "Dinner"]},
        %{kind: :scale, prompt: "How was the week?"},
        %{kind: :words, prompt: "One word for Monday?"}
      ])

    {:ok, presenter, _} = live(conn, ~p"/present/#{poll.presenter_token}")
    {:ok, audience, _} = live(build_conn(), ~p"/p/#{poll.code}")

    presenter |> element("#next") |> render_click()
    assert render(audience) =~ "How was the week?"
    html = audience |> element("#rate-4") |> render_click()
    assert html =~ "1 rating"
    settle()
    assert render(presenter) =~ "1 rating"

    render_keydown(presenter, "key", %{"key" => "ArrowRight"})
    assert render(audience) =~ "One word for Monday?"
    audience |> form("#word-form", text: "Rested") |> render_submit()
    settle()
    assert has_element?(presenter, "#cloud", "rested")

    render_keydown(presenter, "key", %{"key" => "ArrowLeft"})
    assert render(audience) =~ "How was the week?"
  end

  test "closing a question stops answers for everyone watching", %{conn: conn} do
    poll = session_fixture()
    {:ok, presenter, _} = live(conn, ~p"/present/#{poll.presenter_token}")
    {:ok, audience, _} = live(build_conn(), ~p"/p/#{poll.code}")

    presenter |> element("#close") |> render_click()
    assert render(audience) =~ "Answers are closed for this question"
    refute has_element?(audience, "#choices")

    presenter |> element("#reopen") |> render_click()
    assert has_element?(audience, "#choices")
  end

  test "the presenter can hide results on phones", %{conn: conn} do
    poll = session_fixture()
    [lunch, _] = hd(poll.questions).options
    {:ok, presenter, _} = live(conn, ~p"/present/#{poll.presenter_token}")
    {:ok, audience, _} = live(build_conn(), ~p"/p/#{poll.code}")

    presenter |> element("#toggle-results") |> render_click()
    html = audience |> element("#option-#{lunch.id}") |> render_click()
    assert html =~ "Results are on the main screen"
    refute html =~ ~s(id="total")
  end

  test "clearing answers asks first", %{conn: conn} do
    poll = session_fixture()
    [q] = poll.questions
    :ok = Polls.respond(q, "ana", hd(q.options).id)
    {:ok, presenter, _} = live(conn, ~p"/present/#{poll.presenter_token}")

    assert presenter |> element("#reset") |> render_click() =~ "Remove all 1 answers?"
    presenter |> element("#confirm-reset") |> render_click()
    assert render(presenter) =~ "0 votes"
  end

  test "after clearing, people who had answered can answer again", %{conn: conn} do
    poll = session_fixture()
    [q] = poll.questions
    {:ok, presenter, _} = live(conn, ~p"/present/#{poll.presenter_token}")
    {:ok, audience, _} = live(build_conn(), ~p"/p/#{poll.code}")
    assert audience |> element("#option-#{hd(q.options).id}") |> render_click() =~ "answer is in"

    :ok = Polls.reset_question(q)
    refute render(audience) =~ "answer is in"
    assert render(presenter) =~ "0 votes"
  end

  test "the presenter takes a word off the cloud and brings it back", %{conn: conn} do
    poll = session_fixture([%{kind: :words, prompt: "One word?"}])
    [q] = poll.questions
    :ok = Polls.add_word(q, "ana", "Rude")
    {:ok, presenter, _} = live(conn, ~p"/present/#{poll.presenter_token}")

    presenter |> element("#cloud button", "rude") |> render_click()
    presenter |> element("#hide-word") |> render_click()
    refute has_element?(presenter, "#cloud", "rude")
    assert has_element?(presenter, "#hidden-words", "1 word taken off")

    presenter |> element("#show-words") |> render_click()
    assert has_element?(presenter, "#cloud", "rude")
  end

  test "the presenter's link stays out of the request log, and the cookie is Secure over TLS" do
    assert LivepollWeb.Endpoint.log_level(build_conn(:get, "/present/secret")) == false
    assert LivepollWeb.Endpoint.log_level(build_conn(:get, "/p/TEAM24")) == :info

    cookie = fn conn -> conn |> get("/") |> get_resp_header("set-cookie") |> hd() end
    refute cookie.(build_conn()) =~ "secure"
    assert cookie.(put_req_header(build_conn(), "x-forwarded-proto", "https")) =~ "secure"
  end

  test "the presenter adds and edits questions", %{conn: conn} do
    {:ok, poll} = Polls.create_session(%{"title" => "Empty"}, "blank")
    {:ok, presenter, html} = live(conn, ~p"/present/#{poll.presenter_token}")
    assert html =~ "Add your first question"

    {:ok, audience, html} = live(build_conn(), ~p"/p/#{poll.code}")
    assert html =~ "Waiting for the first question"

    presenter |> element("#add-question") |> render_click()

    assert presenter
           |> form("#question-form",
             question: %{kind: "choice", prompt: "Tea or coffee?", options_text: "Tea"}
           )
           |> render_submit() =~ "add at least two options"

    presenter
    |> form("#question-form",
      question: %{kind: "choice", prompt: "Tea or coffee?", options_text: "Tea\nCoffee"}
    )
    |> render_submit()

    assert render(presenter) =~ "Question added"
    assert render(audience) =~ "Tea or coffee?"

    [q] = Polls.load(poll.id).questions
    presenter |> element("#edit-#{q.id}") |> render_click()

    presenter
    |> form("#question-form", question: %{kind: "words", prompt: "Your favourite drink?"})
    |> render_submit()

    assert render(audience) =~ "Your favourite drink?"
    assert has_element?(audience, "#word-form")
  end

  test "audience Q&A: ask, upvote, and the presenter marks it answered", %{conn: conn} do
    poll = session_fixture()
    {:ok, presenter, _} = live(conn, ~p"/present/#{poll.presenter_token}")
    {:ok, audience, _} = live(build_conn(), ~p"/p/#{poll.code}")

    audience |> element("#tab-qa") |> render_click()

    audience
    |> form("#ask-form", ask: %{body: "Will there be pizza?", name: "Ana"})
    |> render_submit()

    [ask] = Polls.list_asks(poll)
    settle()
    assert has_element?(presenter, "#ask-#{ask.id}", "Will there be pizza?")

    audience |> element("#ask-#{ask.id} .upvote") |> render_click()
    settle()
    assert has_element?(presenter, "#ask-#{ask.id}", "▲ 1")

    presenter |> element("#ask-#{ask.id} button", "Mark answered") |> render_click()
    settle()
    assert has_element?(audience, "#ask-#{ask.id}", "Answered")
  end

  test "reactions float up on the presenter's screen", %{conn: conn} do
    poll = session_fixture()
    {:ok, presenter, _} = live(conn, ~p"/present/#{poll.presenter_token}")
    {:ok, audience, _} = live(build_conn(), ~p"/p/#{poll.code}")

    audience |> element("#reactions-bar button[phx-value-emoji='🎉']") |> render_click()
    assert eventually(fn -> has_element?(presenter, "#reactions .float", "🎉") end)
  end

  test "the presenter exports results as CSV", %{conn: conn} do
    poll = session_fixture()
    [q] = poll.questions
    :ok = Polls.respond(q, "ana", hd(q.options).id)
    {:ok, _} = Polls.ask(poll, "ana", %{"body" => "=HYPERLINK(1) is this safe?"})

    conn = get(conn, ~p"/present/#{poll.presenter_token}/export.csv")
    assert response_content_type(conn, :csv) =~ "text/csv"
    body = response(conn, 200)
    assert body =~ ~s("Lunch or dinner?","choice","Lunch","1","100%")
    assert body =~ ~s{"'=HYPERLINK(1) is this safe?"}

    assert get(build_conn(), "/present/not-a-token/export.csv").status == 404
  end

  test "unknown codes and tokens go back home", %{conn: conn} do
    assert {:error, {:live_redirect, %{to: "/"}}} = live(conn, ~p"/p/NOPE99")
    assert {:error, {:live_redirect, %{to: "/"}}} = live(conn, ~p"/present/not-a-token")
  end

  test "health check", %{conn: conn} do
    assert json_response(get(conn, ~p"/healthz"), 200) == %{"status" => "ok"}
  end
end
