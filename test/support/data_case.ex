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

    on_exit(fn ->
      Livepoll.DataCase.settle()
      Ecto.Adapters.SQL.Sandbox.stop_owner(pid)
    end)

    :ok
  end

  @doc "Waits until the tallies have announced everything they heard of."
  def settle do
    for {_, pid, _, _} <- PartitionSupervisor.which_children(Livepoll.Tallies), is_pid(pid) do
      settle(pid, 200)
    end

    :ok
  end

  defp settle(pid, tries) do
    if tries > 0 and :sys.get_state(pid).timer do
      Process.sleep(10)
      settle(pid, tries - 1)
    end
  end

  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end

  @doc """
  A session with the given questions (by default one multiple-choice question,
  "Lunch or dinner?"), the first one on screen.
  """
  def session_fixture(
        questions \\ [%{kind: :choice, prompt: "Lunch or dinner?", options: ["Lunch", "Dinner"]}]
      ) do
    {:ok, poll} = Livepoll.Polls.create_session(%{"title" => "Team sync"}, "blank")

    for {q, i} <- Enum.with_index(questions), do: Livepoll.Polls.insert_question!(poll, q, i)

    case Livepoll.Polls.load(poll.id) do
      %{questions: [first | _]} = poll ->
        {:ok, poll} = Livepoll.Polls.go_to(poll, first.id)
        poll

      poll ->
        poll
    end
  end
end
