# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/rules'

class OccupationProfilesTest < Minitest::Test
  def test_all_164_occupations_have_verified_source_pages_and_adult_gate
    assert_equal 164, Fatal::OccupationProfiles.catalog.size
    Fatal::OccupationProfiles.catalog.each do |id, profile|
      assert_kind_of Integer, profile['source_page'], id
      assert profile['source_page'] >= 207, id
    end

    %w[whore brotheler courtesan wench].each do |id|
      assert Fatal::OccupationProfiles.adult?(id)
      assert Fatal::OccupationProfiles.for(id)['adult']
    end
    refute Fatal::OccupationProfiles.adult?('blacksmith')
    assert_equal '4 s.p.', Fatal::OccupationProfiles.daily_wages('artist')
    assert_equal 3, Fatal::OccupationProfiles.estimate_level(10)
  end
end
