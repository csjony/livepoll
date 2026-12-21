defmodule LivepollWeb.HealthController do
  use LivepollWeb, :controller

  def show(conn, _params) do
    Ecto.Adapters.SQL.query!(Livepoll.Repo, "SELECT 1")
    json(conn, %{status: "ok"})
  end
end
