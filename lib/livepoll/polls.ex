defmodule Livepoll.Polls do
  @moduledoc """
  Polls, options and votes.

  Every change that affects results is broadcast on the poll's PubSub topic, so
  every open presenter and audience view updates within milliseconds, on any node.
  """

  import Ecto.Query

  alias Livepoll.Polls.{Option, Poll, Vote}
  alias Livepoll.Repo

  # No 0/O or 1/I/L, so codes read out loud or off a slide are not mistyped.
  @code_alphabet ~c"ABCDEFGHJKMNPQRSTUVWXYZ23456789"
  @code_length 6

  def topic(%Poll{id: id}), do: "poll:#{id}"

  def subscribe(%Poll{} = poll), do: Phoenix.PubSub.subscribe(Livepoll.PubSub, topic(poll))

  def change_new_poll(attrs \\ %{}) do
    Poll.create_changeset(%Poll{options: [%Option{}, %Option{}]}, attrs)
  end

  @doc "Creates a poll with a join code for the audience and a secret token for the presenter."
  def create_poll(attrs, attempts \\ 3) do
    changeset =
      %Poll{options: []}
      |> Poll.create_changeset(attrs)
      |> Ecto.Changeset.put_change(:code, new_code())
      |> Ecto.Changeset.put_change(
        :presenter_token,
        :crypto.strong_rand_bytes(24) |> Base.url_encode64(padding: false)
      )
      |> Ecto.Changeset.unique_constraint(:code)

    case Repo.insert(changeset) do
      {:ok, poll} ->
        {:ok, poll}

      {:error, %{errors: errors} = cs} ->
        if Keyword.has_key?(errors, :code) and attempts > 1,
          do: create_poll(attrs, attempts - 1),
          else: {:error, cs}
    end
  end

  def get_by_code(code) when is_binary(code) do
    Poll |> where(code: ^String.upcase(String.trim(code))) |> preload(:options) |> Repo.one()
  end

  def get_by_token(token) when is_binary(token) do
    Poll |> where(presenter_token: ^token) |> preload(:options) |> Repo.one()
  end

  @doc """
  Records a vote, or changes it when the poll allows that.

  The insert relies on the unique index, so two tabs voting at the same moment still
  end with one vote per person.
  """
  def vote(%Poll{} = poll, voter_id, option_id) when is_binary(voter_id) do
    poll = Repo.reload!(poll)

    cond do
      poll.status != :open ->
        {:error, :closed}

      not Repo.exists?(from o in Option, where: o.id == ^option_id and o.poll_id == ^poll.id) ->
        {:error, :unknown_option}

      true ->
        now = DateTime.utc_now(:second)

        vote = %Vote{
          poll_id: poll.id,
          voter_id: voter_id,
          option_id: option_id,
          inserted_at: now,
          updated_at: now
        }

        on_conflict =
          if poll.allow_change,
            do: [set: [option_id: option_id, updated_at: now]],
            else: :nothing

        case Repo.insert(vote, on_conflict: on_conflict, conflict_target: [:poll_id, :voter_id]) do
          {:ok, %Vote{id: nil}} ->
            {:error, :already_voted}

          {:ok, _} ->
            broadcast_results(poll)
            :ok
        end
    end
  end

  def my_vote(%Poll{id: poll_id}, voter_id) do
    Repo.one(
      from v in Vote,
        where: v.poll_id == ^poll_id and v.voter_id == ^voter_id,
        select: v.option_id
    )
  end

  @doc "Counts per option, in option order, plus the total."
  def results(%Poll{id: poll_id}) do
    rows =
      Repo.all(
        from o in Option,
          left_join: v in Vote,
          on: v.option_id == o.id,
          where: o.poll_id == ^poll_id,
          group_by: o.id,
          order_by: o.position,
          select: %{id: o.id, label: o.label, votes: count(v.id)}
      )

    total = Enum.sum_by(rows, & &1.votes)

    %{
      total: total,
      options:
        Enum.map(
          rows,
          &Map.put(&1, :percent, if(total == 0, do: 0, else: round(&1.votes * 100 / total)))
        )
    }
  end

  def close(%Poll{} = poll), do: set_status(poll, :closed)
  def reopen(%Poll{} = poll), do: set_status(poll, :open)

  def reset(%Poll{} = poll) do
    Repo.delete_all(from v in Vote, where: v.poll_id == ^poll.id)
    broadcast_results(poll)
    :ok
  end

  # Reload first: the caller's struct can be stale (another tab may have closed the
  # poll), and a changeset against a stale status would silently skip the update.
  defp set_status(poll, status) do
    {:ok, updated} =
      poll
      |> Repo.reload!()
      |> Ecto.Changeset.change(status: status)
      |> Repo.update()

    Phoenix.PubSub.broadcast(Livepoll.PubSub, topic(poll), {:status, status})
    {:ok, %{poll | status: updated.status, updated_at: updated.updated_at}}
  end

  defp broadcast_results(poll) do
    Phoenix.PubSub.broadcast(Livepoll.PubSub, topic(poll), {:results, results(poll)})
  end

  defp new_code do
    for _ <- 1..@code_length, into: "", do: <<Enum.random(@code_alphabet)>>
  end
end
