defmodule LivepollWeb.DemoLiveTest do
  use LivepollWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  setup do
    Application.put_env(:livepoll, :demo, true)
    on_exit(fn -> Application.delete_env(:livepoll, :demo) end)
    :ok
  end

  test "the home page links to the demo poll in demo mode", %{conn: conn} do
    Livepoll.Demo.reset()
    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, "#demo a[href='/present/demo-presenter-screen']")
    assert has_element?(view, "#demo a[href='/p/TEAM24']")

    {:ok, _presenter, html} = live(conn, ~p"/present/demo-presenter-screen")
    assert html =~ "Which day suits the team offsite?"
    assert html =~ "9 votes"
  end
end
