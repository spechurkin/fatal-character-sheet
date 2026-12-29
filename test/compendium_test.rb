# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/fatal/sheet'

class CompendiumTest < Minitest::Test
  def setup
    @index = Fatal::Compendium::Index.new
  end

  def test_search_filter_sort_and_localization
    all_en = @index.entries(locale: :en)
    assert all_en.any? { |e| e.kind == :races }
    assert all_en.any? { |e| e.kind == :skills }
    assert all_en.any? { |e| e.kind == :occupations }
    assert all_en.any? { |e| e.kind == :weapons_melee }
    assert all_en.any? { |e| e.kind == :armor }
    assert all_en.any? { |e| e.kind == :spells }
    assert all_en.any? { |e| e.kind == :ingredients }

    ru_matches = @index.search(query: 'Кузнец', kind: :occupations, locale: :ru)
    assert ru_matches.any? { |e| e.id == 'blacksmith' }

    ru_spells = @index.search(query: 'Призыв тумана', kind: :spells, locale: :ru)
    assert ru_spells.any? { |e| e.id == 'Call Fog' && e.name == 'Призыв тумана' }

    ru_ceremonial = @index.search(query: 'церемониальная', kind: :spells, locale: :ru)
    assert ru_ceremonial.any? { |e| e.id == 'Evil Sleep I' }

    page_filtered = @index.search(kind: :skills, page: 318, sort_by: :page, locale: :en)
    refute_empty page_filtered
    assert page_filtered.all? { |e| e.source_page == 318 }
  end

  def test_adult_gate_filters_default_views_and_always_hides_out_of_scope
    safe_spells = @index.search(kind: :spells, locale: :en)
    adult_spells = @index.search(kind: :spells, locale: :en, adult: true)
    assert_equal 10, adult_spells.size - safe_spells.size
    refute safe_spells.any? { |e| e.tags.include?('adult') }
    assert_nil @index.find(kind: :spells, id: 'Develop Breasts', locale: :en)
    refute_nil @index.find(kind: :spells, id: 'Develop Breasts', locale: :en, adult: true)
    assert_equal({}, @index.references_for(kind: :spells, id: 'Develop Breasts'))
    assert_equal 'chaos', @index.references_for(kind: :spells, id: 'Develop Breasts', adult: true)['magic']

    safe_traits = @index.search(kind: :anakim_traits, locale: :en)
    adult_traits = @index.search(kind: :anakim_traits, locale: :en, adult: true)
    assert_equal 4, adult_traits.size - safe_traits.size
    %w[anakim_trait_001 anakim_trait_024 anakim_trait_025 anakim_trait_040].each do |id|
      assert_nil @index.find(kind: :anakim_traits, id: id)
      refute_nil @index.find(kind: :anakim_traits, id: id, adult: true)
    end
    %w[anakim_trait_003 anakim_trait_014].each do |id|
      assert_nil @index.find(kind: :anakim_traits, id: id, adult: true)
    end

    safe_entries = @index.entries(locale: :en)
    refute safe_entries.any? { |e| e.tags.include?('adult') }
    assert_nil @index.find(kind: :phobias, id: 'agraphobia', adult: true)
    assert_nil @index.find(kind: :ingredients, id: '1313', adult: true)
    assert_nil @index.find(kind: :ingredients, id: '1388', adult: true)
    assert_nil @index.find(kind: :ingredients, id: '1556', adult: true)
    assert_nil @index.find(kind: :ingredients, id: '1663')
    refute_nil @index.find(kind: :ingredients, id: '1663', adult: true)
    %w[873 1078 1079 1185 1243 1578 1714 1902 1903 321 955 1576 1590].each do |id|
      assert_nil @index.find(kind: :ingredients, id: id), "expected ingredient #{id} hidden when adult: false"
      refute_nil @index.find(kind: :ingredients, id: id, adult: true), "expected ingredient #{id} visible when adult: true"
    end
    assert_equal({}, @index.references_for(kind: :spells, id: 'Develop Breasts', adult: false))
    refute_nil @index.find(kind: :ingredients, id: '1501')
    refute_nil @index.find(kind: :ingredients, id: '1502')
  end

  def test_all_adult_catalog_categories_and_out_of_scope_counts
    safe = @index.entries(locale: :en)
    full = @index.entries(locale: :en, adult: true)

    expected_occ = Fatal::Occupation.data.fetch('names').keys.count do |id|
      profile = Fatal::OccupationProfiles.for(id)
      profile && profile['adult']
    end
    assert_equal expected_occ, full.count { |e| e.kind == :occupations } - safe.count { |e| e.kind == :occupations }

    expected_phobias = Fatal::Phobias.catalog.count { |_id, spec| spec['adult'] && !spec['out_of_scope'] }
    assert_equal expected_phobias, full.count { |e| e.kind == :phobias } - safe.count { |e| e.kind == :phobias }
    Fatal::Phobias.catalog.each do |id, spec|
      assert_nil @index.find(kind: :phobias, id: id, adult: true) if spec['out_of_scope']
    end

    expected_rme = Fatal::RandomMagicalEffects.catalog.count { |_id, entry| entry['adult'] && !entry['out_of_scope'] }
    assert_equal expected_rme, full.count { |e| e.kind == :random_magical_effects } - safe.count { |e| e.kind == :random_magical_effects }
    Fatal::RandomMagicalEffects.catalog.each do |id, entry|
      assert_nil @index.find(kind: :random_magical_effects, id: id.to_s, adult: true) if entry['out_of_scope']
    end

    Fatal::Compendium::Index::OUT_OF_SCOPE_INGREDIENTS.each do |id|
      assert_nil @index.find(kind: :ingredients, id: id, adult: true), "OOS ingredient #{id} leaked"
    end
    assert_operator full.count { |e| e.kind == :ingredients }, :>, safe.count { |e| e.kind == :ingredients }
  end

  def test_empty_and_regex_metacharacter_queries_do_not_raise
    expected_total = @index.entries(locale: :en).size
    ['', '   ', "\t\n"].each do |blank|
      assert_equal expected_total, @index.search(query: blank, locale: :en).size
    end
    ['[', '(', '.*', '\\', 'a+b', '(foo|bar)?', '^$'].each do |needle|
      results = @index.search(query: needle, locale: :en)
      assert_kind_of Array, results
      refute results.any? { |e| e.tags.include?('adult') }
    end
  end

  def test_cross_references_between_occupations_and_skills
    occ_refs = @index.references_for(kind: :occupations, id: 'blacksmith')
    assert_equal 5, occ_refs.fetch('skill_bonuses').fetch('blacksmithing')

    skill_refs = @index.references_for(kind: :skills, id: 'blacksmithing')
    assert_includes skill_refs.fetch('granted_by_occupations'), 'blacksmith'
    assert_equal %w[Strength Spatial], skill_refs.fetch('abilities')
  end

  def test_missing_or_corrupt_json_catalog_raises_fatal_error
    Dir.mktmpdir('fatal-compendium-test-', Dir.pwd) do |dir|
      missing = Fatal::Compendium::Index.new(common_path: File.join(dir, 'absent.json'))
      error = assert_raises(Fatal::Error) { missing.entries(locale: :en) }
      assert_equal 'errors.catalog_missing', error.key
      assert_equal 'absent.json', error.details[:path]
      refute_includes error.details[:path], dir

      corrupt_path = File.join(dir, 'broken.json')
      File.write(corrupt_path, '{not json', encoding: 'UTF-8')
      corrupt = Fatal::Compendium::Index.new(ingredients_path: corrupt_path)
      error = assert_raises(Fatal::Error) { corrupt.entries(locale: :en) }
      assert_equal 'errors.catalog_missing', error.key
      assert_equal 'broken.json', error.details[:path]
    end
  end
end
