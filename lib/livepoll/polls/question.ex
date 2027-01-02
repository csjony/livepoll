defmodule Livepoll.Polls.Question do
  @moduledoc """
  One slide of a session. Three kinds:

    * `:choice` - pick one of two to six options
    * `:scale` - a rating from 1 to 5
    * `:words` - up to three short words each, shown as a word cloud
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Livepoll.Polls.{Option, Poll}

  @kinds [:choice, :scale, :words]

  schema "questions" do
    field :kind, Ecto.Enum, values: @kinds, default: :choice
    field :prompt, :string
    field :position, :integer
    field :allow_change, :boolean, default: true
    field :locked, :boolean, default: false
    field :hidden_words, {:array, :string}, default: []
    # One option per line in the editor; turned into Option rows on save.
    field :options_text, :string, virtual: true

    belongs_to :poll, Poll
    has_many :options, Option, preload_order: [asc: :position], on_replace: :delete

    timestamps(type: :utc_datetime)
  end

  def kinds, do: @kinds

  def label(:choice), do: "Multiple choice"
  def label(:scale), do: "Rating 1 to 5"
  def label(:words), do: "Word cloud"

  @doc """
  The editor's changeset. Options come as text, one per line, and only matter for
  multiple choice.
  """
  def changeset(question, attrs) do
    question
    |> cast(attrs, [:kind, :prompt, :allow_change, :options_text])
    |> update_change(:prompt, &String.trim/1)
    |> validate_required([:prompt], message: "write a question")
    |> validate_length(:prompt, min: 3)
    |> validate_length(:prompt, max: 200, count: :codepoints)
    |> put_options()
  end

  defp put_options(changeset) do
    if get_field(changeset, :kind) == :choice do
      labels =
        (get_field(changeset, :options_text) || "")
        |> String.split(["\r\n", "\n"])
        |> Enum.map(&String.trim/1)
        |> Enum.reject(&(&1 == ""))

      cond do
        length(labels) < 2 ->
          add_error(changeset, :options_text, "add at least two options, one per line")

        length(labels) > 6 ->
          add_error(changeset, :options_text, "use at most six options")

        Enum.any?(labels, &(length(String.codepoints(&1)) > 80)) ->
          add_error(changeset, :options_text, "keep each option under 80 characters")

        length(Enum.uniq_by(labels, &String.downcase/1)) != length(labels) ->
          add_error(changeset, :options_text, "options must be different")

        true ->
          put_assoc(changeset, :options, match_options(changeset.data.options, labels))
      end
    else
      put_assoc(changeset, :options, [])
    end
  end

  # An option that is still there keeps its row, and so its votes, wherever it moved to.
  defp match_options(options, labels) do
    options = if is_list(options), do: options, else: []

    for {label, i} <- Enum.with_index(labels) do
      kept = Enum.find(options, &(String.downcase(&1.label) == String.downcase(label)))
      change(kept || %Option{}, label: label, position: i)
    end
  end

  @doc "The option labels as editor text, one per line."
  def options_text(%__MODULE__{options: options}) when is_list(options),
    do: Enum.map_join(options, "\n", & &1.label)

  def options_text(_), do: ""
end
