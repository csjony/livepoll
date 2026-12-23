defmodule Livepoll.Polls.Ask do
  @moduledoc """
  A question from the audience for the speaker. Others upvote it; the presenter
  marks it answered or hides it.
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "asks" do
    field :voter_id, :string
    field :name, :string
    field :body, :string
    field :status, Ecto.Enum, values: [:open, :answered, :hidden], default: :open
    field :upvotes, :integer, default: 0
    field :mine, :boolean, virtual: true, default: false
    field :voted, :boolean, virtual: true, default: false
    belongs_to :poll, Livepoll.Polls.Poll

    timestamps(type: :utc_datetime)
  end

  def changeset(ask, attrs) do
    ask
    |> cast(attrs, [:name, :body])
    |> update_change(:body, &String.trim/1)
    |> update_change(:name, &String.trim/1)
    |> validate_required([:body], message: "write your question")
    |> validate_length(:body, min: 5, max: 280)
    |> validate_length(:name, max: 40)
  end
end
