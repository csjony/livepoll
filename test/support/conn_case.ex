defmodule LivepollWeb.ConnCase do
  use ExUnit.CaseTemplate

  using do
    quote do
      @endpoint LivepollWeb.Endpoint
      use LivepollWeb, :verified_routes
      import Plug.Conn
      import Phoenix.ConnTest
      import Phoenix.LiveViewTest
      import Livepoll.DataCase, only: [session_fixture: 0, session_fixture: 1, settle: 0]
    end
  end

  setup tags do
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(Livepoll.Repo, shared: not tags[:async])

    on_exit(fn ->
      Livepoll.DataCase.settle()
      Ecto.Adapters.SQL.Sandbox.stop_owner(pid)
    end)

    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end
end
