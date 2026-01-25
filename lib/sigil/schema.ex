defmodule Sigil.Schema do
  defmacro __using__(_opts) do
    quote do
      import unquote(__MODULE__), only: [schema: 1, field: 2]
    end
  end

  defmacro field(name, schema) do
    # This macro is used within schema blocks to define fields
    # The schema macro will extract these calls and build a map
    quote do
      {unquote(name), unquote(schema)}
    end
  end

  defmacro schema(do: block) do
    # Extract field definitions from the block AST
    fields = extract_fields(block)

    # Build the schema map AST from field definitions or use map block as-is
    schema_map = if(fields != [], do: {:%{}, [], fields}, else: block)

    schema = quote do: Zoi.struct(__MODULE__, unquote(schema_map), coerce: true, strict: true)

    quote do
      @schema unquote(schema)

      def schema, do: unquote(schema)

      @enforce_keys Zoi.Struct.enforce_keys(unquote(schema))
      defstruct Zoi.Struct.struct_fields(unquote(schema))
    end
  end

  # Extract all field/2 calls from the block AST
  defp extract_fields(block) do
    {_, fields} =
      Macro.prewalk(block, [], fn
        # Handle field calls: field(:name, schema) or field :name, schema
        {:field, _, [name, schema]} = ast, acc ->
          {ast, [{name, schema} | acc]}

        # Handle field calls with module prefix: Tastebuds.Schema.field(...)
        {{:., _, [{:__aliases__, _, _}, :field]}, _, [name, schema]} = ast, acc ->
          {ast, [{name, schema} | acc]}

        # Handle any other AST node - pass through unchanged
        ast, acc ->
          {ast, acc}
      end)

    Enum.reverse(fields)
  end
end
