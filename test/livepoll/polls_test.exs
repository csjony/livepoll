defmodule Livepoll.PollsTest do
  use Livepoll.DataCase, async: false

  alias Livepoll.Polls
  alias Livepoll.Polls.Question

  @three [
    %{kind: :choice, prompt: "Lunch or dinner?", options: ["Lunch", "Dinner"]},
    %{kind: :scale, prompt: "How was the week?"},
    %{kind: :words, prompt: "One word for Monday?"}
  ]

  describe "sessions" do
    test "get a readable join code, a secret presenter token and the template's questions" do
      {:ok, poll} = Polls.create_session(%{"title" => "All-hands"}, "allhands")
      assert poll.code =~ ~r/^[A-HJKMNP-Z2-9]{6}$/
      assert byte_size(poll.presenter_token) >= 32
      assert Enum.map(poll.questions, & &1.kind) == [:scale, :choice, :words]
      assert Enum.map(poll.questions, & &1.position) == [0, 1, 2]
      assert Polls.current_question(poll).prompt == "How was this quarter for you?"

      assert Enum.map(Enum.at(poll.questions, 1).options, & &1.label) ==
               ~w(Thursday Friday Monday)
    end

    test "start empty from the blank template, and need a name" do
      {:ok, poll} = Polls.create_session(%{"title" => "Empty"}, "blank")
      assert poll.questions == []
      assert Polls.current_question(poll) == nil

      assert {:error, cs} = Polls.create_session(%{"title" => "  "}, "blank")
      assert "give the session a name" in errors_on(cs).title
    end

    test "are found by code in any case, and by token" do
      poll = session_fixture()
      assert Polls.get_by_code(" " <> String.downcase(poll.code)).id == poll.id
      assert Polls.get_by_token(poll.presenter_token).id == poll.id
      assert Polls.get_by_code("NOPE99") == nil
    end

    test "move through the deck and tell everyone watching" do
      poll = session_fixture(@three)
      [first, second, third] = poll.questions
      Polls.subscribe(poll)

      {:ok, poll} = Polls.step(poll, :next)
      assert poll.current_question_id == second.id
      assert_receive {:deck, %{current_question_id: id}, _results} when id == second.id

      {:ok, poll} = Polls.step(poll, :next)
      {:ok, poll} = Polls.step(poll, :next)
      assert poll.current_question_id == third.id

      {:ok, poll} = Polls.go_to(poll, first.id)
      {:ok, poll} = Polls.step(poll, :previous)
      assert poll.current_question_id == first.id
      assert {:error, :unknown_question} = Polls.go_to(poll, -1)
    end
  end

  describe "the question editor" do
    test "checks multiple-choice options" do
      check = fn text ->
        %Question{options: []}
        |> Question.changeset(%{
          "kind" => "choice",
          "prompt" => "Pick one",
          "options_text" => text
        })
        |> errors_on()
        |> Map.get(:options_text, [])
      end

      assert check.("Only one") == ["add at least two options, one per line"]
      assert check.("a\nb\nc\nd\ne\nf\ng") == ["use at most six options"]
      assert check.("Yes\n yes ") == ["options must be different"]
      assert check.("Yes\n\nNo\n") == []
    end

    test "adds, reorders, edits and deletes questions" do
      poll = session_fixture()
      [lunch_q] = poll.questions

      {:ok, rating, _poll} = Polls.add_question(poll, %{"kind" => "scale", "prompt" => "Rate it"})
      assert rating.position == 1
      {:ok, poll} = Polls.move_question(rating, :up)
      assert Enum.map(poll.questions, & &1.id) == [rating.id, lunch_q.id]

      {:ok, renamed, _poll} =
        Polls.update_question(lunch_q, %{
          "prompt" => "Lunch, dinner or both?",
          "options_text" => "Lunch\nDinner\nBoth"
        })

      assert renamed.prompt == "Lunch, dinner or both?"

      assert Enum.map(
               Polls.load(poll.id).questions |> List.last() |> Map.get(:options),
               & &1.label
             ) ==
               ["Lunch", "Dinner", "Both"]

      {:ok, poll} = Polls.delete_question(rating)
      assert Enum.map(poll.questions, &{&1.id, &1.position}) == [{lunch_q.id, 0}]
    end

    test "keeps votes when the options stay the same, and clears them when the kind changes" do
      poll = session_fixture()
      [q] = poll.questions
      :ok = Polls.respond(q, "ana", hd(q.options).id)

      {:ok, same, _} =
        Polls.update_question(q, %{
          "prompt" => "Lunch or dinner, really?",
          "options_text" => "Lunch\nDinner"
        })

      assert %{total: 1} = Polls.results(same)

      {:ok, scale, _} = Polls.update_question(same, %{"kind" => "scale"})
      assert %{kind: :scale, total: 0} = Polls.results(scale)
    end
  end

  test "deleting the question on screen shows the one that takes its place" do
    poll = session_fixture(@three)
    [first, second, third] = poll.questions
    {:ok, poll} = Polls.go_to(poll, second.id)
    {:ok, poll} = Polls.delete_question(Enum.at(poll.questions, 1))
    assert poll.current_question_id == third.id
    {:ok, poll} = Polls.delete_question(Enum.at(poll.questions, 1))
    assert poll.current_question_id == first.id
    # Deleted from another tab in the meantime.
    assert {:ok, _} = Polls.delete_question(second)
  end

  test "a session holds fifty questions" do
    poll = session_fixture(for i <- 1..50, do: %{kind: :scale, prompt: "Number #{i}"})
    attrs = %{"kind" => "scale", "prompt" => "One more"}
    assert {:error, changeset} = Polls.add_question(poll, attrs)
    assert ["a session holds 50 questions"] = errors_on(changeset).prompt
  end

  test "a code or a link that can't exist is simply not found" do
    for odd <- ["", "\0", "TEAM24'--", String.duplicate("A", 500)] do
      assert Polls.get_by_code(odd) == nil
      assert Polls.get_by_token(odd) == nil
    end
  end

  describe "multiple choice" do
    setup do
      poll = session_fixture()
      [question] = poll.questions
      [lunch, dinner] = question.options
      %{poll: poll, question: question, lunch: lunch, dinner: dinner}
    end

    test "counts one vote per person and lets them change it", c do
      assert :ok = Polls.respond(c.question, "ana", c.lunch.id)
      assert :ok = Polls.respond(c.question, "ben", c.lunch.id)
      assert :ok = Polls.respond(c.question, "ana", c.dinner.id)

      assert %{
               total: 2,
               options: [
                 %{label: "Lunch", votes: 1, percent: 50, leading: true},
                 %{label: "Dinner", votes: 1, leading: true}
               ]
             } = Polls.results(c.question)

      assert Polls.my_response(c.question, "ana") == c.dinner.id
    end

    test "keeps the first vote when changes are not allowed" do
      poll =
        session_fixture([%{kind: :choice, prompt: "Pick", options: ~w(A B), allow_change: false}])

      [q] = poll.questions
      [a, b] = q.options
      assert :ok = Polls.respond(q, "ana", a.id)
      assert {:error, :already_voted} = Polls.respond(q, "ana", b.id)
      assert Polls.my_response(q, "ana") == a.id
    end

    test "refuses answers to a closed question or with another question's option", c do
      other = session_fixture()
      other_option = other.questions |> hd() |> Map.get(:options) |> hd()
      assert {:error, :unknown_option} = Polls.respond(c.question, "ana", other_option.id)

      {:ok, _} = Polls.set_locked(c.question, true)
      assert {:error, :closed} = Polls.respond(c.question, "ana", c.lunch.id)
      {:ok, _} = Polls.set_locked(c.question, false)
      assert :ok = Polls.respond(c.question, "ana", c.lunch.id)
    end

    test "broadcasts new results, and clearing them", c do
      Polls.subscribe(c.poll)
      :ok = Polls.respond(c.question, "ana", c.lunch.id)
      question_id = c.question.id
      assert_receive {:results, ^question_id, %{total: 1}}
      :ok = Polls.reset_question(c.question)
      assert_receive {:cleared, ^question_id}
      assert %{total: 0} = Polls.results(c.question)
    end

    test "an option keeps its votes when it moves, and loses them when it is reworded", c do
      :ok = Polls.respond(c.question, "ana", c.lunch.id)
      :ok = Polls.respond(c.question, "ben", c.dinner.id)

      {:ok, q, _} = Polls.update_question(c.question, %{"options_text" => "Both\nDinner\nlunch"})
      assert ["Both", "Dinner", "lunch"] = Enum.map(Polls.results(q).options, & &1.label)
      assert [0, 1, 1] = Enum.map(Polls.results(q).options, & &1.votes)

      {:ok, q, _} = Polls.update_question(q, %{"options_text" => "Brunch\nDinner"})
      assert [0, 1] = Enum.map(Polls.results(q).options, & &1.votes)
    end
  end

  describe "ratings" do
    test "take 1 to 5 and report the average and the spread" do
      poll = session_fixture([%{kind: :scale, prompt: "How was it?"}])
      [q] = poll.questions

      for {voter, value} <- [{"a", 5}, {"b", 4}, {"c", 4}, {"d", 3}],
          do: :ok = Polls.respond(q, voter, value)

      assert {:error, :unknown_option} = Polls.respond(q, "e", 6)

      assert %{total: 4, average: 4.0, levels: levels} = Polls.results(q)
      assert Enum.map(levels, & &1.votes) == [0, 0, 1, 2, 1]
      assert Polls.my_response(q, "b") == 4
    end
  end

  describe "word clouds" do
    test "take three short answers each and group them regardless of case" do
      poll = session_fixture([%{kind: :words, prompt: "One word?"}])
      [q] = poll.questions

      assert :ok = Polls.add_word(q, "ana", "Growth")
      assert :ok = Polls.add_word(q, "ana", "  focus  ")
      assert :ok = Polls.add_word(q, "ana", "calm")
      assert {:error, :enough} = Polls.add_word(q, "ana", "more")
      assert :ok = Polls.add_word(q, "ben", "growth")
      assert {:error, :too_long} = Polls.add_word(q, "ben", String.duplicate("x", 26))
      assert {:error, :empty} = Polls.add_word(q, "ben", "   ")

      assert %{total: 2, words: words} = Polls.results(q)
      assert Enum.find(words, &(&1.text == "growth")) == %{text: "growth", count: 2, size: 5}
      assert Enum.find(words, &(&1.text == "focus")).size == 3
      assert Polls.my_response(q, "ana") == ["Growth", "focus", "calm"]
    end

    test "a family of emoji is refused kindly, not by the database" do
      [q] = session_fixture([%{kind: :words, prompt: "One word?"}]).questions
      assert {:error, :too_long} = Polls.add_word(q, "ana", String.duplicate("👨‍👩‍👧‍👦", 8))
    end

    test "a word taken off the cloud stays off, for everyone, until it is brought back" do
      poll = session_fixture([%{kind: :words, prompt: "One word?"}])
      [q] = poll.questions
      :ok = Polls.add_word(q, "ana", "Rude")
      :ok = Polls.add_word(q, "ben", "calm")

      {:ok, _} = Polls.hide_word(q, "rude")
      {:ok, poll} = Polls.hide_word(q, "rude")
      :ok = Polls.add_word(q, "cleo", "RUDE")
      assert %{total: 1, hidden: 1, words: [%{text: "calm"}]} = Polls.results(q.id)
      refute Enum.any?(Polls.export_rows(poll), &("rude" in &1))

      {:ok, _} = Polls.show_hidden_words(q)
      assert %{total: 3, hidden: 0} = Polls.results(q.id)
    end

    test "the cloud shows 40 words and the export has them all" do
      poll = session_fixture([%{kind: :words, prompt: "One word?"}])
      [q] = poll.questions
      for i <- 1..45, do: :ok = Polls.add_word(q, "voter-#{i}", "word #{i}")
      assert length(Polls.results(q).words) == 40
      assert Enum.count(Polls.export_rows(poll), &(Enum.at(&1, 1) == "word cloud")) == 45
    end
  end

  describe "audience Q&A" do
    setup do
      %{poll: session_fixture()}
    end

    test "lists questions by upvotes and toggles an upvote", %{poll: poll} do
      {:ok, first} = Polls.ask(poll, "ana", %{"body" => "Is the offsite remote-friendly?"})

      {:ok, second} =
        Polls.ask(poll, "ben", %{"body" => "When is the next release?", "name" => "Ben"})

      {:ok, :added} = Polls.toggle_upvote(poll, second.id, "ana")
      assert [%{id: id, upvotes: 1}, %{voter_id: "ana"}] = Polls.list_asks(poll)
      assert id == second.id
      assert Polls.my_upvotes(poll, "ana") == MapSet.new([id])

      {:ok, :removed} = Polls.toggle_upvote(poll, second.id, "ana")
      assert [%{id: ^id, upvotes: 0} | _] = Enum.sort_by(Polls.list_asks(poll), & &1.id, :desc)
      assert Polls.my_upvotes(poll, "ana") == MapSet.new()

      :ok = Polls.set_ask_status(poll, first.id, :answered)
      :ok = Polls.set_ask_status(poll, second.id, :hidden)
      assert [%{status: :answered}] = Polls.list_asks(poll)
      assert {:error, :not_found} = Polls.toggle_upvote(poll, second.id, "ana")
      assert length(Polls.list_asks(poll, include_hidden: true)) == 2
    end

    test "checks questions, limits how fast one person asks, and respects Q&A off", %{poll: poll} do
      assert {:error, cs} = Polls.ask(poll, "ana", %{"body" => "hi"})
      assert "should be at least 5 character(s)" in errors_on(cs).body

      for i <- 1..3, do: {:ok, _} = Polls.ask(poll, "ana", %{"body" => "Question number #{i}"})
      assert {:error, :too_fast} = Polls.ask(poll, "ana", %{"body" => "Question number 4"})

      {:ok, poll} = Polls.update_settings(poll, %{qa_enabled: false})
      assert {:error, :closed} = Polls.ask(poll, "ben", %{"body" => "Anyone there?"})
    end
  end

  test "reactions are broadcast, unknown ones refused" do
    poll = session_fixture()
    Polls.subscribe_stage(poll)
    assert :ok = Polls.react(poll, "👏")
    assert_receive {:reaction, "👏"}
    assert {:error, :unknown_reaction} = Polls.react(poll, "<script>")
  end

  test "the export has a row per answer and the Q&A" do
    poll = session_fixture(@three)
    [choice, scale, words] = poll.questions
    :ok = Polls.respond(choice, "ana", hd(choice.options).id)
    :ok = Polls.respond(scale, "ana", 4)
    :ok = Polls.add_word(words, "ana", "Rested")
    {:ok, _} = Polls.ask(poll, "ana", %{"body" => "Pizza on Friday?"})

    [header | rows] = Polls.export_rows(poll)
    assert header == ["Question", "Kind", "Answer", "Responses", "Share"]
    assert ["Lunch or dinner?", "choice", "Lunch", 1, "100%"] in rows
    assert ["How was the week?", "rating", "average", 4.0, ""] in rows
    assert ["One word for Monday?", "word cloud", "rested", 1, ""] in rows
    assert ["Audience Q&A", "open", "Pizza on Friday?", 0, ""] in rows
  end
end
