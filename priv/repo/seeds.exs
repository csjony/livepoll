# The demo session for local development: mix run priv/repo/seeds.exs
poll = Livepoll.Demo.reset()

IO.puts("Audience: http://localhost:4000/p/#{poll.code}")
IO.puts("Presenter: http://localhost:4000/present/#{poll.presenter_token}")
