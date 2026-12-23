defmodule Livepoll.Polls.Option do
  use Ecto.Schema

  schema "options" do
    field :label, :string
    field :position, :integer
    belongs_to :question, Livepoll.Polls.Question

    timestamps(type: :utc_datetime)
  end
end
