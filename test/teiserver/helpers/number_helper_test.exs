defmodule Teiserver.General.NumberHelperTest do
  alias Decimal
  alias Teiserver.Helper.NumberHelper

  use Teiserver.DataCase, async: true

  test "int_parse" do
    params = [
      {"", 0},
      {nil, 0},
      {1, 1},
      {1.4, 1},
      {[1, 2, 3], [1, 2, 3]},
      {"10", 10},
      {"102 ", 102}
    ]

    for {input, expected} <- params do
      result = NumberHelper.int_parse(input)
      assert result == expected
    end

    assert_raise ArgumentError, fn ->
      NumberHelper.int_parse("10.2")
    end
  end

  describe "strict_int_parse" do
    test "needs a string" do
      assert {:error, :invalid_integer} == NumberHelper.strict_int_parse(1)
      assert {:error, :invalid_integer} == NumberHelper.strict_int_parse(true)
      assert {:error, :invalid_integer} == NumberHelper.strict_int_parse(:atom)
    end

    test "string must only contain an integer" do
      assert {:error, :invalid_integer} == NumberHelper.strict_int_parse(" 1")
      assert {:error, :invalid_integer} == NumberHelper.strict_int_parse("1 ")
      assert {:error, :invalid_integer} == NumberHelper.strict_int_parse("1lol")
    end

    test "works for valid int" do
      assert {:ok, 123} == NumberHelper.strict_int_parse("123")
    end

    test "works for negative ints" do
      assert {:ok, -456} == NumberHelper.strict_int_parse("-456")
    end
  end

  test "float_parse" do
    params = [
      {"", 0},
      {nil, 0},
      {1, 1.0},
      {1.4, 1.4},
      {[1.1, 2.2, 3], [1.1, 2.2, 3.0]},
      {"10", 10.0},
      {"11.2 ", 11.2}
    ]

    for {input, expected} <- params do
      result = NumberHelper.float_parse(input)
      assert result == expected
    end
  end

  # test "dec_parse" do
  #   params = [
  #     {"", Decimal.new(0)},
  #     {"ABC", Decimal.new(0)},
  #     {nil, Decimal.new(0)},
  #     {"10", Decimal.new(10)},
  #     {"11", Decimal.new(11)},
  #     {"10.23", Decimal.new(10.23)},
  #     {"10.11 ", Decimal.new(10.11)},
  #     {"10.00 ", Decimal.new(10)}
  #   ]

  #   for {input, expected} <- params do
  #     result = NumberHelper.dec_parse(input)
  #     assert result == expected
  #   end
  # end

  test "c_round" do
    params = [
      {123, 123},
      {987.4, 987},
      {456.7, 457},
      {nil, 0},
      {-100.9, -101},
      {Decimal.new("10.23"), 10},
      {Decimal.new("10.11"), 10},
      {Decimal.new(10), 10}
    ]

    for {input, expected} <- params do
      result = NumberHelper.c_round(input)
      assert result == expected
    end
  end
end
