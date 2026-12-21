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
        <.live_title default="Livepoll">{assigns[:page_title]}</.live_title>
        <link rel="stylesheet" href={~p"/assets/app.css"} />
        <script type="module" src={~p"/assets/app.js"}>
        </script>
      </head>
      <body>
        <header class="top">
          <a href={~p"/"} class="brand">Livepoll</a>
        </header>
        <main>
          {@inner_content}
        </main>
      </body>
    </html>
    """
  end
end
