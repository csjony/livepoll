import Config

config :livepoll,
  ecto_repos: [Livepoll.Repo],
  generators: [timestamp_type: :utc_datetime]

config :livepoll, LivepollWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: LivepollWeb.ErrorHTML, json: LivepollWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Livepoll.PubSub,
  live_view: [signing_salt: "3kQ8vZpW"]

config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

config :phoenix, :json_library, Jason
config :phoenix, :filter_parameters, ["password", "secret", "token"]

import_config "#{config_env()}.exs"
