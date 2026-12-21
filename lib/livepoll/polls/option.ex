defmodule Livepoll.Polls.Option do
  use Ecto.Schema
  import Ecto.Changeset

  schema "options" do
    field :label, :string
    field :position, :integer
    belongs_to :poll, Livepoll.Polls.Poll

    timestamps(type: :utc_datetime)
  end

  def changeset(option, attrs, position) do
    option
    |> cast(attrs, [:label])
    |> update_change(:label, &String.trim/1)
    |> validate_required([:label], message: "can't be empty")
    |> validate_length(:label, max: 80)
    |> put_change(:position, position)
  end
end
