defmodule Livepoll.Demo do
  @moduledoc """
  The public demo's sample session, a company all-hands. With `LIVEPOLL_DEMO=1` the
  server recreates it at every start, with answers and audience questions already in,
  and the home page links to it. `Livepoll.Demo.Crowd` then keeps a light trickle of
  made-up votes coming, so the screens move while a visitor watches.
  """

  import Ecto.Query

  alias Livepoll.Polls
  alias Livepoll.Polls.{Answer, Ask, Poll, Vote}
  alias Livepoll.Repo

  @code "TEAM24"
  @presenter_token "demo-presenter-screen"

  def enabled?, do: Application.get_env(:livepoll, :demo, false)
  def code, do: @code
  def presenter_token, do: @presenter_token

  @questions [
    %{kind: :scale, prompt: "How was this quarter for you?"},
    %{
      kind: :choice,
      prompt: "Which day suits the team offsite?",
      options: ~w(Thursday Friday Monday)
    },
    %{kind: :words, prompt: "One word for next year?"},
    %{
      kind: :choice,
      prompt: "Where should we put more effort next quarter?",
      options: ["Faster sync", "Mobile app", "Team plans", "Integrations"]
    }
  ]

  @words ~w(growth growth growth growth growth focus focus focus focus teamwork teamwork teamwork
            customers customers customers momentum momentum calm calm quality quality launch launch
            learning balance speed clarity fun mobile simplify trust)
         |> Kernel.++(["ship it", "ship it", "ship it", "less meetings", "bold"])

  @asks [
    {"Will the offsite be remote-friendly for people who can't travel?", "Priya", 14, :open},
    {"Any plans to hire more support people next quarter?", nil, 11, :open},
    {"What's the timeline for the mobile app redesign?", "Diego", 9, :open},
    {"Can we get a shared calendar of release dates?", "Hana", 6, :open},
    {"How did the new pricing land with existing customers?", nil, 4, :open},
    {"Is the Friday no-meeting rule staying?", "Sam", 12, :answered}
  ]

  @doc "Deletes the old demo session and sessions older than a week, then creates the demo."
  def reset do
    week_ago = DateTime.add(DateTime.utc_now(), -7, :day)
    Repo.delete_all(from p in Poll, where: p.code == @code or p.inserted_at < ^week_ago)

    poll =
      Repo.insert!(%Poll{
        title: "Northwind all-hands, Q4",
        code: @code,
        presenter_token: @presenter_token,
        show_results: true,
        qa_enabled: true
      })

    [mood, offsite, word, effort] =
      for {q, i} <- Enum.with_index(@questions), do: Polls.insert_question!(poll, q, i)

    rate(mood, [1, 2, 6, 14, 10])
    choose(offsite, [14, 9, 5])
    choose(effort, [11, 8, 6, 3])

    for {text, i} <- Enum.with_index(@words) do
      Repo.insert!(%Answer{question_id: word.id, voter_id: "demo-w#{div(i, 2)}", text: text})
    end

    for {{body, name, upvotes, status}, i} <- Enum.with_index(@asks) do
      ask =
        Repo.insert!(%Ask{
          poll_id: poll.id,
          voter_id: "demo-ask-#{i}",
          name: name,
          body: body,
          status: status,
          upvotes: upvotes,
          inserted_at: DateTime.add(DateTime.utc_now(:second), -(30 - i * 4), :minute)
        })

      Repo.insert_all(
        "ask_votes",
        for(n <- 1..upvotes//1, do: %{ask_id: ask.id, voter_id: "demo-up-#{n}"})
      )
    end

    poll |> Ecto.Changeset.change(current_question_id: offsite.id) |> Repo.update!()
  end

  defp rate(question, counts) do
    for {n, value} <- Enum.with_index(counts, 1), i <- 1..n//1 do
      Repo.insert!(%Vote{
        question_id: question.id,
        value: value,
        voter_id: "demo-#{question.id}-#{value}-#{i}"
      })
    end
  end

  defp choose(question, counts) do
    for {n, option} <- Enum.zip(counts, question.options), i <- 1..n//1 do
      Repo.insert!(%Vote{
        question_id: question.id,
        option_id: option.id,
        voter_id: "demo-#{option.id}-#{i}"
      })
    end
  end
end
