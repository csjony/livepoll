defmodule Livepoll.Release do
  @moduledoc "Tasks run from the release, where Mix isn't available: bin/migrate."
  @app :livepoll

  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end

  @doc "Recreates the demo poll (see Livepoll.Demo). The server runs it when LIVEPOLL_DEMO=1."
  def seed_demo do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, fn _repo -> Livepoll.Demo.reset() end)
    end
  end

  defp repos, do: Application.fetch_env!(@app, :ecto_repos)

  defp load_app do
    Application.ensure_all_started(:ssl)
    Application.ensure_loaded(@app)
  end
end
