# frozen_string_literal: true

module Branca
  # Bitcoin-style Base62 encoder/decoder compatible with the JavaScript
  # `base-x` library (https://github.com/cryptocoinjs/base-x).
  #
  # Leading \x00 bytes in the input map 1:1 to leading '0' characters
  # in the encoded output, and vice-versa on decode.
  module Base62
    ALPHABET = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz'
    BASE = ALPHABET.length

    ALPHABET_MAP = ALPHABET.each_char.with_index.to_h.freeze

    # An operation on a big integer costs about the same for one digit as for ten.
    # Ten digits are the most that Ruby keeps out of a bignum on 64-bit systems.
    CHUNK_SIZE = 10
    CHUNK_BASE = BASE**CHUNK_SIZE

    # The value of each byte in base 62, or nil when it is not in the alphabet.
    BYTE_VALUES = Array.new(256) { |byte| ALPHABET.index(byte.chr) }.freeze

    private_constant :CHUNK_SIZE, :CHUNK_BASE, :BYTE_VALUES

    class << self
      def encode(data)
        data = data.b
        return '' if data.empty?

        leading_zeros = count_leading_bytes(data, 0x00)

        int_val = bytes_to_integer(data)

        encoded = integer_to_base62(int_val)

        (ALPHABET[0] * leading_zeros) + encoded
      end

      def decode(string)
        return ''.b if string.empty?

        leading_zeros = count_leading_chars(string, ALPHABET[0])

        int_val = base62_to_integer(string, leading_zeros)

        bytes = integer_to_bytes(int_val)

        ("\x00".b * leading_zeros) + bytes
      end

      private

      def count_leading_bytes(data, byte)
        count = 0
        data.each_byte { |b| b == byte ? (count += 1) : break }
        count
      end

      def count_leading_chars(string, char)
        count = 0
        string.each_char { |c| c == char ? (count += 1) : break }
        count
      end

      def bytes_to_integer(data)
        data.unpack1('H*').to_i(16)
      end

      def integer_to_base62(int_val)
        return '' if int_val.zero?

        result = ''.b

        int_val.digits(CHUNK_BASE).each do |chunk|
          CHUNK_SIZE.times do
            chunk, remainder = chunk.divmod(BASE)
            result << ALPHABET.getbyte(remainder)
          end
        end

        # The last chunk can have fewer digits, and gets zeros up to ten.
        result.reverse.sub(/\A0+/, '')
      end

      def base62_to_integer(string, skip)
        # In UTF-16 and similar encodings, two valid bytes can be one invalid character.
        raise_invalid_character(string) unless string.encoding.ascii_compatible?

        int_val = 0

        string[skip..].bytes.each_slice(CHUNK_SIZE) do |bytes|
          chunk = 0
          bytes.each { |byte| chunk = chunk * BASE + (BYTE_VALUES[byte] || raise_invalid_character(string)) }

          int_val = int_val * BASE**bytes.size + chunk
        end

        int_val
      end

      def raise_invalid_character(string)
        char = string.each_char.find { |c| !ALPHABET_MAP.key?(c) }

        raise ArgumentError, "invalid base62 character: #{char.inspect}"
      end

      def integer_to_bytes(int_val)
        return ''.b if int_val.zero?

        hex = int_val.to_s(16)
        hex = "0#{hex}" if hex.length.odd?

        [hex].pack('H*')
      end
    end
  end
end
