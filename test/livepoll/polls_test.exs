defmodule Livepoll.PollsTest do
  use Livepoll.DataCase, async: true

  alias Livepoll.Polls

  defp options(labels),
    do: labels |> Enum.with_index() |> Map.new(fn {l, i} -> {"#{i}", %{"label" => l}} end)

  describe "create_poll/1" do
    test "gives a readable join code and a secret presenter token" do
      poll = poll_fixture()
      assert poll.code =~ ~r/^[A-HJKMNP-Z2-9]{6}$/
      assert byte_size(poll.presenter_token) >= 32
      assert Enum.map(poll.options, & &1.label) == ["Lunch", "Dinner"]
      assert Enum.map(poll.options, & &1.position) == [0, 1]
    end

    test "checks the question and the options" do
      assert {:error, cs} =
               Polls.create_poll(%{"question" => "  ", "options" => options(["A", "B"])})

      assert "write a question" in errors_on(cs).question

      assert {:error, cs} =
               Polls.create_poll(%{"question" => "Pick one", "options" => options(["Only one"])})

      assert "add at least two options" in errors_on(cs).options

      assert {:error, cs} =
               Polls.create_poll(%{
                 "question" => "Pick one",
                 "options" => options(~w(a b c d e f g))
               })

      assert "use at most six options" in errors_on(cs).options

      assert {:error, cs} =
               Polls.create_poll(%{
                 "question" => "Pick one",
                 "options" => options(["Yes", " yes "])
               })

      assert "options must be different" in errors_on(cs).options
    end

    test "finds polls by code in any case, and by token" do
      poll = poll_fixture()
      assert Polls.get_by_code(String.downcase(poll.code)).id == poll.id
      assert Polls.get_by_token(poll.presenter_token).id == poll.id
      assert Polls.get_by_code("NOPE99") == nil
    end
  end

  describe "vote/3" do
    setup do
      poll = poll_fixture()
      [lunch, dinner] = poll.options
      %{poll: poll, lunch: lunch, dinner: dinner}
    end

    test "counts one vote per person and lets them change it", %{
      poll: poll,
      lunch: lunch,
      dinner: dinner
    } do
      assert :ok = Polls.vote(poll, "ana", lunch.id)
      assert :ok = Polls.vote(poll, "ben", lunch.id)
      assert :ok = Polls.vote(poll, "ana", dinner.id)

      assert %{
               total: 2,
               options: [%{label: "Lunch", votes: 1, percent: 50}, %{label: "Dinner", votes: 1}]
             } =
               Polls.results(poll)

      assert Polls.my_vote(poll, "ana") == dinner.id
    end

    test "keeps the first vote when changes are not allowed" do
      poll = poll_fixture(%{"allow_change" => "false"})
      [lunch, dinner] = poll.options
      assert :ok = Polls.vote(poll, "ana", lunch.id)
      assert {:error, :already_voted} = Polls.vote(poll, "ana", dinner.id)
      assert Polls.my_vote(poll, "ana") == lunch.id
    end

    test "refuses votes on a closed poll or for another poll's option", %{
      poll: poll,
      lunch: lunch
    } do
      other = poll_fixture()
      assert {:error, :unknown_option} = Polls.vote(poll, "ana", hd(other.options).id)
      {:ok, _} = Polls.close(poll)
      assert {:error, :closed} = Polls.vote(poll, "ana", lunch.id)
      {:ok, _} = Polls.reopen(poll)
      assert :ok = Polls.vote(poll, "ana", lunch.id)
    end

    test "broadcasts new results and status changes", %{poll: poll, lunch: lunch} do
      Polls.subscribe(poll)
      :ok = Polls.vote(poll, "ana", lunch.id)
      assert_receive {:results, %{total: 1}}
      {:ok, _} = Polls.close(poll)
      assert_receive {:status, :closed}
      :ok = Polls.reset(poll)
      assert_receive {:results, %{total: 0}}
    end

    test "many people voting at once are all counted", %{poll: poll, lunch: lunch, dinner: dinner} do
      parent = self()

      1..40
      |> Task.async_stream(
        fn i ->
          Ecto.Adapters.SQL.Sandbox.allow(Livepoll.Repo, parent, self())
          Polls.vote(poll, "voter-#{i}", if(rem(i, 4) == 0, do: dinner.id, else: lunch.id))
        end,
        max_concurrency: 10
      )
      |> Enum.each(fn {:ok, result} -> assert result == :ok end)

      assert %{total: 40, options: [%{votes: 30, percent: 75}, %{votes: 10, percent: 25}]} =
               Polls.results(poll)
    end
  end
end
