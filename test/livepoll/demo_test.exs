defmodule Livepoll.DemoTest do
  use Livepoll.DataCase, async: false

  alias Livepoll.{Demo, Polls}

  test "reset creates the demo session with answers and Q&A, and running it again starts over" do
    poll = Demo.reset()
    assert poll.code == Demo.code()

    poll = Polls.load(poll.id)
    assert length(poll.questions) == 4
    assert %{prompt: "Which day suits the team offsite?"} = offsite = Polls.current_question(poll)
    assert %{total: 28} = Polls.results(offsite)
    assert %{total: 33, average: 3.9} = Polls.results(hd(poll.questions))
    assert %{words: [_ | _]} = Polls.results(Enum.at(poll.questions, 2))
    assert [%{upvotes: 14} | _] = Polls.list_asks(poll, nil)

    again = Demo.reset()
    assert again.id != poll.id
    assert Polls.get_by_code(Demo.code()).id == again.id
  end

  test "the made-up crowd answers the question on screen" do
    Demo.reset()
    poll = Polls.get_by_code(Demo.code())
    before = poll |> Polls.current_question() |> Polls.results()

    {:ok, pid} = Demo.Crowd.start_link(every: 10_000)
    Ecto.Adapters.SQL.Sandbox.allow(Livepoll.Repo, self(), pid)
    send(pid, :tick)
    :sys.get_state(pid)
    GenServer.stop(pid)

    assert (poll |> Polls.current_question() |> Polls.results()).total == before.total + 1
  end
end
