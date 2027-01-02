defmodule Livepoll.Polls do
  @moduledoc """
  Sessions, their questions, the audience's responses, and audience Q&A.

  Every change is broadcast, so every open presenter and audience view updates a moment
  later, on any node. Everyone hears the session's own topic:

    * `{:deck, poll, results}` - questions, the current question or settings changed
    * `{:cleared, question_id}` - the presenter removed the answers to a question
    * `{:results, question_id, results}` - answers arrived (counted by `Livepoll.Polls.Tally`)
    * `{:asks, asks}` - audience Q&A changed (also from the tally)

  Only the presenter hears the stage topic, which would be noise for a room of phones:

    * `{:reaction, emoji}` - someone in the audience reacted
    * presence changes, for the 'watching' count
  """

  import Ecto.Query

  alias Livepoll.Polls.{Answer, Ask, Option, Poll, Question, Tally, Vote}
  alias Livepoll.{Repo, Templates}

  # No 0/O or 1/I/L, so codes read out loud or off a slide are not mistyped.
  @code_alphabet ~c"ABCDEFGHJKMNPQRSTUVWXYZ23456789"
  @code_length 6
  @max_words_each 3
  @max_questions 50
  @reactions ~w(👍 👏 ❤️ 😂 🎉 🤔)

  def reactions, do: @reactions

  def topic(%Poll{id: id}), do: topic(id)
  def topic(id) when is_integer(id), do: "poll:#{id}"

  def stage_topic(%Poll{id: id}), do: "stage:#{id}"

  def subscribe(%Poll{} = poll), do: Phoenix.PubSub.subscribe(Livepoll.PubSub, topic(poll))

  def subscribe_stage(%Poll{} = poll),
    do: Phoenix.PubSub.subscribe(Livepoll.PubSub, stage_topic(poll))

  defp broadcast(poll_or_id, message),
    do: Phoenix.PubSub.broadcast(Livepoll.PubSub, topic(poll_or_id), message)

  # Two requests of one person about the same thing wait for each other, so a limit
  # checked before an insert still holds when they arrive together.
  defp one_at_a_time!(key),
    do: Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [key])

  ## Sessions

  def change_new_session(attrs \\ %{}), do: Poll.create_changeset(%Poll{}, attrs)

  @doc """
  Creates a session from a template, with a join code for the audience and a secret
  token for the presenter. The first question becomes the current one.
  """
  def create_session(attrs, template_key \\ "blank", attempts \\ 3) do
    template = Templates.get(template_key)

    changeset =
      %Poll{}
      |> Poll.create_changeset(attrs)
      |> Ecto.Changeset.put_change(:code, new_code())
      |> Ecto.Changeset.put_change(
        :presenter_token,
        :crypto.strong_rand_bytes(24) |> Base.url_encode64(padding: false)
      )
      |> Ecto.Changeset.unique_constraint(:code)

    result =
      Repo.transact(fn ->
        with {:ok, poll} <- Repo.insert(changeset) do
          questions =
            for {q, i} <- Enum.with_index(template.questions) do
              insert_question!(poll, q, i)
            end

          poll =
            case questions do
              [first | _] ->
                poll |> Ecto.Changeset.change(current_question_id: first.id) |> Repo.update!()

              [] ->
                poll
            end

          {:ok, poll}
        end
      end)

    case result do
      {:ok, poll} ->
        {:ok, load(poll.id)}

      {:error, %Ecto.Changeset{errors: errors} = cs} ->
        if Keyword.has_key?(errors, :code) and attempts > 1,
          do: create_session(attrs, template_key, attempts - 1),
          else: {:error, cs}
    end
  end

  @doc false
  def insert_question!(%Poll{id: poll_id}, attrs, position) do
    question =
      Repo.insert!(%Question{
        poll_id: poll_id,
        kind: attrs.kind,
        prompt: attrs.prompt,
        position: position,
        allow_change: Map.get(attrs, :allow_change, true)
      })

    options =
      for {label, i} <- Enum.with_index(Map.get(attrs, :options, [])) do
        Repo.insert!(%Option{question_id: question.id, label: label, position: i})
      end

    %{question | options: options}
  end

  def get_by_code(code) when is_binary(code) do
    code = code |> String.trim() |> String.upcase()

    with true <- code =~ ~r/\A[A-Z0-9]{1,6}\z/,
         %Poll{id: id} <- Repo.get_by(Poll, code: code) do
      load(id)
    else
      _ -> nil
    end
  end

  def get_by_token(token) when is_binary(token) do
    with true <- token =~ ~r/\A[\w-]{1,64}\z/,
         %Poll{id: id} <- Repo.get_by(Poll, presenter_token: token) do
      load(id)
    else
      _ -> nil
    end
  end

  @doc "A session with its questions (and their options) in order."
  def load(id) do
    Poll |> Repo.get!(id) |> Repo.preload(questions: :options)
  end

  @doc "The question on screen now, or nil before any question exists."
  def current_question(%Poll{questions: questions, current_question_id: id}),
    do: Enum.find(questions, &(&1.id == id)) || List.first(questions)

  def change_settings(%Poll{} = poll, attrs \\ %{}), do: Poll.settings_changeset(poll, attrs)

  def update_settings(%Poll{} = poll, attrs) do
    with {:ok, _} <- poll |> Poll.settings_changeset(attrs) |> Repo.update() do
      {:ok, deck_changed(poll)}
    end
  end

  @doc "Shows another question to the audience."
  def go_to(%Poll{} = poll, question_id) do
    if Enum.any?(poll.questions, &(&1.id == question_id)) do
      from(p in Poll, where: p.id == ^poll.id)
      |> Repo.update_all(set: [current_question_id: question_id])

      {:ok, deck_changed(poll)}
    else
      {:error, :unknown_question}
    end
  end

  def step(%Poll{} = poll, direction) when direction in [:next, :previous] do
    ids = Enum.map(poll.questions, & &1.id)
    current = current_question(poll)
    index = Enum.find_index(ids, &(current && &1 == current.id)) || 0
    target = if direction == :next, do: index + 1, else: index - 1

    if target >= 0 and target < length(ids),
      do: go_to(poll, Enum.at(ids, target)),
      else: {:ok, poll}
  end

  # The results travel with the deck, so a room of phones doesn't count them again each.
  defp deck_changed(%Poll{id: id}) do
    poll = load(id)
    question = current_question(poll)
    broadcast(poll, {:deck, poll, question && results(question)})
    poll
  end

  ## Questions

  def change_question(%Question{} = question, attrs \\ %{}) do
    question = Repo.preload(question, :options)

    question
    |> Map.put(:options_text, Question.options_text(question))
    |> Question.changeset(attrs)
  end

  def new_question(%Poll{} = poll),
    do: %Question{poll_id: poll.id, kind: :choice, options: [], position: length(poll.questions)}

  def add_question(%Poll{} = poll, attrs) do
    {count, last} =
      Repo.one(
        from q in Question,
          where: q.poll_id == ^poll.id,
          select: {count(), coalesce(max(q.position), -1)}
      )

    changeset =
      Question.changeset(%Question{poll_id: poll.id, position: last + 1, options: []}, attrs)

    changeset =
      if count >= @max_questions,
        do:
          Ecto.Changeset.add_error(
            changeset,
            :prompt,
            "a session holds #{@max_questions} questions"
          ),
        else: changeset

    case Repo.insert(changeset) do
      {:ok, question} ->
        if is_nil(poll.current_question_id) do
          from(p in Poll, where: p.id == ^poll.id)
          |> Repo.update_all(set: [current_question_id: question.id])
        end

        {:ok, question, deck_changed(poll)}

      error ->
        error
    end
  end

  @doc """
  Saves an edited question. Changing its kind clears the answers it had; taking an
  option away, or wording it differently, clears the answers that option had.
  """
  def update_question(%Question{} = question, attrs) do
    question = Repo.preload(question, :options)

    changeset =
      question
      |> Map.put(:options_text, Question.options_text(question))
      |> Question.changeset(attrs)

    Repo.transact(fn ->
      with {:ok, updated} <- Repo.update(changeset) do
        if updated.kind != question.kind, do: clear_responses(updated)
        {:ok, updated}
      end
    end)
    |> case do
      {:ok, updated} ->
        poll = deck_changed(%Poll{id: question.poll_id})
        broadcast(question.poll_id, {:cleared, updated.id})
        {:ok, updated, poll}

      error ->
        error
    end
  end

  @doc "Deletes a question. If it was on screen, the one that takes its place is shown."
  def delete_question(%Question{} = question) do
    # Another tab may have deleted it already.
    Repo.delete(question, allow_stale: true)
    renumber(question.poll_id)
    poll = load(question.poll_id)

    if is_nil(poll.current_question_id) and poll.questions != [] do
      next = Enum.at(poll.questions, question.position) || List.last(poll.questions)

      from(p in Poll, where: p.id == ^poll.id)
      |> Repo.update_all(set: [current_question_id: next.id])
    end

    {:ok, deck_changed(poll)}
  end

  def move_question(%Question{} = question, direction) when direction in [:up, :down] do
    ids =
      from(q in Question,
        where: q.poll_id == ^question.poll_id,
        order_by: q.position,
        select: q.id
      )
      |> Repo.all()

    index = Enum.find_index(ids, &(&1 == question.id))
    other = if direction == :up, do: index - 1, else: index + 1

    if other >= 0 and other < length(ids) do
      ids =
        ids |> List.replace_at(index, Enum.at(ids, other)) |> List.replace_at(other, question.id)

      write_positions(ids)
    end

    {:ok, deck_changed(%Poll{id: question.poll_id})}
  end

  defp renumber(poll_id) do
    from(q in Question, where: q.poll_id == ^poll_id, order_by: q.position, select: q.id)
    |> Repo.all()
    |> write_positions()
  end

  defp write_positions(ids) do
    for {id, i} <- Enum.with_index(ids) do
      from(q in Question, where: q.id == ^id) |> Repo.update_all(set: [position: i])
    end

    :ok
  end

  def set_locked(%Question{} = question, locked) when is_boolean(locked) do
    from(q in Question, where: q.id == ^question.id) |> Repo.update_all(set: [locked: locked])
    {:ok, deck_changed(%Poll{id: question.poll_id})}
  end

  @doc "Removes every response to one question."
  def reset_question(%Question{} = question) do
    Repo.transact(fn -> {:ok, clear_responses(question)} end)
    broadcast(question.poll_id, {:cleared, question.id})
    :ok
  end

  defp clear_responses(%Question{id: id}) do
    from(q in Question, where: q.id == ^id) |> Repo.update_all(set: [hidden_words: []])
    Repo.delete_all(from v in Vote, where: v.question_id == ^id)
    Repo.delete_all(from a in Answer, where: a.question_id == ^id)
    :ok
  end

  @doc """
  Takes a word off the cloud, whoever sent it and however often, until the presenter
  brings the hidden words back. The answers stay, so nobody gets another try with them.
  """
  def hide_word(%Question{kind: :words} = question, word) do
    from(q in Question,
      where: q.id == ^question.id and ^word not in q.hidden_words,
      update: [push: [hidden_words: ^word]]
    )
    |> Repo.update_all([])

    {:ok, deck_changed(%Poll{id: question.poll_id})}
  end

  def show_hidden_words(%Question{} = question) do
    from(q in Question, where: q.id == ^question.id) |> Repo.update_all(set: [hidden_words: []])
    {:ok, deck_changed(%Poll{id: question.poll_id})}
  end

  ## Responses

  @doc """
  Records a choice (an option id) or a rating (1 to 5), or changes it when the
  question allows that. The insert relies on the unique index, so two tabs answering
  at the same moment still end with one vote per person.
  """
  def respond(%Question{} = question, voter_id, value) when is_binary(voter_id) do
    while_open(question, fn question ->
      with {:ok, fields} <- vote_fields(question, value) do
        now = DateTime.utc_now(:second)

        vote =
          struct!(
            Vote,
            [question_id: question.id, voter_id: voter_id, inserted_at: now, updated_at: now] ++
              fields
          )

        on_conflict =
          if question.allow_change,
            do: [set: fields ++ [updated_at: now]],
            else: :nothing

        case Repo.insert(vote,
               on_conflict: on_conflict,
               conflict_target: [:question_id, :voter_id]
             ) do
          {:ok, %Vote{id: nil}} -> {:error, :already_voted}
          {:ok, _} -> {:ok, :ok}
        end
      end
    end)
  end

  # Runs `fun` while the question is open. The shared lock lets the whole room answer side
  # by side, but makes "close answers" wait for answers on their way in, and the other way
  # round: once the presenter sees it closed, nothing is added.
  defp while_open(%Question{} = question, fun) do
    Repo.transact(fn ->
      case Repo.one(from q in Question, where: q.id == ^question.id, lock: "FOR SHARE") do
        nil -> {:error, :closed}
        %{locked: true} -> {:error, :closed}
        question -> fun.(question)
      end
    end)
    |> case do
      {:ok, _} ->
        Tally.changed(question.poll_id, question.id)
        :ok

      error ->
        error
    end
  end

  defp vote_fields(%Question{kind: :choice, id: id}, option_id) when is_integer(option_id) do
    if Repo.exists?(from o in Option, where: o.id == ^option_id and o.question_id == ^id),
      do: {:ok, [option_id: option_id, value: nil]},
      else: {:error, :unknown_option}
  end

  defp vote_fields(%Question{kind: :scale}, value) when value in 1..5,
    do: {:ok, [value: value, option_id: nil]}

  defp vote_fields(_question, _value), do: {:error, :unknown_option}

  @doc "Adds a word (or a short phrase) to a word-cloud question; three per person."
  def add_word(%Question{kind: :words} = question, voter_id, text) when is_binary(voter_id) do
    text = text |> String.trim() |> String.replace(~r/\s+/u, " ")

    while_open(question, fn question ->
      one_at_a_time!("words:#{question.id}:#{voter_id}")

      mine =
        Repo.aggregate(
          from(a in Answer, where: a.question_id == ^question.id and a.voter_id == ^voter_id),
          :count
        )

      cond do
        text == "" ->
          {:error, :empty}

        # The column holds 40 code points, and an emoji can be made of several.
        String.length(text) > 25 or length(String.codepoints(text)) > 40 ->
          {:error, :too_long}

        mine >= @max_words_each ->
          {:error, :enough}

        true ->
          Repo.insert(%Answer{question_id: question.id, voter_id: voter_id, text: text})
      end
    end)
  end

  def max_words_each, do: @max_words_each

  @doc "What this person answered: an option id, a rating, a list of words, or nil."
  def my_response(%Question{kind: :words, id: id}, voter_id) do
    Repo.all(
      from a in Answer,
        where: a.question_id == ^id and a.voter_id == ^voter_id,
        order_by: a.id,
        select: a.text
    )
  end

  def my_response(%Question{kind: kind, id: id}, voter_id) do
    field = if kind == :choice, do: :option_id, else: :value

    Repo.one(
      from v in Vote,
        where: v.question_id == ^id and v.voter_id == ^voter_id,
        select: field(v, ^field)
    )
  end

  @doc "The results of one question, shaped for its kind."
  def results(question, opts \\ [])

  def results(id, opts) when is_integer(id), do: Question |> Repo.get(id) |> results(opts)

  # Deleted while someone was still answering it.
  def results(nil, _opts), do: nil

  def results(%Question{kind: :choice, id: id}, _opts) do
    rows =
      Repo.all(
        from o in Option,
          left_join: v in Vote,
          on: v.option_id == o.id,
          where: o.question_id == ^id,
          group_by: o.id,
          order_by: o.position,
          select: %{id: o.id, label: o.label, votes: count(v.id)}
      )

    total = Enum.sum_by(rows, & &1.votes)
    leader = rows |> Enum.map(& &1.votes) |> Enum.max(fn -> 0 end)

    %{
      kind: :choice,
      total: total,
      options:
        Enum.map(rows, fn row ->
          row
          |> Map.put(:percent, percent(row.votes, total))
          |> Map.put(:leading, total > 0 and row.votes == leader)
        end)
    }
  end

  def results(%Question{kind: :scale, id: id}, _opts) do
    counts =
      Repo.all(
        from v in Vote,
          where: v.question_id == ^id and not is_nil(v.value),
          group_by: v.value,
          select: {v.value, count(v.id)}
      )
      |> Map.new()

    total = counts |> Map.values() |> Enum.sum()
    sum = Enum.sum(for {value, n} <- counts, do: value * n)

    %{
      kind: :scale,
      total: total,
      average: if(total == 0, do: nil, else: Float.round(sum / total, 1)),
      levels:
        for value <- 1..5 do
          votes = Map.get(counts, value, 0)
          %{value: value, votes: votes, percent: percent(votes, total)}
        end
    }
  end

  # The cloud shows the 40 most frequent words; the export asks for all of them.
  def results(%Question{kind: :words, id: id, hidden_words: hidden}, opts) do
    answers =
      from a in Answer,
        where: a.question_id == ^id and fragment("lower(?)", a.text) not in ^hidden

    rows =
      Repo.all(
        from a in answers,
          group_by: fragment("lower(?)", a.text),
          order_by: [desc: count(a.id), asc: fragment("lower(?)", a.text)],
          limit: ^Keyword.get(opts, :limit, 40),
          select: {fragment("lower(?)", a.text), count(a.id)}
      )

    people = Repo.one(from a in answers, select: count(a.voter_id, :distinct))

    top = rows |> Enum.map(&elem(&1, 1)) |> Enum.max(fn -> 1 end)

    %{
      kind: :words,
      total: people,
      hidden: length(hidden),
      words:
        rows
        |> Enum.map(fn {text, n} -> %{text: text, count: n, size: 1 + round(4 * n / top)} end)
        |> Enum.sort_by(&:erlang.phash2(&1.text))
    }
  end

  defp percent(_n, 0), do: 0
  defp percent(n, total), do: round(n * 100 / total)

  @doc "How many people answered each question, for the presenter's deck list."
  def response_counts(%Poll{id: poll_id}) do
    votes =
      from v in Vote,
        join: q in Question,
        on: q.id == v.question_id,
        where: q.poll_id == ^poll_id,
        group_by: v.question_id,
        select: {v.question_id, count(v.id)}

    words =
      from a in Answer,
        join: q in Question,
        on: q.id == a.question_id,
        where: q.poll_id == ^poll_id,
        group_by: a.question_id,
        select: {a.question_id, count(a.voter_id, :distinct)}

    Map.merge(Map.new(Repo.all(votes)), Map.new(Repo.all(words)))
  end

  @doc "Every response in a session as CSV rows, for the presenter's export."
  def export_rows(%Poll{} = poll) do
    header = ["Question", "Kind", "Answer", "Responses", "Share"]

    rows =
      Enum.flat_map(poll.questions, fn q ->
        case results(q, limit: 100_000) do
          %{kind: :choice} = r ->
            Enum.map(r.options, &[q.prompt, "choice", &1.label, &1.votes, "#{&1.percent}%"])

          %{kind: :scale} = r ->
            Enum.map(r.levels, &[q.prompt, "rating", "#{&1.value}", &1.votes, "#{&1.percent}%"]) ++
              [[q.prompt, "rating", "average", r.average || "", ""]]

          %{kind: :words} = r ->
            Enum.map(r.words, &[q.prompt, "word cloud", &1.text, &1.count, ""])
        end
      end)

    asks =
      poll
      |> list_asks(include_hidden: true)
      |> Enum.map(&["Audience Q&A", to_string(&1.status), &1.body, &1.upvotes, &1.name || ""])

    [header | rows ++ asks]
  end

  ## Audience Q&A

  def change_ask(attrs \\ %{}), do: Ask.changeset(%Ask{}, attrs)

  def ask(%Poll{} = poll, voter_id, attrs) do
    Repo.transact(fn ->
      one_at_a_time!("asks:#{poll.id}:#{voter_id}")

      recent =
        Repo.aggregate(
          from(a in Ask,
            where:
              a.poll_id == ^poll.id and a.voter_id == ^voter_id and
                a.inserted_at > ago(1, "minute")
          ),
          :count
        )

      cond do
        not Repo.exists?(from p in Poll, where: p.id == ^poll.id and p.qa_enabled) ->
          {:error, :closed}

        recent >= 3 ->
          {:error, :too_fast}

        true ->
          %Ask{poll_id: poll.id, voter_id: voter_id} |> Ask.changeset(attrs) |> Repo.insert()
      end
    end)
    |> tap(&if match?({:ok, _}, &1), do: Tally.changed(poll.id, :asks))
  end

  @doc "Audience questions, most upvoted first, answered ones last."
  def list_asks(poll_or_id, opts \\ [])
  def list_asks(%Poll{id: id}, opts), do: list_asks(id, opts)

  def list_asks(poll_id, opts) when is_integer(poll_id) do
    statuses = if opts[:include_hidden], do: [:open, :answered, :hidden], else: [:open, :answered]

    Repo.all(
      from a in Ask,
        where: a.poll_id == ^poll_id and a.status in ^statuses,
        order_by: [
          asc: fragment("CASE ? WHEN 'open' THEN 0 WHEN 'answered' THEN 1 ELSE 2 END", a.status),
          desc: a.upvotes,
          asc: a.inserted_at,
          asc: a.id
        ]
    )
  end

  @doc "The ids of the audience questions this person upvoted."
  def my_upvotes(%Poll{id: poll_id}, voter_id) do
    from(v in "ask_votes",
      join: a in Ask,
      on: a.id == v.ask_id,
      where: a.poll_id == ^poll_id and v.voter_id == ^voter_id,
      select: v.ask_id
    )
    |> Repo.all()
    |> MapSet.new()
  end

  @doc "Upvotes an audience question, or takes the upvote back. Says which it was."
  def toggle_upvote(%Poll{id: poll_id}, ask_id, voter_id) when is_integer(ask_id) do
    Repo.transact(fn ->
      # Locking the question keeps its count and the votes behind it in step when
      # several people tap at the same moment.
      ask =
        Repo.one(
          from a in Ask,
            where: a.id == ^ask_id and a.poll_id == ^poll_id and a.status != :hidden,
            lock: "FOR UPDATE"
        )

      if ask do
        mine = from v in "ask_votes", where: v.ask_id == ^ask_id and v.voter_id == ^voter_id
        {removed, _} = Repo.delete_all(mine)

        if removed == 0,
          do: Repo.insert_all("ask_votes", [%{ask_id: ask_id, voter_id: voter_id}])

        by = if removed == 0, do: 1, else: -1
        from(a in Ask, where: a.id == ^ask_id) |> Repo.update_all(inc: [upvotes: by])
        {:ok, if(removed == 0, do: :added, else: :removed)}
      else
        {:error, :not_found}
      end
    end)
    |> tap(&if match?({:ok, _}, &1), do: Tally.changed(poll_id, :asks))
  end

  def set_ask_status(%Poll{} = poll, ask_id, status) when status in [:open, :answered, :hidden] do
    {n, _} =
      from(a in Ask, where: a.id == ^ask_id and a.poll_id == ^poll.id)
      |> Repo.update_all(set: [status: status, updated_at: DateTime.utc_now(:second)])

    if n == 1, do: Tally.changed(poll.id, :asks)
    :ok
  end

  ## Reactions

  def react(%Poll{} = poll, emoji) when emoji in @reactions do
    Phoenix.PubSub.broadcast(Livepoll.PubSub, stage_topic(poll), {:reaction, emoji})
    :ok
  end

  def react(_poll, _emoji), do: {:error, :unknown_reaction}

  defp new_code do
    for _ <- 1..@code_length, into: "", do: <<Enum.random(@code_alphabet)>>
  end
end
