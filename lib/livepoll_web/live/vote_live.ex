defmodule LivepollWeb.VoteLive do
  @moduledoc """
  The audience view, made for phones. It follows the question the presenter has on
  screen, takes an answer, shows the results (when the presenter allows it), and has
  a Q&A tab where people ask and upvote questions, plus a row of reactions.
  """
  use LivepollWeb, :live_view

  alias Livepoll.{Polls, Presence}

  @reaction_gap_ms 700

  @impl true
  def mount(%{"code" => code}, _session, socket) do
    case Polls.get_by_code(code) do
      nil ->
        {:ok,
         socket |> put_flash(:error, "No session has that code.") |> push_navigate(to: ~p"/")}

      poll ->
        if connected?(socket) do
          Polls.subscribe(poll)

          {:ok, _} =
            Presence.track(self(), Polls.stage_topic(poll), socket.assigns.voter_id, %{
              role: "audience"
            })
        end

        {:ok,
         socket
         |> assign(
           page_title: poll.title,
           poll: poll,
           tab: :poll,
           word: "",
           last_reaction: nil,
           question: nil,
           upvoted: Polls.my_upvotes(poll, socket.assigns.voter_id),
           ask_form: to_form(Polls.change_ask(), as: :ask)
         )
         |> load_question()
         |> load_asks()}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="aud">
      <Layouts.top_bar>
        <span class="aud-code">Code <strong>{@poll.code}</strong></span>
      </Layouts.top_bar>
      <main class="aud-main">
        <.flash_group flash={@flash} />
        <p class="aud-title">{@poll.title}</p>

        <div class="tabs" role="tablist" aria-label="Session">
          <button
            role="tab"
            id="tab-poll"
            phx-click="tab"
            phx-value-tab="poll"
            aria-selected={to_string(@tab == :poll)}
          >
            Poll
          </button>
          <button
            :if={@poll.qa_enabled}
            role="tab"
            id="tab-qa"
            phx-click="tab"
            phx-value-tab="qa"
            aria-selected={to_string(@tab == :qa)}
          >
            Q&amp;A <span class="pill">{length(@asks)}</span>
          </button>
        </div>

        <section :if={@tab == :poll} class="card aud-card" id="poll">
          <div :if={is_nil(@question)} class="waiting" id="waiting">
            <span class="pulse"></span>
            <p>Waiting for the first question. It appears here as soon as the presenter starts.</p>
          </div>

          <div :if={@question}>
            <div class="q-meta">
              <.kind_badge kind={@question.kind} />
              <span class="muted">Question {@number} of {length(@poll.questions)}</span>
            </div>
            <h1 id="prompt">{@question.prompt}</h1>

            <div :if={@question.locked} class="notice" id="closed">
              Answers are closed for this question.
            </div>

            <div :if={!@question.locked and @question.kind == :choice} class="choices" id="choices">
              <button
                :for={o <- @question.options}
                id={"option-#{o.id}"}
                phx-click="answer"
                phx-value-pick={o.id}
                class={["choice", @mine == o.id && "chosen"]}
                disabled={@mine != nil and not @question.allow_change}
                aria-pressed={to_string(@mine == o.id)}
              >
                <span class="dot"></span> {o.label}
              </button>
            </div>

            <div :if={!@question.locked and @question.kind == :scale} class="scale" id="scale">
              <div class="scale-row">
                <button
                  :for={v <- 1..5}
                  id={"rate-#{v}"}
                  phx-click="answer"
                  phx-value-pick={v}
                  class={["rate", @mine == v && "chosen"]}
                  disabled={@mine != nil and not @question.allow_change}
                  aria-pressed={to_string(@mine == v)}
                >
                  {v}
                </button>
              </div>
              <div class="scale-ends"><span>Not at all</span><span>Very much</span></div>
            </div>

            <div :if={!@question.locked and @question.kind == :words} id="words">
              <form
                :if={length(@mine || []) < Polls.max_words_each()}
                id="word-form"
                phx-submit="word"
                class="word-form"
              >
                <input
                  name="text"
                  value={@word}
                  maxlength="25"
                  placeholder="A word or two"
                  aria-label="Your word"
                  autocomplete="off"
                />
                <button type="submit" class="primary">Send</button>
              </form>
              <p class="muted small">
                {length(@mine || [])} of {Polls.max_words_each()} sent
                <span :for={w <- @mine || []} class="chip">{w}</span>
              </p>
            </div>

            <p :if={answered?(@mine) and !@question.locked} class="thanks" id="voted">
              Your answer is in.{if @question.allow_change and @question.kind != :words,
                do: " You can change it until the presenter closes the question."}
            </p>

            <div
              :if={(answered?(@mine) or @question.locked) and @poll.show_results}
              class="aud-results"
            >
              <.results results={@results} mine={if @question.kind == :words, do: nil, else: @mine} />
            </div>
            <p
              :if={answered?(@mine) and !@poll.show_results}
              class="muted"
              id="results-hidden"
            >
              Results are on the main screen.
            </p>
          </div>
        </section>

        <section :if={@tab == :qa} class="aud-qa" id="qa">
          <.form for={@ask_form} id="ask-form" phx-submit="ask" phx-change="ask_change" class="card">
            <.input
              field={@ask_form[:body]}
              type="textarea"
              label="Ask the speaker"
              rows="3"
              maxlength="280"
              placeholder="Type your question"
            />
            <div class="ask-row">
              <.input field={@ask_form[:name]} placeholder="Your name (optional)" maxlength="40" />
              <button type="submit" class="primary">Send</button>
            </div>
          </.form>

          <p :if={@asks == []} class="muted">No questions yet. Be the first.</p>
          <ul class="asks">
            <li
              :for={a <- @asks}
              id={"ask-#{a.id}"}
              class={["ask", a.status == :answered && "answered"]}
            >
              <button
                class={["upvote", a.id in @upvoted && "voted"]}
                phx-click="upvote"
                phx-value-id={a.id}
                aria-pressed={to_string(a.id in @upvoted)}
                aria-label={"Upvote, #{a.upvotes} so far"}
              >
                <span class="arrow">▲</span> {a.upvotes}
              </button>
              <div>
                <p>{a.body}</p>
                <small class="muted">
                  {a.name || "Anonymous"}{if a.voter_id == @voter_id, do: " · you asked"}
                  <span :if={a.status == :answered} class="badge done">Answered</span>
                </small>
              </div>
            </li>
          </ul>
        </section>
      </main>

      <footer class="reactions-bar" id="reactions-bar">
        <button
          :for={e <- Polls.reactions()}
          phx-click="react"
          phx-value-emoji={e}
          aria-label={"React with #{e}"}
        >
          {e}
        </button>
      </footer>
    </div>
    """
  end

  @impl true
  def handle_event("tab", %{"tab" => tab}, socket),
    do: {:noreply, assign(socket, tab: if(tab == "qa", do: :qa, else: :poll))}

  def handle_event("answer", %{"pick" => value}, socket) do
    %{question: question, voter_id: voter_id} = socket.assigns

    with {n, ""} <- Integer.parse(value),
         :ok <- Polls.respond(question, voter_id, n) do
      {:noreply, assign(socket, mine: n, results: Polls.results(question))}
    else
      error -> {:noreply, answer_error(socket, error)}
    end
  end

  def handle_event("word", %{"text" => text}, socket) do
    %{question: question, voter_id: voter_id} = socket.assigns

    case Polls.add_word(question, voter_id, text) do
      :ok ->
        {:noreply,
         assign(socket,
           word: "",
           mine: Polls.my_response(question, voter_id),
           results: Polls.results(question)
         )}

      {:error, :empty} ->
        {:noreply, socket}

      {:error, :too_long} ->
        {:noreply, put_flash(socket, :error, "Keep it to 25 characters.")}

      {:error, :enough} ->
        {:noreply, put_flash(socket, :error, "You've sent all three words.")}

      error ->
        {:noreply, answer_error(socket, error)}
    end
  end

  def handle_event("ask_change", %{"ask" => params}, socket),
    do: {:noreply, assign(socket, ask_form: to_form(Polls.change_ask(params), as: :ask))}

  def handle_event("ask", %{"ask" => params}, socket) do
    case Polls.ask(socket.assigns.poll, socket.assigns.voter_id, params) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(ask_form: to_form(Polls.change_ask(), as: :ask))
         |> put_flash(:info, "Your question is in.")
         |> load_asks()}

      {:error, %Ecto.Changeset{} = cs} ->
        {:noreply, assign(socket, ask_form: to_form(Map.put(cs, :action, :insert), as: :ask))}

      {:error, :too_fast} ->
        {:noreply, put_flash(socket, :error, "That's a lot of questions. Try again in a minute.")}

      {:error, :closed} ->
        {:noreply, put_flash(socket, :error, "Q&A is closed for this session.")}
    end
  end

  def handle_event("upvote", %{"id" => id}, socket) do
    %{poll: poll, voter_id: voter_id, upvoted: upvoted} = socket.assigns

    socket =
      with {id, ""} <- Integer.parse(id),
           {:ok, now} <- Polls.toggle_upvote(poll, id, voter_id) do
        change = if now == :added, do: &MapSet.put/2, else: &MapSet.delete/2
        assign(socket, upvoted: change.(upvoted, id))
      else
        _ -> socket
      end

    {:noreply, load_asks(socket)}
  end

  def handle_event("react", %{"emoji" => emoji}, socket) do
    now = System.monotonic_time(:millisecond)

    last = socket.assigns.last_reaction

    if is_nil(last) or now - last >= @reaction_gap_ms do
      Polls.react(socket.assigns.poll, emoji)
      {:noreply, assign(socket, last_reaction: now)}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info({:deck, poll, results}, socket) do
    {:noreply, socket |> assign(poll: poll, page_title: poll.title) |> load_question(results)}
  end

  # The presenter cleared the answers, so this person can answer again.
  def handle_info({:cleared, question_id}, socket) do
    case socket.assigns.question do
      %{id: ^question_id} -> {:noreply, socket |> assign(question: nil) |> load_question()}
      _ -> {:noreply, socket}
    end
  end

  def handle_info({:results, question_id, results}, socket) do
    case socket.assigns.question do
      %{id: ^question_id} -> {:noreply, assign(socket, results: results)}
      _ -> {:noreply, socket}
    end
  end

  def handle_info({:asks, asks}, socket), do: {:noreply, assign(socket, asks: asks)}

  defp load_question(socket, results \\ nil) do
    %{poll: poll, voter_id: voter_id, question: before} = socket.assigns

    case Polls.current_question(poll) do
      nil ->
        assign(socket, question: nil, number: 0, mine: nil, results: nil)

      question ->
        assign(socket,
          question: question,
          number: Enum.find_index(poll.questions, &(&1.id == question.id)) + 1,
          mine:
            if(before && {before.id, before.kind} == {question.id, question.kind},
              do: socket.assigns.mine,
              else: Polls.my_response(question, voter_id)
            ),
          results: results || Polls.results(question)
        )
    end
  end

  defp load_asks(socket), do: assign(socket, asks: Polls.list_asks(socket.assigns.poll))

  defp answered?(nil), do: false
  defp answered?([]), do: false
  defp answered?(_), do: true

  defp answer_error(socket, {:error, :closed}) do
    socket
    |> put_flash(:error, "Answers are closed for this question.")
    |> assign(poll: Polls.load(socket.assigns.poll.id))
    |> load_question()
  end

  defp answer_error(socket, {:error, :already_voted}),
    do: put_flash(socket, :error, "You've already answered this question.")

  defp answer_error(socket, _),
    do: put_flash(socket, :error, "That answer isn't part of this question.")
end
