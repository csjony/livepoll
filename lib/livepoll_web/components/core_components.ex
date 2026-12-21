defmodule LivepollWeb.CoreComponents do
  @moduledoc "The few shared pieces of markup the app uses."
  use Phoenix.Component

  attr :flash, :map, required: true

  def flash_group(assigns) do
    ~H"""
    <div :if={msg = Phoenix.Flash.get(@flash, :info)} class="flash info" role="status">{msg}</div>
    <div :if={msg = Phoenix.Flash.get(@flash, :error)} class="flash error" role="alert">{msg}</div>
    """
  end

  attr :results, :map, required: true
  attr :mine, :any, default: nil

  @doc "Horizontal bars, one per option. Widths animate in CSS as votes arrive."
  def result_bars(assigns) do
    ~H"""
    <ol class="bars" aria-label="Results">
      <li :for={o <- @results.options} class={["bar", @mine == o.id && "mine"]} id={"result-#{o.id}"}>
        <span class="label">{o.label}</span>
        <span class="track"><span class="fill" style={"width: #{o.percent}%"}></span></span>
        <span class="count" data-votes={o.votes}>{o.votes} ({o.percent}%)</span>
      </li>
    </ol>
    <p class="muted" id="total">
      {@results.total} {if @results.total == 1, do: "vote", else: "votes"}
    </p>
    """
  end

  attr :field, Phoenix.HTML.FormField, required: true
  attr :label, :string, default: nil
  attr :rest, :global, include: ~w(placeholder maxlength autofocus)

  def input(assigns) do
    assigns = assign(assigns, :errors, Enum.map(assigns.field.errors, &translate_error/1))

    ~H"""
    <label class="field">
      <span :if={@label}>{@label}</span>
      <input type="text" id={@field.id} name={@field.name} value={@field.value} {@rest} />
      <span :for={msg <- @errors} class="error">{msg}</span>
    </label>
    """
  end

  def translate_error({msg, opts}) do
    Enum.reduce(opts, msg, fn {key, value}, acc ->
      String.replace(acc, "%{#{key}}", fn _ -> to_string(value) end)
    end)
  end
end
