defmodule LivepollWeb.PresentLive do
  @moduledoc """
  The presenter's console, reached by the secret link the creator gets. On the left the
  deck of questions, in the middle the question on screen with its live results, on the
  right audience Q&A. Arrow keys move through the deck; reactions from the audience float
  up over the results.
  """
  use LivepollWeb, :live_view

  alias Livepoll.{Polls, Presence}
  alias Livepoll.Polls.Question

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    case Polls.get_by_token(token) do
      nil ->
        {:ok,
         socket
         |> put_flash(:error, "That presenter link is not valid.")
         |> push_navigate(to: ~p"/")}

      poll ->
        if connected?(socket) do
          Polls.subscribe(poll)
          Polls.subscribe_stage(poll)
        end

        {:ok,
         socket
         |> assign(
           page_title: "Presenting: " <> poll.title,
           poll: poll,
           join_host: Application.get_env(:livepoll, :join_host) || URI.parse(url(~p"/")).host,
           watching: watching(poll),
           counts: Polls.response_counts(poll),
           editing: nil,
           settings: nil,
           confirm_reset: false,
           confirm_word: nil,
           confirm_delete: false
         )
         |> load_question()
         |> load_asks()
         |> stream(:reactions, [], limit: -16)}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="present" id="present" phx-window-keydown="key">
      <.flash_group flash={@flash} />
      <header class="pbar">
        <.link navigate={~p"/"} class="brand" title="Livepoll home"><span class="logo">L</span></.link>
        <div class="ptitle">
          <h1 class="session-title">{@poll.title}</h1>
          <button phx-click="settings" class="link small" id="open-settings">Settings</button>
        </div>
        <div class="joinbox" id="joinbox">
          <span>Join at <strong>{@join_host}</strong></span>
          <span>code <strong class="code" id="code">{@poll.code}</strong></span>
        </div>
        <span class="watching" id="watching"><span class="live-dot"></span>{@watching} watching</span>
        <a href={~p"/present/#{@poll.presenter_token}/export.csv"} class="button small" id="export">
          Export CSV
        </a>
        <button
          class="small"
          id="focus"
          phx-click={JS.toggle_class("focus", to: "#present")}
          title="Hide the side panels"
        >
          <span class="when-open">Focus view</span>
          <span class="when-focus">Show deck and Q&amp;A</span>
        </button>
      </header>

      <div class="pgrid">
        <aside class="deck" id="deck" aria-label="Questions">
          <div class="panel-head">
            <h2>Questions</h2>
            <span class="muted small">← → to move</span>
          </div>
          <ol class="deck-list">
            <li
              :for={{q, i} <- Enum.with_index(@poll.questions)}
              id={"deck-#{q.id}"}
              class={["deck-item", @question && @question.id == q.id && "current"]}
            >
              <button class="deck-main" phx-click="go" phx-value-id={q.id}>
                <span class="num">{i + 1}</span>
                <span class="deck-text">
                  <.kind_badge kind={q.kind} />
                  <span class="deck-prompt">{q.prompt}</span>
                </span>
                <span class="deck-count" title="People who answered">
                  {Map.get(@counts, q.id, 0)}
                </span>
              </button>
              <div class="deck-tools">
                <span :if={q.locked} class="badge locked">Closed</span>
                <button
                  phx-click="move"
                  phx-value-id={q.id}
                  phx-value-dir="up"
                  disabled={i == 0}
                  aria-label="Move up"
                >
                  ↑
                </button>
                <button
                  phx-click="move"
                  phx-value-id={q.id}
                  phx-value-dir="down"
                  disabled={i == length(@poll.questions) - 1}
                  aria-label="Move down"
                >
                  ↓
                </button>
                <button phx-click="edit" phx-value-id={q.id} id={"edit-#{q.id}"}>Edit</button>
              </div>
            </li>
          </ol>
          <button phx-click="new_question" class="add-question" id="add-question">
            + Add a question
          </button>
        </aside>

        <main class="stage" id="stage">
          <div :if={is_nil(@question)} class="empty-stage" id="empty-stage">
            <h2>Add your first question</h2>
            <p class="muted">
              Multiple choice, a 1 to 5 rating or a word cloud. People who join now wait on a
              holding screen until it's ready.
            </p>
            <button phx-click="new_question" class="primary">Add a question</button>
          </div>

          <div :if={@question} class="stage-inner">
            <div class="stage-head">
              <.kind_badge kind={@question.kind} />
              <span class="muted">Question {@number} of {length(@poll.questions)}</span>
              <span :if={@question.locked} class="badge locked">Answers closed</span>
              <span :if={!@poll.show_results} class="badge">Results hidden on phones</span>
            </div>
            <h1 id="prompt">{@question.prompt}</h1>
            <div class="stage-results">
              <.results results={@results} big on_word="ask_hide_word" />
              <p :if={@confirm_word} class="confirm" id="confirm-word">
                Take "{@confirm_word}" off the cloud?
                <button id="hide-word" phx-click="hide_word" class="danger">Take it off</button>
                <button phx-click="keep_word" class="link">Keep it</button>
              </p>
              <p :if={Map.get(@results, :hidden, 0) > 0} class="muted small" id="hidden-words">
                {@results.hidden} {plural(@results.hidden, "word", "words")} taken off.
                <button id="show-words" phx-click="show_words" class="link small">Bring back</button>
              </p>
            </div>

            <div class="stage-controls">
              <button
                phx-click="step"
                phx-value-dir="previous"
                disabled={@number <= 1}
                id="previous"
              >
                ← Previous
              </button>
              <div class="mid-controls">
                <button :if={!@question.locked} id="close" phx-click="lock">Close answers</button>
                <button :if={@question.locked} id="reopen" phx-click="unlock">Reopen answers</button>
                <button id="toggle-results" phx-click="toggle_results">
                  {if @poll.show_results, do: "Hide results on phones", else: "Show results on phones"}
                </button>
                <button :if={!@confirm_reset} id="reset" phx-click="ask_reset" class="link">
                  Clear answers
                </button>
                <span :if={@confirm_reset} class="confirm">
                  Remove all {@results.total} answers?
                  <button id="confirm-reset" phx-click="reset" class="danger">Clear them</button>
                  <button phx-click="cancel_reset" class="link">Keep them</button>
                </span>
              </div>
              <button
                phx-click="step"
                phx-value-dir="next"
                class="primary"
                disabled={@number >= length(@poll.questions)}
                id="next"
              >
                Next →
              </button>
            </div>
          </div>

          <div id="reactions" class="reaction-layer" phx-update="stream" aria-hidden="true">
            <span
              :for={{dom_id, r} <- @streams.reactions}
              id={dom_id}
              class="float"
              style={"left: #{r.x}%"}
            >
              {r.emoji}
            </span>
          </div>
        </main>

        <aside class="qa-panel" id="qa-panel" aria-label="Audience questions">
          <div class="panel-head">
            <h2>
              Audience Q&amp;A <span class="pill">{Enum.count(@asks, &(&1.status == :open))}</span>
            </h2>
            <button phx-click="toggle_qa" class="link small" id="toggle-qa">
              {if @poll.qa_enabled, do: "Turn off", else: "Turn on"}
            </button>
          </div>
          <p :if={!@poll.qa_enabled} class="muted small">
            Q&amp;A is off, so the audience can't send questions.
          </p>
          <p :if={@asks == []} class="muted small">
            Questions from the audience appear here, the most upvoted first.
          </p>
          <ul class="asks">
            <li
              :for={a <- @asks}
              id={"ask-#{a.id}"}
              class={["ask", a.status == :answered && "answered"]}
            >
              <span class="votes" title="Upvotes">▲ {a.upvotes}</span>
              <div class="ask-body">
                <p>{a.body}</p>
                <small class="muted">{a.name || "Anonymous"}</small>
                <div class="ask-tools">
                  <button
                    :if={a.status == :open}
                    phx-click="ask_status"
                    phx-value-id={a.id}
                    phx-value-status="answered"
                    class="link small"
                  >
                    Mark answered
                  </button>
                  <button
                    :if={a.status == :answered}
                    phx-click="ask_status"
                    phx-value-id={a.id}
                    phx-value-status="open"
                    class="link small"
                  >
                    Reopen
                  </button>
                  <button
                    phx-click="ask_status"
                    phx-value-id={a.id}
                    phx-value-status="hidden"
                    class="link small quiet"
                  >
                    Hide
                  </button>
                </div>
              </div>
            </li>
          </ul>
        </aside>
      </div>

      <div :if={@editing} class="modal-backdrop" id="editor">
        <div class="modal" role="dialog" aria-labelledby="editor-title">
          <h2 id="editor-title">{if @editing.new, do: "New question", else: "Edit question"}</h2>
          <.form
            for={@editing.form}
            id="question-form"
            phx-change="editor_change"
            phx-submit="save_question"
          >
            <fieldset class="kinds">
              <label
                :for={k <- Question.kinds()}
                class={["kind-card", kind(@editing.form) == k && "selected"]}
              >
                <input
                  type="radio"
                  name={@editing.form[:kind].name}
                  value={k}
                  checked={kind(@editing.form) == k}
                />
                <strong>{Question.label(k)}</strong>
                <small>{kind_hint(k)}</small>
              </label>
            </fieldset>
            <.input field={@editing.form[:prompt]} label="Question" maxlength="200" autofocus />
            <.input
              :if={kind(@editing.form) == :choice}
              field={@editing.form[:options_text]}
              type="textarea"
              rows="5"
              label="Options"
              hint="One per line, two to six."
            />
            <.input
              :if={kind(@editing.form) != :words}
              field={@editing.form[:allow_change]}
              type="checkbox"
              label="People can change their answer until you close the question"
            />
            <p :if={!@editing.new and @editing.answers > 0} class="muted small">
              This question has {@editing.answers} answers. Changing its kind clears them, and rewording
              or removing an option clears the answers that option had.
            </p>
            <div class="modal-actions">
              <button
                :if={!@editing.new and !@confirm_delete}
                type="button"
                class="link danger"
                phx-click="ask_delete"
              >
                Delete question
              </button>
              <span :if={@confirm_delete} class="confirm">
                Delete it and its answers?
                <button type="button" id="confirm-delete" class="danger" phx-click="delete_question">
                  Delete
                </button>
              </span>
              <span class="spacer"></span>
              <button type="button" phx-click="cancel_edit">Cancel</button>
              <button type="submit" class="primary">Save</button>
            </div>
          </.form>
        </div>
      </div>

      <div :if={@settings} class="modal-backdrop" id="settings">
        <div class="modal" role="dialog" aria-labelledby="settings-title">
          <h2 id="settings-title">Session settings</h2>
          <.form for={@settings} id="settings-form" phx-submit="save_settings">
            <.input field={@settings[:title]} label="Name" maxlength="200" />
            <.input
              field={@settings[:show_results]}
              type="checkbox"
              label="Show results on people's phones after they answer"
            />
            <.input field={@settings[:qa_enabled]} type="checkbox" label="Audience Q&A is on" />
            <p class="muted small">
              Keep this page's address private: anyone with it can run the session.
            </p>
            <div class="modal-actions">
              <span class="spacer"></span>
              <button type="button" phx-click="cancel_settings">Cancel</button>
              <button type="submit" class="primary">Save</button>
            </div>
          </.form>
        </div>
      </div>
    </div>
    """
  end

  @impl true
  def handle_event("go", %{"id" => id}, socket),
    do: {:noreply, apply_deck(socket, Polls.go_to(socket.assigns.poll, String.to_integer(id)))}

  def handle_event("step", %{"dir" => dir}, socket),
    do: {:noreply, step(socket, if(dir == "next", do: :next, else: :previous))}

  def handle_event("key", %{"key" => key}, socket) do
    modal_open? = socket.assigns.editing || socket.assigns.settings

    cond do
      key == "Escape" ->
        {:noreply,
         assign(socket, editing: nil, settings: nil, confirm_delete: false, confirm_word: nil)}

      modal_open? ->
        {:noreply, socket}

      key in ~w(ArrowRight PageDown) ->
        {:noreply, step(socket, :next)}

      key in ~w(ArrowLeft PageUp) ->
        {:noreply, step(socket, :previous)}

      true ->
        {:noreply, socket}
    end
  end

  def handle_event("lock", _, socket),
    do: {:noreply, apply_deck(socket, Polls.set_locked(socket.assigns.question, true))}

  def handle_event("unlock", _, socket),
    do: {:noreply, apply_deck(socket, Polls.set_locked(socket.assigns.question, false))}

  def handle_event("toggle_results", _, socket) do
    poll = socket.assigns.poll

    {:noreply,
     apply_deck(socket, Polls.update_settings(poll, %{show_results: !poll.show_results}))}
  end

  def handle_event("toggle_qa", _, socket) do
    poll = socket.assigns.poll
    {:noreply, apply_deck(socket, Polls.update_settings(poll, %{qa_enabled: !poll.qa_enabled}))}
  end

  def handle_event("ask_reset", _, socket), do: {:noreply, assign(socket, confirm_reset: true)}

  def handle_event("cancel_reset", _, socket),
    do: {:noreply, assign(socket, confirm_reset: false)}

  def handle_event("reset", _, socket) do
    :ok = Polls.reset_question(socket.assigns.question)
    {:noreply, assign(socket, confirm_reset: false)}
  end

  def handle_event("ask_hide_word", %{"word" => word}, socket),
    do: {:noreply, assign(socket, confirm_word: word)}

  def handle_event("keep_word", _, socket), do: {:noreply, assign(socket, confirm_word: nil)}

  def handle_event("hide_word", _, socket) do
    %{question: question, confirm_word: word} = socket.assigns
    {:noreply, apply_deck(socket, Polls.hide_word(question, word))}
  end

  def handle_event("show_words", _, socket),
    do: {:noreply, apply_deck(socket, Polls.show_hidden_words(socket.assigns.question))}

  def handle_event("new_question", _, socket) do
    question = Polls.new_question(socket.assigns.poll)
    {:noreply, open_editor(socket, question, true)}
  end

  def handle_event("edit", %{"id" => id}, socket) do
    case find_question(socket, id) do
      nil -> {:noreply, socket}
      question -> {:noreply, open_editor(socket, question, false)}
    end
  end

  def handle_event("editor_change", %{"question" => params}, socket) do
    %{editing: editing} = socket.assigns

    form =
      editing.question
      |> Polls.change_question(params)
      |> Map.put(:action, :validate)
      |> to_form(as: :question)

    {:noreply, assign(socket, editing: %{editing | form: form})}
  end

  def handle_event("save_question", %{"question" => params}, socket) do
    %{editing: editing, poll: poll} = socket.assigns

    result =
      if editing.new,
        do: Polls.add_question(poll, params),
        else: Polls.update_question(editing.question, params)

    case result do
      {:ok, _question, poll} ->
        {:noreply,
         socket
         |> assign(editing: nil, confirm_delete: false)
         |> apply_deck({:ok, poll})
         |> put_flash(:info, if(editing.new, do: "Question added.", else: "Question saved."))}

      {:error, changeset} ->
        form = changeset |> Map.put(:action, :insert) |> to_form(as: :question)
        {:noreply, assign(socket, editing: %{editing | form: form})}
    end
  end

  def handle_event("cancel_edit", _, socket),
    do: {:noreply, assign(socket, editing: nil, confirm_delete: false)}

  def handle_event("ask_delete", _, socket), do: {:noreply, assign(socket, confirm_delete: true)}

  def handle_event("delete_question", _, socket) do
    {:ok, poll} = Polls.delete_question(socket.assigns.editing.question)

    {:noreply,
     socket
     |> assign(editing: nil, confirm_delete: false)
     |> apply_deck({:ok, poll})
     |> put_flash(:info, "Question deleted.")}
  end

  def handle_event("move", %{"id" => id, "dir" => dir}, socket) do
    case find_question(socket, id) do
      nil ->
        {:noreply, socket}

      question ->
        direction = if dir == "up", do: :up, else: :down
        {:noreply, apply_deck(socket, Polls.move_question(question, direction))}
    end
  end

  def handle_event("settings", _, socket) do
    form = socket.assigns.poll |> Polls.change_settings() |> to_form(as: :settings)
    {:noreply, assign(socket, settings: form)}
  end

  def handle_event("save_settings", %{"settings" => params}, socket) do
    case Polls.update_settings(socket.assigns.poll, params) do
      {:ok, poll} ->
        {:noreply, socket |> assign(settings: nil) |> apply_deck({:ok, poll})}

      {:error, changeset} ->
        {:noreply,
         assign(socket,
           settings: changeset |> Map.put(:action, :update) |> to_form(as: :settings)
         )}
    end
  end

  def handle_event("cancel_settings", _, socket), do: {:noreply, assign(socket, settings: nil)}

  def handle_event("ask_status", %{"id" => id, "status" => status}, socket) do
    status = %{"open" => :open, "answered" => :answered, "hidden" => :hidden}[status]
    if status, do: Polls.set_ask_status(socket.assigns.poll, String.to_integer(id), status)
    {:noreply, load_asks(socket)}
  end

  @impl true
  def handle_info({:deck, poll, _results}, socket),
    do: {:noreply, apply_deck(socket, {:ok, poll})}

  def handle_info({:cleared, _question_id}, socket), do: {:noreply, load_question(socket)}

  def handle_info({:results, question_id, results}, socket) do
    socket = update(socket, :counts, &Map.put(&1, question_id, results.total))

    case socket.assigns.question do
      %{id: ^question_id} -> {:noreply, assign(socket, results: results)}
      _ -> {:noreply, socket}
    end
  end

  def handle_info({:asks, asks}, socket), do: {:noreply, assign(socket, asks: asks)}

  def handle_info({:reaction, emoji}, socket) do
    reaction = %{id: System.unique_integer([:positive]), emoji: emoji, x: 8 + :rand.uniform(84)}
    {:noreply, stream_insert(socket, :reactions, reaction)}
  end

  def handle_info(%Phoenix.Socket.Broadcast{event: "presence_diff"}, socket) do
    {:noreply, assign(socket, watching: watching(socket.assigns.poll))}
  end

  defp step(socket, direction), do: apply_deck(socket, Polls.step(socket.assigns.poll, direction))

  defp apply_deck(socket, {:ok, poll}) do
    socket
    |> assign(
      poll: poll,
      page_title: "Presenting: " <> poll.title,
      confirm_reset: false,
      confirm_word: nil
    )
    |> load_question()
  end

  defp apply_deck(socket, {:error, _}), do: socket

  defp load_question(socket) do
    poll = socket.assigns.poll

    case Polls.current_question(poll) do
      nil ->
        assign(socket, question: nil, number: 0, results: nil, counts: %{})

      question ->
        assign(socket,
          question: question,
          number: Enum.find_index(poll.questions, &(&1.id == question.id)) + 1,
          results: Polls.results(question),
          counts: Polls.response_counts(poll)
        )
    end
  end

  defp load_asks(socket), do: assign(socket, asks: Polls.list_asks(socket.assigns.poll))

  defp open_editor(socket, question, new?) do
    form = question |> Polls.change_question() |> to_form(as: :question)

    assign(socket,
      editing: %{
        question: question,
        new: new?,
        form: form,
        answers: Map.get(socket.assigns.counts, question.id, 0)
      },
      confirm_delete: false
    )
  end

  defp find_question(socket, id) do
    id = String.to_integer(id)
    Enum.find(socket.assigns.poll.questions, &(&1.id == id))
  end

  defp kind(form) do
    case form[:kind].value do
      kind when is_atom(kind) and not is_nil(kind) -> kind
      "scale" -> :scale
      "words" -> :words
      _ -> :choice
    end
  end

  defp kind_hint(:choice), do: "Pick one of up to six options"
  defp kind_hint(:scale), do: "Rate from 1 to 5, with the average"
  defp kind_hint(:words), do: "Up to three words each, as a cloud"

  defp watching(poll), do: poll |> Polls.stage_topic() |> Presence.list() |> map_size()
end
