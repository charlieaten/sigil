defmodule Sigil do
  @moduledoc """
  Documentation for `Sigil`.
  """
  defdelegate parse(schema, input, opts \\ []), to: Zoi
  defdelegate parse!(schema, input, opts \\ []), to: Zoi
end
