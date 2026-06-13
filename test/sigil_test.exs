defmodule SigilTest do
  use ExUnit.Case
  doctest Sigil

  describe "schema definition" do
    defmodule User do
      use Sigil.Schema

      schema do
        field :name, :string
        field :age, :integer
      end
    end

    test "defines a struct with fields" do
      alias SigilTest.User
      assert %User{name: nil, age: nil} = struct(User)
    end

    test "parse returns an {:ok, struct} with the correct values" do
      alias SigilTest.User

      valid_data = %{name: "Alice", age: 30}

      assert {:ok, %User{name: "Alice", age: 30}} = Sigil.parse(User.schema(), valid_data)
    end

    test "parse returns an {:error, errors} for invalid data" do
      alias SigilTest.User

      invalid_data = %{name: "Bob", age: "thirty"}

      assert {:error, _errors} = Sigil.parse(User.schema(), invalid_data)
    end

    test "parse! raises for invalid data" do
      alias SigilTest.User

      invalid_data = %{name: "Bob", age: "thirty"}

      assert_raise Zoi.ParseError, fn ->
        Sigil.parse!(User.schema(), invalid_data)
      end
    end

    test "parse! raises for missing required fields" do
      alias SigilTest.User

      invalid_data = %{age: 25}

      assert_raise Zoi.ParseError, fn ->
        Sigil.parse!(User.schema(), invalid_data)
      end
    end

    test "parse! raises for extra fields" do
      alias SigilTest.User

      data_with_extra_fields = %{name: "Charlie", age: 28, extra: "field"}

      assert_raise Zoi.ParseError, fn ->
        Sigil.parse!(User.schema(), data_with_extra_fields)
      end
    end
  end

  describe "inline schema definitions" do
    defmodule Blog do
      use Sigil.Schema

      schema do
        field :title, :string

        field :image, Image do
          field :url, :string
          field :blurhash, :string

          field :metadata, Metadata do
            field :size, :integer, allow_nil: true
            field :format, :string, allow_nil: true
          end
        end

        field :meta_map, :map do
          unrecognized_keys :error
          field :source, :string
          field :rating, :integer, allow_nil: true
        end
      end
    end

    test "defines nested module for inline schema" do
      alias SigilTest.Blog

      assert Code.ensure_loaded?(Blog.Image)
      assert function_exported?(Blog.Image, :schema, 0)
      assert function_exported?(Blog.Image, :__struct__, 0)
    end

    test "parse returns an {:ok, struct} with the correct values" do
      alias SigilTest.Blog

      valid_data = %{
        title: "Test Blog",
        image: %{
          url: "https://example.com/image.jpg",
          blurhash: "L6PZfSi_.AyE_3t7t7R**0o#DgR4",
          metadata: %{}
        },
        meta_map: %{source: "news"}
      }

      assert {:ok, %Blog{image: %Blog.Image{}}} = Sigil.parse(Blog.schema(), valid_data)
    end

    test "parse! raises for invalid nested data" do
      alias SigilTest.Blog

      invalid_data = %{
        title: "Test Blog",
        image: %{
          url: "https://example.com/image.jpg",
          blurhash: "L6PZfSi_.AyE_3t7t7R**0o#DgR4",
          metadata: %{size: "invalid"}
        },
        meta_map: %{source: "news"}
      }

      error =
        assert_raise Zoi.ParseError, fn ->
          Sigil.parse!(Blog.schema(), invalid_data)
        end

      assert Enum.any?(error.errors, fn %{path: path} -> path == [:image, :metadata, :size] end)
    end

    test "parse! raises for extra keys in map when unrecognized_keys: :error" do
      alias SigilTest.Blog

      invalid_data = %{
        title: "Test Blog",
        image: %{
          url: "https://example.com/image.jpg",
          blurhash: "L6PZfSi_.AyE_3t7t7R**0o#DgR4",
          metadata: %{}
        },
        meta_map: %{source: "news", extra: "nope"}
      }

      assert_raise Zoi.ParseError, fn ->
        Sigil.parse!(Blog.schema(), invalid_data)
      end
    end
  end

  describe "field options" do
    defmodule UserWithOptions do
      use Sigil.Schema

      schema do
        field :name, :string, refine: &Zoi.min(&1, 2)

        field :age, :integer
        field :nickname, :string, allow_nil: true
        field :twitter, :string, allow_nil: true
      end
    end


    test "defines a struct with fields" do
      alias SigilTest.UserWithOptions
      assert %UserWithOptions{name: nil, age: nil} = struct(UserWithOptions)
    end

    test "parse returns an {:ok, struct} and optional fields can be omitted" do
      alias SigilTest.UserWithOptions

      valid_data = %{name: "Alice", age: 30}

      assert {:ok, %UserWithOptions{name: "Alice", age: 30, nickname: nil}} =
               Sigil.parse(UserWithOptions.schema(), valid_data)
    end

    test "parse returns an {:error, errors} when refine fails" do
      alias SigilTest.UserWithOptions

      invalid_data = %{name: "A", age: 30}

      assert {:error, _errors} = Sigil.parse(UserWithOptions.schema(), invalid_data)
    end

    test "refine can change types and typespec reflects it" do
      debug_info? = Code.get_compiler_option(:debug_info)
      Code.put_compiler_option(:debug_info, true)
      on_exit(fn -> Code.put_compiler_option(:debug_info, debug_info?) end)

      module =
        Module.concat(SigilTest, :"RefinedType#{:erlang.unique_integer([:positive])}")

      [{^module, bin}] =
        Code.compile_string("""
      defmodule #{inspect(module)} do
        use Sigil.Schema

        schema do
          field :status, :string, refine: {:nullable, []}
        end
      end
      """)

      assert {:ok, struct} = Sigil.parse(module.schema(), %{status: nil})
      assert Map.get(struct, :status) == nil

      {:ok, {^module, [abstract_code: {:raw_abstract_v1, forms}]}} =
        :beam_lib.chunks(bin, [:abstract_code])

      type_form =
        Enum.find_value(forms, fn
          {:attribute, _, :type, {:t, type_ast, []}} -> type_ast
          _ -> nil
        end)

      status_type =
        type_form
        |> elem(3)
        |> Enum.find_value(fn
          {:type, _, :map_field_exact, [{:atom, _, :status}, status_type]} -> status_type
          _ -> nil
        end)

      assert {:type, _, :union, members} = status_type
      assert Enum.any?(members, fn {:atom, _, nil} -> true; _ -> false end)
    end
  end
end
