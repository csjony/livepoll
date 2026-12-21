# A demo poll for local development: mix run priv/repo/seeds.exs
{:ok, poll} =
  Livepoll.Polls.create_poll(%{
    "question" => "Which day suits the team offsite?",
    "options" => %{
      "0" => %{"label" => "Thursday"},
      "1" => %{"label" => "Friday"},
      "2" => %{"label" => "Monday"}
    }
  })

IO.puts("Audience: http://localhost:4000/p/#{poll.code}")
IO.puts("Presenter: http://localhost:4000/present/#{poll.presenter_token}")
