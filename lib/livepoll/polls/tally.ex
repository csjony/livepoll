defmodule Livepoll.Polls.Tally do
  @moduledoc """
  Counts the answers for everyone who is watching.

  Without it, each of 300 phones answering in the same second would make every other
  phone redraw, and two answers counted side by side could be announced in the wrong
  order, leaving an old total on the big screen. So an answer only says "this question
  changed". A tally waits a moment for more of the same, counts once, and tells the
  watchers on its own node. Each node counts after the last change it heard of, so the
  last thing every screen shows is the final count.

  There is one process per partition (see `Livepoll.Application`), and a session always
  belongs to the same one, which keeps its announcements in order.
  """
  use GenServer
  require Logger

  alias Livepoll.Polls
  alias Phoenix.PubSub

  @topic "tally"
  @retry_ms 1_000

  def start_link(partition: partition),
    do: GenServer.start_link(__MODULE__, partition)

  @doc "Says that a session's `:asks`, or the answers to one of its questions, changed."
  def changed(poll_id, what), do: PubSub.broadcast(Livepoll.PubSub, @topic, {poll_id, what})

  @impl true
  def init(partition) do
    PubSub.subscribe(Livepoll.PubSub, @topic)
    {:ok, %{partition: partition, waiting: MapSet.new(), timer: nil}}
  end

  @impl true
  def handle_info({poll_id, what}, state) do
    if :erlang.phash2(poll_id, PartitionSupervisor.partitions(Livepoll.Tallies)) ==
         state.partition,
       do:
         {:noreply, later(%{state | waiting: MapSet.put(state.waiting, {poll_id, what})}, gap())},
       else: {:noreply, state}
  end

  def handle_info(:count, state) do
    state = %{state | timer: nil}

    case Enum.filter(state.waiting, &(announce(&1) == :again)) do
      [] -> {:noreply, %{state | waiting: MapSet.new()}}
      again -> {:noreply, later(%{state | waiting: MapSet.new(again)}, @retry_ms)}
    end
  end

  defp later(%{timer: nil} = state, ms),
    do: %{state | timer: Process.send_after(self(), :count, ms)}

  defp later(state, _ms), do: state

  defp announce({poll_id, what}) do
    case what do
      :asks -> tell(poll_id, {:asks, Polls.list_asks(poll_id)})
      id -> if results = Polls.results(id), do: tell(poll_id, {:results, id, results})
    end
  rescue
    # The database was away for a moment: count again once it is back.
    DBConnection.ConnectionError -> :again
    error -> Logger.error("tally: " <> Exception.message(error))
  catch
    :exit, _ -> :again
  end

  defp tell(poll_id, message),
    do: PubSub.local_broadcast(Livepoll.PubSub, Polls.topic(poll_id), message)

  defp gap, do: Application.get_env(:livepoll, :tally_ms, 100)
end
