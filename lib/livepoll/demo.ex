defmodule Livepoll.Demo do
  @moduledoc """
  The public demo's sample poll. With `LIVEPOLL_DEMO=1` the server recreates it
  at every start, with a few votes already in, and the home page links to it.
  """

  import Ecto.Query

  alias Livepoll.Polls.{Option, Poll, Vote}
  alias Livepoll.Repo

  @code "TEAM24"
  @presenter_token "demo-presenter-screen"

  def enabled?, do: Application.get_env(:livepoll, :demo, false)
  def code, do: @code
  def presenter_token, do: @presenter_token

  @doc "Deletes the old demo poll and polls older than a week, then creates the demo poll."
  def reset do
    week_ago = DateTime.add(DateTime.utc_now(), -7, :day)
    Repo.delete_all(from p in Poll, where: p.code == @code or p.inserted_at < ^week_ago)

    poll =
      Repo.insert!(%Poll{
        question: "Which day suits the team offsite?",
        code: @code,
        presenter_token: @presenter_token,
        status: :open,
        allow_change: true
      })

    options =
      for {label, position} <- Enum.with_index(["Thursday", "Friday", "Monday"]) do
        Repo.insert!(%Option{poll_id: poll.id, label: label, position: position})
      end

    for {votes, option} <- Enum.zip([5, 3, 1], options), i <- 1..votes do
      Repo.insert!(%Vote{
        poll_id: poll.id,
        option_id: option.id,
        voter_id: "demo-#{option.position}-#{i}"
      })
    end

    poll
  end
end
