defmodule Livepoll.Polls.Poll do
  use Ecto.Schema
  import Ecto.Changeset

  alias Livepoll.Polls.Option

  schema "polls" do
    field :question, :string
    field :code, :string
    field :presenter_token, :string, redact: true
    field :status, Ecto.Enum, values: [:open, :closed], default: :open
    field :allow_change, :boolean, default: true

    has_many :options, Option, preload_order: [asc: :position]

    timestamps(type: :utc_datetime)
  end

  @doc "Question and options as typed into the new-poll form."
  def create_changeset(poll, attrs) do
    poll
    |> cast(attrs, [:question, :allow_change])
    |> update_change(:question, &String.trim/1)
    |> validate_required([:question], message: "write a question")
    |> validate_length(:question, min: 3, max: 200)
    |> cast_assoc(:options,
      with: &Option.changeset/3,
      sort_param: :options_sort,
      drop_param: :options_drop,
      required: true
    )
    |> validate_options()
  end

  defp validate_options(changeset) do
    options =
      changeset
      |> get_assoc(:options, :changeset)
      |> Enum.filter(&(&1.action in [:insert, :update]))
      |> Enum.map(&get_field(&1, :label))

    labels = Enum.map(options, &String.downcase(&1 || ""))

    cond do
      length(options) < 2 ->
        add_error(changeset, :options, "add at least two options")

      length(options) > 6 ->
        add_error(changeset, :options, "use at most six options")

      length(Enum.uniq(labels)) != length(labels) ->
        add_error(changeset, :options, "options must be different")

      true ->
        changeset
    end
  end
end
