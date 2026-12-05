defmodule QOrchestrator.Transport.CapnpFrame do
  @moduledoc """
  Bounded validation for the standard Cap'n Proto stream segment table.

  This runs before handing a message to a generated schema reader. It checks
  framing and aggregate segment sizes; schema-level pointer traversal limits
  remain the responsibility of the Rust sidecar's Cap'n Proto reader.
  """

  @default_max_bytes 64 * 1024 * 1024
  @default_max_segments 256

  @type validation ::
          {:ok, %{segment_count: pos_integer(), segment_words: [non_neg_integer()]}}
          | {:error, atom()}

  @spec validate(binary(), keyword()) :: validation()
  def validate(message, opts \\ []) when is_binary(message) do
    max_bytes = Keyword.get(opts, :max_bytes, @default_max_bytes)
    max_segments = Keyword.get(opts, :max_segments, @default_max_segments)

    cond do
      byte_size(message) > max_bytes ->
        {:error, :message_too_large}

      byte_size(message) < 4 ->
        {:error, :truncated_segment_count}

      true ->
        validate_segment_table(message, max_segments, max_bytes)
    end
  end

  defp validate_segment_table(
         <<count_minus_one::unsigned-little-32, rest::binary>>,
         max_segments,
         max_bytes
       ) do
    segment_count = count_minus_one + 1
    padding_words = rem(count_minus_one, 2)
    table_bytes = (segment_count + padding_words) * 4

    cond do
      segment_count > max_segments ->
        {:error, :too_many_segments}

      byte_size(rest) < table_bytes ->
        {:error, :truncated_segment_table}

      true ->
        size_table_bytes = segment_count * 4

        <<size_table::binary-size(size_table_bytes), _padding::binary-size(padding_words * 4),
          segment_data::binary>> = rest

        segment_words =
          for <<words::unsigned-little-32 <- size_table :: binary>>, do: words

        expected_data_bytes = Enum.sum(segment_words) * 8

        cond do
          expected_data_bytes > max_bytes ->
            {:error, :segment_data_too_large}

          byte_size(segment_data) < expected_data_bytes ->
            {:error, :truncated_segment_data}

          byte_size(segment_data) > expected_data_bytes ->
            {:error, :trailing_message_data}

          true ->
            {:ok, %{segment_count: segment_count, segment_words: segment_words}}
        end
    end
  end
end
