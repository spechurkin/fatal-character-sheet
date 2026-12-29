# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/fatal/rules'
require_relative '../lib/fatal/export/printable_html'

class LifecycleE2ETest < Minitest::Test
  def test_full_character_lifecycle_generation_through_campaign_save
    # 1. Generate via Factory (hybrid mode)
    domain = Fatal::Builder::CharacterFactory.create(
      mode: :hybrid,
      seed: 101,
      name: 'Valerius',
      race: 'Human',
      gender: 'Male',
      age_years: 10,
      abilities: { 'Physique' => { 'Health' => 115 } }
    )
    assert_equal 115, domain.abilities.base_scores.fetch('Physique').fetch('Health')
    char = domain.to_h

    # 2. Treasure & Purse
    char = Fatal::Combat::Treasure.credit_purse(char, { 'gold' => 5, 'silver' => 30 })
    assert_equal 6, char['purse']['gp']
    assert_equal 10, char['purse']['sp']

    # 3. Combat & Wounds & Corrosive
    enemy = Fatal::Rules::Generator.new(random: Random.new(202)).generate(name: 'Raider', race: 'Human', gender: 'Male', age_years: 22)
    tracker = Fatal::Combat::CombatTracker.new
                                          .add_combatant(id: 'pc', character: char, role: :pc, initiative: 55)
                                          .add_combatant(id: 'npc', character: enemy, role: :enemy, initiative: 30)
    base = Fatal::CombatProfile.unarmored(enemy)
    tracker, atk_res = tracker.resolve_attack(attacker_id: 'pc', defender_id: 'npc', zone: 'upper_torso', type: 'hacking', natural: 18, total: base + 10, damage: 5)
    assert_equal 'hit', atk_res.outcome

    # 4. WorldClock advance & Healing herb
    herb = Fatal::Alchemy::NaturalSubstances.apply_herb('willow')
    assert_equal 1, herb['heal_lp_per_wound']
    clock_res = Fatal::Time::WorldClock.new.advance(days: 1, character: tracker.find_combatant('npc').character.to_h, stabilized: true)
    assert_equal 1, clock_res.days_crossed

    # 5. Advancement & Export & WorkspaceStore persistence
    char = Fatal::Advancement.advance_level(char, ap_gained: 600, dice_engine: Fatal::Core::DiceEngine.new(seed: 12))
    html = Fatal::Export::PrintableHTML.render(char, locale: :en)
    assert_includes html, 'Valerius'
    assert_includes html, '6 gp'

    Dir.mktmpdir do |dir|
      store = Fatal::Persistence::WorkspaceStore.new(dir)
      store.save_character('valerius', char)
      reloaded = store.load_character('valerius')
      assert_equal 'Valerius', reloaded.name
      assert_equal 2, reloaded.raw_data['advancement']['level']
    end
  end
end
