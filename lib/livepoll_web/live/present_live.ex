defmodule LivepollWeb.PresentLive do
  @moduledoc """
  The presenter view, reached by the secret link the creator gets. Shows the join code,
  live results, how many people are watching, and controls to close, reopen or reset.
  """
  use LivepollWeb, :live_view

  alias Livepoll.{Polls, Presence}

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    case Polls.get_by_token(token) do
      nil ->
        {:ok,
         socket
         |> put_flash(:error, "That presenter link is not valid.")
         |> push_navigate(to: ~p"/")}

      poll ->
        if connected?(socket), do: Polls.subscribe(poll)

        {:ok,
         assign(socket,
           page_title: "Presenting: " <> poll.question,
           poll: poll,
           results: Polls.results(poll),
           watching: watching(poll),
           confirm_reset: false
         )}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.flash_group flash={@flash} />
    <section class="card present">
      <div class="join">
        Join at <strong>{url(~p"/p/#{@poll.code}")}</strong>
        or enter the code <strong class="code" id="code">{@poll.code}</strong>
      </div>
      <h1>{@poll.question}</h1>
      <.result_bars results={@results} />
      <p class="muted" id="watching">{@watching} watching now</p>

      <div class="controls">
        <button :if={@poll.status == :open} id="close" phx-click="close" class="primary">Close voting</button>
        <button :if={@poll.status == :closed} id="reopen" phx-click="reopen">Reopen voting</button>
        <button :if={!@confirm_reset} id="reset" phx-click="ask_reset" class="link">Clear all votes</button>
        <span :if={@confirm_reset}>
          This removes every vote ({@results.total} so far).
          <button id="confirm-reset" phx-click="reset" class="danger">Clear them</button>
          <button phx-click="cancel_reset" class="link">Keep them</button>
        </span>
      </div>
      <p class="muted small">Keep this page's address private: anyone with it can close the poll.</p>
    </section>
    """
  end

  @impl true
  def handle_event("close", _, socket),
    do: {:noreply, update_poll(socket, Polls.close(socket.assigns.poll))}

  def handle_event("reopen", _, socket),
    do: {:noreply, update_poll(socket, Polls.reopen(socket.assigns.poll))}

  def handle_event("ask_reset", _, socket), do: {:noreply, assign(socket, confirm_reset: true)}

  def handle_event("cancel_reset", _, socket),
    do: {:noreply, assign(socket, confirm_reset: false)}

  def handle_event("reset", _, socket) do
    :ok = Polls.reset(socket.assigns.poll)
    {:noreply, assign(socket, confirm_reset: false)}
  end

  @impl true
  def handle_info({:results, results}, socket), do: {:noreply, assign(socket, results: results)}

  def handle_info({:status, status}, socket),
    do: {:noreply, assign(socket, poll: %{socket.assigns.poll | status: status})}

  def handle_info(%Phoenix.Socket.Broadcast{event: "presence_diff"}, socket) do
    {:noreply, assign(socket, watching: watching(socket.assigns.poll))}
  end

  defp update_poll(socket, {:ok, poll}),
    do: assign(socket, poll: %{poll | options: socket.assigns.poll.options})

  defp watching(poll), do: poll |> Polls.topic() |> Presence.list() |> map_size()
end
