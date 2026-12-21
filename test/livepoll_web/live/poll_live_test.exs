defmodule LivepollWeb.PollLiveTest do
  use LivepollWeb.ConnCase

  alias Livepoll.Polls

  # Presence updates arrive a moment after a viewer connects.
  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> true
      tries == 0 -> false
      true -> Process.sleep(20) && eventually(fun, tries - 1)
    end
  end

  test "creating a poll takes the presenter to their page", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert view
           |> form("#poll-form", poll: %{question: "x"})
           |> render_change() =~ "should be at least 3 character"

    {:error, {:live_redirect, %{to: "/present/" <> token}}} =
      view
      |> form("#poll-form",
        poll: %{
          question: "Best editor?",
          options: %{"0" => %{label: "Vim"}, "1" => %{label: "Emacs"}}
        }
      )
      |> render_submit()

    assert Polls.get_by_token(token).question == "Best editor?"
  end

  test "joining with a code", %{conn: conn} do
    poll = poll_fixture()
    {:ok, view, _html} = live(conn, ~p"/")

    assert {:error, {:live_redirect, %{to: path}}} =
             view |> form("#join-form", code: poll.code) |> render_submit()

    assert path == "/p/#{poll.code}"

    {:ok, view, _html} = live(conn, ~p"/")

    assert view |> form("#join-form", code: "ZZZZZZ") |> render_submit() =~
             "No poll has that code"
  end

  test "a vote shows up on the presenter's screen at once", %{conn: conn} do
    poll = poll_fixture()
    [lunch, _] = poll.options

    {:ok, presenter, html} = live(conn, ~p"/present/#{poll.presenter_token}")
    assert html =~ poll.code
    assert html =~ "0 votes"

    {:ok, audience, html} = live(build_conn(), ~p"/p/#{poll.code}")
    refute html =~ ~s(id="total")
    assert eventually(fn -> render(presenter) =~ "1 watching now" end)

    html = audience |> element("#option-#{lunch.id}") |> render_click()
    assert html =~ "Your vote is in"
    assert html =~ "1 vote"

    assert render(presenter) =~ "1 vote"
    assert presenter |> element("#result-#{lunch.id} .count") |> render() =~ "1 (100%)"
  end

  test "the same browser keeps one vote across reloads", %{conn: conn} do
    poll = poll_fixture()
    [lunch, dinner] = poll.options
    conn = get(conn, ~p"/p/#{poll.code}")

    {:ok, view, _} = live(conn)
    view |> element("#option-#{lunch.id}") |> render_click()

    {:ok, again, html} = live(recycle(conn), ~p"/p/#{poll.code}")
    assert html =~ "Your vote is in"
    again |> element("#option-#{dinner.id}") |> render_click()

    assert %{total: 1} = Polls.results(poll)
  end

  test "closing the poll stops voting for everyone watching", %{conn: conn} do
    poll = poll_fixture()
    {:ok, presenter, _} = live(conn, ~p"/present/#{poll.presenter_token}")
    {:ok, audience, _} = live(build_conn(), ~p"/p/#{poll.code}")

    presenter |> element("#close") |> render_click()
    assert render(audience) =~ "Voting has closed"
    refute has_element?(audience, "#choices")

    presenter |> element("#reopen") |> render_click()
    assert has_element?(audience, "#choices")
  end

  test "clearing votes asks first", %{conn: conn} do
    poll = poll_fixture()
    :ok = Polls.vote(poll, "ana", hd(poll.options).id)
    {:ok, presenter, _} = live(conn, ~p"/present/#{poll.presenter_token}")

    assert presenter |> element("#reset") |> render_click() =~
             "This removes every vote (1 so far)"

    presenter |> element("#confirm-reset") |> render_click()
    assert render(presenter) =~ "0 votes"
  end

  test "unknown codes and tokens go back home", %{conn: conn} do
    assert {:error, {:live_redirect, %{to: "/"}}} = live(conn, ~p"/p/NOPE99")
    assert {:error, {:live_redirect, %{to: "/"}}} = live(conn, ~p"/present/not-a-token")
  end

  test "health check", %{conn: conn} do
    assert json_response(get(conn, ~p"/healthz"), 200) == %{"status" => "ok"}
  end
end
