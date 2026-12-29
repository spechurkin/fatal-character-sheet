# frozen_string_literal: true
# pattern: Functional Core
# Reason: Provides seeded dice expressions, nested random tables, checks, and calculation traces.

require_relative 'error'

module Fatal
  module Core
    # Reproducible dice, mathematical expression evaluator, nested tables, and calculation traces.
    class DiceEngine
      DieRoll = Data.define(:sides, :value)
      RollResult = Data.define(:expression, :rolls, :modifier, :total, :seed)
      TraceStep = Data.define(:label, :source, :operation, :value, :formula)
      CalculationTrace = Data.define(:target, :base, :steps, :total, :source_page)
      RandomTableEntry = Data.define(:range, :value, :subtable, :subtable_die, :subtable_modifier) do
        def initialize(range:, value: nil, subtable: nil, subtable_die: nil, subtable_modifier: nil)
          unless subtable_modifier.nil? || subtable_modifier.is_a?(Integer)
            raise Error.new('errors.invalid_dice_expression')
          end

          super(range: range, value: value, subtable: subtable, subtable_die: subtable_die, subtable_modifier: subtable_modifier)
        end
      end
      TableResult = Data.define(:roll, :modifier, :total_roll, :status, :value, :trail)
      CheckResult = Data.define(:expression, :roll_result, :modifier, :total, :target, :comparison, :success) do
        def success?
          success
        end
      end

      COMPARISONS = %i[<= < >= > ==].freeze
      MAX_REROLLS = 1000

      attr_reader :seed

      def initialize(seed: nil, random: nil)
        @seed = seed.nil? ? Random.new_seed : seed
        raise Error.new('errors.invalid_dice_expression') unless @seed.is_a?(Integer)

        @random = random || Random.new(@seed)
        @history = []
      end

      def history
        @history.dup.freeze
      end

      def roll(expression)
        source = expression.to_s.strip
        raise Error.new('errors.invalid_dice_expression') if source.empty?

        tokens = tokenize(source)
        rolls = []
        parser = ExpressionParser.new(tokens, @random, rolls)
        total = parser.parse
        modifier = compute_static_modifier(tokens)
        result = RollResult.new(
          expression: source,
          rolls: rolls.freeze,
          modifier: modifier,
          total: total,
          seed: @seed
        )
        @history << result
        result
      end

      def roll_table(entries, die: '1d100', modifier: 0, max_depth: 10)
        raise Error.new('errors.invalid_dice_expression') unless entries.is_a?(Array) && modifier.is_a?(Integer)

        trail = []
        current_entries = entries
        current_die = die
        current_modifier = modifier
        depth = 0
        last_roll = nil

        loop do
          raise Error.new('errors.invalid_dice_expression') if depth >= max_depth

          roll_res = roll(current_die)
          raw_total = roll_res.total + current_modifier
          last_roll = [roll_res.total, current_modifier, raw_total]
          matches = current_entries.select { |entry| entry.range.cover?(raw_total) }

          if matches.empty?
            trail << { roll: roll_res.total, total_roll: raw_total, status: :out_of_range }.freeze
            return TableResult.new(
              roll: roll_res.total,
              modifier: current_modifier,
              total_roll: raw_total,
              status: :unresolved,
              value: nil,
              trail: trail.freeze
            )
          end

          if matches.length > 1
            trail << { roll: roll_res.total, total_roll: raw_total, status: :ambiguous }.freeze
            return TableResult.new(
              roll: roll_res.total,
              modifier: current_modifier,
              total_roll: raw_total,
              status: :ambiguous,
              value: matches.map(&:value).freeze,
              trail: trail.freeze
            )
          end

          match = matches.first
          trail << { roll: roll_res.total, total_roll: raw_total, value: match.value }.freeze
          if match.subtable
            current_entries = match.subtable
            current_die = match.subtable_die || current_die
            current_modifier = match.subtable_modifier.nil? ? 0 : match.subtable_modifier
            depth += 1
          else
            return TableResult.new(
              roll: last_roll[0],
              modifier: last_roll[1],
              total_roll: last_roll[2],
              status: :resolved,
              value: match.value,
              trail: trail.freeze
            )
          end
        end
      end

      def check(expression: '3d10', modifier: 0, target:, comparison: :<=)
        unless modifier.is_a?(Integer) && target.is_a?(Integer) && COMPARISONS.include?(comparison)
          raise Error.new('errors.invalid_dice_expression')
        end

        res = roll(expression)
        total = res.total + modifier
        ok = case comparison
             when :<= then total <= target
             when :< then total < target
             when :>= then total >= target
             when :> then total > target
             when :== then total == target
             end
        CheckResult.new(
          expression: expression,
          roll_result: res,
          modifier: modifier,
          total: total,
          target: target,
          comparison: comparison,
          success: ok
        )
      end

      private

      def compute_static_modifier(tokens)
        return 0 unless tokens.none? { |t| t[:type] == :paren }

        sum = 0
        index = 0
        while index < tokens.length
          sign = 1
          while index < tokens.length && %i[plus minus].include?(tokens[index][:type])
            sign = -sign if tokens[index][:type] == :minus
            index += 1
          end
          break if index >= tokens.length

          first = tokens[index]
          index += 1
          standalone = first[:type] == :number
          while index < tokens.length && %i[mul div].include?(tokens[index][:type])
            standalone = false
            index += 1
            index += 1 while index < tokens.length && %i[plus minus].include?(tokens[index][:type])
            index += 1 if index < tokens.length
          end
          sum += sign * first[:value] if standalone
        end
        sum
      end

      def tokenize(source)
        tokens = []
        pos = 0
        len = source.length
        while pos < len
          char = source[pos]
          if char.match?(/\s/)
            pos += 1
          elsif char == '+'
            tokens << { type: :plus }
            pos += 1
          elsif char == '-'
            tokens << { type: :minus }
            pos += 1
          elsif char == '*'
            tokens << { type: :mul }
            pos += 1
          elsif char == '/'
            tokens << { type: :div }
            pos += 1
          elsif char == '('
            tokens << { type: :paren, value: '(' }
            pos += 1
          elsif char == ')'
            tokens << { type: :paren, value: ')' }
            pos += 1
          elsif (match = /\A(\d*)[dD](%|\d+)(?:([kK][hHlL])(\d+))?(?:[rR]<=(%|\d+))?/.match(source[pos..]))
            count = match[1].empty? ? 1 : match[1].to_i
            sides = match[2] == '%' ? 100 : match[2].to_i
            keep_mode = match[3]&.downcase
            keep_count = match[4]&.to_i
            reroll_max = match[5] ? (match[5] == '%' ? 100 : match[5].to_i) : nil
            validate_dice_token!(count, sides, keep_mode, keep_count, reroll_max)
            tokens << {
              type: :dice,
              count: count,
              sides: sides,
              keep_mode: keep_mode,
              keep_count: keep_count,
              reroll_max: reroll_max
            }
            pos += match[0].length
          elsif (match = /\A\d+/.match(source[pos..]))
            tokens << { type: :number, value: match[0].to_i }
            pos += match[0].length
          else
            raise Error.new('errors.invalid_dice_expression')
          end
        end
        tokens
      end

      def validate_dice_token!(count, sides, keep_mode, keep_count, reroll_max)
        raise Error.new('errors.invalid_dice_expression') if count < 1 || count > 1000 || sides < 1 || sides > 100_000
        if keep_mode && (keep_count.nil? || keep_count < 1 || keep_count > count)
          raise Error.new('errors.invalid_dice_expression')
        end
        return unless reroll_max

        raise Error.new('errors.invalid_dice_expression') if reroll_max < 1 || reroll_max >= sides
      end

      class ExpressionParser
        def initialize(tokens, random, rolls)
          @tokens = tokens
          @random = random
          @rolls = rolls
          @pos = 0
        end

        def parse
          value = parse_expr
          raise Error.new('errors.invalid_dice_expression') unless @pos == @tokens.length

          value
        end

        private

        def peek
          @tokens[@pos]
        end

        def consume
          token = @tokens[@pos]
          @pos += 1
          token
        end

        def parse_expr
          value = parse_term
          while peek && %i[plus minus].include?(peek[:type])
            op = consume[:type]
            rhs = parse_term
            value = op == :plus ? value + rhs : value - rhs
          end
          value
        end

        def parse_term
          value = parse_unary
          while peek && %i[mul div].include?(peek[:type])
            op = consume[:type]
            rhs = parse_unary
            if op == :mul
              value *= rhs
            else
              raise Error.new('errors.invalid_dice_expression') if rhs.zero?

              value = Rational(value, rhs).truncate
            end
          end
          value
        end

        def parse_unary
          if peek && peek[:type] == :minus
            consume
            return -parse_unary
          elsif peek && peek[:type] == :plus
            consume
            return parse_unary
          end

          parse_primary
        end

        def parse_primary
          token = peek
          raise Error.new('errors.invalid_dice_expression') unless token

          if token[:type] == :paren && token[:value] == '('
            consume
            value = parse_expr
            closing = consume
            raise Error.new('errors.invalid_dice_expression') unless closing && closing[:type] == :paren && closing[:value] == ')'

            return value
          elsif token[:type] == :number
            consume
            return token[:value]
          elsif token[:type] == :dice
            consume
            return evaluate_dice(token)
          end

          raise Error.new('errors.invalid_dice_expression')
        end

        def evaluate_dice(token)
          rolled = Array.new(token[:count]) { roll_single(token[:sides], token[:reroll_max]) }
          @rolls.concat(rolled)
          values = rolled.map(&:value)
          kept = case token[:keep_mode]
                 when 'kh' then values.sort.last(token[:keep_count])
                 when 'kl' then values.sort.first(token[:keep_count])
                 else values
                 end
          kept.sum
        end

        def roll_single(sides, reroll_max)
          attempts = 0
          loop do
            value = @random.rand(1..sides)
            return DieRoll.new(sides: sides, value: value) if reroll_max.nil? || value > reroll_max

            attempts += 1
            raise Error.new('errors.invalid_dice_expression') if attempts >= MAX_REROLLS
          end
        end
      end
    end
  end
end
