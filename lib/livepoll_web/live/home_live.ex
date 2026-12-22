defmodule LivepollWeb.HomeLive do
  @moduledoc "Make a poll, or join one with a code."
  use LivepollWeb, :live_view

  alias Livepoll.Polls

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(page_title: "New poll", join_code: "", demo: Livepoll.Demo.enabled?())
     |> assign_form(Polls.change_new_poll())}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.flash_group flash={@flash} />
    <section :if={@demo} class="card demo" id="demo">
      <h2>Try the demo poll</h2>
      <p>
        Open the presenter screen in one window and vote in another (or on your phone with code
        <strong>{Livepoll.Demo.code()}</strong>). Results move the moment a vote lands.
      </p>
      <p class="demo-links">
        <.link navigate={~p"/present/#{Livepoll.Demo.presenter_token()}"} class="button primary">
          Presenter screen
        </.link>
        <.link navigate={~p"/p/#{Livepoll.Demo.code()}"} class="button">Vote as the audience</.link>
      </p>
    </section>
    <section class="card">
      <h1>Ask the room</h1>
      <.form for={@form} id="poll-form" phx-change="validate" phx-submit="create">
        <.input field={@form[:question]} label="Question" maxlength="200" autofocus />
        <.inputs_for :let={opt} field={@form[:options]}>
          <div class="option-row">
            <input type="hidden" name="poll[options_sort][]" value={opt.index} />
            <.input field={opt[:label]} label={"Option #{opt.index + 1}"} maxlength="80" />
            <button
              :if={length(@form[:options].value) > 2}
              type="button"
              name="poll[options_drop][]"
              value={opt.index}
              phx-click={JS.dispatch("change")}
              class="link"
            >
              Remove
            </button>
          </div>
        </.inputs_for>
        <input type="hidden" name="poll[options_drop][]" />
        <p :for={msg <- Enum.map(@form[:options].errors, &translate_error/1)} class="error">{msg}</p>
        <button
          :if={length(@form[:options].value) < 6}
          type="button"
          name="poll[options_sort][]"
          value="new"
          phx-click={JS.dispatch("change")}
          class="link"
        >
          Add an option
        </button>
        <label class="check">
          <input type="hidden" name="poll[allow_change]" value="false" />
          <input
            type="checkbox"
            name="poll[allow_change]"
            value="true"
            checked={@form[:allow_change].value != false}
          /> People can change their vote while the poll is open
        </label>
        <button type="submit" class="primary">Create poll</button>
      </.form>
    </section>

    <section class="card">
      <h2>Have a code?</h2>
      <form id="join-form" phx-submit="join">
        <input name="code" value={@join_code} placeholder="ABC234" maxlength="6" class="code" />
        <button type="submit">Join</button>
      </form>
    </section>
    """
  end

  @impl true
  def handle_event("validate", %{"poll" => params}, socket) do
    {:noreply, assign_form(socket, Polls.change_new_poll(params) |> Map.put(:action, :validate))}
  end

  def handle_event("create", %{"poll" => params}, socket) do
    case Polls.create_poll(params) do
      {:ok, poll} -> {:noreply, push_navigate(socket, to: ~p"/present/#{poll.presenter_token}")}
      {:error, changeset} -> {:noreply, assign_form(socket, changeset)}
    end
  end

  def handle_event("join", %{"code" => code}, socket) do
    case Polls.get_by_code(code) do
      nil ->
        {:noreply,
         socket |> assign(join_code: code) |> put_flash(:error, "No poll has that code.")}

      poll ->
        {:noreply, push_navigate(socket, to: ~p"/p/#{poll.code}")}
    end
  end

  defp assign_form(socket, changeset), do: assign(socket, form: to_form(changeset))
end
