# frozen_string_literal: true

# Compares this checkout with branca-ruby 1.0.5 from RubyGems, without YJIT and with YJIT.
# Each version runs in its own process. The README has the command to run it in Docker.

require 'json'
require 'open3'
require 'rbconfig'

module Bench
  OLD_VERSION = '1.0.5'
  LIB = File.expand_path('../lib', __dir__)
  SIZES = [32, 256, 1024, 4096].freeze
  WARM_UP = 0.3
  ROUND = 0.05
  ROUNDS = 15
  TOKENS = 20

  # What a child process does: it loads one version, and answers in JSON.
  module Child
    class << self
      def run(source, task)
        load_branca(source)

        input = JSON.parse($stdin.read)

        puts JSON.generate(public_send(task, input))
      end

      def tokens(_input)
        SIZES.map { |size| Array.new(TOKENS) { Branca.encode(payload(size)) } }
      end

      def check(input)
        SIZES.zip(input).each do |size, tokens|
          next if tokens.all? { |token| Branca.decode(token).message == payload(size) }

          abort "#{Branca::VERSION} decodes a token of #{size} bytes to a different message"
        end

        { version: Branca::VERSION, yjit: yjit? }
      end

      def measure(_input)
        SIZES.map { |size| medians(jobs(payload(size))) }
      end

      private

      def load_branca(source)
        source == 'old' ? gem('branca-ruby', OLD_VERSION) : $LOAD_PATH.unshift(LIB)

        require 'branca'

        Branca.configure { |config| config.secret_key = 'supersecretkeyyoushouldnotcommit'.b }
      end

      def yjit?
        defined?(RubyVM::YJIT) && RubyVM::YJIT.enabled? ? true : false
      end

      def payload(size)
        ('{"user_id":12345,"scope":"read write"}' * (size / 38 + 1))[0, size]
      end

      def jobs(text)
        token = Branca.encode(text)
        raw = Branca::Base62.decode(token)

        {
          encode: -> { Branca.encode(text) },
          base62_encode: -> { Branca::Base62.encode(raw) },
          decode: -> { Branca.decode(token).message },
          base62_decode: -> { Branca::Base62.decode(token) }
        }
      end

      # The median time of one call of each job, in microseconds. The jobs take turns, so a slow
      # moment of the machine does not fall on one job only.
      def medians(jobs)
        calls = jobs.transform_values { |job| warm_up(&job) }

        rounds = Array.new(ROUNDS) do
          jobs.map { |name, job| microseconds(calls[name], &job) }
        end

        jobs.keys.zip(rounds.transpose.map { |times| median(times) }).to_h
      end

      def median(times)
        times.sort[times.size / 2]
      end

      # Also finds how many calls fill one round.
      def warm_up(&block)
        calls = 1
        spent = 0
        last = 0

        while spent < WARM_UP
          calls *= 2 if last < ROUND / 2
          last = seconds(calls, &block)
          spent += last
        end

        [(calls * ROUND / last).round, 1].max
      end

      def microseconds(calls, &block)
        seconds(calls, &block) / calls * 1_000_000
      end

      def seconds(calls)
        start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        calls.times { yield }

        Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
      end
    end
  end

  class << self
    def run
      puts RUBY_DESCRIPTION

      [false, true].each do |yjit|
        old, new = check(yjit)
        puts "\n#{yjit ? 'With' : 'Without'} YJIT, median time of one call in microseconds\n\n"

        print_table(old, new, child('old', 'measure', yjit), child('new', 'measure', yjit))
      end
    end

    private

    # Each version has to decode its own tokens and the tokens of the other one.
    def check(yjit)
      tokens = %w[old new].map { |source| child(source, 'tokens', yjit) }

      %w[old new].map do |source|
        answers = tokens.map { |input| child(source, 'check', yjit, input) }
        abort "YJIT is not #{yjit ? 'on' : 'off'}" if answers.any? { |answer| answer['yjit'] != yjit }

        answers.first['version']
      end
    end

    def child(source, task, yjit, input = nil)
      command = [RbConfig.ruby, yjit ? '--yjit' : '--disable-yjit', __FILE__, source, task]
      output, status = Open3.capture2(*command, stdin_data: JSON.generate(input))

      abort "#{source} #{task} failed" unless status.success?

      JSON.parse(output)
    end

    def print_table(old_version, new_version, old, new)
      columns = [old_version, new_version, 'Ratio', "Base62 in #{old_version}", "Base62 in #{new_version}"]

      puts "| | Payload | #{columns.join(' | ')} |"
      puts '|---|---:|---:|---:|---:|---:|---:|'

      %w[encode decode].each do |name|
        SIZES.each_with_index { |size, index| puts row(name, size, old[index], new[index]) }
      end
    end

    def row(name, size, old, new)
      times = [old[name], new[name], old[name] / new[name]].map { |number| number.round(1) }
      shares = [share(old, name), share(new, name)].map { |number| "#{number}%" }

      "| `#{name}` | #{size} bytes | #{(times + shares).join(' | ')} |"
    end

    def share(times, name)
      (times["base62_#{name}"] / times[name] * 100).round
    end
  end
end

if ARGV.empty?
  Bench.run
else
  Bench::Child.run(*ARGV)
end
