# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class WorldClockTest < Minitest::Test
  def test_unit_conversions_and_effect_ticks
    clock = Fatal::Time::WorldClock.new
    buff = Fatal::Effects::Effect.new(id: 'b1', name: 'Focus', source_type: :spell, target: 'Analytic', operation: :add, value: 10, duration_rounds: 25)

    step1 = clock.advance(minutes: 1, effects: [buff])
    assert_equal 20, step1.clock.elapsed_rounds
    assert_equal 1, step1.clock.elapsed_minutes
    assert_equal 5, step1.effects.first.remaining_rounds
    assert_equal 0, step1.days_crossed

    step2 = step1.clock.advance(rounds: 5, effects: step1.effects)
    assert_empty step2.effects
    assert_equal :expired, step2.effect_events.first.type
  end

  def test_crossing_days_triggers_game_time_natural_healing
    raw = Fatal::Rules::Generator.new(random: Random.new(15)).generate(name: 'Vorn', race: 'Human', gender: 'Male', age_years: 22)
    raw = Fatal::Wounds.apply(raw, part: 'upper_torso', damage: 5)
    before_life = Fatal::Wounds.state(raw).fetch('life')

    clock = Fatal::Time::WorldClock.new
    res = clock.advance(hours: 48, character: raw)
    assert_equal 2, res.days_crossed
    assert_equal 2, res.clock.elapsed_days
    assert_equal 57_600, res.clock.elapsed_rounds
    after_life = Fatal::Wounds.state(res.character).fetch('life')
    assert after_life > before_life
  end

  def test_clock_serialization_round_trip
    clock = Fatal::Time::WorldClock.new(elapsed_rounds: 14_400, months_elapsed: 2, years_elapsed: 1)
    restored = Fatal::Time::WorldClock.from_h(JSON.parse(JSON.generate(clock.to_h)))
    assert_equal clock, restored
    assert_equal 'errors.invalid_game_time', assert_raises(Fatal::Error) { Fatal::Time::WorldClock.new(elapsed_rounds: -1) }.key
  end

  def test_months_respect_calendar_rule_setting
    clock = Fatal::Time::WorldClock.new
    err = assert_raises(Fatal::Error) { clock.advance(months: 2) }
    assert_equal 'errors.unresolved_calendar_month', err.key
    assert_equal 0, clock.elapsed_rounds
    assert_equal 0, clock.months_elapsed

    fixed = Fatal::Core::RuleSettings.new(calendar_month_days: :fixed_28)
    fixed_res = clock.advance(months: 2, rule_settings: fixed)
    assert_equal 56, fixed_res.days_crossed
    assert_equal 56 * Fatal::Time::WorldClock::ROUNDS_PER_DAY, fixed_res.clock.elapsed_rounds
    assert_equal 2, fixed_res.clock.months_elapsed
    assert_equal 0, fixed_res.clock.years_elapsed

    year_res = clock.advance(days: 365)
    assert_equal 1, year_res.clock.years_elapsed
    explicit_year = clock.advance(years: 1)
    assert_equal year_res.clock.elapsed_rounds, explicit_year.clock.elapsed_rounds
    assert_equal 1, explicit_year.clock.years_elapsed

    assert_equal 0, clock.advance(months: 0).clock.elapsed_rounds
    assert_equal 0, clock.advance(days: 364).clock.years_elapsed
    assert_equal 1, clock.advance(days: 364).clock.advance(days: 1).clock.years_elapsed
    legacy = Fatal::Time::WorldClock.new(elapsed_rounds: 0, months_elapsed: 1, years_elapsed: 2)
    assert_equal 2, legacy.advance(days: 1).clock.years_elapsed
    assert_equal 3, legacy.advance(days: 365).clock.years_elapsed

    err_partial = assert_raises(Fatal::Error) { clock.advance(months: 2, days: 1) }
    assert_equal 'errors.unresolved_calendar_month', err_partial.key
    assert_equal 0, clock.elapsed_rounds
  end

  def test_invalid_arguments_and_unhealed_unresolved_character_states
    clock = Fatal::Time::WorldClock.new
    %i[rounds minutes hours days weeks months years].each do |unit|
      [-1, 1.5, '1', nil, true].each do |bad|
        err = assert_raises(Fatal::Error) { clock.advance(unit => bad) }
        assert_equal 'errors.invalid_game_time', err.key, "#{unit}=#{bad.inspect}"
      end
    end
    assert_equal 'errors.invalid_game_time', assert_raises(Fatal::Error) { Fatal::Time::WorldClock.from_h('elapsed_rounds' => 0) }.key

    raw = Fatal::Rules::Generator.new(random: Random.new(15)).generate(name: 'Vorn', race: 'Human', gender: 'Male', age_years: 22)
    max_lp = Fatal::Vitality.life(raw)
    parts = Fatal::Vitality.body_parts(raw)
    unconscious = raw
    remaining = max_lp - (max_lp / 5)
    %w[left_upper_leg right_upper_leg left_lower_leg right_lower_leg left_upper_arm right_upper_arm lower_torso].each do |part|
      break if remaining <= 0

      chunk = [parts.fetch(part) - 1, remaining].min
      next unless chunk.positive?

      unconscious = Fatal::Wounds.apply(unconscious, part: part, damage: chunk)
      remaining -= chunk
    end
    assert_equal 'unconscious', Fatal::Wounds.state(unconscious).fetch('status')
    blocked = clock.advance(days: 2, character: unconscious, stabilized: false)
    assert_equal 'unresolved', blocked.character.dig('game_time', 'entries', 0, 'status')
    assert_equal Fatal::Wounds.state(unconscious).fetch('life'), Fatal::Wounds.state(blocked.character).fetch('life')
    assert_equal 'errors.unresolved_health_time', assert_raises(Fatal::Error) {
      blocked.clock.advance(days: 1, character: blocked.character)
    }.key

    legacy = raw.merge('version' => 2)
    legacy.delete('body')
    unknown_lp = clock.advance(days: 1, character: legacy)
    assert_equal 'unresolved', unknown_lp.character.dig('game_time', 'entries', 0, 'status')
  end
end
