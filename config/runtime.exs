import Config

if System.get_env("PHX_SERVER") do
  config :livepoll, LivepollWeb.Endpoint, server: true
end

if config_env() == :prod do
  # The public demo shares one Neon project between several apps: NEON_URL is
  # the project's connection string and DEMO_DB this app's database in it.
  {database_url, ssl} =
    case {System.get_env("DATABASE_URL"), System.get_env("NEON_URL")} do
      {url, _} when is_binary(url) ->
        {url, false}

      {nil, neon} when is_binary(neon) ->
        uri = URI.parse(neon)
        path = "/" <> System.get_env("DEMO_DB", "livepoll")
        {URI.to_string(%{uri | path: path, query: nil}), true}

      _ ->
        raise "DATABASE_URL is missing, e.g. ecto://USER:PASS@HOST/DATABASE"
    end

  ssl_options =
    if ssl or System.get_env("DATABASE_SSL") in ~w(true 1) do
      host = URI.parse(database_url).host

      [
        verify: :verify_peer,
        cacerts: :public_key.cacerts_get(),
        server_name_indication: String.to_charlist(host),
        customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
      ]
    else
      false
    end

  config :livepoll, Livepoll.Repo,
    url: database_url,
    ssl: ssl_options,
    pool_size: String.to_integer(System.get_env("POOL_SIZE", "10")),
    socket_options: if(System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: [])

  config :livepoll, :demo, System.get_env("LIVEPOLL_DEMO") in ~w(true 1)
  config :livepoll, :demo_crowd, System.get_env("LIVEPOLL_CROWD", "1") in ~w(true 1)

  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise "SECRET_KEY_BASE is missing; generate one with: mix phx.gen.secret"

  # Phoenix needs at least 64 bytes. Hosts such as Render generate shorter random
  # values, so a short one is stretched with SHA-512 (deterministic, keeps sessions valid).
  secret_key_base =
    if byte_size(secret_key_base) < 64,
      do: :crypto.hash(:sha512, secret_key_base) |> Base.encode64(),
      else: secret_key_base

  # Render sets RENDER_EXTERNAL_HOSTNAME; LiveView's websocket checks the origin against it.
  host = System.get_env("PHX_HOST") || System.get_env("RENDER_EXTERNAL_HOSTNAME") || "localhost"
  port = String.to_integer(System.get_env("PORT", "4000"))

  config :livepoll, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  # The address shown on the presenter screen, when people join somewhere other than this host
  # (CI's screenshots run on localhost but show the public demo's address).
  config :livepoll, :join_host, System.get_env("JOIN_HOST")

  config :livepoll, LivepollWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [ip: {0, 0, 0, 0, 0, 0, 0, 0}, port: port],
    secret_key_base: secret_key_base,
    # Any scheme and port on this host (TLS ends at the load balancer on most hosts).
    check_origin: ["//#{host}"]
end
