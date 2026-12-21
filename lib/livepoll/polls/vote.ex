defmodule Livepoll.Polls.Vote do
  @moduledoc "One person's choice in one poll. The unique index on (poll_id, voter_id) makes it one each."
  use Ecto.Schema

  schema "votes" do
    field :voter_id, :string
    belongs_to :poll, Livepoll.Polls.Poll
    belongs_to :option, Livepoll.Polls.Option

    timestamps(type: :utc_datetime)
  end
end
