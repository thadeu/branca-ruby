#  Branca Tokens for Ruby

Authenticated and encrypted API tokens using modern crypto.

[![Gem Version](https://badge.fury.io/rb/branca-ruby.svg)](https://badge.fury.io/rb/branca-ruby)
[![ci](https://github.com/thadeu/branca-ruby/actions/workflows/ruby.yml/badge.svg?branch=main)](https://github.com/thadeu/branca-ruby/actions/workflows/ruby.yml)
[![Software License](https://img.shields.io/badge/license-MIT-brightgreen.svg?style=flat-square)](LICENSE)

## What?

[Branca](https://github.com/thadeu/branca-ruby) is a secure easy to use token format which makes it hard to shoot yourself in the foot. It uses IETF XChaCha20-Poly1305 AEAD symmetric encryption to create encrypted and tamperproof tokens. Payload itself is an arbitrary sequence of bytes. You can use for example a JSON object, plain text string or even binary data serialized by [MessagePack](http://msgpack.org/) or [Protocol Buffers](https://developers.google.com/protocol-buffers/).

It is possible to use [Branca as an alternative to JWT](https://appelsiini.net/2017/branca-alternative-to-jwt/).

## Install

Add this line to your application's Gemfile, Note that you also must have [libsodium](https://download.libsodium.org/doc/) installed.

```ruby
gem 'branca-ruby'
```

## Configure

You must be configure `secret_key` and `ttl` using this.

```ruby
require 'branca'

Branca.configure do |config|
  config.secret_key = 'supersecretkeyyoushouldnotcommit'.b
  config.ttl = 86_400 # in seconds
end
```

## Usage

The payload of the token can be anything, like a simple string.

### Encode

```ruby
Branca.encode('with string')

# 1y48BiLKOcB4N8xjazwFpas3DwOovXzu6vtbiUr4bDAGLaVyFjIN5Xwz5p3qvNYsi5kWjk7ilgnS
```

or JSON stringified

```ruby
Branca.encode(JSON.generate({ permissions: [] }))

# ATkzLjriA1ijbBcuZOJ1zMR0z5oVXDGDVjUWwrqJWszynAM4GLGiTwZnC6nUvtVIuavAVCMbwcsYqlYKejOI4
```

You can also pass `secret_key` in runtime

```ruby
specific_secret_key = SecureRandom.bytes(32)
payload = "sensitive data"
token = Branca.encode(payload, secret_key: specific_secret_key)
```

Will generate a token using `secret_key` in runtime instead global `secret_key`.

So, you can also pass `timestamp` to encode.

```ruby
Branca.encode('with string', Time.now.utc)

# 1y48BiV0jaalTYiARPdbm52IKgGEhfwq8DlP9ulKBx8LMLFrjNKe88vIGIUxsWzybIwBhmVvIam5
```

### Decode

If you branca token isnt expired. You will receive something like this

```ruby
decode = Branca.decode('1y48BiV0jaalTYiARPdbm52IKgGEhfwq8DlP9ulKBx8LMLFrjNKe88vIGIUxsWzybIwBhmVvIam5')

# <Branca::Decoder:0x00007fde4e3e6398 @message="with string", @timestamp=2020-10-27 03:44:03 UTC>

decode.message
# "with string"
```

You can also pass `secret_key` or `ttl` in runtime. For example:

```ruby
specific_secret_key = SecureRandom.bytes(32)
tmp_token = "1y48BiV0jaalTYiARPdbm52IKgGEhfwq8DlP9ulKBx8LMLFrjNKe88vIGIUxsWzybIwBhmVvIam5"
token = Branca.decode(tmp_token, secret_key: specific_secret_key, ttl: 30)
```

Will decode token OR throw exception `DecodeError`

## Exceptions

Token is expired, you will receive exception `Branca::ExpiredTokenError`

Invalid Version, you will receive exception `Branca::VersionError`

When handle error, you will receive exception `Branca::DecodeError`

All of them are a `Branca::Error`, so this is enough for a token that comes from outside:

```ruby
begin
  Branca.decode(params[:token])
rescue Branca::Error
  # The token is not good
end
```

## Benchmarks

The time of one call, so lower is better. Version 1.1.0 changed only the Base62 part, the encryption is the same.

| | Payload | 1.0.5 | 1.1.0 | 1.0.5 with YJIT | 1.1.0 with YJIT |
|---|---:|---:|---:|---:|---:|
| `encode` | 32 bytes | 21.8 us | 10.7 us | 16.8 us | 5.5 us |
| `encode` | 256 bytes | 125.5 us | 40.7 us | 109.4 us | 23.9 us |
| `encode` | 1024 bytes | 1016.1 us | 125.2 us | 950.0 us | 68.2 us |
| `encode` | 4096 bytes | 13602.5 us | 533.4 us | 13478.8 us | 309.1 us |
| `decode` | 32 bytes | 24.6 us | 10.4 us | 19.3 us | 6.6 us |
| `decode` | 256 bytes | 110.2 us | 34.1 us | 90.3 us | 22.1 us |
| `decode` | 1024 bytes | 622.5 us | 141.7 us | 557.7 us | 96.7 us |
| `decode` | 4096 bytes | 6941.4 us | 935.3 us | 6685.1 us | 764.8 us |

- With a payload of 32 bytes the difference is small: 11 to 14 us for each call. It grows with the payload.
- Base62 is still the largest part of the time in 1.1.0. Without YJIT, it takes 6.6 us of the 10.4 us of `decode` with 32 bytes, and 504.0 us of the 533.4 us of `encode` with 4096 bytes.
- The time of `decode` still grows faster than the payload: in 1.1.0 without YJIT, from 141.7 us for 1024 bytes to 935.3 us for 4096 bytes.

Measured on 2026-12-30 with Ruby 4.1.0, in Docker on an Apple M5 Pro (arm64), with 2 CPUs. Each number is the median of 15 rounds after a warm-up. The numbers move between runs: in seven runs, `decode` of 1024 bytes with 1.0.5 and without YJIT took from 611.3 us to 788.2 us. Other machines will give other numbers.

To run it again, which takes about one minute:

```bash
docker run --rm --cpus=2 -v "$PWD":/app:ro -w /app ruby:4.1 sh -c '
  apt-get update && apt-get install -y libsodium-dev &&
  gem install branca-ruby -v 1.0.5 &&
  ruby bench/run.rb'
```

## Contributing

We have a long list of valued contributors. Check them all at: https://github.com/thadeu/branca-ruby.
