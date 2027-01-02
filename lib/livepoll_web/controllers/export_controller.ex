defmodule LivepollWeb.ExportController do
  @moduledoc "The presenter's CSV export of every question's results and the audience Q&A."
  use LivepollWeb, :controller

  alias Livepoll.Polls

  def show(conn, %{"token" => token}) do
    case Polls.get_by_token(token) do
      nil ->
        conn |> put_status(:not_found) |> text("Not found")

      poll ->
        csv = poll |> Polls.export_rows() |> Enum.map_join(&row/1)

        conn
        |> put_resp_content_type("text/csv")
        |> put_resp_header(
          "content-disposition",
          ~s(attachment; filename="livepoll-#{poll.code}.csv")
        )
        |> send_resp(200, csv)
    end
  end

  defp row(cells), do: Enum.map_join(cells, ",", &cell/1) <> "\r\n"

  # Quote every cell, and defuse values a spreadsheet would run as a formula.
  defp cell(value) do
    text = to_string(value)

    text =
      if String.starts_with?(text, ["=", "+", "-", "@", "\t", "\r"]), do: "'" <> text, else: text

    ~s(") <> String.replace(text, ~s("), ~s("")) <> ~s(")
  end
end
