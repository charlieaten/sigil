defmodule Sigil.Schema do
  defmacro __using__(_opts) do
    quote do
      import unquote(__MODULE__), only: [schema: 1, field: 3]
    end
  end

  defmacro field(_name, _schema_or_module, _opts \\ []), do: quote(do: nil)

  defmacro schema(do: block) do
    {_ast, fields} = Macro.prewalk(block, [], &visit_schema_node/2)

    modules =
      fields
      |> Enum.filter(&(Map.has_key?(&1, :module) and Map.has_key?(&1, :block)))
      |> Enum.map(&{&1.module, &1.block})
      |> Enum.reverse()

    fields =
      fields
      |> Enum.map(&{&1.name, &1.schema})
      |> Enum.reverse()

    schema_map = if(fields != [], do: {:%{}, [], fields}, else: block)

    schema =
      quote do
        Zoi.struct(__MODULE__, unquote(schema_map),
          coerce: true,
          unrecognized_keys: :error
        )
      end

    quote do
      unquote_splicing(modules |> Enum.map(&define_schema_module/1))

      @schema unquote(schema)
      def schema, do: unquote(schema)
      @enforce_keys Zoi.Struct.enforce_keys(unquote(schema))
      defstruct Zoi.Struct.struct_fields(unquote(schema))
    end
  end

  def define_schema_module({module, block}) do
    quote do
      defmodule unquote(module) do
        use Sigil.Schema

        schema do
          unquote(block)
        end
      end
    end
  end

  def visit_schema_node({:field, meta, [name, module, [do: block]]}, acc) do
    {{:field, meta, [name, module]},
     [
       %{
         name: name,
         schema: quote(do: unquote(module).schema()),
         module: module,
         block: block
       }
       | acc
     ]}
  end

  def visit_schema_node({:field, _meta, [name, schema]} = node, acc) do
    {node, [%{name: name, schema: schema} | acc]}
  end

  def visit_schema_node(node, acc), do: {node, acc}
end
