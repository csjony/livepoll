defmodule LivepollWeb.Router do
  use LivepollWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {LivepollWeb.Layouts, :root}
    plug :protect_from_forgery

    plug :put_secure_browser_headers, %{
      "content-security-policy" =>
        "default-src 'self'; style-src 'self' 'unsafe-inline'; connect-src 'self' ws: wss:"
    }

    plug LivepollWeb.VoterId
  end

  scope "/", LivepollWeb do
    pipe_through :browser

    live_session :default, on_mount: LivepollWeb.VoterId do
      live "/", HomeLive
      live "/p/:code", VoteLive
      live "/present/:token", PresentLive
    end
  end

  scope "/", LivepollWeb do
    get "/healthz", HealthController, :show
    get "/present/:token/export.csv", ExportController, :show
  end
end
