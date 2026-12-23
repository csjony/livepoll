defmodule Livepoll.Repo.Migrations.SessionsAndQuestionTypes do
  @moduledoc """
  A poll becomes a session: a title, a deck of questions (multiple choice, rating scale
  or word cloud) and audience Q&A. Each existing poll becomes a session with one
  multiple-choice question, so old links and votes keep working.
  """
  use Ecto.Migration

  def up do
    create table(:questions) do
      add :poll_id, references(:polls, on_delete: :delete_all), null: false
      add :kind, :string, null: false, default: "choice"
      add :prompt, :string, size: 200, null: false
      add :position, :integer, null: false
      add :allow_change, :boolean, null: false, default: true
      add :locked, :boolean, null: false, default: false
      timestamps(type: :utc_datetime)
    end

    create index(:questions, [:poll_id, :position])

    execute """
    INSERT INTO questions (poll_id, kind, prompt, position, allow_change, locked, inserted_at, updated_at)
    SELECT id, 'choice', question, 0, allow_change, status = 'closed', inserted_at, updated_at FROM polls
    """

    alter table(:options) do
      add :question_id, references(:questions, on_delete: :delete_all)
    end

    execute "UPDATE options o SET question_id = q.id FROM questions q WHERE q.poll_id = o.poll_id"

    alter table(:votes) do
      add :question_id, references(:questions, on_delete: :delete_all)
      add :value, :integer
      modify :option_id, :bigint, null: true
    end

    execute "UPDATE votes v SET question_id = q.id FROM questions q WHERE q.poll_id = v.poll_id"

    drop unique_index(:votes, [:poll_id, :voter_id])
    drop index(:options, [:poll_id, :position])

    alter table(:options) do
      modify :question_id, :bigint, null: false
      remove :poll_id
    end

    alter table(:votes) do
      modify :question_id, :bigint, null: false
      remove :poll_id
    end

    create index(:options, [:question_id, :position])
    create unique_index(:votes, [:question_id, :voter_id])

    create table(:answers) do
      add :question_id, references(:questions, on_delete: :delete_all), null: false
      add :voter_id, :string, null: false
      add :text, :string, size: 40, null: false
      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:answers, [:question_id, :voter_id])

    create table(:asks) do
      add :poll_id, references(:polls, on_delete: :delete_all), null: false
      add :voter_id, :string, null: false
      add :name, :string, size: 40
      add :body, :string, size: 280, null: false
      add :status, :string, null: false, default: "open"
      add :upvotes, :integer, null: false, default: 0
      timestamps(type: :utc_datetime)
    end

    create index(:asks, [:poll_id, :status])

    create table(:ask_votes, primary_key: false) do
      add :ask_id, references(:asks, on_delete: :delete_all), null: false, primary_key: true
      add :voter_id, :string, null: false, primary_key: true
    end

    rename table(:polls), :question, to: :title

    alter table(:polls) do
      add :current_question_id, references(:questions, on_delete: :nilify_all)
      add :show_results, :boolean, null: false, default: true
      add :qa_enabled, :boolean, null: false, default: true
      remove :status
      remove :allow_change
    end

    execute "UPDATE polls p SET current_question_id = q.id FROM questions q WHERE q.poll_id = p.id"
  end

  def down do
    raise Ecto.MigrationError, "sessions can't be folded back into single polls"
  end
end
