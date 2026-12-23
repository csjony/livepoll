defmodule LivepollWeb.HomeLive do
  @moduledoc "Join a session with a code, or start one from a template."
  use LivepollWeb, :live_view

  alias Livepoll.{Polls, Templates}

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       page_title: "Live polls, word clouds and Q&A",
       join_code: "",
       template: "allhands",
       templates: Templates.all(),
       demo: Livepoll.Demo.enabled?()
     )
     |> assign_form(Polls.change_new_session())}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.top_bar />
    <main class="home">
      <.flash_group flash={@flash} />
      <section class="hero">
        <div class="hero-copy">
          <h1>Ask the room. Watch the answers arrive.</h1>
          <p class="lead">
            Live polls, ratings, word clouds and audience Q&amp;A for meetings, classes and talks.
            People join from their phones with a code; your screen updates the moment they answer.
          </p>
          <form id="join-form" phx-submit="join" class="join-form">
            <label for="join-code">Have a code?</label>
            <div class="join-row">
              <input
                id="join-code"
                name="code"
                value={@join_code}
                placeholder="ABC234"
                maxlength="6"
                autocomplete="off"
                class="code"
              />
              <button type="submit" class="primary">Join</button>
            </div>
          </form>
        </div>
        <div :if={@demo} class="demo-card" id="demo">
          <span class="eyebrow">Live demo</span>
          <h2>Northwind all-hands, Q4</h2>
          <p>
            A made-up company meeting with four questions and audience Q&amp;A. Open the presenter screen,
            then join from your phone with code <strong>{Livepoll.Demo.code()}</strong>
            and watch your answer land.
          </p>
          <div class="demo-links">
            <.link navigate={~p"/present/#{Livepoll.Demo.presenter_token()}"} class="button primary">
              Open the presenter screen
            </.link>
            <.link navigate={~p"/p/#{Livepoll.Demo.code()}"} class="button">Join as the audience</.link>
          </div>
        </div>
      </section>

      <section class="card start" id="start">
        <h2>Start a session</h2>
        <p class="muted">
          No account needed. You get a join code for the room and a private presenter link.
        </p>
        <.form for={@form} id="session-form" phx-change="validate" phx-submit="create">
          <.input
            field={@form[:title]}
            label="Name"
            placeholder="e.g. Friday team sync"
            maxlength="200"
          />
          <fieldset class="templates">
            <legend class="field-label">Start from</legend>
            <label :for={t <- @templates} class={["template", @template == t.key && "selected"]}>
              <input type="radio" name="template" value={t.key} checked={@template == t.key} />
              <strong>{t.name}</strong>
              <span>{t.blurb}</span>
              <small :if={t.questions != []}>{length(t.questions)} questions ready to go</small>
            </label>
          </fieldset>
          <button type="submit" class="primary">Create session</button>
        </.form>
      </section>

      <section class="features">
        <div>
          <h3>Three kinds of question</h3>
          <p>Multiple choice, a 1 to 5 rating, or a word cloud of up to three words each.</p>
        </div>
        <div>
          <h3>Audience Q&amp;A</h3>
          <p>People ask and upvote questions; you mark them answered as you go.</p>
        </div>
        <div>
          <h3>Fair and live</h3>
          <p>One answer per person, enforced by the database, and results on every screen at once.</p>
        </div>
      </section>
    </main>
    """
  end

  @impl true
  def handle_event("validate", %{"session" => params} = all, socket) do
    {:noreply,
     socket
     |> assign(template: all["template"] || socket.assigns.template)
     |> assign_form(Polls.change_new_session(params) |> Map.put(:action, :validate))}
  end

  def handle_event("create", %{"session" => params} = all, socket) do
    case Polls.create_session(params, all["template"] || socket.assigns.template) do
      {:ok, poll} ->
        {:noreply, push_navigate(socket, to: ~p"/present/#{poll.presenter_token}")}

      {:error, changeset} ->
        {:noreply, assign_form(socket, Map.put(changeset, :action, :insert))}
    end
  end

  def handle_event("join", %{"code" => code}, socket) do
    case Polls.get_by_code(code) do
      nil ->
        {:noreply,
         socket |> assign(join_code: code) |> put_flash(:error, "No session has that code.")}

      poll ->
        {:noreply, push_navigate(socket, to: ~p"/p/#{poll.code}")}
    end
  end

  defp assign_form(socket, changeset), do: assign(socket, form: to_form(changeset, as: :session))
end
