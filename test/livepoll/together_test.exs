defmodule Livepoll.TogetherTest do
  @moduledoc """
  A room taps at the same moment. These tests leave the sandbox, where every process shares
  one connection and so nothing really happens side by side, and use the pool as the app does.
  """
  use ExUnit.Case

  import Ecto.Query
  import Livepoll.DataCase, only: [session_fixture: 1, settle: 0]

  alias Ecto.Adapters.SQL.Sandbox
  alias Livepoll.{Polls, Repo}
  alias Livepoll.Polls.Poll

  setup do
    Sandbox.mode(Repo, :auto)

    poll =
      session_fixture([
        %{kind: :choice, prompt: "Lunch or dinner?", options: ["Lunch", "Dinner"]},
        %{kind: :words, prompt: "One word?"}
      ])

    on_exit(fn ->
      settle()
      Repo.delete_all(from p in Poll, where: p.id == ^poll.id)
      Sandbox.mode(Repo, :manual)
    end)

    [choice, words] = poll.questions
    %{poll: poll, choice: choice, words: words}
  end

  defp together(list, fun) do
    list
    |> Task.async_stream(fun, max_concurrency: length(list), timeout: 20_000)
    |> Enum.map(fn {:ok, result} -> result end)
  end

  test "200 people answering are all counted, in a few announcements that end on the total", c do
    Polls.subscribe(c.poll)
    Application.put_env(:livepoll, :tally_ms, 50)
    on_exit(fn -> Application.put_env(:livepoll, :tally_ms, 0) end)
    [lunch, dinner] = c.choice.options

    answers =
      together(Enum.to_list(1..200), fn i ->
        Polls.respond(c.choice, "voter-#{i}", if(rem(i, 4) == 0, do: dinner.id, else: lunch.id))
      end)

    assert Enum.all?(answers, &(&1 == :ok))
    settle()

    totals = announced(c.choice.id)
    assert List.last(totals) == 200
    assert totals == Enum.sort(totals)
    assert length(totals) < 60
    assert %{options: [%{votes: 150}, %{votes: 50}]} = Polls.results(c.choice)
  end

  test "one person in two tabs has one answer", c do
    ids = Enum.map(c.choice.options, & &1.id)
    together(for(_ <- 1..5, id <- ids, do: id), &Polls.respond(c.choice, "ana", &1))
    assert %{total: 1} = Polls.results(c.choice)
  end

  test "three words each, however fast they are sent", c do
    results = together(Enum.to_list(1..12), &Polls.add_word(c.words, "ana", "word #{&1}"))
    assert Enum.frequencies(results) == %{:ok => 3, {:error, :enough} => 9}
  end

  test "three questions a minute, however fast they are sent", c do
    results =
      together(Enum.to_list(1..8), &Polls.ask(c.poll, "ana", %{"body" => "Question #{&1}"}))

    assert Enum.count(results, &match?({:ok, _}, &1)) == 3
    assert Enum.count(results, &(&1 == {:error, :too_fast})) == 5
  end

  test "upvotes that arrive together all count", c do
    {:ok, ask} = Polls.ask(c.poll, "ana", %{"body" => "Is lunch included?"})
    together(Enum.to_list(1..60), &Polls.toggle_upvote(c.poll, ask.id, "voter-#{&1}"))
    assert [%{upvotes: 60}] = Polls.list_asks(c.poll)
  end

  test "once answers are closed, none slip in", c do
    [lunch, _] = c.choice.options

    results =
      together(Enum.to_list(1..40), fn
        20 ->
          {:ok, _} = Polls.set_locked(c.choice, true)
          {:closed, Polls.results(c.choice).total}

        i ->
          Polls.respond(c.choice, "voter-#{i}", lunch.id)
      end)

    assert {:closed, total} = Enum.find(results, &match?({:closed, _}, &1))
    assert %{total: ^total} = Polls.results(c.choice)
  end

  defp announced(question_id) do
    receive do
      {:results, ^question_id, %{total: total}} -> [total | announced(question_id)]
    after
      0 -> []
    end
  end
end
