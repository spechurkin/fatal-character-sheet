# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class DiceEngineTest < Minitest::Test
  def test_seed_reproducibility_and_history_tracking
    a = Fatal::Core::DiceEngine.new(seed: 1234)
    b = Fatal::Core::DiceEngine.new(seed: 1234)

    rolls_a = Array.new(10) { a.roll('3d10+5') }
    rolls_b = Array.new(10) { b.roll('3d10+5') }

    assert_equal rolls_a.map(&:total), rolls_b.map(&:total)
    assert_equal rolls_a.map(&:rolls), rolls_b.map(&:rolls)
    assert_equal 10, a.history.size
    assert_equal 5, rolls_a.first.modifier
  end

  def test_compound_math_expressions_keep_highest_lowest_and_reroll
    engine = Fatal::Core::DiceEngine.new(seed: 77)
    res = engine.roll('(2d6+4)*2 - 3/2')
    assert_equal (res.rolls.sum(&:value) + 4) * 2 - 1, res.total

    kh = engine.roll('4d6kh3')
    assert_equal 4, kh.rolls.size
    assert_equal kh.rolls.map(&:value).sort.last(3).sum, kh.total

    kl = engine.roll('4d6kl2')
    assert_equal kl.rolls.map(&:value).sort.first(2).sum, kl.total

    reroll = engine.roll('20d6r<=2')
    assert reroll.rolls.all? { |die| die.value >= 3 }

    pct = engine.roll('1d%')
    assert (1..100).cover?(pct.total)
  end

  def test_nested_tables_gaps_and_overlaps
    subtable = [
      Fatal::Core::DiceEngine::RandomTableEntry.new(range: 1..50, value: :low_sub),
      Fatal::Core::DiceEngine::RandomTableEntry.new(range: 51..100, value: :high_sub)
    ]
    main_table = [
      Fatal::Core::DiceEngine::RandomTableEntry.new(range: 1..40, value: :plain),
      Fatal::Core::DiceEngine::RandomTableEntry.new(range: 41..100, value: :branch, subtable: subtable)
    ]
    engine = Fatal::Core::DiceEngine.new(seed: 99)
    resolved = engine.roll_table(main_table)
    assert_includes %i[plain low_sub high_sub], resolved.value
    assert_equal :resolved, resolved.status

    gapped = [Fatal::Core::DiceEngine::RandomTableEntry.new(range: 1..10, value: :ok)]
    gap_res = Fatal::Core::DiceEngine.new(seed: 1).roll_table(gapped, die: '1d20', modifier: 20)
    assert_equal :unresolved, gap_res.status
    assert_nil gap_res.value

    overlap = [
      Fatal::Core::DiceEngine::RandomTableEntry.new(range: 1..100, value: :first),
      Fatal::Core::DiceEngine::RandomTableEntry.new(range: 1..100, value: :second)
    ]
    ambiguous = Fatal::Core::DiceEngine.new(seed: 2).roll_table(overlap)
    assert_equal :ambiguous, ambiguous.status
    assert_equal %i[first second], ambiguous.value

    custom_sub = [Fatal::Core::DiceEngine::RandomTableEntry.new(range: 5..10, value: :custom_hit)]
    custom_main = [
      Fatal::Core::DiceEngine::RandomTableEntry.new(
        range: 1..20,
        value: :branch,
        subtable: custom_sub,
        subtable_die: '1d6',
        subtable_modifier: 4
      )
    ]
    custom_res = Fatal::Core::DiceEngine.new(seed: 3).roll_table(custom_main, die: '1d20')
    assert_equal :resolved, custom_res.status
    assert_equal :custom_hit, custom_res.value
    assert_equal 4, custom_res.modifier

    inherited_sub = [Fatal::Core::DiceEngine::RandomTableEntry.new(range: 1..20, value: :same_die)]
    inherited_main = [Fatal::Core::DiceEngine::RandomTableEntry.new(range: 1..20, value: :outer, subtable: inherited_sub)]
    inherited_res = Fatal::Core::DiceEngine.new(seed: 4).roll_table(inherited_main, die: '1d20', modifier: 0)
    assert_equal :resolved, inherited_res.status
    assert_equal :same_die, inherited_res.value
    assert_includes 1..20, inherited_res.roll

    assert_equal 'errors.invalid_dice_expression', assert_raises(Fatal::Error) {
      Fatal::Core::DiceEngine::RandomTableEntry.new(range: 1..10, subtable_modifier: '4')
    }.key
  end

  def test_static_modifier_matches_signed_expression_evaluation
    engine = Fatal::Core::DiceEngine.new(seed: 12)
    {
      '1d6 - -2' => 2,
      '1d6 + -2' => -2,
      '1d6 - +2' => -2,
      '1d6 -- -2' => -2,
      '- -2 + 1d6' => 2,
      '1d6 * -2 + 3' => 3
    }.each do |expr, expected_mod|
      res = engine.roll(expr)
      assert_equal expected_mod, res.modifier, expr
      die_val = res.rolls.first.value
      expected_total = expr == '1d6 * -2 + 3' ? (die_val * -2 + 3) : (die_val + expected_mod)
      assert_equal expected_total, res.total, expr
    end
  end

  def test_check_thresholds_and_statistical_bounds
    engine = Fatal::Core::DiceEngine.new(seed: 42)
    pass_check = engine.check(expression: '3d10', modifier: -100, target: 0, comparison: :<=)
    assert pass_check.success?

    fail_check = engine.check(expression: '3d10', modifier: 100, target: 50, comparison: :<=)
    refute fail_check.success?

    samples = Array.new(400) { engine.roll('3d10').total }
    assert samples.all? { |v| (3..30).cover?(v) }
    mean = samples.sum / 400.0
    assert_in_delta 16.5, mean, 1.5
  end

  def test_invalid_expressions_raise_fatal_error
    engine = Fatal::Core::DiceEngine.new(seed: 1)
    ['', '   ', '0d6', '1001d6', '1d100001', '2d0', '1d6/0', '1d6/(2-2)', '4d6kh0', '4d6kh5', '1d6r<=0', '1d6r<=6', '(1d6', '1d6)', '1d6+', '-', 'abc'].each do |bad|
      err = assert_raises(Fatal::Error) { engine.roll(bad) }
      assert_equal 'errors.invalid_dice_expression', err.key, bad.inspect
    end

    assert_equal 'errors.invalid_dice_expression', assert_raises(Fatal::Error) { Fatal::Core::DiceEngine.new(seed: 'bad') }.key
    assert_equal 'errors.invalid_dice_expression', assert_raises(Fatal::Error) { engine.roll_table('bad') }.key
    assert_equal 'errors.invalid_dice_expression', assert_raises(Fatal::Error) { engine.roll_table([], modifier: 1.5) }.key
  end

  def test_dice_bounds_subtable_cycles_and_reroll_limit
    engine = Fatal::Core::DiceEngine.new(seed: 5)
    assert_equal 1, engine.roll('1d1').total
    big = engine.roll('1000d100000')
    assert_equal 1000, big.rolls.size
    assert_includes 1000..100_000_000, big.total

    parenthesized = engine.roll('(1d6+2)')
    assert_equal 0, parenthesized.modifier
    assert_equal parenthesized.rolls.first.value + 2, parenthesized.total

    lead_neg = engine.roll('---1d6 + 2')
    assert_equal 2, lead_neg.modifier
    assert_equal(-lead_neg.rolls.first.value + 2, lead_neg.total)

    cycle_sub = []
    cycle_sub << Fatal::Core::DiceEngine::RandomTableEntry.new(range: 1..100, value: :loop, subtable: cycle_sub)
    assert_equal 'errors.invalid_dice_expression', assert_raises(Fatal::Error) {
      engine.roll_table(cycle_sub, max_depth: 5)
    }.key
    assert_equal 'errors.invalid_dice_expression', assert_raises(Fatal::Error) {
      engine.roll_table(cycle_sub, max_depth: 0)
    }.key

    sub_gap = [Fatal::Core::DiceEngine::RandomTableEntry.new(range: 1..5, value: :low)]
    main_gap = [Fatal::Core::DiceEngine::RandomTableEntry.new(range: 1..10, value: :branch, subtable: sub_gap, subtable_die: '1d6', subtable_modifier: 10)]
    gap_res = engine.roll_table(main_gap, die: '1d10')
    assert_equal :unresolved, gap_res.status
    assert_equal 2, gap_res.trail.size

    stuck_rng = Object.new
    stuck_rng.define_singleton_method(:rand) { |_range| 1 }
    stuck = Fatal::Core::DiceEngine.new(seed: 1, random: stuck_rng)
    assert_equal 'errors.invalid_dice_expression', assert_raises(Fatal::Error) { stuck.roll('1d6r<=5') }.key
  end
end
