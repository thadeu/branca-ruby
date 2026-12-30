# frozen_string_literal: true

require 'rbnacl'

require 'branca/version'
require 'branca/exceptions'
require 'branca/decoder'
require 'branca/base62'

module Branca
  class << self
    VERSION = 0xBA

    # The version, the time and the nonce
    HEADER_SIZE = 1 + 4 + 24

    # What the cipher adds to each message
    TAG_SIZE = 16

    private_constant :HEADER_SIZE, :TAG_SIZE

    attr_accessor :secret_key, :ttl

    def encode(message, timestamp = Time.now.utc, secret_key: self.secret_key)
      cipher = create_cipher(secret_key)
      nonce = RbNaCl::Random.random_bytes(cipher.nonce_bytes)

      header = [VERSION, timestamp.to_i].pack('C N') + nonce
      ciphertext = cipher.encrypt(nonce, message, header)
      raw_token = header + ciphertext

      Branca::Base62.encode(raw_token)
    end

    def decode(token, ttl: self.ttl, secret_key: self.secret_key)
      header, bytes = token_explode(token)
      version, timestamp, nonce = header_explode(header)

      raise VersionError unless version == VERSION
      raise DecodeError if bytes.size < TAG_SIZE
      raise ExpiredTokenError if (timestamp + ttl) < Time.now.utc.to_i

      cipher = create_cipher(secret_key)
      message = cipher.decrypt(nonce, bytes.pack('C*'), header.pack('C*'))
    rescue RbNaCl::CryptoError
      raise DecodeError
    else
      Decoder.new(message, Time.at(timestamp).utc)
    end

    def ttl
      @ttl ||= ttl_default
    end

    def secret_key
      @secret_key&.b || RbNaCl::Random.random_bytes(32)
    end

    def configure
      yield self if block_given?
    end

    private

    def create_cipher(key)
      RbNaCl::AEAD::XChaCha20Poly1305IETF.new(key)
    end

    def token_explode(token)
      raise DecodeError unless token.is_a?(String)

      bytes = token_bytes(token)
      raise DecodeError if bytes.size < HEADER_SIZE

      header = bytes.shift(HEADER_SIZE)

      [header, bytes]
    end

    def token_bytes(token)
      Branca::Base62.decode(token).bytes
    rescue ArgumentError
      # A character that is not in the alphabet
      raise DecodeError
    end

    def header_explode(header)
      version = header[0]
      nonce = header[5..header.size].pack('C*')
      timestamp = header[1..4].pack('C*').unpack('N')&.first

      [version, timestamp, nonce]
    end

    def ttl_default
      @ttl_default ||= 86_400
    end
  end
end
