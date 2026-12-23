defmodule Livepoll.Polls.Vote do
  @moduledoc """
  One person's answer to a multiple-choice or rating question: an option, or a value
  from 1 to 5. The unique index on (question_id, voter_id) makes it one each.
  """
  use Ecto.Schema

  schema "votes" do
    field :voter_id, :string
    field :value, :integer
    belongs_to :question, Livepoll.Polls.Question
    belongs_to :option, Livepoll.Polls.Option

    timestamps(type: :utc_datetime)
  end
end
