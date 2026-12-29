# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class SocialRulesTest < Minitest::Test
  def test_offspring_inheritance_demographics_and_crime_severity
    child = Fatal::SocialRules.offspring_inherit(mother_value: 100, father_value: 120, random: Random.new(3))
    assert_equal 110, child['basis']
    assert_includes 1..100, child['roll']
    assert_equal 157, child['source_page']

    assert_equal 95, Fatal::SocialRules.percentile_for_level(race: 'Human', level: 7)
    assert_equal 90, Fatal::SocialRules.percentile_for_level(race: 'Bugbear', level: 9)
    lvl = Fatal::SocialRules.roll_npc_level(race: 'Human', random: Random.new(8))
    assert_includes 1..20, lvl

    assert_equal 10, Fatal::SocialRules.crime_severity(crime_id: 'treason', society: 'Human')
    assert_equal 1, Fatal::SocialRules.crime_severity(crime_id: 'slander', society: 'Elf, Light')
    assert_nil Fatal::SocialRules.crime_severity(crime_id: 'gambling', society: 'Bugbear')
  end
end
