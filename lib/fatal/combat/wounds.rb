# frozen_string_literal: true
# pattern: Functional Core
# Reason: Records resolved damage and derives current life and body-part points without rolling.

module Fatal
  # Resolved LP and BPP damage, excluding bleeding and other ongoing effects (pp. 472-474).
  class Wounds
    PARTS = (Vitality::PARTS + ['head_face']).freeze
    VITAL = %w[head_face upper_torso lower_torso].freeze
    SEVERE = { 'hacking' => 'dismembered', 'pounding' => 'fracture', 'stabbing' => 'impalement_pending' }.freeze
    AGILITY_STACKING = %w[once per_leg per_part].freeze
    COMA_UNITS = %w[days weeks months years decades].freeze
    ROUNDS_PER_MINUTE = 20
    HEALING_PERCENT = { 'infant' => 30, 'child' => 25, 'puberty' => 20, 'young_adult' => 10, 'middle_age' => 5, 'old_age' => 3, 'venerable' => 1 }.freeze

    def self.valid?(entries)
      entries.is_a?(Array) && entries.all? do |entry|
        entry.is_a?(Hash) && entry.keys.all? { |key| %w[damage part attack_index potential_bpp limb_state disabled_at_injury armor_damage head_resistance stabilization].include?(key) } && entry.key?('damage') && entry.key?('part') && (!entry.key?('attack_index') || (entry['attack_index'].is_a?(Integer) && entry['attack_index'] >= 0)) && (!entry.key?('potential_bpp') || (entry.key?('attack_index') && entry['potential_bpp'].is_a?(Integer) && entry['potential_bpp'].positive?)) && (!entry.key?('limb_state') || (!entry.key?('attack_index') && leg?(entry['part']) && %w[attached dismembered].include?(entry['limb_state']))) && (!entry.key?('disabled_at_injury') || entry['disabled_at_injury'] == true) && (!entry.key?('head_resistance') || (entry.key?('attack_index') && valid_head_resistance?(entry['head_resistance'], entry['damage']))) && (!entry.key?('armor_damage') || (entry.key?('attack_index') && ArmorDamage.valid_record?(entry['armor_damage'], entry.key?('head_resistance') ? entry['head_resistance']['input_damage'] : entry['damage']))) && (!entry.key?('stabilization') || valid_stabilization?(entry['stabilization'])) && PARTS.include?(entry['part']) && entry['damage'].is_a?(Integer) && (entry['damage'].positive? || (entry['damage'].zero? && entry.key?('head_resistance')))
      end
    end

    def self.valid_head_resistance?(trace, damage)
      return false unless trace.is_a?(Hash) && trace.keys.all? { |key| key.is_a?(String) } && trace.keys.sort == %w[applied face_choice input_damage rounding trait_index] && [true, false].include?(trace['applied']) && [nil, true, false].include?(trace['face_choice']) && trace['input_damage'].is_a?(Integer) && trace['input_damage'].positive? && trace['trait_index'].is_a?(Integer) && trace['trait_index'] >= 0 && (trace['rounding'].nil? || ArmorDamage::ROUNDING.include?(trace['rounding'])) && damage.is_a?(Integer)

      exact = trace['applied'] ? Rational(trace['input_damage'], 2) : Rational(trace['input_damage'], 1)
      return false if exact.denominator != 1 && trace['rounding'].nil?

      damage == (trace['rounding'] == 'ceil' ? exact.ceil : exact.truncate)
    end

    def self.valid_stabilization?(check)
      check.is_a?(Hash) && check.keys.all? { |key| key.is_a?(String) } && (check.keys.sort - %w[bleeding_interval bleeding_intervals bleeding_losses bleeding_preempted coma_rolls retries]) == ['dice'] && check['dice'].is_a?(Array) && check['dice'].length == 3 && check['dice'].all? { |die| die.is_a?(Integer) && (1..10).cover?(die) } && (!check.key?('bleeding_interval') || (check['bleeding_interval'].is_a?(Integer) && (1..10).cover?(check['bleeding_interval']))) && (!check.key?('retries') || (check['retries'].is_a?(Array) && !check['retries'].empty? && check['retries'].all? do |dice|
        dice.is_a?(Array) && dice.length == 3 && dice.all? { |die| die.is_a?(Integer) && (1..10).cover?(die) }
      end)) && valid_bleeding_history?(check) && (!check.key?('coma_rolls') || (check['dice'].sum == 3 && check['coma_rolls'].is_a?(Array) && check['coma_rolls'].length == 2 && check['coma_rolls'].all? { |die| die.is_a?(Integer) && (1..10).cover?(die) }))
    end

    def self.valid_bleeding_history?(check)
      extra = check.fetch('bleeding_intervals', [])
      losses = check.fetch('bleeding_losses', [])
      retries = check.fetch('retries', [])
      return false unless extra.is_a?(Array) && losses.is_a?(Array) && retries.is_a?(Array)
      return false if (check.key?('bleeding_intervals') && extra.empty?) || (check.key?('bleeding_losses') && losses.empty?)
      return false unless extra.all? { |die| die.is_a?(Integer) && (1..10).cover?(die) }
      intervals = check.key?('bleeding_interval') ? [check['bleeding_interval']] + extra : []
      return false if intervals.empty? && (!extra.empty? || !losses.empty?)
      return false unless losses.length <= intervals.length && intervals.length <= losses.length + 1

      due = 0
      valid = losses.each_with_index.all? do |event, index|
        due += intervals[index] * ROUNDS_PER_MINUTE
        event.is_a?(Hash) && event.keys.all? { |key| key.is_a?(String) } && event.keys.sort == %w[order round] && %w[before after].include?(event['order']) && event['round'] == due && retries.length >= due - (event['order'] == 'before' ? 1 : 0)
      end
      return false unless valid

      next_due = (intervals.sum + (intervals.length == losses.length ? 1 : 0)) * ROUNDS_PER_MINUTE
      if check.key?('bleeding_preempted')
        check['bleeding_preempted'] == true && intervals.length > losses.length && retries.length == next_due
      else
        retries.length < next_due
      end
    end

    # The first die selects the unit, the second the duration (p. 474).
    def self.coma_duration(check)
      rolls = check['coma_rolls']
      return nil unless rolls

      { 'unit' => COMA_UNITS.fetch((rolls[0] - 1) / 2), 'duration' => rolls[1], 'rolls' => rolls }
    end

    def self.record_coma(character, index:, random: Random.new)
      Rules.validate!(character)
      entries = character.fetch('wounds', [])
      raise Error.new('errors.invalid_coma') unless index.is_a?(Integer) && index >= 0 && index < entries.length

      check = entries[index]['stabilization']
      raise Error.new('errors.invalid_coma') unless check && check['dice'].sum == 3 && !check.key?('coma_rolls')

      updated = check.merge('coma_rolls' => Array.new(2) { random.rand(1..10) })
      raise Error.new('errors.invalid_coma') unless valid_stabilization?(updated)

      character.merge('wounds' => entries.each_with_index.map { |entry, i| i == index ? entry.merge('stabilization' => updated) : entry })
    end

    def self.undo_coma(character, index:)
      Rules.validate!(character)
      entries = character.fetch('wounds', [])
      raise Error.new('errors.invalid_coma') unless index.is_a?(Integer) && index >= 0 && index < entries.length

      check = entries[index]['stabilization']
      raise Error.new('errors.invalid_coma') unless check&.key?('coma_rolls')

      updated = check.reject { |key, _| key == 'coma_rolls' }
      character.merge('wounds' => entries.each_with_index.map { |entry, i| i == index ? entry.merge('stabilization' => updated) : entry })
    end

    # Initial 3d10 Health check; the referee accepts 14 as success (p. 474).
    def self.stabilization(character, check: nil)
      check ||= character.fetch('wounds', []).last&.fetch('stabilization', nil)
      return nil unless check

      modifier = Rules.domain_for(character).abilities.skill_modifier('Physique', 'Health')
      total = modifier && check['dice'].sum + modifier
      initial = if total.nil?
                  'unresolved'
                else
                  total >= 14 ? 'stabilized' : 'failed'
                end
      retries = check.fetch('retries', []).map do |dice|
        retry_total = modifier && dice.sum + modifier
        { 'dice' => dice, 'total' => retry_total, 'outcome' => retry_total.nil? ? 'unresolved' : (retry_total >= 25 ? 'stabilized' : 'failed') }
      end
      outcome = ([initial] + retries.map { |retry_check| retry_check['outcome'] }).include?('stabilized') ? 'stabilized' : initial
      outcome = 'unresolved' if check['bleeding_preempted'] && outcome != 'stabilized'
      { 'dice' => check['dice'], 'modifier' => modifier, 'total' => total, 'initial_outcome' => initial, 'outcome' => outcome, 'retries' => retries, 'coma' => check['dice'].sum == 3 }
    end

    # One 3-second round per retry; bleeding may begin at 60 seconds (pp. 316, 471, 474).
    def self.retry_stabilization(character, random: Random.new, bleeding_order: nil)
      Rules.validate!(character)
      entries = character.fetch('wounds', [])
      check = entries.last&.fetch('stabilization', nil)
      result = check && stabilization(character)
      unless check && result['outcome'] == 'failed' && state(character)&.fetch('status') == 'unconscious' && !character.fetch('natural_healing', []).any? { |event| event['after_wounds'] == entries.length } && !character.dig('game_time', 'entries')&.any? { |entry| entry['wound_count'] == entries.length || entry['status'] == 'unresolved' }
        raise Error.new('errors.invalid_stabilization')
      end
      retries = check.fetch('retries', [])
      intervals = check.key?('bleeding_interval') ? [check['bleeding_interval']] + check.fetch('bleeding_intervals', []) : []
      losses = check.fetch('bleeding_losses', [])
      due = (intervals.sum + (intervals.length == losses.length ? 1 : 0)) * ROUNDS_PER_MINUTE
      boundary = retries.length + 1 == due
      raise Error.new('errors.invalid_stabilization') unless [nil, 'before', 'after'].include?(bleeding_order)
      raise Error.new('errors.invalid_stabilization') if !boundary && bleeding_order
      raise Error.new('errors.stabilization_round_limit') if boundary && intervals.length == losses.length
      raise Error.new('errors.bleeding_order_required') if boundary && bleeding_order.nil?

      if boundary && bleeding_order == 'before'
        check = check.merge('bleeding_losses' => losses + [{ 'round' => due, 'order' => 'before' }])
        wounded = character.merge('wounds' => entries[0...-1] + [entries.last.merge('stabilization' => check)])
        return wounded if state(wounded)['status'] == 'dead'
      end

      updated = check.merge('retries' => retries + [AttackCheck.roll(random: random)])
      if boundary && bleeding_order == 'after'
        retry_result = stabilization(character, check: updated)
        updated = if retry_result['outcome'] == 'stabilized'
                    updated.merge('bleeding_preempted' => true)
                  else
                    updated.merge('bleeding_losses' => losses + [{ 'round' => due, 'order' => 'after' }])
                  end
      end
      raise Error.new('errors.invalid_stabilization') unless valid_stabilization?(updated)

      character.merge('wounds' => entries[0...-1] + [entries.last.merge('stabilization' => updated)])
    end

    # First LP loss is due after 1d10 minutes; keep the die separate from the health checks (p. 474).
    def self.roll_bleeding_interval(character, random: Random.new)
      Rules.validate!(character)
      entries = character.fetch('wounds', [])
      check = entries.last&.fetch('stabilization', nil)
      intervals = check && (check.key?('bleeding_interval') ? [check['bleeding_interval']] + check.fetch('bleeding_intervals', []) : [])
      losses = check && check.fetch('bleeding_losses', [])
      unless check && intervals.length == losses.length && stabilization(character)['outcome'] == 'failed' && state(character)&.fetch('status') == 'unconscious' && !character.fetch('natural_healing', []).any? { |event| event['after_wounds'] == entries.length } && !character.dig('game_time', 'entries')&.any? { |entry| entry['wound_count'] == entries.length || entry['status'] == 'unresolved' }
        raise Error.new('errors.invalid_bleeding_interval')
      end

      die = random.rand(1..10)
      updated = if intervals.empty?
                  check.merge('bleeding_interval' => die)
                else
                  check.merge('bleeding_intervals' => check.fetch('bleeding_intervals', []) + [die])
                end
      raise Error.new('errors.invalid_bleeding_interval') unless valid_stabilization?(updated)

      character.merge('wounds' => entries[0...-1] + [entries.last.merge('stabilization' => updated)])
    end

    def self.undo_bleeding_interval(character)
      Rules.validate!(character)
      entries = character.fetch('wounds', [])
      check = entries.last&.fetch('stabilization', nil)
      intervals = check && (check.key?('bleeding_interval') ? [check['bleeding_interval']] + check.fetch('bleeding_intervals', []) : [])
      losses = check && check.fetch('bleeding_losses', [])
      if !check || intervals.empty? || intervals.length <= losses.length || check['bleeding_preempted'] || check.fetch('retries', []).length >= ((intervals[0...-1].sum + 1) * ROUNDS_PER_MINUTE) || character.fetch('natural_healing', []).any? { |event| event['after_wounds'] == entries.length } || character.dig('game_time', 'entries')&.any? { |entry| entry['wound_count'] == entries.length }
        raise Error.new('errors.invalid_bleeding_interval')
      end

      updated = if intervals.length == 1
                  check.reject { |key, _| key == 'bleeding_interval' }
                elsif intervals.length == 2
                  check.reject { |key, _| key == 'bleeding_intervals' }
                else
                  check.merge('bleeding_intervals' => check['bleeding_intervals'][0...-1])
                end
      character.merge('wounds' => entries[0...-1] + [entries.last.merge('stabilization' => updated)])
    end

    def self.undo_stabilization_retry(character)
      Rules.validate!(character)
      entries = character.fetch('wounds', [])
      check = entries.last&.fetch('stabilization', nil)
      retries = check&.fetch('retries', [])
      if !retries || retries.empty? || character.fetch('natural_healing', []).any? { |event| event['after_wounds'] == entries.length } || character.dig('game_time', 'entries')&.any? { |entry| entry['wound_count'] == entries.length }
        raise Error.new('errors.invalid_stabilization')
      end
      loss = check.fetch('bleeding_losses', []).last
      if loss && loss['order'] == 'before' && retries.length < loss['round']
        raise Error.new('errors.undo_bleeding_loss_first')
      end
      if loss && loss['order'] == 'after' && retries.length == loss['round'] && check.fetch('bleeding_intervals', []).length + 1 > check.fetch('bleeding_losses', []).length
        raise Error.new('errors.undo_bleeding_interval_first')
      end

      updated = retries.length == 1 ? check.reject { |key, _| key == 'retries' } : check.merge('retries' => retries[0...-1])
      if loss && loss['order'] == 'after' && retries.length == loss['round']
        losses = check['bleeding_losses']
        updated = losses.length == 1 ? updated.reject { |key, _| key == 'bleeding_losses' } : updated.merge('bleeding_losses' => losses[0...-1])
      end
      updated = updated.reject { |key, _| key == 'bleeding_preempted' }
      character.merge('wounds' => entries[0...-1] + [entries.last.merge('stabilization' => updated)])
    end

    def self.undo_bleeding_loss(character)
      Rules.validate!(character)
      entries = character.fetch('wounds', [])
      check = entries.last&.fetch('stabilization', nil)
      losses = check&.fetch('bleeding_losses', [])
      retries = check&.fetch('retries', [])
      event = losses&.last
      intervals = check && [check['bleeding_interval']] + check.fetch('bleeding_intervals', [])
      if !event || event['order'] != 'before' || intervals.length != losses.length || retries.length >= event['round'] || character.fetch('natural_healing', []).any? { |item| item['after_wounds'] == entries.length } || character.dig('game_time', 'entries')&.any? { |item| item['wound_count'] == entries.length }
        raise Error.new('errors.invalid_bleeding_loss')
      end

      updated = losses.length == 1 ? check.reject { |key, _| key == 'bleeding_losses' } : check.merge('bleeding_losses' => losses[0...-1])
      character.merge('wounds' => entries[0...-1] + [entries.last.merge('stabilization' => updated)])
    end

    def self.record_stabilization(character, random: Random.new)
      Rules.validate!(character)
      entries = character.fetch('wounds', [])
      current = state(character)
      if entries.empty? || entries.last.key?('stabilization') || !current || current['status'] != 'unconscious' || character.fetch('natural_healing', []).any? { |event| event['after_wounds'] == entries.length } || character.dig('game_time', 'entries')&.any? { |entry| entry['wound_count'] == entries.length || entry['status'] == 'unresolved' }
        raise Error.new('errors.invalid_stabilization')
      end
      previous = character.merge('wounds' => entries[0...-1])
      raise Error.new('errors.invalid_stabilization') unless state(previous)&.fetch('status') == 'above_threshold'

      check = { 'dice' => AttackCheck.roll(random: random) }
      raise Error.new('errors.invalid_stabilization') unless valid_stabilization?(check)

      character.merge('wounds' => entries[0...-1] + [entries.last.merge('stabilization' => check)])
    end

    def self.undo_stabilization(character)
      Rules.validate!(character)
      entries = character.fetch('wounds', [])
      raise Error.new('errors.invalid_stabilization') unless entries.last&.key?('stabilization')
      raise Error.new('errors.undo_stabilization_retry_first') if entries.last['stabilization'].key?('retries')
      raise Error.new('errors.undo_bleeding_interval_first') if entries.last['stabilization'].key?('bleeding_interval')
      raise Error.new('errors.undo_coma_first') if entries.last['stabilization'].key?('coma_rolls')
      raise Error.new('errors.invalid_stabilization') if character.fetch('natural_healing', []).any? { |event| event['after_wounds'] == entries.length } || character.dig('game_time', 'entries')&.any? { |entry| entry['wound_count'] == entries.length }

      character.merge('wounds' => entries[0...-1] + [entries.last.reject { |key, _| key == 'stabilization' }])
    end

    def self.valid_links?(character)
      attacks = character.fetch('attack_checks', [])
      linked = character.fetch('wounds', []).select { |entry| entry.key?('attack_index') }
      indexes = linked.map { |entry| entry['attack_index'] }
      indexes.uniq.length == indexes.length && linked.all? do |entry|
        attack = attacks[entry['attack_index']]
        attack && attack['outcome'] == 'hit' && entry['part'] == part_for_zone(attack['zone']) && (!entry.key?('head_resistance') || valid_head_link?(character, attack, entry['head_resistance'])) && (!entry.key?('armor_damage') || (attack['armor_layers'].is_a?(Array) && attack['armor_layers'].length == entry['armor_damage']['modifiers'].length))
      end
    end

    def self.valid_head_link?(character, attack, trace)
      return false unless character['version'] >= 31 && character.fetch('anakim_traits', [])[trace['trait_index']] == 73

      (attack['zone'] == 'head' && trace['face_choice'].nil? && trace['applied']) || (attack['zone'] == 'face' && [true, false].include?(trace['face_choice']) && trace['applied'] == trace['face_choice'])
    end

    # The skull halves physical head damage; the face and rounding require rulings (pp. 15, 473).
    def self.head_damage(character, attack:, damage:, face_choice: nil, rounding: nil)
      raise Error.new('errors.invalid_head_resistance') unless damage.is_a?(Integer) && damage.positive? && [nil, true, false].include?(face_choice) && (rounding.nil? || ArmorDamage::ROUNDING.include?(rounding))

      index = character.fetch('anakim_traits', []).index(73) if character['version'] >= 31
      return [damage, nil] unless index && %w[head face].include?(attack['zone'])

      raise Error.new('errors.head_face_ruling_required') if attack['zone'] == 'face' && face_choice.nil?
      raise Error.new('errors.invalid_head_resistance') if attack['zone'] == 'head' && !face_choice.nil?

      applied = attack['zone'] == 'head' || face_choice
      exact = applied ? Rational(damage, 2) : Rational(damage, 1)
      raise Error.new('errors.head_rounding_required') if exact.denominator != 1 && rounding.nil?

      result = rounding == 'ceil' ? exact.ceil : exact.truncate
      [result, { 'applied' => applied, 'face_choice' => face_choice, 'input_damage' => damage, 'rounding' => rounding, 'trait_index' => index }]
    end

    def self.validate_head_armor_order!(character, attack:, exact:, face_choice:)
      return if exact.denominator == 1 || character['version'] < 31 || !character.fetch('anakim_traits', []).include?(73)
      return unless %w[head face].include?(attack['zone'])
      raise Error.new('errors.head_face_ruling_required') if attack['zone'] == 'face' && face_choice.nil?
      return if attack['zone'] == 'face' && face_choice == false

      raise Error.new('errors.head_armor_order_unresolved')
    end

    def self.part_for_zone(zone)
      %w[head face].include?(zone) ? 'head_face' : zone
    end

    def self.apply(character, part:, damage:, limb_state: nil)
      Rules.validate!(character)
      entry = { 'part' => part, 'damage' => damage }
      entry['limb_state'] = limb_state unless limb_state.nil?
      raise Error.new('errors.invalid_wounds') unless valid?([entry])

      current = state(character)
      raise Error.new('errors.invalid_wounds') unless current && current['parts'].key?(part) && current['status'] != 'dead'
      if limb_state && (current['parts'][part].zero? || damage < current['parts'][part])
        raise Error.new('errors.invalid_wounds')
      end
      entry['disabled_at_injury'] = true if current['parts'][part].positive? && damage >= current['parts'][part]

      character.merge('wounds' => character.fetch('wounds', []) + [entry])
    end

    def self.apply_attack(character, index:, damage:, face_choice: nil, head_rounding: nil)
      Rules.validate!(character)
      attacks = character.fetch('attack_checks', [])
      valid_index = index.is_a?(Integer) && index >= 0 && index < attacks.length
      raise Error.new('errors.invalid_wounds') unless valid_index && attacks[index]['outcome'] == 'hit'
      raise Error.new('errors.invalid_wounds') if character.fetch('wounds', []).any? { |entry| entry['attack_index'] == index }
      validate_weapon_damage!(character, attacks[index])
      damage, trace = head_damage(character, attack: attacks[index], damage: damage, face_choice: face_choice, rounding: head_rounding)

      updated = if damage.zero?
                  current = state(character)
                  part = part_for_zone(attacks[index]['zone'])
                  raise Error.new('errors.invalid_wounds') unless current && current['status'] != 'dead' && current['parts'].key?(part)

                  character.merge('wounds' => character.fetch('wounds', []) + [{ 'part' => part, 'damage' => 0 }])
                else
                  apply(character, part: part_for_zone(attacks[index]['zone']), damage: damage)
                end
      wounds = updated.fetch('wounds')
      potential = Vitality.body_parts(character).fetch(wounds.last['part'])
      entry = wounds.last.merge('attack_index' => index, 'potential_bpp' => potential)
      entry['head_resistance'] = trace if trace
      updated.merge('wounds' => wounds[0...-1] + [entry])
    end

    # Anakim trait 95 protects against nonmagical weapons (p. 16).
    def self.validate_weapon_damage!(character, attack)
      return unless character['version'] >= 31 && character.fetch('anakim_traits', []).include?(95)

      raise Error.new('errors.weapon_magic_required') unless attack['weapon_magic']
      raise Error.new('errors.nonmagical_weapon_immunity') if attack['weapon_magic'] == 'nonmagical'
    end

    def self.apply_calculated_attack(character, index:, damage:, stacking: nil, rounding: nil, face_choice: nil, head_rounding: nil)
      Rules.validate!(character)
      attacks = character.fetch('attack_checks', [])
      raise Error.new('errors.invalid_wounds') unless index.is_a?(Integer) && index >= 0 && index < attacks.length

      result = ArmorDamage.calculate(attack: attacks[index], damage: damage, stacking: stacking, rounding: rounding)
      raise Error.new('errors.invalid_damage_calculation') unless result.status == 'resolved' && result.rounded.positive?
      validate_head_armor_order!(character, attack: attacks[index], exact: result.exact, face_choice: face_choice)

      updated = apply_attack(character, index: index, damage: result.rounded, face_choice: face_choice, head_rounding: head_rounding)
      wounds = updated.fetch('wounds')
      details = { 'raw_damage' => damage, 'modifiers' => result.modifiers, 'stacking' => stacking, 'rounding' => rounding }
      updated.merge('wounds' => wounds[0...-1] + [wounds.last.merge('armor_damage' => details)])
    end

    def self.undo_last(character)
      Rules.validate!(character)
      entries = character.fetch('wounds', [])
      raise Error.new('errors.invalid_wounds') if entries.empty?
      raise Error.new('errors.undo_stabilization_first') if entries.last.key?('stabilization')
      last_time = character.dig('game_time', 'entries')&.last
      if last_time && last_time['wound_count'] == entries.length && last_time['healing_count'] == character.fetch('natural_healing', []).length
        raise Error.new('errors.undo_time_first')
      end
      if character.fetch('natural_healing', []).any? { |event| event['after_wounds'] == entries.length }
        raise Error.new('errors.undo_healing_first')
      end

      character.merge('wounds' => entries[0...-1])
    end

    # Daily recovery uses the potential LP and age category at the recorded time (p. 481).
    def self.heal(character, days:, stabilized: false)
      Rules.validate!(character)
      raise Error.new('errors.invalid_healing') unless days.is_a?(Integer) && days.positive? && [true, false].include?(stabilized)
      raise Error.new('errors.unresolved_health_time') if character.dig('game_time', 'entries')&.any? { |entry| entry['status'] == 'unresolved' }

      domain = Rules.domain_for(character)
      current = state(character)
      potential = Vitality.life(character)
      unless domain.anatomy.has_age? && current && current['status'] != 'dead' && current['life'] < potential
        raise Error.new('errors.invalid_healing')
      end
      checked = stabilization(character)&.fetch('outcome') == 'stabilized'
      raise Error.new('errors.stabilization_required') if current['status'] == 'unconscious' && !stabilized && !checked

      event = { 'after_wounds' => character.fetch('wounds', []).length, 'days' => days, 'category' => domain.anatomy.age_category, 'potential_life' => potential }
      event['stabilized'] = true if current['status'] == 'unconscious' && (stabilized || checked)
      trait_index = character.fetch('anakim_traits', []).index(92) if character['version'] >= 31
      event['healing_trait_index'] = trait_index unless trait_index.nil?
      character.merge('natural_healing' => character.fetch('natural_healing', []) + [event])
    end

    def self.undo_healing(character)
      Rules.validate!(character)
      events = character.fetch('natural_healing', [])
      raise Error.new('errors.invalid_healing') if events.empty? || events.last['after_wounds'] != character.fetch('wounds', []).length
      last_time = character.dig('game_time', 'entries')&.last
      raise Error.new('errors.undo_time_first') if last_time && last_time['healing_count'] == events.length

      character.merge('natural_healing' => events[0...-1])
    end

    def self.valid_healing?(character)
      events = character['natural_healing']
      return false unless events.is_a?(Array)

      previous = 0
      events.all? do |event|
        valid = event.is_a?(Hash) && event.keys.all? { |key| key.is_a?(String) } && (event.keys - %w[healing_trait_index stabilized]).sort == %w[after_wounds category days potential_life] && (!event.key?('stabilized') || event['stabilized'] == true) && (!event.key?('healing_trait_index') || (character['version'] >= 31 && event['healing_trait_index'].is_a?(Integer) && event['healing_trait_index'] >= 0 && character.fetch('anakim_traits', [])[event['healing_trait_index']] == 92)) && event['after_wounds'].is_a?(Integer) && event['after_wounds'] >= previous && event['after_wounds'] <= character.fetch('wounds', []).length && event['days'].is_a?(Integer) && event['days'].positive? && HEALING_PERCENT.key?(event['category']) && event['potential_life'].is_a?(Integer) && event['potential_life'].positive?
        previous = event['after_wounds'] if valid
        valid
      end
    end

    def self.state(character)
      return nil if character.fetch('version') < 3

      life = Vitality.life(character)
      parts = Vitality.body_parts(character)
      return nil unless life&.positive? && parts

      current_life = life
      current_parts = parts.dup
      severe = []
      mobility = 'none'
      recoveries = character.fetch('natural_healing', []).group_by { |event| event['after_wounds'] }
      recover = lambda do |wound_count|
        recoveries.fetch(wound_count, []).each do |event|
          next if current_life.zero? || VITAL.any? { |part| current_parts[part] == 0 }

          multiplier = event.key?('healing_trait_index') ? 2 : 1
          amount = Rational(event['potential_life'] * HEALING_PERCENT.fetch(event['category']) * event['days'] * multiplier, 100)
          current_life = [current_life + amount, life].min
        end
      end
      recover.call(0)
      character.fetch('wounds', []).each_with_index do |entry, index|
        part, damage = entry.values_at('part', 'damage')
        return nil unless current_parts.key?(part)

        attack_type = nil
        outcome = nil
        if entry.key?('attack_index')
          attack_type = character.fetch('attack_checks').fetch(entry['attack_index']).fetch('type')
          if SEVERE.key?(attack_type)
            potential = entry['potential_bpp']
            outcome = potential.nil? ? 'unresolved' : (SEVERE.fetch(attack_type) if damage > potential)
            severe << { 'part' => part, 'effect' => outcome, 'attack_index' => entry['attack_index'] } if outcome
          end
        end

        applied = limb?(part) ? [damage, current_parts.fetch(part)].min : damage
        current_life = [current_life - applied, 0].max
        current_life = [current_life - entry.fetch('stabilization', {}).fetch('bleeding_losses', []).length, 0].max
        previously = current_parts.fetch(part)
        current_parts[part] = [current_parts.fetch(part) - applied, 0].max
        current_parts[part] = 0 if entry['disabled_at_injury'] || outcome == 'dismembered' || entry['limb_state'] == 'dismembered'
        if leg?(part)
          if outcome == 'dismembered' || entry['limb_state'] == 'dismembered'
            mobility = 'crawl'
          elsif previously.positive? && current_parts[part].zero? && mobility != 'crawl'
            uncertain = (attack_type.nil? && entry['limb_state'].nil?) || (attack_type == 'hacking' && entry['potential_bpp'].nil?)
            mobility = 'unresolved' if uncertain
            mobility = 'walk' if !uncertain && mobility == 'none'
          end
        end
        recover.call(index + 1)
      end
      dead = current_life.zero? || VITAL.any? { |part| current_parts[part] == 0 }
      status = if dead
                 'dead'
               else
                 current_life * 5 <= life ? 'unconscious' : 'above_threshold'
               end
      unusable = current_parts.select { |_part, value| value.zero? }.keys
      %w[left right].each do |side|
        [%w[upper_arm lower_arm hand], %w[upper_leg lower_leg foot]].each do |limb|
          limb.each_with_index do |name, index|
            next unless current_parts["#{side}_#{name}"].zero?

            unusable.concat(limb.drop(index + 1).map { |child| "#{side}_#{child}" })
          end
        end
      end
      { 'life' => current_life, 'parts' => current_parts, 'status' => status, 'unusable' => unusable.uniq, 'severe' => severe, 'mobility' => mobility }
    end

    def self.limb?(part)
      part.start_with?('left_', 'right_')
    end

    def self.leg?(part)
      part.is_a?(String) && part.match?(/\A(?:left|right)_(?:foot|lower_leg|upper_leg)\z/)
    end

    def self.choose_agility_stacking(character, choice)
      Rules.validate!(character)
      raise Error.new('errors.invalid_agility_stacking') unless choice.nil? || AGILITY_STACKING.include?(choice)

      choice ? character.merge('leg_agility_stacking' => choice) : character.reject { |key, _| key == 'leg_agility_stacking' }
    end

    # A single unusable foot has a 90% Agility penalty (p. 473).
    def self.agility_factor(character)
      return Rational(1) unless character.fetch('wounds', []).any? { |entry| leg?(entry['part']) }

      result = state(character)
      return nil unless result

      affected = result['unusable'].select { |part| leg?(part) }
      return Rational(1) if affected.empty?
      return Rational(1, 10) if affected.length == 1 && affected.first.end_with?('_foot')

      count = case character['leg_agility_stacking']
              when 'once' then 1
              when 'per_leg' then affected.map { |part| part.split('_').first }.uniq.length
              when 'per_part' then affected.length
              else # type code here
              end
      count && Rational(1, 10) ** count
    end

    # Useless/Missing Body Part percent penalties (p. 473 PNG-verified).
    LIMB_PENALTY_PCT = {
      'hand' => { 'Bodily Attractiveness' => -5, 'Strength' => -10, 'Hand-Eye Coordination' => -90 }.freeze,
      'lower_arm' => { 'Bodily Attractiveness' => -30, 'Strength' => -30, 'Hand-Eye Coordination' => -90, 'Agility' => -10 }.freeze,
      'upper_arm' => { 'Bodily Attractiveness' => -50, 'Strength' => -60, 'Hand-Eye Coordination' => -90, 'Agility' => -30 }.freeze,
      'foot' => { 'Bodily Attractiveness' => -10, 'Strength' => -10, 'Agility' => -90 }.freeze,
      'lower_leg' => { 'Bodily Attractiveness' => -40, 'Strength' => -30, 'Agility' => -90 }.freeze,
      'upper_leg' => { 'Bodily Attractiveness' => -60, 'Strength' => -60, 'Agility' => -90 }.freeze
    }.freeze

    # Emits active Effect objects for useless/missing limbs (p. 473).
    def self.effects_for(character)
      st = state(character)
      return [].freeze unless st

      effects = []
      st.fetch('unusable', []).each do |part|
        base_part = part.sub(/\A(?:left|right)_/, '')
        penalties = LIMB_PENALTY_PCT[base_part]
        next unless penalties

        penalties.each do |subability, pct|
          effects << Effects::Effect.new(
            id: "wound_#{part}_#{subability.downcase.tr(' -', '_')}",
            name: "Disabled #{part}: #{subability}",
            source_type: :wound,
            target: "sub_ability.#{subability}",
            operation: :percent,
            value: pct,
            source_page: 473
          )
        end
      end
      effects.freeze
    end

    # Continual bleeding percentile chance: (damage / potential_bpp) * 100 (p. 473).
    def self.continual_bleeding_chance(damage:, potential_bpp:)
      return nil unless damage.is_a?(Numeric) && !damage.is_a?(Complex) && damage.finite? && damage >= 0 &&
                        potential_bpp.is_a?(Numeric) && !potential_bpp.is_a?(Complex) && potential_bpp.finite? && potential_bpp.positive?

      (Rational(damage.to_s) * 100 / Rational(potential_bpp.to_s)).to_f
    end

    # Blood loss every 1d10 minutes = Body Part Proportion * 100 LP (p. 473).
    def self.bleeding_lp_loss(race:, part:)
      return nil unless race.is_a?(String) && PARTS.include?(part)
      return nil if part == 'head_face'

      idx = Vitality::PARTS.index(part)
      return nil unless idx

      group = case race.split(',').first
              when 'Dwarf', 'Ogre' then 'dwarf_ogre'
              when 'Troll' then race == 'Troll, Hill' ? 'hill_troll' : 'troll'
              else 'standard'
              end
      Vitality::PROPORTIONS.fetch(group).fetch(idx)
    end

    # Rabies (1% unknown animal bite) and gangrene ((damage/potential_bpp)*100) infection chances (p. 474).
    def self.infection_risks(attack_type:, damage:, potential_bpp:, animal_bite: false)
      valid_damage = damage.is_a?(Numeric) && !damage.is_a?(Complex) && damage.finite? && damage.positive?
      valid_potential = potential_bpp.is_a?(Numeric) && !potential_bpp.is_a?(Complex) && potential_bpp.finite? && potential_bpp.positive?
      gangrene = if %w[hacking stabbing].include?(attack_type.to_s) && valid_damage && valid_potential
                   (Rational(damage.to_s) * 100 / Rational(potential_bpp.to_s)).to_f
                 else
                   0.0
                 end
      rabies = animal_bite ? 1.0 : 0.0
      { 'rabies_percent' => rabies, 'gangrene_percent' => gangrene, 'source_page' => 474 }.freeze
    end
  end
end
