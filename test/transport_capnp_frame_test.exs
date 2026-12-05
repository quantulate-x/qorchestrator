defmodule QOrchestrator.Transport.CapnpFrameTest do
  use ExUnit.Case, async: true

  alias QOrchestrator.Transport.CapnpFrame

  test "accepts one-segment messages" do
    message = <<0::unsigned-little-32, 1::unsigned-little-32, 0::64>>

    assert {:ok, %{segment_count: 1, segment_words: [1]}} =
             CapnpFrame.validate(message)
  end

  test "accepts even segment counts with the required table padding" do
    message = <<1::unsigned-little-32, 1::unsigned-little-32, 1::unsigned-little-32,
      0::unsigned-little-32, 0::64, 0::64>>

    assert {:ok, %{segment_count: 2, segment_words: [1, 1]}} =
             CapnpFrame.validate(message)
  end

  test "rejects incomplete headers and segment tables" do
    assert {:error, :truncated_segment_count} = CapnpFrame.validate(<<0, 0, 0>>)
    assert {:error, :truncated_segment_table} = CapnpFrame.validate(<<0::unsigned-little-32>>)
  end

  test "rejects segment counts above the configured bound" do
    message = <<4::unsigned-little-32>>

    assert {:error, :too_many_segments} =
             CapnpFrame.validate(message, max_segments: 4)
  end

  test "rejects truncated segment bodies and trailing bytes" do
    truncated = <<0::unsigned-little-32, 1::unsigned-little-32, 0::64>>
    trailing = <<0::unsigned-little-32, 0::unsigned-little-32, 0>>

    assert {:error, :truncated_segment_data} = CapnpFrame.validate(truncated)
    assert {:error, :trailing_message_data} = CapnpFrame.validate(trailing)
  end

  test "rejects messages above the configured byte limit" do
    message = <<0::unsigned-little-32, 0::unsigned-little-32>>

    assert {:error, :message_too_large} =
             CapnpFrame.validate(message, max_bytes: 7)
  end

  test "rejects segment sizes whose aggregate exceeds the configured limit" do
    message = <<0::unsigned-little-32, 1::unsigned-little-32, 0::64>>

    assert {:error, :segment_data_too_large} =
             CapnpFrame.validate(message, max_bytes: 8)
  end
end