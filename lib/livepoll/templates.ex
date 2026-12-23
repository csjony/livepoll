defmodule Livepoll.Templates do
  @moduledoc "Ready-made decks to start a session from."

  @templates [
    %{
      key: "allhands",
      name: "All-hands",
      blurb: "Mood check, a quick decision, one word for next year, and open Q&A.",
      questions: [
        %{kind: :scale, prompt: "How was this quarter for you?"},
        %{
          kind: :choice,
          prompt: "Which day suits the team offsite?",
          options: ~w(Thursday Friday Monday)
        },
        %{kind: :words, prompt: "One word for next year?"}
      ]
    },
    %{
      key: "retro",
      name: "Team retro",
      blurb: "How the sprint felt, in a number and a word, and what to change first.",
      questions: [
        %{kind: :scale, prompt: "How did this sprint feel?"},
        %{kind: :words, prompt: "Describe the sprint in one word"},
        %{
          kind: :choice,
          prompt: "What should we change first?",
          options: ["Fewer meetings", "Clearer priorities", "Better handoffs", "More focus time"]
        }
      ]
    },
    %{
      key: "workshop",
      name: "Workshop check-in",
      blurb: "Find out what the room knows and wants before you start.",
      questions: [
        %{kind: :scale, prompt: "How familiar are you with today's topic?"},
        %{kind: :words, prompt: "What do you hope to learn today?"},
        %{
          kind: :choice,
          prompt: "Which format suits you best?",
          options: ["Talk", "Hands-on", "A mix"]
        }
      ]
    },
    %{
      key: "blank",
      name: "Blank",
      blurb: "Start empty and add your own questions.",
      questions: []
    }
  ]

  def all, do: @templates

  def get(key), do: Enum.find(@templates, &(&1.key == key)) || List.last(@templates)
end
