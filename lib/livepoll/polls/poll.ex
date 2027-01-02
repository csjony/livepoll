defmodule Livepoll.Polls.Poll do
  @moduledoc """
  A session: what the presenter runs in a meeting or a talk. It has a join code for the
  audience, a secret presenter token, a deck of questions and audience Q&A.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Livepoll.Polls.Question

  schema "polls" do
    field :title, :string
    field :code, :string
    field :presenter_token, :string, redact: true
    field :show_results, :boolean, default: true
    field :qa_enabled, :boolean, default: true

    belongs_to :current_question, Question
    has_many :questions, Question, preload_order: [asc: :position]

    timestamps(type: :utc_datetime)
  end

  def create_changeset(poll, attrs) do
    poll
    |> cast(attrs, [:title])
    |> update_change(:title, &String.trim/1)
    |> validate_required([:title], message: "give the session a name")
    |> validate_length(:title, min: 3)
    |> validate_length(:title, max: 200, count: :codepoints)
  end

  def settings_changeset(poll, attrs) do
    poll
    |> cast(attrs, [:title, :show_results, :qa_enabled])
    |> update_change(:title, &String.trim/1)
    |> validate_required([:title], message: "give the session a name")
    |> validate_length(:title, min: 3)
    |> validate_length(:title, max: 200, count: :codepoints)
  end
end
