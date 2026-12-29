# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/fatal/rules'

class AdvancementCampaignWorkspaceTest < Minitest::Test
  def test_advancement_session_bonus_level_up_and_dual_occupation
    assert_equal 1, Fatal::Advancement.initial_level_for_experience(0)
    assert_equal 3, Fatal::Advancement.initial_level_for_experience(9)

    reward = Fatal::Advancement.session_bonus(base_bp: 1000, cohesiveness_pct: 50, task_pct: 25, odds_pct: 20, creativity_pct: 10)
    assert_equal 250, reward.cohesiveness
    assert_equal 250, reward.task_performance
    assert_equal 100, reward.insurmountable_odds
    assert_equal 100, reward.creativity
    assert_equal 700, reward.total_ap

    char = (1..20).lazy.map do |s|
      Fatal::Rules::Generator.new(random: Random.new(s)).generate(name: 'Adv', race: 'Human', gender: 'Male', age_years: 10)
    end.find { |c| Fatal::Occupation.mode(c) == 'choice' }
    char = char.merge('occupation' => { 'roll' => nil, 'choice' => 'armorer' })
    engine = Fatal::Core::DiceEngine.new(random: Random.new(13))
    leveled = Fatal::Advancement.advance_level(char, ap_gained: reward.total_ap, dice_engine: engine)
    assert_equal 2, leveled['advancement']['level']
    assert_equal 700, leveled['advancement']['ap']
    assert leveled['advancement']['unspent_sp'].between?(1, 10)
    assert_equal 2, leveled['advancement']['occupations']['armorer']

    dual = Fatal::Advancement.add_occupation(leveled, new_occupation_id: 'baker')
    assert_equal 1, dual['advancement']['occupations']['baker']
  end

  def test_aedile_tools_campaign_and_workspace_store
    engine = Fatal::Core::DiceEngine.new(random: Random.new(21))
    assert_equal 100, Fatal::AedileTools.quick_ability_score(mode: :fixed_100, dice_engine: engine)
    assert Fatal::AedileTools.quick_ability_score(mode: :average, dice_engine: engine).between?(91, 109)
    assert Fatal::AedileTools.quick_ability_score(mode: :wide, dice_engine: engine).between?(51, 150)

    batch = Fatal::AedileTools.generate_npc_batch(count: 3, race: 'Human', gender: 'Male', seed: 100)
    assert_equal 3, batch.size
    assert_includes [true, false], Fatal::AedileTools.powerless?(batch.first)

    Dir.mktmpdir do |dir|
      store = Fatal::Persistence::WorkspaceStore.new(dir)
      store.save_character('hero_1', batch.first)
      store.save_character('hero_1', batch.first) # triggers rolling .bak
      assert_equal ['hero_1'], store.list_characters
      loaded = store.load_character('hero_1')
      assert_equal batch.first['name'], loaded.name

      camp = Fatal::Campaign::CampaignState.new(id: 'camp_1', name: 'Valerion')
                                           .add_party_member('hero_1')
                                           .advance_time(hours: 2)
                                           .log_treasure({ 'sp' => 50 })
      store.save_campaign(camp)
      assert_equal ['camp_1'], store.list_campaigns
      loaded_camp = store.load_campaign('camp_1')
      assert_equal ['hero_1'], loaded_camp.party_ids
      assert_equal 2, loaded_camp.world_clock.elapsed_hours

      neg_reward = Fatal::Advancement.session_bonus(base_bp: 1000, cohesiveness_pct: -50, task_pct: -10)
      assert_equal 0, neg_reward.total_ap

      rs = Fatal::Core::RuleSettings.new(coin_weight_policy: :eighth_ounce_128_per_lb, calendar_month_days: :fixed_28)
      store.save_rule_settings(rs)
      reloaded_rs = store.load_rule_settings
      assert_equal :eighth_ounce_128_per_lb, reloaded_rs.coin_weight_policy
      assert_equal :fixed_28, reloaded_rs.calendar_month_days

      assert_raises(Fatal::Error) { store.delete_character('../escape') }
      store.delete_character('hero_1')
      assert_equal [], store.list_characters
    end
  end
end
