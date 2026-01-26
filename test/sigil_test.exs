defmodule SigilTest do
  use ExUnit.Case
  doctest Sigil

  describe "schema definition" do
    defmodule User do
      use Sigil.Schema

      schema do
        field :name, Zoi.string()
        field :age, Zoi.integer()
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
        field :title, Zoi.string()

        field :image, Image do
          field :url, Zoi.string()
          field :blurhash, Zoi.string()

          field :metadata, Metadata do
            field :size, Zoi.integer() |> Zoi.optional()
            field :format, Zoi.string() |> Zoi.optional()
          end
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
        }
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
        }
      }

      error =
        assert_raise Zoi.ParseError, fn ->
          Sigil.parse!(Blog.schema(), invalid_data)
        end

      assert Enum.any?(error.errors, fn %{path: path} -> path == [:image, :metadata, :size] end)
    end
  end
end
