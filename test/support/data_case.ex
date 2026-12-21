defmodule Livepoll.DataCase do
  use ExUnit.CaseTemplate

  using do
    quote do
      alias Livepoll.Repo
      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import Livepoll.DataCase
    end
  end

  setup tags do
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(Livepoll.Repo, shared: not tags[:async])
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
    :ok
  end

  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end

  def poll_fixture(attrs \\ %{}) do
    {:ok, poll} =
      attrs
      |> Enum.into(%{
        "question" => "Lunch or dinner?",
        "options" => %{"0" => %{"label" => "Lunch"}, "1" => %{"label" => "Dinner"}}
      })
      |> Livepoll.Polls.create_poll()

    Livepoll.Repo.preload(poll, :options, force: true)
  end
end
