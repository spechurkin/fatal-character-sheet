# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class MovementTest < Minitest::Test
  def test_sprint_table_boundaries
    cases = {
      [1, 12] => 1, [7, 12] => 6, [12, 23] => 6, [12, 24] => 7,
      [97, 60] => 55, [102, 71] => 55, [103, 72] => 59,
      [300, 83] => 100, [300, 84] => 105, [300, 167] => 135
    }
    cases.each do |(fitness, height), value|
      assert_equal value, Fatal::Movement.sprint(physical_fitness: fitness, height_inches: height)
    end
    assert_equal 6, Fatal::Movement.sprint(physical_fitness: 12, height_inches: Rational(47, 2))
    assert_nil Fatal::Movement.sprint(physical_fitness: 0, height_inches: 60)
    assert_nil Fatal::Movement.sprint(physical_fitness: 301, height_inches: 60)
    assert_nil Fatal::Movement.sprint(physical_fitness: 100, height_inches: 11)
    assert_nil Fatal::Movement.sprint(physical_fitness: 100, height_inches: 168)
  end

  def test_other_movement_speeds_are_fractions_of_sprint
    profile = Fatal::Movement.profile(physical_fitness: 100, height_inches: 60)
    assert_equal 55, profile['sprint']
    assert_equal Rational(165, 4), profile['run']
    assert_equal Rational(143, 4), profile['brisk_jog']
    assert_equal Rational(55, 4), profile['walk']
    assert_equal Rational(11, 4), profile['prone']
    assert_nil Fatal::Movement.profile(physical_fitness: 0, height_inches: 60)
  end

  def test_encumbrance_respects_book_ranges_and_ambiguous_boundaries
    { 0 => 1, 24 => 1, 26 => Rational(3, 4), 50 => Rational(3, 4),
      51 => Rational(1, 2), 75 => Rational(1, 2), 76 => Rational(1, 4),
      94 => Rational(1, 4), 96 => 0, 101 => 0 }.each do |load, factor|
      assert_equal factor, Fatal::Movement.encumbrance(load: load, dead_lift: 100)
    end
    [25, Rational(101, 4), Rational(201, 4), Rational(301, 4), 95].each do |load|
      assert_nil Fatal::Movement.encumbrance(load: load, dead_lift: 100)
    end
    assert_nil Fatal::Movement.encumbrance(load: -1, dead_lift: 100)
    assert_nil Fatal::Movement.encumbrance(load: 1, dead_lift: 0)
  end

  def test_load_adjusts_agility_by_the_character_sheet_percentages
    { 1 => 100, Rational(3, 4) => 95, Rational(1, 2) => 85, Rational(1, 4) => 75 }.each do |factor, expected|
      assert_equal expected, Fatal::Movement.encumbered_agility(agility: 100, movement_factor: factor)
    end
    assert_nil Fatal::Movement.encumbered_agility(agility: 100, movement_factor: 0)
  end

  def test_agility_order_applies_each_stage_and_preserves_unresolved_loads
    args = { agility: 103, load: 60, dead_lift: 100, armor_penalty: -5, injury_factor: Rational(1, 10) }
    assert_nil Fatal::Movement.effective_agility(**args)
    assert_equal 7, Fatal::Movement.effective_agility(**args, order: %w[armor injury load])
    assert_equal 3, Fatal::Movement.effective_agility(**args, order: %w[injury load armor])
    assert_equal 8, Fatal::Movement.effective_agility(**args, order: %w[load armor injury])
    assert_nil Fatal::Movement.effective_agility(**args.merge(load: 25), order: %w[armor injury load])
    assert_nil Fatal::Movement.effective_agility(**args.merge(injury_factor: nil), order: %w[armor injury load])
    assert_raises(Fatal::Error) { Fatal::Movement.effective_agility(**args, order: %w[armor armor load]) }
  end

  def test_sprint_check_uses_invested_points_without_fitness_modifier
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    character['version'] = 2
    character['abilities']['Physique']['Physical Fitness'] = 150
    skill = Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch('sprint'), initial_points: 3)
    assert_equal 3, skill.total_modifier(character)
    character['abilities']['Physique']['Physical Fitness'] = 30
    assert_equal 3, skill.total_modifier(character)
  end

  def test_carried_weight_is_validated_and_displayed
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    character['carried_weight'] = 0
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(character)))
    assert_includes Fatal::Sheet.render(character, locale: :en), 'movement 100%'
    character['carried_weight'] = -1
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(character) }
  end

  def test_load_affects_skills_and_defense_without_changing_base_scores
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    base = Fatal::Rules.adjusted_abilities(character)
    strength = base['Physique']['Strength']
    lift = Fatal::Strength.lifting(strength)['dead_lift']
    character['carried_weight'] = lift * 0.6
    effective = Fatal::Rules.effective_agility(character)
    assert_equal (base['Dexterity']['Agility'] * Rational(85, 100)).truncate, effective
    assert_equal base, Fatal::Rules.adjusted_abilities(character)
    assert_equal [Fatal::CombatProfile.agility_armor_modifier(effective) + 10, 1].max, Fatal::CombatProfile.unarmored(character)
    definition = Fatal::SkillDefinition.catalog.fetch('balance')
    assert_equal Fatal::SkillModifier.for(effective), definition.base_modifier(character)
    character['carried_weight'] = lift * Rational(95, 100)
    assert_nil Fatal::Rules.effective_agility(character)
    assert_nil definition.base_modifier(character)
    assert_nil Fatal::CombatProfile.unarmored(character)
  end

  def test_worn_armor_affects_agility_and_conditional_stealth_checks
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['abilities']['Dexterity']['Agility'] = 103
    character['abilities']['Physique']['Strength'] = 160
    character = Fatal::SkillLedger.set_silence_rule(character, 'stationary')
    raw_abilities = Fatal::Rules.adjusted_abilities(character)
    helmet = { 'name' => 'Great helm', 'catalog_id' => 'armor_helm_great', 'quantity' => 1, 'weight' => 3, 'equipped' => true }
    worn = Fatal::Inventory.replace(character, [helmet])
    assert_equal raw_abilities, Fatal::Rules.adjusted_abilities(worn)
    assert_equal raw_abilities['Dexterity']['Agility'] - 1, Fatal::Rules.effective_agility(worn)
    balance = Fatal::SkillDefinition.catalog.fetch('balance')
    assert_equal Fatal::SkillModifier.for(Fatal::Rules.effective_agility(worn)), balance.base_modifier(worn)
    hide = Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch('hide'), initial_points: 5)
    silence = Fatal::Skill.new(definition: Fatal::SkillDefinition.catalog.fetch('silence'), initial_points: 5)
    assert_equal hide.total_modifier(worn) - 2, hide.total_modifier(worn, armor_applicable: true)
    assert_equal silence.total_modifier(worn) - 1, silence.total_modifier(worn, armor_applicable: true)
    assert_includes Fatal::Sheet.render(worn, locale: :en), 'If the armor penalty applies, modifier:'
    lift = Fatal::Strength.lifting(raw_abilities['Physique']['Strength'])['dead_lift']
    loaded = worn.merge('carried_weight' => lift * Rational(3, 5))
    assert_nil Fatal::Rules.effective_agility(loaded)
    assert_nil hide.total_modifier(loaded, armor_applicable: true)
    refute_nil silence.total_modifier(loaded, armor_applicable: true)
  end

  def test_inventory_totals_are_saved_as_carried_weight
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    items = [{ 'name' => 'Rope', 'quantity' => 2, 'weight' => 1.5 }, { 'name' => 'Knife', 'quantity' => 1, 'weight' => 2 }]
    saved = Fatal::Inventory.replace(character, items)
    assert_equal 5.0, saved['carried_weight']
    assert_equal items, JSON.parse(JSON.generate(saved))['inventory']
    assert Fatal::Rules.validate!(saved)
    assert_raises(Fatal::Error) { Fatal::Inventory.replace(character, [{ 'name' => 'Rope', 'quantity' => 0, 'weight' => 1 }]) }
  end

  def test_invalid_inventory_is_rejected_when_validating_a_saved_character
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    character['inventory'] = [{ 'name' => 'Rope', 'quantity' => -1, 'weight' => 2 }]
    error = assert_raises(Fatal::Error) { Fatal::Rules.validate!(JSON.parse(JSON.generate(character))) }
    assert_equal 'errors.invalid_inventory', error.key
  end

  def test_inventory_cost_handles_missing_and_invalid_prices
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    items = [{ 'name' => 'Rope', 'quantity' => 2, 'weight' => 10, 'price_sp' => 10 },
             { 'name' => 'Custom', 'quantity' => 1, 'weight' => 1 }]
    saved = Fatal::Inventory.replace(character, items)
    assert_equal 20, Fatal::Inventory.known_cost(items)
    assert_includes Fatal::Sheet.render(saved, locale: :en), 'Known item value: 20.00'
    assert_equal items, JSON.parse(JSON.generate(saved))['inventory']
    items.first['price_sp'] = -1
    assert_raises(Fatal::Error) { Fatal::Inventory.replace(character, items) }
  end

  def test_only_marked_purchases_change_the_starting_balance
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    items = [{ 'name' => 'Rope', 'quantity' => 2, 'weight' => 10, 'price_sp' => 3, 'purchased' => true },
             { 'name' => 'Gift', 'quantity' => 1, 'weight' => 1, 'price_sp' => 100 }]
    saved = Fatal::Inventory.replace(character, items)
    assert_equal 6, Fatal::Inventory.purchase_cost(items)
    assert_includes Fatal::Sheet.render(saved, locale: :en), 'Marked purchases: 6.00 silver'
    assert_equal saved, JSON.parse(JSON.generate(saved))
    items[0].delete('price_sp')
    assert_nil Fatal::Inventory.purchase_cost(items)
    assert_includes Fatal::Sheet.render(Fatal::Inventory.replace(character, items), locale: :en), 'Balance is unknown'
  end

  def test_purchase_warnings_preserve_unknown_prices_and_use_exact_arithmetic
    raw = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male', age_years: 25)
    raw['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 50, 'funds_rolls' => [1], 'birthplace_roll' => 1)
    raw['occupation'] = Fatal::Occupation.generate(raw, random: Random.new(1))
    items = [{ 'name' => 'A', 'quantity' => 3, 'weight' => 1, 'price_sp' => 0.1, 'purchased' => true },
             { 'name' => 'B', 'quantity' => 1, 'weight' => 1, 'price_sp' => 0.7, 'purchased' => true }]
    saved = Fatal::Inventory.replace(raw, items)
    before = JSON.generate(saved)
    ids = Fatal::Rules.domain_for(saved).pending_decisions.map(&:id)
    refute_includes ids, :inventory_budget_exceeded
    refute_includes ids, :inventory_price_pending
    assert_equal before, JSON.generate(saved)
    tiny = Fatal::Inventory.replace(raw, [{ 'name' => 'A', 'quantity' => 1, 'weight' => 1, 'price_sp' => 1, 'purchased' => true },
                                          { 'name' => 'B', 'quantity' => 1, 'weight' => 1, 'price_sp' => 1e-17, 'purchased' => true }])
    assert_equal Rational(-1, 100_000_000_000_000_000), Fatal::Rules.domain_for(tiny).wealth.remaining_funds_sp
    assert_includes Fatal::Rules.domain_for(tiny).pending_decisions.map(&:id), :inventory_budget_exceeded
    items << { 'name' => 'Unknown', 'quantity' => 1, 'weight' => 1, 'purchased' => true }
    uncertain = Fatal::Inventory.replace(raw, items)
    ids = Fatal::Rules.domain_for(uncertain).pending_decisions.map(&:id)
    assert_includes ids, :inventory_price_pending
    refute_includes ids, :inventory_budget_exceeded
    items.first['price_sp'] = 0.2
    excessive = Fatal::Inventory.replace(raw, items)
    decisions = Fatal::Rules.domain_for(excessive).pending_decisions
    assert_includes decisions.map(&:id), :inventory_budget_exceeded
    assert_equal :open_inventory, Fatal::Builder::DecisionGuide.route(decisions.find { |item| item.id == :inventory_budget_exceeded }).last
    assert_includes decisions.map(&:id), :inventory_price_pending
    legacy = excessive.merge('version' => 1)
    refute_includes Fatal::Rules.domain_for(legacy, validate: true).pending_decisions.map(&:id), :inventory_budget_exceeded
  end

  def test_catalog_weights_and_decimal_totals
    assert_equal 10, Fatal::Inventory.catalog.fetch('rope_50ft').fetch('weight')
    assert_equal 0.25, Fatal::Inventory.catalog.fetch('sack').fetch('weight')
    items = [{ 'name' => 'A', 'quantity' => 1, 'weight' => 0.1 }, { 'name' => 'B', 'quantity' => 1, 'weight' => 0.2 }]
    assert_equal 0.3, Fatal::Inventory.total(items)
    assert_nil Fatal::Movement.encumbrance(load: 0.3, dead_lift: 1.2)
  end

  def test_missile_equipment_uses_book_weights_prices_and_localized_names
    catalog = Fatal::Inventory.catalog
    assert_equal({ 'weight' => 2, 'price_sp' => 150, 'source_page' => 440, 'delivery_penalty' => 20,
                   'attack_type' => 'A', 'size_inches_rule' => '48', 'range_feet' => 60, 'damage_dice' => '1d12' }, catalog.fetch('missile_shortbow'))
    assert_equal({ 'weight' => 3, 'price_sp' => 20, 'source_page' => 440, 'delivery_penalty' => nil }, catalog.fetch('missile_bolts_20'))
    assert_nil catalog.fetch('missile_rock')['price_sp']
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    item = { 'name' => 'Shortbow', 'catalog_id' => 'missile_shortbow', 'quantity' => 2,
             'weight' => 2, 'price_sp' => 150, 'purchased' => true }
    saved = Fatal::Inventory.replace(character, [item])
    assert_equal 4, saved['carried_weight']
    assert_equal 300, Fatal::Inventory.purchase_cost(saved['inventory'])
    assert_includes Fatal::Sheet.render(saved, locale: :ru), 'Короткий лук'
    [:en, :ru].each do |locale|
      catalog.each_key do |id|
        label = Fatal::I18n.t(locale, "equipment.#{id}")
        assert_equal id, Fatal::Inventory.identify(label, locale: locale), "#{locale}: #{id}"
      end
    end
  end

  def test_shield_catalog_uses_book_values_and_racial_weight
    assert_equal 9, Fatal::Armor.catalog.values.count { |item| item['source_page'] == 457 && item['armor_bonus'] }
    shield = Fatal::Armor.catalog.fetch('armor_shield_heater_steel')
    assert_equal [100, 7, 25, -4, -4], shield.values_at('price_sp', 'weight', 'integrity_points', 'agility', 'hide')
    assert_equal [20, 15, 15, 15], shield.fetch('armor_bonus').values_at('brawling', 'hacking', 'pounding', 'stabbing')
    assert_equal Rational(469, 100), Fatal::Armor.weight_for('armor_shield_heater_steel', race: 'Elf, Light')
    assert_equal Rational(21, 2), Fatal::Armor.weight_for('armor_shield_heater_steel', race: 'Anakim')
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    item = { 'name' => 'Steel heater shield', 'catalog_id' => 'armor_shield_heater_steel', 'quantity' => 1,
             'weight' => 7, 'price_sp' => 100, 'purchased' => true }
    saved = Fatal::Inventory.replace(character, [item])
    assert_equal 7, saved['carried_weight']
    assert_equal 100, Fatal::Inventory.purchase_cost(saved['inventory'])
    sheet = Fatal::Sheet.render(saved, locale: :en)
    assert_includes sheet, 'B/H/P/S 20/15/15/15'
    assert_includes sheet, 'Coverage and use are not applied'
    assert_includes Fatal::Sheet.render(saved, locale: :ru), 'Стальной треугольный щит'
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(saved)))
  end

  def test_individual_armor_uses_source_values_and_marks_gauntlet_effect
    assert_equal 36, Fatal::Armor.catalog.values.count { |item| item['source_page'] == 456 && !item.key?('face_bonus') && item['weight'] }
    armor = Fatal::Armor.catalog.fetch('armor_chainmail_hauberk_4')
    assert_equal [1000, 30, 10, -2, -3, -4], armor.values_at('price_sp', 'weight', 'integrity_points', 'agility', 'hide', 'silence')
    assert_equal [12, 10, 8, 8], armor.fetch('armor_bonus').values_at('brawling', 'hacking', 'pounding', 'stabbing')
    assert_equal Rational(45, 2), Fatal::Armor.weight_for('armor_chainmail_hauberk_4', race: 'Dwarf, Mountain')
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    item = { 'name' => 'Gauntlets', 'catalog_id' => 'armor_gauntlets_clamshell', 'quantity' => 1, 'weight' => 1 }
    sheet = Fatal::Sheet.render(Fatal::Inventory.replace(character, [item]), locale: :en)
    assert_includes sheet, 'Hand-Eye Coordination while worn: -15'
    assert_includes sheet, 'Coverage and use are not applied'
  end

  def test_helmet_head_and_face_protection_remain_separate
    entries = Fatal::Armor.catalog.values.select { |item| item.key?('face_bonus') }
    assert_equal 12, entries.size
    helm = Fatal::Armor.catalog.fetch('armor_helm_conical_nasal')
    assert_equal [10, 5, 5, 10], helm['armor_bonus'].values_at('brawling', 'hacking', 'pounding', 'stabbing')
    assert_equal [1, 1, 1, nil], helm['face_bonus'].values_at('brawling', 'hacking', 'pounding', 'stabbing')
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    items = [{ 'name' => 'Helm', 'catalog_id' => 'armor_helm_conical_nasal', 'quantity' => 1, 'weight' => 2 },
             { 'name' => 'Great helm', 'catalog_id' => 'armor_helm_great', 'quantity' => 1, 'weight' => 3 }]
    sheet = Fatal::Sheet.render(Fatal::Inventory.replace(character, items), locale: :en)
    assert_includes sheet, 'Head B/H/P/S 10/5/5/10'
    assert_includes sheet, 'Face B/H/P/S 1/1/1/-'
    assert_includes sheet, 'Vision and Sound while worn: -10'
    assert_includes sheet, 'Coverage and use are not applied'
  end

  def test_equipped_helmet_calculates_head_and_face_before_proficiency
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['abilities']['Dexterity']['Agility'] = 100
    character['abilities']['Physique']['Strength'] = 100
    item = { 'name' => 'Helm', 'catalog_id' => 'armor_helm_conical_nasal', 'quantity' => 1, 'weight' => 2, 'equipped' => true }
    saved = Fatal::Inventory.replace(character, [item])
    domain = Fatal::Domain::Character.from(saved)
    base = domain.combat.unarmored_defense
    protection = domain.combat.head_protection
    assert_equal base + 10, protection['head']['brawling']
    assert_equal base + 1, protection['face']['brawling']
    assert_nil protection['face']['stabbing']
    assert_includes Fatal::Sheet.render(saved, locale: :en), 'Face CA before proficiency'
    assert_equal protection, Fatal::Domain::Character.from(JSON.parse(JSON.generate(saved))).combat.head_protection
    coif = { 'name' => 'Coif', 'catalog_id' => 'armor_chainmail_coif_4', 'quantity' => 1, 'weight' => 5, 'equipped' => true }
    layered = Fatal::Inventory.replace(character, [item, coif])
    layered_base = Fatal::Domain::Character.from(layered).combat.unarmored_defense
    layered_protection = Fatal::Domain::Character.from(layered).combat.head_protection
    assert_equal layered_base + 22, layered_protection['head']['brawling']
    assert_equal layered_base + 1, layered_protection['face']['brawling']
    heavy_helm = { 'name' => 'Great helm', 'catalog_id' => 'armor_helm_great', 'quantity' => 1, 'weight' => 3, 'equipped' => true }
    overloaded = Fatal::Inventory.replace(character, [heavy_helm]).merge('carried_weight' => 1_000_000)
    assert_nil Fatal::Domain::Character.from(overloaded).combat.head_protection['head']['brawling']
    item['equipped'] = false
    assert_nil Fatal::Domain::Character.from(Fatal::Inventory.replace(character, [item])).combat.head_protection
    item.merge!('catalog_id' => 'armor_shield_heater_steel', 'equipped' => true)
    assert_raises(Fatal::Error) { Fatal::Inventory.replace(character, [item]) }
  end

  def test_equipped_torso_armor_only_protects_documented_zones
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['abilities']['Dexterity']['Agility'] = 100
    character['abilities']['Physique']['Strength'] = 100
    item = { 'name' => 'Gambeson', 'catalog_id' => 'armor_gambeson', 'quantity' => 1, 'weight' => 2, 'equipped' => true }
    saved = Fatal::Inventory.replace(character, [item])
    domain = Fatal::Domain::Character.from(saved)
    protection = domain.combat.zonal_protection
    base = domain.combat.unarmored_defense
    assert_equal base + 3, protection['upper_torso']['brawling']
    assert_equal base + 2, protection['groin']['stabbing']
    assert_equal base + 3, protection['left_upper_arm']['hacking']
    assert_equal base, protection['left_lower_arm']['hacking']
    assert_includes protection['covered_zones'], 'upper_torso'
    refute_includes protection['covered_zones'], 'left_lower_arm'
    assert_includes Fatal::Sheet.render(saved, locale: :en), 'upper torso CA before proficiency'
    assert_equal protection, Fatal::Domain::Character.from(JSON.parse(JSON.generate(saved))).combat.zonal_protection
    assert_equal 461, Fatal::Armor.catalog.fetch('armor_gambeson')['coverage_page']
  end

  def test_sided_armor_respects_quantity_and_arm_exclusivity
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['abilities']['Dexterity']['Agility'] = 100
    character['abilities']['Physique']['Strength'] = 160
    arm = { 'name' => 'Articulated arm', 'catalog_id' => 'armor_articulated_arms', 'quantity' => 1,
            'weight' => 2, 'equipped' => true, 'equipped_side' => 'left' }
    saved = Fatal::Inventory.replace(character, [arm])
    protection = Fatal::Domain::Character.from(saved).combat.zonal_protection
    assert_equal 20, protection['left_lower_arm']['brawling'] - protection['right_lower_arm']['brawling']
    assert_equal(-1, protection['agility_penalty'])
    assert_includes Fatal::Sheet.render(saved, locale: :en), 'Worn side: Left'
    assert_equal protection, Fatal::Domain::Character.from(JSON.parse(JSON.generate(saved))).combat.zonal_protection
    arm['equipped_side'] = 'both'
    assert_raises(Fatal::Error) { Fatal::Inventory.replace(character, [arm]) }
    arm['quantity'] = 2
    both = Fatal::Inventory.replace(character, [arm])
    assert_equal(-2, Fatal::Domain::Character.from(both).combat.zonal_protection['agility_penalty'])
    arm['quantity'] = 1
    arm['equipped_side'] = 'left'
    bracer = { 'name' => 'Steel bracer', 'catalog_id' => 'armor_bracers_steel', 'quantity' => 1,
               'weight' => 1, 'equipped' => true, 'equipped_side' => 'left' }
    assert_raises(Fatal::Error) { Fatal::Inventory.replace(character, [arm, bracer]) }
    bracer['equipped_side'] = 'right'
    assert Fatal::Rules.validate!(Fatal::Inventory.replace(character, [arm, bracer]))
    bracer.delete('equipped_side')
    assert_raises(Fatal::Error) { Fatal::Inventory.replace(character, [bracer]) }
  end

  def test_held_shield_only_adds_front_protection_on_selected_side
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['abilities']['Dexterity']['Agility'] = 100
    character['abilities']['Physique']['Strength'] = 160
    shield = { 'name' => 'Heater shield', 'catalog_id' => 'armor_shield_heater_steel', 'quantity' => 1,
               'weight' => 7, 'equipped' => true, 'equipped_side' => 'left' }
    saved = Fatal::Inventory.replace(character, [shield])
    protection = Fatal::Domain::Character.from(saved).combat.zonal_protection
    assert_equal 20, protection['front']['left_hand']['brawling'] - protection['left_hand']['brawling']
    assert_equal protection['right_hand'], protection['front']['right_hand']
    assert_equal 15, protection['front']['upper_torso']['hacking'] - protection['upper_torso']['hacking']
    refute_includes protection['front_covered_zones'], 'head'
    assert_includes Fatal::Sheet.render(saved, locale: :en), 'CA from the front, on the shielded side'
    assert_equal protection, Fatal::Domain::Character.from(JSON.parse(JSON.generate(saved))).combat.zonal_protection
    shield['equipped_side'] = 'both'
    shield['quantity'] = 2
    assert_raises(Fatal::Error) { Fatal::Inventory.replace(character, [shield]) }
  end

  def test_redirected_shield_records_explicit_coverage_ruling
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['abilities']['Dexterity']['Agility'] = 100
    character['abilities']['Physique']['Strength'] = 160
    shield = { 'name' => 'Buckler', 'catalog_id' => 'armor_buckler_steel', 'quantity' => 1,
               'weight' => 3, 'equipped' => true, 'equipped_side' => 'left',
               'shield_target' => 'head', 'shield_mode' => 'replace' }
    saved = Fatal::Inventory.replace(character, [shield])
    result = Fatal::Domain::Character.from(saved).combat.zonal_protection
    assert_equal 20, result['front']['head']['brawling'] - result['head']['brawling']
    assert_equal result['left_lower_arm'], result['front']['left_lower_arm']
    assert_includes Fatal::Sheet.render(saved, locale: :en), 'Directed to Head; Aedile interpretation: Replace'
    shield['shield_mode'] = 'additional'
    updated = Fatal::Inventory.replace(character, [shield])
    result = Fatal::Domain::Character.from(updated).combat.zonal_protection
    assert_equal 20, result['front']['head']['brawling'] - result['head']['brawling']
    assert_equal 20, result['front']['left_lower_arm']['brawling'] - result['left_lower_arm']['brawling']
    assert_equal updated, JSON.parse(JSON.generate(updated))
    shield.delete('shield_mode')
    assert_raises(Fatal::Error) { Fatal::Inventory.replace(character, [shield]) }
    shield['shield_mode'] = 'additional'
    shield['shield_target'] = 'invalid'
    assert_raises(Fatal::Error) { Fatal::Inventory.replace(character, [shield]) }
  end

  def test_boots_and_chausses_cover_the_documented_leg_zones
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 25
    character['skill_point_rolls'] = Array.new(25, 1)
    character['occupation_percent_rolls'] = Array.new(25, 50)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    character['abilities']['Dexterity']['Agility'] = 100
    character['abilities']['Physique']['Strength'] = 160
    boots = { 'name' => 'Knee boots', 'catalog_id' => 'armor_boots_knee', 'quantity' => 1, 'weight' => 4, 'equipped' => true }
    saved = Fatal::Inventory.replace(character, [boots])
    domain = Fatal::Domain::Character.from(saved)
    result = domain.combat.zonal_protection
    base = domain.combat.unarmored_defense
    assert_equal base + 10, result['left_foot']['brawling']
    assert_equal base + 5, result['right_lower_leg']['hacking']
    assert_equal base, result['right_upper_leg']['brawling']
    assert_includes Fatal::Sheet.render(saved, locale: :en), 'left foot CA before proficiency'
    assert_equal result, Fatal::Domain::Character.from(JSON.parse(JSON.generate(saved))).combat.zonal_protection
    boots['equipped_side'] = 'left'
    assert_raises(Fatal::Error) { Fatal::Inventory.replace(character, [boots]) }
    assert_equal %w[left_foot right_foot left_lower_leg right_lower_leg left_upper_leg right_upper_leg],
                 Fatal::Armor.catalog.fetch('armor_chainmail_chausses_4')['coverage']
  end

  def test_suits_use_component_references_and_unknown_weights_remain_unresolved
    suits = Fatal::Armor.catalog.values.select { |item| item['component_note'] }
    assert_equal 5, suits.size
    suit = Fatal::Armor.catalog.fetch('armor_platemail_ceremonial')
    assert_nil suit['armor_bonus']
    assert_nil suit['integrity_points']
    assert_equal [1_000_000, 65, -10, -15, -25, 99], suit.values_at('price_sp', 'weight', 'agility', 'hide', 'silence', 'fit_percent')
    assert_nil Fatal::Armor.weight_for('armor_arming_cap', race: 'Human')
    refute Fatal::Inventory.catalog.key?('armor_arming_cap')
    refute Fatal::Inventory.catalog.key?('armor_bracers_leather')
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    item = { 'name' => 'Ceremonial armor', 'catalog_id' => 'armor_platemail_ceremonial', 'quantity' => 1, 'weight' => 65 }
    saved = Fatal::Inventory.replace(character, [item])
    sheet = Fatal::Sheet.render(saved, locale: :en)
    assert_includes sheet, 'Armor bonuses and IP depend on components; not applied'
    assert_includes sheet, 'at least 99% similarity'
    assert_includes sheet, 'bell-cuffed gauntlets'
    assert_includes Fatal::Sheet.render(saved, locale: :ru), 'Парадный латный комплект'
    assert Fatal::Rules.validate!(JSON.parse(JSON.generate(saved)))
  end

  def test_catalog_inventory_names_follow_locale_and_custom_names_are_preserved
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    items = [{ 'name' => 'Rope, 50 feet', 'catalog_id' => 'rope_50ft', 'quantity' => 1, 'weight' => 10 },
             { 'name' => 'My rope', 'quantity' => 1, 'weight' => 1 }]
    saved = Fatal::Inventory.replace(character, items)
    assert_includes Fatal::Sheet.render(saved, locale: :en), 'Rope, 50 feet'
    assert_includes Fatal::Sheet.render(saved, locale: :ru), 'Верёвка, 50 футов'
    assert_includes Fatal::Sheet.render(saved, locale: :ru), 'My rope'
    assert_equal 'rope_50ft', Fatal::Inventory.identify('Верёвка, 50 футов', locale: :ru)
    assert_nil Fatal::Inventory.identify('My rope', locale: :en)
    items.first['catalog_id'] = 'missing'
    assert_raises(Fatal::Error) { Fatal::Inventory.replace(character, items) }
  end

  def test_weapon_inventory_entries_use_the_melee_reference
    entry = Fatal::Inventory.catalog.fetch('weapon_sword_broad')
    weapon = Fatal::WeaponTraining.melee_catalog.fetch('sword_broad')
    assert_equal weapon['weight'], entry['weight']
    assert_equal weapon['price_sp'], entry['price_sp']
    assert_nil Fatal::Inventory.catalog.fetch('weapon_club')['price_sp']
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    items = [{ 'name' => 'Broadsword', 'catalog_id' => 'weapon_sword_broad', 'quantity' => 2,
               'weight' => entry['weight'], 'price_sp' => entry['price_sp'], 'purchased' => true }]
    saved = Fatal::Inventory.replace(character, items)
    assert_equal 6, saved['carried_weight']
    assert_equal 100, Fatal::Inventory.purchase_cost(items)
    assert_includes Fatal::Sheet.render(saved, locale: :ru), 'Широкий меч'
  end

  def test_equipment_catalog_has_localized_names_and_valid_prices
    Fatal::Inventory.catalog.each do |id, item|
      assert_operator item.fetch('weight'), :>=, 0
      assert_operator item.fetch('price_sp'), :>=, 0 unless item['price_sp'].nil?
      %w[en ru].each do |locale|
        refute_equal "equipment.#{id}", Fatal::I18n.t(locale, "equipment.#{id}")
      end
    end
  end

  def test_sheet_displays_movement_for_current_height
    character = Fatal::Rules::Generator.new(random: Random.new(4)).generate(name: '', race: 'Human', gender: 'Male')
    assert_includes Fatal::Sheet.render(character, locale: :en), 'Unencumbered movement'
    assert_includes Fatal::Sheet.render(character, locale: :ru), 'Движение без нагрузки'
  end
end

