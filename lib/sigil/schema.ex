defmodule Sigil.Schema do
  defmodule Field do
    @moduledoc false
    defstruct [
      :name,
      :schema,
      :coerce,
      :unrecognized_keys,
      :allow_nil,
      :refine,
      fields: [],
      __spark_metadata__: nil
    ]
  end

  defmodule Dsl do
    @moduledoc false

    @field %Spark.Dsl.Entity{
      name: :field,
      describe: "Defines a schema field",
      args: [:name, :schema],
      target: Sigil.Schema.Field,
      recursive_as: :fields,
      entities: [fields: []],
      schema: [
        name: [type: :atom, required: true, doc: "Field name"],
        schema: [type: :any, required: true, doc: "Zoi schema or nested module"],
        coerce: [type: :boolean, doc: "Coerce nested struct/map input"],
        allow_nil: [type: :boolean, doc: "Allow nil values for this field"],
        refine: [type: :any, doc: "Apply additional Zoi transformations to the schema"],
        unrecognized_keys: [
          type: :any,
          doc: "How to handle unrecognized keys (use Zoi options)"
        ]
      ]
    }

    @schema_section %Spark.Dsl.Section{
      name: :schema,
      describe: "Define schema fields",
      entities: [@field]
    }

    use Spark.Dsl.Extension,
      sections: [@schema_section],
      transformers: [Sigil.Schema.Transformers.GenerateSchema]
  end

  defmodule Info do
    @moduledoc false

    def fields(module_or_dsl) do
      Spark.Dsl.Extension.get_entities(module_or_dsl, :schema)
    end
  end

  defmodule Transformers.GenerateSchema do
    @moduledoc false
    use Spark.Dsl.Transformer

    def transform(dsl_state) do
      module = Spark.Dsl.Transformer.get_persisted(dsl_state, :module)
      fields = Sigil.Schema.Info.fields(dsl_state)

      {module_defs, schema_map_ast, opts_map} = build_schema_data(fields, module)

      schema_base_raw_ast =
        quote do
          Zoi.struct(__MODULE__, unquote(schema_map_ast),
            coerce: true,
            unrecognized_keys: :error
          )
        end

      quoted =
        quote do
          unquote_splicing(module_defs)
          @schema_base_raw unquote(schema_base_raw_ast)
          @schema_opts unquote(Macro.escape(opts_map))
          @schema_base Sigil.Schema.apply_allow_nil(@schema_base_raw, @schema_opts)

          def schema do
            Sigil.Schema.apply_field_options(@schema_base_raw, @schema_opts)
          end

          @enforce_keys Zoi.Struct.enforce_keys(@schema_base)
          defstruct Zoi.Struct.struct_fields(@schema_base)
        end

      {:ok, Spark.Dsl.Transformer.eval(dsl_state, [], quoted)}
    end

    defp build_schema_data(fields, module) do
      Enum.reduce(fields, {[], [], %{}}, fn field, {modules, pairs, opts_map} ->
        case field.fields || [] do
          [] ->
            type_ast =
              case field.schema do
                :string ->
                  quote(do: Zoi.string())

                :integer ->
                  quote(do: Zoi.integer())

                :boolean ->
                  quote(do: Zoi.boolean())

                schema when is_atom(schema) ->
                  resolved_module = resolve_module(schema, module)
                  quote(do: unquote(resolved_module).schema())

                _ ->
                  Macro.escape(field.schema)
              end

            opts_map = Map.put(opts_map, field.name, field_opts(field, module))

            {modules, [{field.name, type_ast} | pairs], opts_map}

          nested_fields ->
            case field.schema do
              :map ->
                {nested_modules, nested_schema_map, nested_opts_map} =
                  build_schema_data(nested_fields, module)

                map_opts = nested_opts_ast(field)
                map_ast = quote(do: Zoi.map(unquote(nested_schema_map), unquote(map_opts)))
                opts_map =
                  Map.put(
                    opts_map,
                    field.name,
                    field_opts(field, module)
                    |> Map.put(:kind, :map)
                    |> Map.put(:nested_opts, nested_opts_map)
                  )

                {modules ++ nested_modules, [{field.name, map_ast} | pairs], opts_map}

              _ ->
                schema_module = resolve_module(field.schema, module)

                unless is_atom(schema_module) do
                  raise Spark.Error.DslError,
                    module: module,
                    message:
                      "Nested schema fields require a module name (or :map) as the second argument",
                    path: [:schema, field.name],
                    location: Spark.Dsl.Entity.anno(field)
                end

                {nested_modules, nested_schema_map, nested_opts_map} =
                  build_schema_data(nested_fields, schema_module)

                struct_opts = nested_opts_ast(field)

                module_def =
                  quote do
                    defmodule unquote(schema_module) do
                      @schema_base_raw Zoi.struct(
                                         __MODULE__,
                                         unquote(nested_schema_map),
                                         unquote(struct_opts)
                                       )

                      @schema_opts unquote(Macro.escape(nested_opts_map))
                      @schema_base Sigil.Schema.apply_allow_nil(
                                     @schema_base_raw,
                                     @schema_opts
                                   )

                      def schema do
                        Sigil.Schema.apply_field_options(@schema_base_raw, @schema_opts)
                      end

                      @enforce_keys Zoi.Struct.enforce_keys(@schema_base)
                      defstruct Zoi.Struct.struct_fields(@schema_base)
                    end
                  end

                opts_map =
                  Map.put(
                    opts_map,
                    field.name,
                    field_opts(field, module)
                    |> Map.put(:kind, :struct)
                  )

                {modules ++ nested_modules ++ [module_def],
                 [{field.name, quote(do: unquote(schema_module).schema())} | pairs], opts_map}
            end
        end
      end)
      |> then(fn {modules, pairs, opts_map} ->
        {modules, {:%{}, [], Enum.reverse(pairs)}, opts_map}
      end)
    end

    defp field_opts(field, module) do
      %{}
      |> maybe_put_map(:allow_nil, field.allow_nil)
      |> maybe_put_map(:refine, normalize_refine(field, module))
    end

    defp normalize_refine(%{refine: nil}, _module), do: nil

    defp normalize_refine(%{refine: fun}, _module) when is_function(fun, 1), do: fun

    defp normalize_refine(%{refine: {fun, args}} = field, module)
         when is_atom(fun) and is_list(args) do
      normalize_refinements([{fun, args}], field, module)
    end

    defp normalize_refine(%{refine: refinements} = field, module) when is_list(refinements) do
      normalize_refinements(refinements, field, module)
    end

    defp normalize_refine(_field, _module), do: nil

    defp nested_opts_ast(field) do
      opts =
        []
        |> maybe_put_opt(:coerce, if(is_nil(field.coerce), do: true, else: field.coerce))
        |> maybe_put_opt(
          :unrecognized_keys,
          if(is_nil(field.unrecognized_keys), do: :error, else: field.unrecognized_keys)
        )

      Macro.escape(opts)
    end

    defp maybe_put_opt(opts, _key, nil), do: opts
    defp maybe_put_opt(opts, key, value), do: Keyword.put(opts, key, value)

    defp maybe_put_map(map, _key, nil), do: map
    defp maybe_put_map(map, key, value), do: Map.put(map, key, value)

    defp resolve_module(schema_module, parent_module) when is_atom(schema_module) do
      case Module.split(schema_module) do
        [_single] -> Module.concat(parent_module, schema_module)
        _ -> schema_module
      end
    end

    defp normalize_refinements(refinements, field, module) do
      Enum.map(refinements, fn
        {fun, args} when is_atom(fun) and is_list(args) ->
          validate_refine!(fun, args, field, module)
          {fun, args}

        {fun, arg} when is_atom(fun) ->
          validate_refine!(fun, [arg], field, module)
          {fun, [arg]}

        other ->
          raise Spark.Error.DslError,
            module: module,
            message:
              "Invalid refine entry #{inspect(other)}. Use keyword list like [min: 1] or a function.",
            path: [:schema, field.name, :refine],
            location: refine_location(field)
      end)
    end

    defp validate_refine!(fun, args, field, module) do
      unless function_exported?(Zoi, fun, length(args) + 1) or
               function_exported?(Zoi, fun, length(args) + 2) do
        raise Spark.Error.DslError,
          module: module,
          message:
            "Unknown Zoi function #{inspect(fun)}/#{length(args) + 1} for refine. " <>
              "Expected a function in Zoi with arity #{length(args) + 1} or #{length(args) + 2}.",
          path: [:schema, field.name, :refine],
          location: refine_location(field)
      end
    end

    defp refine_location(field) do
      field.__spark_metadata__
      |> case do
        %{properties_anno: annos} -> Map.get(annos, :refine)
        _ -> nil
      end
    end
  end

  use Spark.Dsl,
    default_extensions: [
      extensions: [Sigil.Schema.Dsl]
    ]

  def apply_field_options(schema, opts_map) do
    schema
    |> apply_refinements(opts_map)
    |> apply_allow_nil(opts_map)
  end

  def apply_allow_nil(schema, opts_map) do
    update_struct_fields(schema, opts_map, fn type, opts ->
      type =
        case {type, Map.get(opts, :kind)} do
          {%Zoi.Types.Map{} = map_schema, :map} ->
            nested_opts = Map.get(opts, :nested_opts, %{})
            apply_allow_nil_map(map_schema, nested_opts)

          _ ->
            type
        end

      apply_allow_nil_runtime(type, Map.get(opts, :allow_nil))
    end)
  end

  defp apply_refinements(schema, opts_map) do
    update_struct_fields(schema, opts_map, fn type, opts ->
      apply_refine_runtime(type, Map.get(opts, :refine))
    end)
  end

  defp update_struct_fields(schema, opts_map, fun) do
    case schema do
      %Zoi.Types.Struct{fields: fields} = struct_schema ->
        updated_fields =
          Enum.map(fields, fn {name, type} ->
            opts = Map.get(opts_map, name, %{})
            {name, fun.(type, opts)}
          end)

        %{struct_schema | fields: updated_fields}

      _ ->
        schema
    end
  end

  defp apply_allow_nil_map(%Zoi.Types.Map{fields: fields} = map_schema, opts_map) do
    updated_fields =
      Enum.map(fields, fn {name, type} ->
        opts = Map.get(opts_map, name, %{})
        type = apply_refine_runtime(type, Map.get(opts, :refine))
        type = apply_allow_nil_runtime(type, Map.get(opts, :allow_nil))
        {name, type}
      end)

    %{map_schema | fields: updated_fields}
  end

  defp apply_allow_nil_runtime(type, true) do
    Zoi.optional(Zoi.nullable(type))
  end

  defp apply_allow_nil_runtime(type, _), do: type

  defp apply_refine_runtime(type, nil), do: type

  defp apply_refine_runtime(type, fun) when is_function(fun, 1) do
    fun.(type)
  end

  defp apply_refine_runtime(type, {fun, args}) when is_atom(fun) and is_list(args) do
    apply(Zoi, fun, [type | args])
  end

  defp apply_refine_runtime(type, refinements) when is_list(refinements) do
    Enum.reduce(refinements, type, fn
      {fun, args}, acc when is_atom(fun) and is_list(args) ->
        apply(Zoi, fun, [acc | args])

      {fun, arg}, acc when is_atom(fun) ->
        apply(Zoi, fun, [acc, arg])

      _other, acc ->
        acc
    end)
  end
end
