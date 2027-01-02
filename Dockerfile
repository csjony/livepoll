ARG ELIXIR=1.19
FROM elixir:${ELIXIR} AS build
ENV MIX_ENV=prod
WORKDIR /app
RUN mix local.hex --force && mix local.rebar --force
COPY mix.exs mix.lock ./
RUN mix deps.get --only prod --check-locked && mix deps.compile
COPY config config
COPY lib lib
COPY priv priv
COPY rel rel
RUN mix phx.digest && mix compile && mix release

FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends libstdc++6 openssl libncurses6 locales ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && sed -i '/en_US.UTF-8/s/^# //' /etc/locale.gen && locale-gen
ENV LANG=en_US.UTF-8 MIX_ENV=prod PORT=4000
WORKDIR /app
RUN useradd --system --home /app livepoll
COPY --from=build --chown=livepoll /app/_build/prod/rel/livepoll ./
USER livepoll
EXPOSE 4000
CMD ["/app/bin/server"]
