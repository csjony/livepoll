defmodule LivepollWeb.VoteLive do
  @moduledoc "The audience view: pick an option, then watch the results move."
  use LivepollWeb, :live_view

  alias Livepoll.{Polls, Presence}

  @impl true
  def mount(%{"code" => code}, _session, socket) do
    case Polls.get_by_code(code) do
      nil ->
        {:ok, socket |> put_flash(:error, "No poll has that code.") |> push_navigate(to: ~p"/")}

      poll ->
        if connected?(socket) do
          Polls.subscribe(poll)

          {:ok, _} =
            Presence.track(self(), Polls.topic(poll), socket.assigns.voter_id, %{role: "audience"})
        end

        {:ok,
         assign(socket,
           page_title: poll.question,
           poll: poll,
           mine: Polls.my_vote(poll, socket.assigns.voter_id),
           results: Polls.results(poll)
         )}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.flash_group flash={@flash} />
    <section class="card">
      <p class="muted">Code {@poll.code}</p>
      <h1>{@poll.question}</h1>

      <div :if={@poll.status == :closed} class="notice" id="closed">Voting has closed.</div>

      <div :if={@poll.status == :open} class="choices" id="choices">
        <button
          :for={o <- @poll.options}
          id={"option-#{o.id}"}
          phx-click="vote"
          phx-value-option={o.id}
          class={["choice", @mine == o.id && "chosen"]}
          disabled={@mine != nil and not @poll.allow_change}
          aria-pressed={to_string(@mine == o.id)}
        >
          {o.label}
        </button>
      </div>
      <p :if={@mine && @poll.status == :open} class="muted" id="voted">
        Your vote is in.{if @poll.allow_change, do: " You can change it until the poll closes."}
      </p>

      <.result_bars :if={@mine || @poll.status == :closed} results={@results} mine={@mine} />
    </section>
    """
  end

  @impl true
  def handle_event("vote", %{"option" => option}, socket) do
    %{poll: poll, voter_id: voter_id} = socket.assigns

    with {id, ""} <- Integer.parse(option),
         :ok <- Polls.vote(poll, voter_id, id) do
      {:noreply, assign(socket, mine: id, results: Polls.results(poll))}
    else
      {:error, :closed} ->
        {:noreply,
         socket
         |> assign(poll: %{poll | status: :closed})
         |> put_flash(:error, "Voting has closed.")}

      {:error, :already_voted} ->
        {:noreply, put_flash(socket, :error, "You have already voted in this poll.")}

      _ ->
        {:noreply, put_flash(socket, :error, "That option is not part of this poll.")}
    end
  end

  @impl true
  def handle_info({:results, results}, socket), do: {:noreply, assign(socket, results: results)}

  def handle_info({:status, status}, socket) do
    {:noreply, assign(socket, poll: %{socket.assigns.poll | status: status})}
  end

  def handle_info(%Phoenix.Socket.Broadcast{event: "presence_diff"}, socket),
    do: {:noreply, socket}
end
