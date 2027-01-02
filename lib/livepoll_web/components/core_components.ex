defmodule LivepollWeb.CoreComponents do
  @moduledoc "The shared pieces of markup: flash messages, form fields and result views."
  use Phoenix.Component

  alias Phoenix.LiveView.JS

  attr :flash, :map, required: true

  def flash_group(assigns) do
    ~H"""
    <div class="flashes">
      <div
        :if={msg = Phoenix.Flash.get(@flash, :info)}
        class="flash info"
        role="status"
        phx-click={JS.push("lv:clear-flash", value: %{key: :info})}
      >
        {msg}
      </div>
      <div
        :if={msg = Phoenix.Flash.get(@flash, :error)}
        class="flash error"
        role="alert"
        phx-click={JS.push("lv:clear-flash", value: %{key: :error})}
      >
        {msg}
      </div>
    </div>
    """
  end

  attr :field, Phoenix.HTML.FormField, required: true
  attr :label, :string, default: nil
  attr :type, :string, default: "text"
  attr :hint, :string, default: nil
  attr :rest, :global, include: ~w(placeholder maxlength autofocus rows autocomplete)

  def input(%{type: "textarea"} = assigns) do
    assigns = assign(assigns, :errors, errors(assigns.field))

    ~H"""
    <label class="field">
      <span :if={@label} class="field-label">{@label}</span>
      <textarea id={@field.id} name={@field.name} {@rest}>{Phoenix.HTML.Form.normalize_value("textarea", @field.value)}</textarea>
      <span :if={@hint} class="hint">{@hint}</span>
      <span :for={msg <- @errors} class="error">{msg}</span>
    </label>
    """
  end

  def input(%{type: "checkbox"} = assigns) do
    assigns =
      assign(
        assigns,
        :checked,
        Phoenix.HTML.Form.normalize_value("checkbox", assigns.field.value)
      )

    ~H"""
    <label class="check">
      <input type="hidden" name={@field.name} value="false" />
      <input type="checkbox" id={@field.id} name={@field.name} value="true" checked={@checked} />
      <span>{@label}</span>
    </label>
    """
  end

  def input(assigns) do
    assigns = assign(assigns, :errors, errors(assigns.field))

    ~H"""
    <label class="field">
      <span :if={@label} class="field-label">{@label}</span>
      <input type={@type} id={@field.id} name={@field.name} value={@field.value} {@rest} />
      <span :if={@hint} class="hint">{@hint}</span>
      <span :for={msg <- @errors} class="error">{msg}</span>
    </label>
    """
  end

  defp errors(%Phoenix.HTML.FormField{} = field) do
    if Phoenix.Component.used_input?(field),
      do: Enum.map(field.errors, &translate_error/1),
      else: []
  end

  def translate_error({msg, opts}) do
    Enum.reduce(opts, msg, fn {key, value}, acc ->
      String.replace(acc, "%{#{key}}", fn _ -> to_string(value) end)
    end)
  end

  attr :kind, :atom, required: true

  @doc "A small badge naming a question's kind."
  def kind_badge(assigns) do
    ~H"""
    <span class={["kind", "kind-#{@kind}"]}>{Livepoll.Polls.Question.label(@kind)}</span>
    """
  end

  attr :results, :map, required: true
  attr :mine, :any, default: nil
  attr :big, :boolean, default: false
  attr :on_word, :string, default: nil, doc: "makes each word a button that sends this event"

  @doc """
  A question's results, drawn for its kind: bars for multiple choice, the average
  and a column per rating for a scale, a word cloud for words. Sizes animate in CSS
  as answers arrive.
  """
  def results(%{results: %{kind: :choice}} = assigns) do
    ~H"""
    <ol class={["bars", @big && "big"]} aria-label="Results">
      <li
        :for={o <- @results.options}
        class={["bar", @mine == o.id && "mine", o.leading && "leading"]}
        id={"result-#{o.id}"}
      >
        <span class="label">{o.label}</span>
        <span class="track"><span class="fill" style={"width: #{o.percent}%"}></span></span>
        <span class="count" data-votes={o.votes}><b>{o.percent}%</b> <small>{o.votes}</small></span>
      </li>
    </ol>
    <p class="total" id="total">{@results.total} {plural(@results.total, "vote", "votes")}</p>
    """
  end

  def results(%{results: %{kind: :scale}} = assigns) do
    ~H"""
    <div class={["scale-result", @big && "big"]}>
      <div class="avg" id="average">
        <strong>{@results.average || "-"}</strong>
        <span>average out of 5</span>
      </div>
      <div class="cols">
        <div
          :for={l <- @results.levels}
          class={["col", @mine == l.value && "mine"]}
          id={"level-#{l.value}"}
        >
          <span class="n">{l.votes}</span>
          <span class="colbar"><span style={"height: #{max(l.percent, 2)}%"}></span></span>
          <span class="v">{l.value}</span>
        </div>
      </div>
    </div>
    <p class="total" id="total">{@results.total} {plural(@results.total, "rating", "ratings")}</p>
    """
  end

  def results(%{results: %{kind: :words}} = assigns) do
    ~H"""
    <div class={["cloud", @big && "big"]} id="cloud" aria-label="Word cloud">
      <%= for w <- @results.words do %>
        <button
          :if={@on_word}
          id={"word-#{:erlang.phash2(w.text)}"}
          class={"w s#{w.size}"}
          title={"#{w.count}, press to take it off"}
          phx-click={@on_word}
          phx-value-word={w.text}
        >
          {w.text}
        </button>
        <span
          :if={!@on_word}
          id={"word-#{:erlang.phash2(w.text)}"}
          class={"w s#{w.size}"}
          title={"#{w.count}"}
        >
          {w.text}
        </span>
      <% end %>
      <p :if={@results.words == []} class="muted">
        No words yet. They appear here as people send them.
      </p>
    </div>
    <p class="total" id="total">{@results.total} {plural(@results.total, "person", "people")}</p>
    """
  end

  def plural(1, one, _many), do: one
  def plural(_n, _one, many), do: many
end
