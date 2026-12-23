defmodule Livepoll.Demo.Crowd do
  @moduledoc """
  A made-up audience for the public demo. Every few seconds it answers the question
  on screen, and now and then upvotes an audience question or sends a reaction, so a
  visitor sees the presenter screen move without bringing a room of people. It stops
  adding to a question at 60 answers.
  """
  use GenServer

  alias Livepoll.{Demo, Polls}

  @cap 60
  @words ~w(growth focus customers teamwork momentum calm quality launch speed clarity trust bold)

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(opts) do
    every = Keyword.get(opts, :every, 6_000)
    schedule(every)
    {:ok, %{every: every, tick: 0}}
  end

  @impl true
  def handle_info(:tick, %{tick: tick} = state) do
    try do
      with %{} = poll <- Polls.get_by_code(Demo.code()),
           %{} = question <- Polls.current_question(poll) do
        answer(question, tick)
        if rem(tick, 3) == 1, do: Polls.react(poll, Enum.random(Polls.reactions()))
        if rem(tick, 5) == 2, do: upvote(poll, tick)
      end
    rescue
      # A sleeping database must not take the demo down; the next tick tries again.
      _ -> :ok
    end

    schedule(state.every)
    {:noreply, %{state | tick: tick + 1}}
  end

  defp schedule(every),
    do: Process.send_after(self(), :tick, every + :rand.uniform(div(every, 2)))

  defp answer(question, tick) do
    results = Polls.results(question)
    voter = "crowd-#{System.system_time(:millisecond)}-#{tick}"

    if results.total < @cap do
      case question.kind do
        :choice ->
          Polls.respond(
            question,
            voter,
            weighted(Enum.map(results.options, &{&1.id, &1.votes + 2}))
          )

        :scale ->
          Polls.respond(question, voter, weighted([{2, 1}, {3, 2}, {4, 5}, {5, 3}]))

        :words ->
          Polls.add_word(question, voter, Enum.random(@words))
      end
    end
  end

  defp upvote(poll, tick) do
    case poll |> Polls.list_asks(nil) |> Enum.filter(&(&1.status == :open)) do
      [] -> :ok
      asks -> Polls.toggle_upvote(poll, Enum.random(asks).id, "crowd-up-#{tick}")
    end
  end

  defp weighted(pairs) do
    total = pairs |> Enum.map(&elem(&1, 1)) |> Enum.sum()
    pick = :rand.uniform(total)

    Enum.reduce_while(pairs, pick, fn {value, weight}, left ->
      if left <= weight, do: {:halt, value}, else: {:cont, left - weight}
    end)
  end
end
