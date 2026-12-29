# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class GameTimeTest < Minitest::Test
  def setup
    @character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    @character['age']['years'] = 25
    @character['skill_point_rolls'] = Array.new(25, 1)
    @character['occupation_percent_rolls'] = Array.new(25, 50)
    @character['occupation'] = Fatal::Occupation.generate(@character, random: Random.new(1))
  end

  def test_clock_advances_and_heals_once_then_undoes_atomically
    injured = Fatal::Wounds.apply(@character, part: 'groin', damage: 5)
    started = Fatal::GameTime.start(injured)
    advanced = Fatal::GameTime.advance(started, days: 1)
    assert_equal 1, advanced.dig('game_time', 'elapsed_days')
    assert_equal 'healed', advanced.dig('game_time', 'entries', 0, 'status')
    assert_equal 1, advanced.fetch('natural_healing').length
    assert_equal [Fatal::Wounds.state(injured)['life'] + Rational(Fatal::Vitality.life(injured), 10), Fatal::Vitality.life(injured)].min,
                 Fatal::Wounds.state(advanced)['life']
    assert_equal injured['age'], advanced['age']
    refute injured.key?('game_time')
    restored = JSON.parse(JSON.generate(advanced))
    assert Fatal::Rules.validate!(restored)
    assert_equal started, Fatal::GameTime.undo(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Elapsed days since starting the counter: 1.'
    assert_raises(Fatal::Error) { Fatal::Wounds.undo_healing(restored) }
  end

  def test_time_undo_requires_later_events_to_be_undone_first
    started = Fatal::GameTime.start(@character)
    advanced = Fatal::GameTime.advance(started, days: 3)
    assert_equal 'not_needed', advanced.dig('game_time', 'entries', 0, 'status')
    later = Fatal::Wounds.apply(advanced, part: 'groin', damage: 1)
    assert_raises(Fatal::Error) { Fatal::GameTime.undo(later) }
    undone = Fatal::GameTime.undo(Fatal::Wounds.undo_last(later))
    assert_equal started['game_time'], undone['game_time']
    assert_empty undone['wounds']
    healed = Fatal::GameTime.advance(Fatal::GameTime.start(Fatal::Wounds.apply(@character, part: 'groin', damage: 5)), days: 1)
    assert_raises(Fatal::Error) { Fatal::Wounds.undo_last(healed) }
    assert_equal 0, Fatal::GameTime.undo(healed).dig('game_time', 'elapsed_days')
  end

  def test_old_or_unknown_health_is_not_backfilled
    legacy = @character.merge('version' => 2)
    started = Fatal::GameTime.start(legacy)
    advanced = Fatal::GameTime.advance(started, days: 2)
    assert_equal 'unresolved', advanced.dig('game_time', 'entries', 0, 'status')
    refute advanced.key?('natural_healing')
    assert_includes Fatal::Sheet.render(advanced, locale: :en), 'Natural recovery or deterioration unresolved'
    assert_equal legacy['ability_rolls'], advanced['ability_rolls']
  end

  def test_unconscious_recovery_requires_confirmed_stabilization
    life = Fatal::Vitality.life(@character)
    injured = Fatal::Wounds.apply(@character, part: 'groin', damage: life - life / 5)
    assert_equal 'unconscious', Fatal::Wounds.state(injured)['status']
    started = Fatal::GameTime.start(injured)
    unresolved = Fatal::GameTime.advance(started, days: 1)
    assert_equal 'unresolved', unresolved.dig('game_time', 'entries', 0, 'status')
    assert_equal Fatal::Wounds.state(injured), Fatal::Wounds.state(unresolved)
    refute unresolved.key?('natural_healing')
    assert_equal 'errors.unresolved_health_time', assert_raises(Fatal::Error) { Fatal::GameTime.advance(unresolved, days: 1, stabilized: true) }.key
    assert_equal 'errors.unresolved_health_time', assert_raises(Fatal::Error) { Fatal::Wounds.heal(unresolved, days: 1, stabilized: true) }.key
    healed = Fatal::GameTime.advance(Fatal::GameTime.undo(unresolved), days: 1, stabilized: true)
    assert_equal 'healed', healed.dig('game_time', 'entries', 0, 'status')
    assert_equal true, healed.fetch('natural_healing').last['stabilized']
    restored = JSON.parse(JSON.generate(healed))
    assert Fatal::Rules.validate!(restored)
    assert_equal started, Fatal::GameTime.undo(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Stabilization before this recovery was confirmed'
    assert_raises(Fatal::Error) { Fatal::GameTime.advance(started, days: 1, stabilized: 'yes') }
  end

  def test_attack_damage_and_time_undo_follow_history_dependencies
    started = Fatal::GameTime.start(@character)
    advanced = Fatal::GameTime.advance(started, days: 1)
    attacked = Fatal::AttackCheck.record(advanced, zone: 'left_hand', type: 'hacking', total: 100, natural: 15)
    injured = Fatal::Wounds.apply_attack(attacked, index: 0, damage: 1)
    assert_equal 'errors.undo_linked_wound_first', assert_raises(Fatal::Error) { Fatal::AttackCheck.undo_last(injured) }.key
    assert_raises(Fatal::Error) { Fatal::GameTime.undo(injured) }
    no_wound = Fatal::Wounds.undo_last(injured)
    no_attack = Fatal::AttackCheck.undo_last(no_wound)
    assert_empty no_attack['attack_checks']
    assert_equal 0, Fatal::GameTime.undo(no_attack).dig('game_time', 'elapsed_days')
    before_time = Fatal::AttackCheck.record(started, zone: 'left_hand', type: 'hacking', total: 100, natural: 15)
    after_time = Fatal::GameTime.advance(before_time, days: 1)
    assert_equal 'errors.undo_time_first', assert_raises(Fatal::Error) { Fatal::AttackCheck.undo_last(after_time) }.key
    assert_empty Fatal::AttackCheck.undo_last(Fatal::GameTime.undo(after_time))['attack_checks']
    assert_raises(Fatal::Error) { Fatal::AttackCheck.undo_last(@character) }
  end

  def test_rejects_invalid_time_data_and_cannot_restart
    started = Fatal::GameTime.start(@character)
    assert_raises(Fatal::Error) { Fatal::GameTime.start(started) }
    assert_raises(Fatal::Error) { Fatal::GameTime.advance(started, days: 0) }
    assert_raises(Fatal::Error) { Fatal::GameTime.undo(started) }
    bad = started.merge('game_time' => { 'elapsed_days' => 10, 'entries' => [] })
    assert_equal 'errors.invalid_game_time', assert_raises(Fatal::Error) { Fatal::Rules.validate!(bad) }.key
  end
end
