# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/fatal/sheet'

class CharacterDetailsTest < Minitest::Test
  def setup
    @character = Fatal::Rules::Generator.new(random: Random.new(25)).generate(name: 'Test', race: 'Human', gender: 'Male')
  end

  def test_identity_fields_survive_round_trip_and_render_in_both_locales
    values = { 'player_name' => ' Player ', 'homeland' => ' North ', 'religion' => ' Faith ', 'notes' => "Line 1\r\nLine 2" }
    updated = Fatal::CharacterDetails.update(@character, values)
    refute @character.key?('character_details')
    assert_equal 'Player', updated['character_details']['player_name']
    assert_equal "Line 1\nLine 2", updated['character_details']['notes']
    restored = JSON.parse(JSON.generate(updated))
    assert Fatal::Rules.validate!(restored)
    assert_includes Fatal::Sheet.render(restored, locale: :en), 'Homeland: North'
    assert_includes Fatal::Sheet.render(restored, locale: :ru), 'Религия: Faith'
    assert_equal @character['ability_rolls'], restored['ability_rolls']
  end

  def test_invalid_details_are_rejected_without_affecting_legacy_characters
    assert Fatal::Rules.validate!(@character)
    legacy = Fatal::CharacterDetails.update(@character.merge('version' => 1), { 'player_name' => 'Player' })
    assert_equal 1, Fatal::Rules.validate!(JSON.parse(JSON.generate(legacy)))['version']
    assert_equal 'errors.invalid_character_details', assert_raises(Fatal::Error) { Fatal::CharacterDetails.update(@character, { 'player_name' => "bad\u0000" }) }.key
    assert_raises(Fatal::Error) { Fatal::CharacterDetails.update(@character, { 'homeland' => 'x' * 101 }) }
    assert_raises(Fatal::Error) { Fatal::Rules.validate!(@character.merge('character_details' => { 'unknown' => 'x' })) }
    assert_empty Fatal::CharacterDetails.update(@character, { 'notes' => '  ' })['character_details']
  end
end
