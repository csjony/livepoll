defmodule Livepoll.Repo.Migrations.CreatePolls do
  use Ecto.Migration

  def change do
    create table(:polls) do
      add :question, :string, size: 200, null: false
      add :code, :string, size: 6, null: false
      add :presenter_token, :string, null: false
      add :status, :string, null: false, default: "open"
      add :allow_change, :boolean, null: false, default: true
      timestamps(type: :utc_datetime)
    end

    create unique_index(:polls, [:code])
    create unique_index(:polls, [:presenter_token])

    create table(:options) do
      add :poll_id, references(:polls, on_delete: :delete_all), null: false
      add :label, :string, size: 80, null: false
      add :position, :integer, null: false
      timestamps(type: :utc_datetime)
    end

    create index(:options, [:poll_id, :position])

    create table(:votes) do
      add :poll_id, references(:polls, on_delete: :delete_all), null: false
      add :option_id, references(:options, on_delete: :delete_all), null: false
      add :voter_id, :string, null: false
      timestamps(type: :utc_datetime)
    end

    create unique_index(:votes, [:poll_id, :voter_id])
    create index(:votes, [:option_id])
  end
end
