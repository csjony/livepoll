defmodule Livepoll.Polls.Answer do
  @moduledoc "A word (or two) sent to a word-cloud question. Up to three per person."
  use Ecto.Schema

  schema "answers" do
    field :voter_id, :string
    field :text, :string
    belongs_to :question, Livepoll.Polls.Question

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
