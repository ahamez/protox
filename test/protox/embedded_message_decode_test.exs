defmodule Protox.EmbeddedMessageDecodeTest do
  use ExUnit.Case, async: true

  use Protox,
    namespace: __MODULE__,
    schema: """
    syntax = "proto3";

    message Item {
      int32 count = 1;
      repeated int32 samples = 2;
    }

    message Details {
      Item item = 1;
      map<string, Item> items = 2;
      oneof choice {
        Item selected = 3;
        bool cleared = 4;
      }
    }

    message Record {
      Details details = 1;
      optional Item optional_item = 2;
      oneof choice {
        Item selected = 3;
        bool cleared = 4;
      }
      repeated Item entries = 5;
    }
    """

  import Bitwise

  alias __MODULE__.{Details, Item, Record}

  test "merges nested messages in wire order, including explicit defaults and unknown fields" do
    first = delimited(1, <<8, 7, 16, 1, 80, 10>>)
    second = delimited(1, <<8, 0, 18, 2, 2, 3, 80, 20>>)
    third = delimited(1, <<16, 4>>)

    record = Record.decode!(delimited(1, first) <> delimited(1, second) <> delimited(1, third))

    assert record.details.item == %Item{count: 0, samples: [1, 2, 3, 4], __uf__: [{10, 0, <<10>>}, {10, 0, <<20>>}]}
  end

  test "keeps the previous scalar value when a later occurrence omits it" do
    first = delimited(2, <<8, 7, 16, 1>>)
    second = delimited(2, <<16, 2>>)

    assert %Record{optional_item: %Item{count: 7, samples: [1, 2]}} = Record.decode!(first <> second)
    assert %Record{optional_item: %Item{}} = Record.decode!(delimited(2, <<>>))
  end

  test "merges the active oneof member and starts over after a switch" do
    first = delimited(3, <<8, 7, 16, 1>>)
    second = delimited(3, <<16, 2>>)

    assert %Record{choice: {:selected, %Item{count: 7, samples: [1, 2]}}} = Record.decode!(first <> second)

    assert %Record{choice: {:selected, %Item{count: 0, samples: [2]}}} =
             Record.decode!(first <> <<32, 1>> <> second)

    assert %Record{details: %Details{choice: {:selected, %Item{count: 0, samples: [2]}}}} =
             Record.decode!(delimited(1, first) <> delimited(1, <<32, 1>> <> second))
  end

  test "replaces duplicate map entries and keeps repeated messages independent" do
    first_entry = delimited(1, "key") <> delimited(2, <<16, 1>>)
    second_entry = delimited(1, "key") <> delimited(2, <<16, 2>>)
    first = delimited(1, delimited(2, first_entry))
    second = delimited(1, delimited(2, second_entry))
    entries = delimited(5, <<16, 3>>) <> delimited(5, <<16, 4>>)

    assert %Record{
             details: %Details{items: %{"key" => %Item{samples: [2]}}},
             entries: [%Item{samples: [3]}, %Item{samples: [4]}]
           } = Record.decode!(first <> entries <> second)
  end

  test "rejects a truncated embedded field at its own boundary" do
    for tag <- [1, 2, 3] do
      first = delimited(tag, <<8>>)
      # A complete fixed32 field. Flattening the fragments would turn its key
      # into the missing varint and treat its data as two samples.
      second = delimited(tag, <<13, 16, 1, 16, 2>>)

      assert {:error, %Protox.DecodingError{}} = Record.decode(first <> second)
    end
  end

  test "decoding embedded fragments uses linear reductions" do
    item = %Item{samples: [1, 2, 3, 4], __uf__: [{10, 0, <<1>>}]}

    for message <- [%Record{details: %Details{item: item}}, %Record{choice: {:selected, item}}] do
      {iodata, _size} = Record.encode!(message)
      fragment = IO.iodata_to_binary(iodata)

      small = decode_reductions(fragment, 512)
      large = decode_reductions(fragment, 2_048)
      larger = decode_reductions(fragment, 8_192)

      # Each step quadruples the input. Leave room for GC and OTP differences
      # while distinguishing linear work from copying a growing list.
      assert large < 6 * small
      assert larger < 6 * large
    end
  end

  defp decode_reductions(fragment, count) do
    bytes = :binary.copy(fragment, count)

    task =
      Task.async(fn ->
        {:reductions, before_decode} = Process.info(self(), :reductions)
        record = Record.decode!(bytes)
        {:reductions, after_decode} = Process.info(self(), :reductions)

        item = if record.details, do: record.details.item, else: elem(record.choice, 1)
        assert length(item.samples) == 4 * count
        assert length(Item.unknown_fields(item)) == count

        after_decode - before_decode
      end)

    Task.await(task)
  end

  defp delimited(tag, bytes), do: <<tag <<< 3 ||| 2, byte_size(bytes), bytes::binary>>
end
