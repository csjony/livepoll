defmodule Livepoll.DemoTest do
  use Livepoll.DataCase, async: false

  alias Livepoll.{Demo, Polls}

  test "reset creates the demo poll with votes, and running it again starts over" do
    poll = Demo.reset()
    assert poll.code == Demo.code()
    assert %{total: 9} = Polls.results(poll)

    again = Demo.reset()
    assert again.id != poll.id
    assert Polls.get_by_code(Demo.code()).id == again.id
    assert %{total: 9} = Polls.results(again)
  end
end
