defmodule LivepollWeb.ErrorHTML do
  use LivepollWeb, :html

  def render(template, _assigns), do: Phoenix.Controller.status_message_from_template(template)
end
