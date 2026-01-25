defmodule SigilTest do
  use ExUnit.Case
  doctest Sigil

  describe "schema definition" do
    defmodule Basic do
      use Sigil.Schema

      schema do
        field :name, Zoi.string()
        field :age, Zoi.integer()
      end
    end

    test "defines a struct with fields" do
      alias SigilTest.Basic
      assert %Basic{name: nil, age: nil} = struct(Basic)
    end

    test "parse returns an {:ok, struct} with the correct values" do
      alias SigilTest.Basic

      valid_data = %{name: "Alice", age: 30}

      assert {:ok, %Basic{name: "Alice", age: 30}} = Sigil.parse(Basic.schema(), valid_data)
    end

    test "parse returns an {:error, errors} for invalid data" do
      alias SigilTest.Basic

      invalid_data = %{name: "Bob", age: "thirty"}

      assert {:error, _errors} = Sigil.parse(Basic.schema(), invalid_data)
    end

    test "parse! raises for invalid data" do
      alias SigilTest.Basic

      invalid_data = %{name: "Bob", age: "thirty"}

      assert_raise Zoi.ParseError, fn ->
        Sigil.parse!(Basic.schema(), invalid_data)
      end
    end

    test "parse! raises for missing required fields" do
      alias SigilTest.Basic

      invalid_data = %{age: 25}

      assert_raise Zoi.ParseError, fn ->
        Sigil.parse!(Basic.schema(), invalid_data)
      end
    end

    test "parse! raises for extra fields" do
      alias SigilTest.Basic

      data_with_extra_fields = %{name: "Charlie", age: 28, extra: "field"}

      assert_raise Zoi.ParseError, fn ->
        Sigil.parse!(Basic.schema(), data_with_extra_fields)
      end
    end
  end
end
