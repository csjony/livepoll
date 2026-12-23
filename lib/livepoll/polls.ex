defmodule Livepoll.Polls do
  @moduledoc """
  Sessions, their questions, the audience's responses, and audience Q&A.

  Every change is broadcast on the session's PubSub topic, so every open presenter
  and audience view updates within milliseconds, on any node:

    * `{:deck, poll}` - questions, the current question or settings changed
    * `{:results, question_id, results}` - a response arrived or was cleared
    * `:asks` - audience Q&A changed
    * `{:reaction, emoji}` - someone in the audience reacted
  """

  import Ecto.Query

  alias Livepoll.Polls.{Answer, Ask, Option, Poll, Question, Vote}
  alias Livepoll.{Repo, Templates}

  # No 0/O or 1/I/L, so codes read out loud or off a slide are not mistyped.
  @code_alphabet ~c"ABCDEFGHJKMNPQRSTUVWXYZ23456789"
  @code_length 6
  @max_words_each 3
  @reactions ~w(👍 👏 ❤️ 😂 🎉 🤔)

  def reactions, do: @reactions

  def topic(%Poll{id: id}), do: topic(id)
  def topic(id) when is_integer(id), do: "poll:#{id}"

  def subscribe(%Poll{} = poll), do: Phoenix.PubSub.subscribe(Livepoll.PubSub, topic(poll))

  defp broadcast(poll_or_id, message),
    do: Phoenix.PubSub.broadcast(Livepoll.PubSub, topic(poll_or_id), message)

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
    case Repo.get_by(Poll, code: code |> String.trim() |> String.upcase()) do
      nil -> nil
      poll -> load(poll.id)
    end
  end

  def get_by_token(token) when is_binary(token) do
    case Repo.get_by(Poll, presenter_token: token) do
      nil -> nil
      poll -> load(poll.id)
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

  defp deck_changed(%Poll{id: id}) do
    poll = load(id)
    broadcast(poll, {:deck, poll})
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
    position = (Enum.map(poll.questions, & &1.position) |> Enum.max(fn -> -1 end)) + 1

    %Question{poll_id: poll.id, position: position, options: []}
    |> Question.changeset(attrs)
    |> Repo.insert()
    |> case do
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

  @doc "Saves an edited question. Changing its kind clears the responses it had."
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
        broadcast(question.poll_id, {:results, updated.id, results(updated)})
        {:ok, updated, deck_changed(%Poll{id: question.poll_id})}

      error ->
        error
    end
  end

  def delete_question(%Question{} = question) do
    Repo.delete!(question)
    renumber(question.poll_id)
    poll = load(question.poll_id)

    if is_nil(poll.current_question_id) and poll.questions != [] do
      from(p in Poll, where: p.id == ^poll.id)
      |> Repo.update_all(set: [current_question_id: hd(poll.questions).id])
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
    clear_responses(question)
    broadcast(question.poll_id, {:results, question.id, results(question)})
    :ok
  end

  defp clear_responses(%Question{id: id}) do
    Repo.delete_all(from v in Vote, where: v.question_id == ^id)
    Repo.delete_all(from a in Answer, where: a.question_id == ^id)
  end

  ## Responses

  @doc """
  Records a choice (an option id) or a rating (1 to 5), or changes it when the
  question allows that. The insert relies on the unique index, so two tabs answering
  at the same moment still end with one vote per person.
  """
  def respond(%Question{} = question, voter_id, value) when is_binary(voter_id) do
    question = Repo.reload!(question)

    with :ok <- open?(question),
         {:ok, fields} <- vote_fields(question, value) do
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

      case Repo.insert(vote, on_conflict: on_conflict, conflict_target: [:question_id, :voter_id]) do
        {:ok, %Vote{id: nil}} ->
          {:error, :already_voted}

        {:ok, _} ->
          broadcast(question.poll_id, {:results, question.id, results(question)})
          :ok
      end
    end
  end

  defp open?(%Question{locked: true}), do: {:error, :closed}
  defp open?(_question), do: :ok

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
    question = Repo.reload!(question)
    text = text |> String.trim() |> String.replace(~r/\s+/u, " ")

    mine =
      Repo.aggregate(
        from(a in Answer, where: a.question_id == ^question.id and a.voter_id == ^voter_id),
        :count
      )

    cond do
      question.locked ->
        {:error, :closed}

      text == "" ->
        {:error, :empty}

      String.length(text) > 25 ->
        {:error, :too_long}

      mine >= @max_words_each ->
        {:error, :enough}

      true ->
        Repo.insert!(%Answer{question_id: question.id, voter_id: voter_id, text: text})
        broadcast(question.poll_id, {:results, question.id, results(question)})
        :ok
    end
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
  def results(%Question{kind: :choice, id: id}) do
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

  def results(%Question{kind: :scale, id: id}) do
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

  def results(%Question{kind: :words, id: id}) do
    rows =
      Repo.all(
        from a in Answer,
          where: a.question_id == ^id,
          group_by: fragment("lower(?)", a.text),
          order_by: [desc: count(a.id), asc: fragment("lower(?)", a.text)],
          limit: 40,
          select: {fragment("lower(?)", a.text), count(a.id)}
      )

    people =
      Repo.one(
        from a in Answer, where: a.question_id == ^id, select: count(a.voter_id, :distinct)
      )

    top = rows |> Enum.map(&elem(&1, 1)) |> Enum.max(fn -> 1 end)

    %{
      kind: :words,
      total: people,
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
        case results(q) do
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
      |> list_asks(nil, include_hidden: true)
      |> Enum.map(&["Audience Q&A", to_string(&1.status), &1.body, &1.upvotes, &1.name || ""])

    [header | rows ++ asks]
  end

  ## Audience Q&A

  def change_ask(attrs \\ %{}), do: Ask.changeset(%Ask{}, attrs)

  def ask(%Poll{} = poll, voter_id, attrs) do
    recent =
      Repo.aggregate(
        from(a in Ask,
          where:
            a.poll_id == ^poll.id and a.voter_id == ^voter_id and a.inserted_at > ago(1, "minute")
        ),
        :count
      )

    cond do
      not poll.qa_enabled ->
        {:error, :closed}

      recent >= 3 ->
        {:error, :too_fast}

      true ->
        with {:ok, ask} <-
               %Ask{poll_id: poll.id, voter_id: voter_id} |> Ask.changeset(attrs) |> Repo.insert() do
          broadcast(poll, :asks)
          {:ok, ask}
        end
    end
  end

  @doc """
  Audience questions, most upvoted first, answered ones last. `voter_id` marks the
  ones this person asked or upvoted.
  """
  def list_asks(%Poll{id: poll_id}, voter_id, opts \\ []) do
    statuses = if opts[:include_hidden], do: [:open, :answered, :hidden], else: [:open, :answered]

    voted =
      if voter_id,
        do:
          from(v in "ask_votes", where: v.voter_id == ^voter_id, select: v.ask_id)
          |> Repo.all()
          |> MapSet.new(),
        else: MapSet.new()

    from(a in Ask,
      where: a.poll_id == ^poll_id and a.status in ^statuses,
      order_by: [
        asc: fragment("CASE ? WHEN 'open' THEN 0 WHEN 'answered' THEN 1 ELSE 2 END", a.status),
        desc: a.upvotes,
        asc: a.inserted_at
      ]
    )
    |> Repo.all()
    |> Enum.map(
      &%{
        &1
        | mine: voter_id != nil and &1.voter_id == voter_id,
          voted: MapSet.member?(voted, &1.id)
      }
    )
  end

  @doc "Upvotes an audience question, or takes the upvote back."
  def toggle_upvote(%Poll{id: poll_id} = poll, ask_id, voter_id) when is_integer(ask_id) do
    with %Ask{poll_id: ^poll_id} <- Repo.get(Ask, ask_id) do
      Repo.transact(fn ->
        {added, _} =
          Repo.insert_all("ask_votes", [%{ask_id: ask_id, voter_id: voter_id}],
            on_conflict: :nothing
          )

        if added == 0 do
          Repo.delete_all(
            from v in "ask_votes", where: v.ask_id == ^ask_id and v.voter_id == ^voter_id
          )
        end

        count = Repo.one(from v in "ask_votes", where: v.ask_id == ^ask_id, select: count())
        from(a in Ask, where: a.id == ^ask_id) |> Repo.update_all(set: [upvotes: count])
        {:ok, count}
      end)
      |> tap(fn _ -> broadcast(poll, :asks) end)
    else
      _ -> {:error, :not_found}
    end
  end

  def set_ask_status(%Poll{} = poll, ask_id, status) when status in [:open, :answered, :hidden] do
    {n, _} =
      from(a in Ask, where: a.id == ^ask_id and a.poll_id == ^poll.id)
      |> Repo.update_all(set: [status: status, updated_at: DateTime.utc_now(:second)])

    if n == 1, do: broadcast(poll, :asks)
    :ok
  end

  ## Reactions

  def react(%Poll{} = poll, emoji) when emoji in @reactions do
    broadcast(poll, {:reaction, emoji})
    :ok
  end

  def react(_poll, _emoji), do: {:error, :unknown_reaction}

  defp new_code do
    for _ <- 1..@code_length, into: "", do: <<Enum.random(@code_alphabet)>>
  end
end
