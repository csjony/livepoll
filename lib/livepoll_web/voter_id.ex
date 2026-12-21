defmodule LivepollWeb.VoterId do
  @moduledoc """
  Gives every browser a random voter id in its signed session cookie, and puts it on the
  LiveView socket. Votes are unique per (poll, voter id) in the database.
  """
  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    case get_session(conn, :voter_id) do
      nil -> put_session(conn, :voter_id, new_id())
      _ -> conn
    end
  end

  def on_mount(:default, _params, session, socket) do
    {:cont, Phoenix.Component.assign(socket, :voter_id, session["voter_id"] || new_id())}
  end

  defp new_id, do: :crypto.strong_rand_bytes(16) |> Base.url_encode64(padding: false)
end
