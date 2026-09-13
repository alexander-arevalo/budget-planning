defmodule BudgetPlanningApp.Theming do
  @moduledoc """
  Derives a full "Custom" theme CSS rule from the small, curated set of
  colors a user picks in Settings (see `curated_keys/0`), and renders it as
  a CSS string for injection into the root layout.

  Only these curated tokens are ever set under `[data-theme="custom"]`.
  Everything else this app themes with — --color-neutral, --color-info/
  -warning/-error, and the shape tokens (--radius-*, --size-*, --border,
  --depth, --noise) — is deliberately left undefined here. That's safe, not
  an oversight: the light theme's own rule in app.css matches via
  `:where(:root)`, which has zero specificity but still matches the root
  element regardless of its `data-theme` value, so those tokens fall back to
  the light theme's values automatically. The dark theme's fallback, by
  contrast, is gated on `data-theme` being entirely absent
  (`:root:not([data-theme])`), so it never leaks into "custom" — only light's
  does. (Verified directly against the compiled CSS, not assumed.)
  """

  @curated_keys ~w(background primary secondary accent income expense bills debt other_expenses savings)

  @defaults %{
    "background" => "#f8f8f8",
    "primary" => "#6366f1",
    "secondary" => "#64748b",
    "accent" => "#14b8a6",
    "income" => "#10b981",
    "expense" => "#ef4444",
    "bills" => "#db2777",
    "debt" => "#ea580c",
    "other_expenses" => "#7c3aed",
    "savings" => "#059669"
  }

  @hex_pattern ~r/^#[0-9a-fA-F]{6}$/

  def curated_keys, do: @curated_keys
  def defaults, do: @defaults

  @doc "True if `hex` is a well-formed `#rrggbb` string."
  def valid_hex?(hex), do: is_binary(hex) and Regex.match?(@hex_pattern, hex)

  @doc """
  Normalizes a hand-typed color into the canonical `#rrggbb` form that
  `valid_hex?/1` and `User.custom_theme_changeset/2` expect: adds a missing
  leading `#`, expands `#abc` shorthand to `#aabbcc`, trims whitespace and
  downcases.

  Anything that still isn't a hex color is returned **unchanged** rather than
  guessed at, so validation rejects it with an error the user can see instead
  of this function silently inventing a color.
  """
  def normalize_hex(value) when is_binary(value) do
    digits = value |> String.trim() |> String.replace_leading("#", "") |> String.downcase()

    cond do
      Regex.match?(~r/^[0-9a-f]{6}$/, digits) ->
        "#" <> digits

      Regex.match?(~r/^[0-9a-f]{3}$/, digits) ->
        "#" <> (digits |> String.graphemes() |> Enum.map_join(&(&1 <> &1)))

      true ->
        value
    end
  end

  def normalize_hex(value), do: value

  @doc "Runs `normalize_hex/1` over every value in a `%{key => color}` map."
  def normalize(colors) when is_map(colors) do
    Map.new(colors, fn {key, value} -> {key, normalize_hex(value)} end)
  end

  def normalize(colors), do: colors

  @doc """
  Renders the `[data-theme="custom"] { ... }` CSS rule for the given color
  map (string keys matching `curated_keys/0`, `#rrggbb` values — as posted
  from an HTML `<input type="color">`). Returns "" for a nil/empty map so
  callers can render it unconditionally without a separate presence check.
  """
  def custom_theme_css(nil), do: ""
  def custom_theme_css(colors) when map_size(colors) == 0, do: ""

  def custom_theme_css(colors) do
    get = fn key -> Map.get(colors, key, @defaults[key]) end

    bg = get.("background")
    primary = get.("primary")
    secondary = get.("secondary")
    accent = get.("accent")
    income = get.("income")
    expense = get.("expense")
    bills = get.("bills")
    debt = get.("debt")
    other_expenses = get.("other_expenses")
    savings = get.("savings")

    {base_200, base_300} = recessed_shades(bg)

    [
      {"--color-base-100", bg},
      {"--color-base-200", base_200},
      {"--color-base-300", base_300},
      {"--color-base-content", content_for(bg)},
      {"--color-primary", primary},
      {"--color-primary-content", content_for(primary)},
      {"--color-secondary", secondary},
      {"--color-secondary-content", content_for(secondary)},
      {"--color-accent", accent},
      {"--color-accent-content", content_for(accent)},
      {"--color-income", income},
      {"--color-income-content", content_for(income)},
      {"--color-expense", expense},
      {"--color-expense-content", content_for(expense)},
      {"--color-group-bills", bills},
      {"--color-group-debt", debt},
      {"--color-group-other_expenses", other_expenses},
      {"--color-group-savings", savings},
      {"--color-group-content", content_for(bg)}
    ]
    |> Enum.map_join(" ", fn {var, value} -> "#{var}: #{value};" end)
    |> then(&"[data-theme=\"custom\"] { #{&1} }")
  end

  # Picks near-black or near-white, whichever contrasts more against `hex` —
  # the standard "pick readable text for an arbitrary background" approach.
  # Near-black/white rather than pure #000/#fff so it doesn't look harsh.
  defp content_for(hex) do
    luminance = relative_luminance(hex)
    contrast_against_black = (luminance + 0.05) / 0.05
    contrast_against_white = 1.05 / (luminance + 0.05)
    if contrast_against_black >= contrast_against_white, do: "#0a0a0a", else: "#fafafa"
  end

  # base-200/300 are always meant to read as progressively more "recessed"
  # than base-100, in both this app's shipped themes (each darkens toward
  # black regardless of light/dark). A custom background near black already,
  # though, has nowhere left to darken into without collapsing into
  # indistinguishable near-black steps — so below a luminance floor this
  # recesses toward white instead.
  defp recessed_shades(bg_hex) do
    direction = if relative_luminance(bg_hex) < 0.15, do: :white, else: :black
    {mix(bg_hex, direction, 0.06), mix(bg_hex, direction, 0.12)}
  end

  defp mix(hex, :black, fraction), do: mix(hex, {0, 0, 0}, fraction)
  defp mix(hex, :white, fraction), do: mix(hex, {255, 255, 255}, fraction)

  defp mix(hex, {tr, tg, tb}, fraction) do
    {r, g, b} = hex_to_rgb(hex)

    rgb_to_hex(
      round(r + (tr - r) * fraction),
      round(g + (tg - g) * fraction),
      round(b + (tb - b) * fraction)
    )
  end

  # WCAG relative luminance (sRGB -> linear -> weighted sum). Same formula
  # used to validate contrast ratios across this app's palette work.
  defp relative_luminance(hex) do
    {r, g, b} = hex_to_rgb(hex)
    0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
  end

  defp linearize(channel) do
    c = channel / 255
    if c <= 0.03928, do: c / 12.92, else: :math.pow((c + 0.055) / 1.055, 2.4)
  end

  defp hex_to_rgb(hex) do
    if valid_hex?(hex) do
      <<"#", r::binary-size(2), g::binary-size(2), b::binary-size(2)>> = hex
      {String.to_integer(r, 16), String.to_integer(g, 16), String.to_integer(b, 16)}
    else
      {128, 128, 128}
    end
  end

  defp rgb_to_hex(r, g, b) do
    clamp = fn n -> n |> max(0) |> min(255) end
    "#" <> Base.encode16(<<clamp.(r), clamp.(g), clamp.(b)>>, case: :lower)
  end
end
