defmodule Livepoll.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children =
      [
        LivepollWeb.Telemetry,
        Livepoll.Repo,
        {DNSCluster, query: Application.get_env(:livepoll, :dns_cluster_query) || :ignore},
        {Phoenix.PubSub, name: Livepoll.PubSub},
        {PartitionSupervisor,
         child_spec: Livepoll.Polls.Tally,
         name: Livepoll.Tallies,
         with_arguments: fn [_], partition -> [[partition: partition]] end},
        Livepoll.Presence,
        LivepollWeb.Endpoint
      ] ++ demo_crowd()

    Supervisor.start_link(children, strategy: :one_for_one, name: Livepoll.Supervisor)
  end

  # The public demo's made-up audience (see Livepoll.Demo.Crowd).
  defp demo_crowd do
    if Application.get_env(:livepoll, :demo, false) and
         Application.get_env(:livepoll, :demo_crowd, false),
       do: [Livepoll.Demo.Crowd],
       else: []
  end

  @impl true
  def config_change(changed, _new, removed) do
    LivepollWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
