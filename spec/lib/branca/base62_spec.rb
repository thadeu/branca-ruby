# frozen_string_literal: true

require 'spec_helper'

# The algorithm of version 1.0.5, one digit at a time. It is slow and easy to check,
# so the specs compare the real one with it.
module Base62Reference
  ALPHABET = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz'

  def self.encode(data)
    zeros = data.bytes.take_while(&:zero?).size
    number = data.bytes.inject(0) { |sum, byte| sum * 256 + byte }
    encoded = +''

    while number.positive?
      number, digit = number.divmod(62)
      encoded << ALPHABET[digit]
    end

    '0' * zeros + encoded.reverse
  end

  def self.decode(string)
    zeros = string[/\A0*/].size
    number = string.chars.inject(0) { |sum, char| sum * 62 + ALPHABET.index(char) }
    bytes = []

    while number.positive?
      number, byte = number.divmod(256)
      bytes << byte
    end

    ([0] * zeros + bytes.reverse).pack('C*')
  end
end

RSpec.describe Branca::Base62 do
  def hex(string)
    [string].pack('H*')
  end

  # Computed with version 1.0.5.
  known_vectors = {
    'one byte' => { bytes: '01', encoded: '1' },
    'one high byte' => { bytes: 'ff', encoded: '47' },
    'text' => { bytes: '68656c6c6f20776f726c64', encoded: 'AAwf93rvy4aWQVw' },
    'leading zero bytes' => { bytes: '000068656c6c6f', encoded: '007tQLFHz' },
    'one zero byte' => { bytes: '00', encoded: '0' },
    'only zero bytes' => { bytes: '000000', encoded: '000' },
    'the smallest number of 9 digits' => { bytes: 'c694446f0100', encoded: '100000000' },
    'the largest number of 9 digits' => { bytes: '3017e892e23dff', encoded: 'zzzzzzzzz' },
    'the smallest number of 10 digits' => { bytes: '3017e892e23e00', encoded: '1000000000' },
    'the largest number of 10 digits' => { bytes: '0ba5ca5392cb03ff', encoded: 'zzzzzzzzzz' },
    'the smallest number of 11 digits' => { bytes: '0ba5ca5392cb0400', encoded: '10000000000' },
    'the largest number of 11 digits' => { bytes: '02d227003d8d2af7ff', encoded: 'zzzzzzzzzzz' },
    'the smallest number of 20 digits' => { bytes: '02302c69c73c9073d73d0eb2f80000', encoded: '10000000000000000000' },
    'the largest number of 20 digits' => { bytes: '87aac19e40aafc0e20c98f580fffff', encoded: 'zzzzzzzzzzzzzzzzzzzz' },
    'the smallest number of 21 digits' => { bytes: '87aac19e40aafc0e20c98f58100000', encoded: '100000000000000000000' },
    'the largest number of 21 digits' => {
      bytes: '20db5ae453a9690b6bf0d0b753dfffff',
      encoded: 'zzzzzzzzzzzzzzzzzzzzz'
    },
    'the size of a token' => {
      bytes: "ba#{(0..60).to_a.pack('C*').unpack1('H*')}",
      encoded: '2X2yORFZoezKLgblt40PgYLSfwBxMvxzoFgxQMkZ2mwJfyP5jGo1AYufSj9Xberc6MV9ruD5YNT6sOsRm4BI'
    }
  }.freeze

  describe 'known vectors' do
    known_vectors.each do |name, vector|
      it "encodes #{name}" do
        expect(described_class.encode(hex(vector[:bytes]))).to eq(vector[:encoded])
      end

      it "decodes #{name}" do
        expect(described_class.decode(vector[:encoded])).to eq(hex(vector[:bytes]))
      end
    end
  end

  describe 'same answers as the reference' do
    let(:random) { Random.new(62) }

    it 'encodes and decodes random bytes' do
      500.times do
        data = ("\x00" * random.rand(4)).b + random.bytes(random.rand(200))
        encoded = Base62Reference.encode(data)

        expect(described_class.encode(data)).to eq(encoded)
        expect(described_class.decode(encoded)).to eq(data)
      end
    end

    it 'decodes and encodes each length from 1 to 45 digits' do
      (1..45).each do |length|
        20.times do
          string = Array.new(length) { described_class::ALPHABET[random.rand(62)] }.join
          data = Base62Reference.decode(string)

          expect(described_class.decode(string)).to eq(data)
          expect(described_class.encode(data)).to eq(Base62Reference.encode(data))
        end
      end
    end

    it 'keeps the zeros in the middle, at each position' do
      (1..24).each do |zeros|
        (1..12).each do |digits|
          string = "7#{'0' * zeros}#{'z' * digits}"
          data = Base62Reference.decode(string)

          expect(described_class.decode(string)).to eq(data)
          expect(described_class.encode(data)).to eq(string)
        end
      end
    end

    it 'keeps the zeros at the end' do
      (1..24).each do |zeros|
        string = "7#{'0' * zeros}"
        data = Base62Reference.decode(string)

        expect(described_class.decode(string)).to eq(data)
        expect(described_class.encode(data)).to eq(string)
      end
    end
  end

  describe 'empty input' do
    it { expect(described_class.encode('')).to eq('') }

    it { expect(described_class.decode('')).to eq('') }
  end

  describe 'encodings' do
    ['', "\x00\x00", 'abc', 'a long text, with more than ten digits'].each do |data|
      it "keeps the encodings of the results for #{data.inspect}" do
        encoded = described_class.encode(data)

        expect(encoded.encoding).to eq(Encoding::UTF_8)
        expect(described_class.decode(encoded).encoding).to eq(Encoding::BINARY)
      end
    end

    it 'encodes the bytes of a string in any encoding' do
      ['olá, 日本'.dup, 'olá'.encode('UTF-16LE'), 'olá'.encode('ISO-8859-1'), "\xFF\xFE".dup].each do |data|
        expect(described_class.encode(data)).to eq(Base62Reference.encode(data.b))
      end
    end

    it 'decodes a string in any encoding compatible with ASCII' do
      %w[UTF-8 US-ASCII BINARY ISO-8859-1 Shift_JIS].each do |encoding|
        expect(described_class.decode('AAwf93rvy4aWQVw'.encode(encoding))).to eq('hello world')
      end
    end

    it 'does not change the input' do
      data = "\x00olá".dup
      token = '0AAwf93rvy4aWQVw'.dup

      described_class.encode(data)
      described_class.decode(token)

      expect(data).to eq("\x00olá")
      expect(data.encoding).to eq(Encoding::UTF_8)
      expect(token).to eq('0AAwf93rvy4aWQVw')
    end
  end

  describe 'invalid characters' do
    {
      'at the start' => { string: '-AAwf93rvy4aWQVw', char: '-' },
      'in the middle of the first ten digits' => { string: 'AAw_f93rvy4aWQVw', char: '_' },
      'as the tenth digit' => { string: 'AAwf93rvy+4aWQVw', char: '+' },
      'after the first ten digits' => { string: 'AAwf93rvy4 aWQVw', char: ' ' },
      'at the end' => { string: "AAwf93rvy4aWQVw\n", char: "\n" },
      'after leading zeros' => { string: '000-AAwf', char: '-' },
      'after only zeros' => { string: '000-', char: '-' },
      'that is multibyte' => { string: 'AAwf日93r', char: '日' },
      'that is multibyte, at the start' => { string: 'éAAwf', char: 'é' },
      'that is a broken byte' => { string: "AAwf\xFF93r", char: "\xFF" },
      'before another one' => { string: 'AA-wf_93r', char: '-' }
    }.each do |name, input|
      it "raises for a character #{name}" do
        expect { described_class.decode(input[:string]) }
          .to raise_error(ArgumentError, "invalid base62 character: #{input[:char].inspect}")
      end
    end

    # The two bytes of this character are "AA".
    it 'raises for a UTF-16 character made of two valid bytes' do
      string = 'AA'.dup.force_encoding('UTF-16BE')

      expect { described_class.decode(string) }
        .to raise_error(ArgumentError, "invalid base62 character: #{string.inspect}")
    end
  end

  describe 'round trip of a token' do
    let(:secret_key) { 'supersecretkeyyoushouldnotcommit'.b }

    [0, 1, 50, 300, 1_000].each do |size|
      it "encodes and decodes a message of #{size} bytes" do
        message = Random.new(size).bytes(size)
        token = Branca.encode(message, secret_key: secret_key)

        expect(token).to eq(Base62Reference.encode(Base62Reference.decode(token)))
        expect(Branca.decode(token, ttl: 60, secret_key: secret_key).message).to eq(message)
      end
    end

    # Made with version 1.0.5, with a fixed key, nonce and time.
    it 'decodes a token of the version before' do
      token = '1xq8IehMdUnlOw53LbCYqGo4XaatfzaFBD5diyBcDxwbsukIIK1cdLs3OHy7hIC8QPCYoVDJHoXD'
      decoded = Branca.decode(token, ttl: 10**10, secret_key: secret_key)

      expect(decoded.message).to eq('with string')
      expect(decoded.timestamp).to eq(Time.at(123_206_400).utc)
    end
  end
end
