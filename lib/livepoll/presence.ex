defmodule Livepoll.Presence do
  @moduledoc "Who is looking at a poll right now, across every node in the cluster."
  use Phoenix.Presence, otp_app: :livepoll, pubsub_server: Livepoll.PubSub
end
