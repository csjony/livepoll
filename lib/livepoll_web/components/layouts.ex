defmodule LivepollWeb.Layouts do
  use LivepollWeb, :html

  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta name="csrf-token" content={get_csrf_token()} />
        <.live_title default="Livepoll" suffix=" · Livepoll">{assigns[:page_title]}</.live_title>
        <link rel="icon" href={~p"/favicon.svg"} type="image/svg+xml" />
        <link rel="stylesheet" href={~p"/assets/app.css"} />
        <script type="module" src={~p"/assets/app.js"}>
        </script>
      </head>
      <body>
        <aside :if={Livepoll.Demo.enabled?()} class="demo-banner" aria-label="About this demo">
          Public demo: the company, its people and their answers are made up, and the data resets when the server restarts.
          <a href="https://github.com/csjony/livepoll">Source on GitHub</a>
        </aside>
        {@inner_content}
      </body>
    </html>
    """
  end

  slot :inner_block

  @doc "The thin top bar with the brand, on the home and audience pages."
  def top_bar(assigns) do
    ~H"""
    <header class="top">
      <.link navigate={~p"/"} class="brand"><span class="logo">L</span> Livepoll</.link>
      <div class="top-extra">{render_slot(@inner_block)}</div>
    </header>
    """
  end
end
