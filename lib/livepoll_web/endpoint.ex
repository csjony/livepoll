defmodule LivepollWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :livepoll

  @session_options [
    store: :cookie,
    key: "_livepoll_key",
    signing_salt: "Vb7nQ2xR",
    same_site: "Lax",
    # Keep the voter id for a year, so a refresh or a closed tab can't vote twice.
    max_age: 365 * 24 * 3600
  ]

  socket "/live", Phoenix.LiveView.Socket,
    websocket: [connect_info: [session: @session_options]],
    longpoll: [connect_info: [session: @session_options]]

  plug Plug.Static, at: "/", from: :livepoll, gzip: false, only: LivepollWeb.static_paths()

  # The Phoenix and LiveView browser clients, served straight from the packages, so the app
  # needs no JavaScript build step.
  plug Plug.Static, at: "/vendor/phoenix", from: {:phoenix, "priv/static"}, only: ~w(phoenix.mjs)

  plug Plug.Static,
    at: "/vendor/phoenix_live_view",
    from: {:phoenix_live_view, "priv/static"},
    only: ~w(phoenix_live_view.esm.js)

  if code_reloading? do
    socket "/phoenix/live_reload/socket", Phoenix.LiveReloader.Socket
    plug Phoenix.LiveReloader
    plug Phoenix.CodeReloader
    plug Phoenix.Ecto.CheckRepoStatus, otp_app: :livepoll
  end

  # Behind a load balancer that ends TLS, this is what makes the session cookie Secure.
  plug Plug.RewriteOn, [:x_forwarded_proto]
  plug Plug.RequestId

  plug Plug.Telemetry,
    event_prefix: [:phoenix, :endpoint],
    log: {__MODULE__, :log_level, []}

  plug Plug.Parsers,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()

  plug Plug.MethodOverride
  plug Plug.Head
  plug Plug.Session, @session_options
  plug LivepollWeb.Router

  # A presenter's link is the key to the session, so it stays out of the request log.
  def log_level(%{path_info: ["present" | _]}), do: false
  def log_level(_conn), do: :info
end
