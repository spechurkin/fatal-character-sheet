# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class HealingTest < Minitest::Test
  def setup
    @character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    @character['age']['years'] = 25
    @character['skill_point_rolls'] = Array.new(25, 1)
    @character['occupation_percent_rolls'] = Array.new(25, 50)
    @character['occupation'] = Fatal::Occupation.generate(@character, random: Random.new(1))
  end

  def test_healing_keeps_exact_fraction_and_does_not_restore_body_parts
    potential = Fatal::Vitality.life(@character)
    injured = Fatal::Wounds.apply(@character, part: 'groin', damage: 5)
    before = Fatal::Wounds.state(injured)
    healed = Fatal::Wounds.heal(injured, days: 1)
    expected = [before['life'] + Rational(potential, 10), potential].min
    assert_equal expected, Fatal::Wounds.state(healed)['life']
    assert_equal before['parts'], Fatal::Wounds.state(healed)['parts']
    assert_equal 'young_adult', healed['natural_healing'].first['category']
    assert_equal potential, healed['natural_healing'].first['potential_life']
    refute injured.key?('natural_healing')
    restored = JSON.parse(JSON.generate(healed))
    assert Fatal::Rules.validate!(restored)
    assert_equal expected, Fatal::Wounds.state(restored)['life']
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Natural healing:'
    assert_includes Fatal::Sheet.render(restored, locale: :ru), 'Естественное восстановление:'
  end

  def test_anakim_healing_trait_doubles_new_lp_recovery_without_rewriting_old_events
    character = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    character['version'] = 31
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['anakim_traits'] = [92, 92]
    potential = Fatal::Vitality.life(character)
    injured = Fatal::Wounds.apply(character, part: 'groin', damage: 5)
    previous_life = Fatal::Wounds.state(injured)['life']
    started = Fatal::GameTime.start(injured)
    healed = Fatal::GameTime.advance(started, days: 1)
    event = healed.fetch('natural_healing').last
    assert_equal 0, event['healing_trait_index']
    assert_equal [previous_life + Rational(potential * 20, 100), potential].min, Fatal::Wounds.state(healed)['life']
    assert_equal Fatal::Wounds.state(injured)['parts'], Fatal::Wounds.state(healed)['parts']
    restored = JSON.parse(JSON.generate(healed))
    assert Fatal::Rules.validate!(restored)
    assert_equal started, Fatal::GameTime.undo(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Anakim trait 92 doubles LP recovery'
    legacy_event = event.reject { |key, _| key == 'healing_trait_index' }
    legacy = healed.merge('natural_healing' => [legacy_event])
    assert Fatal::Rules.validate!(legacy)
    assert_equal [previous_life + Rational(potential * 10, 100), potential].min, Fatal::Wounds.state(legacy)['life']
    invalid = healed.merge('natural_healing' => [event.merge('healing_trait_index' => 2)])
    assert_equal 'errors.invalid_healing', assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }.key
  end

  def test_recovery_and_wounds_replay_in_order_and_undo_in_reverse_order
    injured = Fatal::Wounds.apply(@character, part: 'groin', damage: 5)
    healed = Fatal::Wounds.heal(injured, days: 1)
    after_heal = Fatal::Wounds.state(healed)['life']
    later = Fatal::Wounds.apply(healed, part: 'groin', damage: 2)
    assert_equal after_heal - 2, Fatal::Wounds.state(later)['life']
    assert_equal 'errors.undo_healing_first', assert_raises(Fatal::Error) { Fatal::Wounds.undo_last(healed) }.key
    assert_raises(Fatal::Error) { Fatal::Wounds.undo_healing(later) }
    assert_equal injured['wounds'], Fatal::Wounds.undo_last(later)['wounds']
    assert_equal Fatal::Wounds.state(injured), Fatal::Wounds.state(Fatal::Wounds.undo_healing(healed))
  end

  def test_invalid_recovery_and_dead_characters_are_rejected
    assert_raises(Fatal::Error) { Fatal::Wounds.heal(@character, days: 1) }
    injured = Fatal::Wounds.apply(@character, part: 'groin', damage: 1)
    assert_raises(Fatal::Error) { Fatal::Wounds.heal(injured, days: 0) }
    dead = Fatal::Wounds.apply(@character, part: 'groin', damage: Fatal::Vitality.life(@character))
    assert_equal 'dead', Fatal::Wounds.state(dead)['status']
    assert_raises(Fatal::Error) { Fatal::Wounds.heal(dead, days: 1) }
    invalid = injured.merge('natural_healing' => [{ 'after_wounds' => 2, 'days' => 1, 'category' => 'young_adult', 'potential_life' => 20 }])
    assert_equal 'errors.invalid_healing', assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }.key
  end

  def test_unconscious_manual_healing_records_explicit_stabilization
    life = Fatal::Vitality.life(@character)
    injured = Fatal::Wounds.apply(@character, part: 'groin', damage: life - life / 5)
    assert_equal 'unconscious', Fatal::Wounds.state(injured)['status']
    assert_equal 'errors.stabilization_required', assert_raises(Fatal::Error) { Fatal::Wounds.heal(injured, days: 1) }.key
    healed = Fatal::Wounds.heal(injured, days: 1, stabilized: true)
    assert_equal true, healed.fetch('natural_healing').last['stabilized']
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(healed)))
    invalid = healed.merge('natural_healing' => [healed['natural_healing'].last.merge('stabilized' => false)])
    assert_equal 'errors.invalid_healing', assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }.key
    legacy = healed.merge('natural_healing' => [healed['natural_healing'].last.reject { |key, _| key == 'stabilized' }])
    assert Fatal::Rules.validate!(legacy)
    assert_equal Fatal::Wounds.state(healed), Fatal::Wounds.state(legacy)
  end

  def test_initial_stabilization_check_accepts_total_fourteen_and_preserves_dice
    life = Fatal::Vitality.life(@character)
    injured = Fatal::Wounds.apply(@character, part: 'groin', damage: life - life / 5)
    assert_equal 3, Fatal::Rules.domain_for(injured).abilities.skill_modifier('Physique', 'Health')
    random = Object.new
    dice = [3, 4, 4]
    random.define_singleton_method(:rand) { |range| raise unless range == (1..10); dice.shift }
    checked = Fatal::Wounds.record_stabilization(injured, random: random)
    result = Fatal::Wounds.stabilization(checked)
    assert_equal [3, 4, 4], result['dice']
    assert_equal 14, result['total']
    assert_equal 'stabilized', result['outcome']
    assert_equal 'errors.undo_stabilization_first', assert_raises(Fatal::Error) { Fatal::Wounds.undo_last(checked) }.key
    assert_equal injured, Fatal::Wounds.undo_stabilization(checked)
    restored = JSON.parse(JSON.generate(checked))
    assert Fatal::Rules.validate!(restored)
    healed = Fatal::GameTime.advance(Fatal::GameTime.start(restored), days: 1)
    assert_equal 'healed', healed.dig('game_time', 'entries', 0, 'status')
    assert_equal true, healed.fetch('natural_healing').last['stabilized']
    assert_raises(Fatal::Error) { Fatal::Wounds.undo_stabilization(healed) }
    assert_includes Fatal::Sheet.render(healed, locale: :en), 'total 14; stabilized'
    invalid = checked.merge('wounds' => [checked['wounds'].last.merge('stabilization' => { 'dice' => ['x', 1, 1] })])
    assert_equal 'errors.invalid_wounds', assert_raises(Fatal::Error) { Fatal::Rules.validate!(invalid) }.key
  end

  def test_failed_stabilization_stays_unresolved_and_natural_three_flags_coma
    life = Fatal::Vitality.life(@character)
    injured = Fatal::Wounds.apply(@character, part: 'groin', damage: life - life / 5)
    random = Object.new
    random.define_singleton_method(:rand) { |_range| 1 }
    checked = Fatal::Wounds.record_stabilization(injured, random: random)
    assert_equal 'failed', Fatal::Wounds.stabilization(checked)['outcome']
    assert Fatal::Wounds.stabilization(checked)['coma']
    assert_equal 'errors.stabilization_required', assert_raises(Fatal::Error) { Fatal::Wounds.heal(checked, days: 1) }.key
    advanced = Fatal::GameTime.advance(Fatal::GameTime.start(checked), days: 1)
    assert_equal 'unresolved', advanced.dig('game_time', 'entries', 0, 'status')
    assert_includes Fatal::Sheet.render(checked, locale: :en), 'Natural 3: coma duration'
    dice = [3, 3, 4]
    random.define_singleton_method(:rand) { |_range| dice.shift }
    below = Fatal::Wounds.record_stabilization(injured, random: random)
    assert_equal 13, Fatal::Wounds.stabilization(below)['total']
    assert_equal 'failed', Fatal::Wounds.stabilization(below)['outcome']
    injured_again = Fatal::Wounds.apply(below, part: 'groin', damage: 1)
    assert_equal 'errors.invalid_stabilization', assert_raises(Fatal::Error) { Fatal::Wounds.record_stabilization(injured_again, random: random) }.key
  end

  def test_coma_duration_rolls_cover_unit_boundaries_and_remain_referee_only
    life = Fatal::Vitality.life(@character)
    injured = Fatal::Wounds.apply(@character, part: 'groin', damage: life - life / 5)
    one = Object.new
    one.define_singleton_method(:rand) { |_range| 1 }
    checked = Fatal::Wounds.record_stabilization(injured, random: one)
    %w[days weeks months years decades].each_with_index do |unit, index|
      [index * 2 + 1, index * 2 + 2].each do |unit_roll|
        dice = [unit_roll, 10]
        random = Object.new
        random.define_singleton_method(:rand) { |range| raise unless range == (1..10); dice.shift }
        recorded = Fatal::Wounds.record_coma(checked, index: 0, random: random)
        check = recorded['wounds'][0]['stabilization']
        assert_equal({ 'unit' => unit, 'duration' => 10, 'rolls' => [unit_roll, 10] }, Fatal::Wounds.coma_duration(check))
        restored = JSON.parse(JSON.generate(recorded))
        assert Fatal::Rules.validate!(restored)
        assert_equal 'errors.undo_coma_first', assert_raises(Fatal::Error) { Fatal::Wounds.undo_stabilization(restored) }.key
        assert_equal checked, Fatal::Wounds.undo_coma(restored, index: 0)
        assert_includes Fatal::Sheet.render(recorded, locale: :en), 'the Aedile has recorded the coma duration'
      end
    end
    assert_raises(Fatal::Error) { Fatal::Wounds.record_coma(injured, index: 0, random: one) }
    invalid = checked['wounds'][0]['stabilization'].merge('coma_rolls' => [0, 1])
    refute Fatal::Wounds.valid_stabilization?(invalid)
    refute Fatal::Wounds.valid_stabilization?({ 'dice' => [2, 1, 1], 'coma_rolls' => [1, 1] })
  end

  def test_stabilization_retries_record_each_round_and_accept_twenty_five
    life = Fatal::Vitality.life(@character)
    injured = Fatal::Wounds.apply(@character, part: 'groin', damage: life - life / 5)
    dice = [1, 2, 7, 7, 7, 7, 7, 7, 8]
    random = Object.new
    random.define_singleton_method(:rand) { |range| raise unless range == (1..10); dice.shift }
    checked = Fatal::Wounds.record_stabilization(injured, random: random)
    failed = Fatal::Wounds.retry_stabilization(checked, random: random)
    assert_equal 24, Fatal::Wounds.stabilization(failed)['retries'].last['total']
    assert_equal 'failed', Fatal::Wounds.stabilization(failed)['outcome']
    stabilized = Fatal::Wounds.retry_stabilization(failed, random: random)
    result = Fatal::Wounds.stabilization(stabilized)
    assert_equal 25, result['retries'].last['total']
    assert_equal 'stabilized', result['outcome']
    assert_equal [[7, 7, 7], [7, 7, 8]], stabilized.dig('wounds', 0, 'stabilization', 'retries')
    assert_equal 'errors.undo_stabilization_retry_first', assert_raises(Fatal::Error) { Fatal::Wounds.undo_stabilization(stabilized) }.key
    assert_equal failed, Fatal::Wounds.undo_stabilization_retry(stabilized)
    restored = JSON.parse(JSON.generate(stabilized))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Round 2, TH 25: dice 7, 7, 8, total 25; stabilized'
    healed = Fatal::GameTime.advance(Fatal::GameTime.start(restored), days: 1)
    assert_equal 'healed', healed.dig('game_time', 'entries', 0, 'status')
    assert_raises(Fatal::Error) { Fatal::Wounds.undo_stabilization_retry(healed) }
    assert_raises(Fatal::Error) { Fatal::Wounds.retry_stabilization(stabilized, random: random) }
  end

  def test_stabilization_retries_stop_before_possible_blood_loss
    life = Fatal::Vitality.life(@character)
    injured = Fatal::Wounds.apply(@character, part: 'groin', damage: life - life / 5)
    random = Object.new
    random.define_singleton_method(:rand) { |_range| 1 }
    checked = Fatal::Wounds.record_stabilization(injured, random: random)
    19.times { checked = Fatal::Wounds.retry_stabilization(checked, random: random) }
    assert_equal 19, checked.dig('wounds', 0, 'stabilization', 'retries').length
    assert_equal 'errors.stabilization_round_limit', assert_raises(Fatal::Error) { Fatal::Wounds.retry_stabilization(checked, random: random) }.key
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(checked)))
    invalid = checked['wounds'][0]['stabilization'].merge('retries' => [[1, 2, 'x']])
    refute Fatal::Wounds.valid_stabilization?(invalid)
  end

  def test_bleeding_interval_preserves_roll_and_extends_retries_until_due
    life = Fatal::Vitality.life(@character)
    injured = Fatal::Wounds.apply(@character, part: 'groin', damage: life - life / 5)
    one = Object.new
    one.define_singleton_method(:rand) { |_range| 1 }
    two = Object.new
    two.define_singleton_method(:rand) { |range| raise unless range == (1..10); 2 }
    checked = Fatal::Wounds.record_stabilization(injured, random: one)
    timed = Fatal::Wounds.roll_bleeding_interval(checked, random: two)
    assert_equal 2, timed.dig('wounds', 0, 'stabilization', 'bleeding_interval')
    assert_equal checked, Fatal::Wounds.undo_bleeding_interval(timed)
    assert_equal 'errors.undo_bleeding_interval_first', assert_raises(Fatal::Error) { Fatal::Wounds.undo_stabilization(timed) }.key
    assert_raises(Fatal::Error) { Fatal::Wounds.roll_bleeding_interval(timed, random: two) }
    39.times { timed = Fatal::Wounds.retry_stabilization(timed, random: one) }
    assert_equal Fatal::Wounds.state(injured)['life'], Fatal::Wounds.state(timed)['life']
    assert_equal 'errors.bleeding_order_required', assert_raises(Fatal::Error) { Fatal::Wounds.retry_stabilization(timed, random: one) }.key
    assert_equal 'errors.invalid_bleeding_interval', assert_raises(Fatal::Error) { Fatal::Wounds.undo_bleeding_interval(timed) }.key
    restored = JSON.parse(JSON.generate(timed))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Initial bleeding interval: 2 minute(s)'
    20.times { restored = Fatal::Wounds.undo_stabilization_retry(restored) }
    assert_nil Fatal::Wounds.undo_bleeding_interval(restored).dig('wounds', 0, 'stabilization', 'bleeding_interval')
    refute Fatal::Wounds.valid_stabilization?({ 'dice' => [1, 1, 1], 'bleeding_interval' => 0 })
    refute Fatal::Wounds.valid_stabilization?({ 'dice' => [1, 1, 1], 'bleeding_interval' => 11 })
    assert Fatal::Wounds.valid_stabilization?({ 'dice' => [1, 1, 1], 'bleeding_interval' => 10, 'retries' => Array.new(199) { [1, 1, 1] } })
    refute Fatal::Wounds.valid_stabilization?({ 'dice' => [1, 1, 1], 'bleeding_interval' => 10, 'retries' => Array.new(200) { [1, 1, 1] } })
  end

  def test_bleeding_order_losses_and_repeated_intervals
    life = Fatal::Vitality.life(@character)
    injured = Fatal::Wounds.apply(@character, part: 'groin', damage: life - life / 5)
    one = Object.new
    one.define_singleton_method(:rand) { |_range| 1 }
    checked = Fatal::Wounds.record_stabilization(injured, random: one)
    timed = Fatal::Wounds.roll_bleeding_interval(checked, random: one)
    19.times { timed = Fatal::Wounds.retry_stabilization(timed, random: one) }
    before = Fatal::Wounds.retry_stabilization(timed, random: one, bleeding_order: 'before')
    assert_equal Fatal::Wounds.state(injured)['life'] - 1, Fatal::Wounds.state(before)['life']
    assert_equal [{ 'round' => 20, 'order' => 'before' }], before.dig('wounds', 0, 'stabilization', 'bleeding_losses')
    assert_equal timed, Fatal::Wounds.undo_bleeding_loss(Fatal::Wounds.undo_stabilization_retry(before))
    second = Fatal::Wounds.roll_bleeding_interval(before, random: one)
    19.times { second = Fatal::Wounds.retry_stabilization(second, random: one) }
    second = Fatal::Wounds.retry_stabilization(second, random: one, bleeding_order: 'after')
    assert_equal Fatal::Wounds.state(injured)['life'] - 2, Fatal::Wounds.state(second)['life']
    assert_equal [{ 'round' => 20, 'order' => 'before' }, { 'round' => 40, 'order' => 'after' }],
                 second.dig('wounds', 0, 'stabilization', 'bleeding_losses')
    restored = JSON.parse(JSON.generate(second))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Round 40: lost 1 LP (after the check)'
    undone = Fatal::Wounds.undo_stabilization_retry(restored)
    assert_equal Fatal::Wounds.state(injured)['life'] - 1, Fatal::Wounds.state(undone)['life']
    check = restored.dig('wounds', 0, 'stabilization')
    refute Fatal::Wounds.valid_stabilization?(check.merge('bleeding_losses' => [{ 'round' => 19, 'order' => 'after' }]))
    refute Fatal::Wounds.valid_stabilization?(check.merge('bleeding_losses' => [{ :round => 20, 'order' => 'before' }]))
    refute Fatal::Wounds.valid_stabilization?(check.merge('bleeding_intervals' => [0]))
  end

  def test_successful_check_before_loss_and_lethal_loss_before_check
    life = Fatal::Vitality.life(@character)
    injured = Fatal::Wounds.apply(@character, part: 'groin', damage: life - 1)
    one = Object.new
    one.define_singleton_method(:rand) { |_range| 1 }
    timed = Fatal::Wounds.roll_bleeding_interval(Fatal::Wounds.record_stabilization(injured, random: one), random: one)
    19.times { timed = Fatal::Wounds.retry_stabilization(timed, random: one) }
    lethal = Fatal::Wounds.retry_stabilization(timed, random: one, bleeding_order: 'before')
    assert_equal 'dead', Fatal::Wounds.state(lethal)['status']
    assert_equal 19, lethal.dig('wounds', 0, 'stabilization', 'retries').length
    assert_equal timed, Fatal::Wounds.undo_bleeding_loss(lethal)
    dice = [7, 7, 8]
    successful = Object.new
    successful.define_singleton_method(:rand) { |_range| dice.shift }
    saved = Fatal::Wounds.retry_stabilization(timed, random: successful, bleeding_order: 'after')
    assert_equal 'stabilized', Fatal::Wounds.stabilization(saved)['outcome']
    assert_equal 1, Fatal::Wounds.state(saved)['life']
    assert_nil saved.dig('wounds', 0, 'stabilization', 'bleeding_losses')
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(saved)))
    assert_equal timed, Fatal::Wounds.undo_stabilization_retry(saved)
  end

  def test_fractional_daily_recovery_accumulates_for_old_age
    old = JSON.parse(JSON.generate(@character))
    old['age']['years'] = 41
    old['skill_point_rolls'] = Array.new(41, 1)
    old['occupation_percent_rolls'] = Array.new(41, 50)
    potential = Fatal::Vitality.life(old)
    injured = Fatal::Wounds.apply(old, part: 'groin', damage: [5, potential - 1].min)
    once = Fatal::Wounds.heal(injured, days: 1)
    twice = Fatal::Wounds.heal(once, days: 1)
    expected = [Fatal::Wounds.state(injured)['life'] + Rational(potential * 6, 100), potential].min
    assert_equal expected, Fatal::Wounds.state(twice)['life']
    assert_equal %w[old_age old_age], twice['natural_healing'].map { |event| event['category'] }
    assert_equal Fatal::Wounds.state(twice)['life'], Fatal::Wounds.state(Fatal::Wounds.heal(injured, days: 2))['life']
  end
end
