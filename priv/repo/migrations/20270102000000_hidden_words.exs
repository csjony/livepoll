defmodule Livepoll.Repo.Migrations.HiddenWords do
  use Ecto.Migration

  def change do
    alter table(:questions) do
      # Words the presenter took off the cloud, in lower case.
      add :hidden_words, {:array, :string}, null: false, default: []
    end
  end
end
