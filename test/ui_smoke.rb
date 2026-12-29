# frozen_string_literal: true

# Run with JRuby, JRubyFX and JavaFX on the classpath; requires a graphical session.
require_relative '../bin/fatal'
require 'tempfile'

java_import javafx.application.Platform
java_import javafx.stage.Stage
java_import java.util.concurrent.CountDownLatch
java_import java.util.concurrent.TimeUnit

finished = CountDownLatch.new(1)
failure = nil
Platform.run_later do
  stage = nil
  begin
    app = FatalApplication.new
    stage = Stage.new
    app.start(stage)
    raise 'stage icons missing' if stage.icons.empty?
    raise 'brand icon missing' unless stage.scene.lookup('#hero-brand-icon')
    empty_card = stage.scene.lookup('#dashboard-empty-state')
    raise 'dashboard empty state missing before character' unless empty_card && empty_card.visible?
    app.instance_variable_get(:@language).selection_model.select(app.instance_variable_get(:@locale_keys).index('en'))
    app.instance_variable_get(:@creation_age).text = '25'
    app.instance_variable_get(:@language).selection_model.select(app.instance_variable_get(:@locale_keys).index('ru'))
    raise 'creation age lost on locale switch' unless app.instance_variable_get(:@creation_age).text == '25'
    app.instance_variable_get(:@language).selection_model.select(app.instance_variable_get(:@locale_keys).index('en'))
    app.instance_variable_get(:@gender).selection_model.select(app.instance_variable_get(:@gender_keys).index('Random'))
    app.send(:generate_character)
    generated = app.instance_variable_get(:@character)
    raise 'random gender roll missing' unless generated['gender_roll'].is_a?(Integer)
    raise 'chosen age not used' unless generated['age']['years'] == 25 && generated['age_choice'] == 25
    app.instance_variable_get(:@creation_age).text = ''
    raise 'random gender did not match roll' unless Fatal::Rules.gender_for_roll(generated['race'], generated['gender_roll']) == generated['gender']
    Dir.mktmpdir('fatal-html-ui-', Dir.pwd) do |directory|
      html_path = File.join(directory, 'sheet.html')
      app.define_singleton_method(:choose_file) { |*_, **_| Struct.new(:path).new(html_path) }
      stage.scene.lookup('#export-html-button').fire
      app.singleton_class.remove_method(:choose_file)
      html = File.read(html_path, encoding: 'UTF-8')
      raise 'printable HTML export missing' unless html.include?('<html lang="en">') && html.include?('@media print')
    end
    pdfbox_loaded = begin
                      %w[org.apache.pdfbox.Loader org.apache.pdfbox.io.RandomAccessReadBuffer org.apache.fontbox.ttf.TTFParser org.apache.commons.logging.LogFactory].each do |name|
                        Java::JavaLang::Class.for_name(name)
                      end
                      true
                    rescue Java::JavaLang::ClassNotFoundException, Java::JavaLang::LinkageError
                      false
                    end
    pdf_font = ENV['FATAL_PDFBOX_TEST_FONT'] || app.send(:resolve_pdf_font)
    if pdfbox_loaded && pdf_font && File.file?(pdf_font)
      orig_pdf_font = ENV['FATAL_PDF_FONT']
      orig_pdf_template = ENV['FATAL_PDF_TEMPLATE']
      begin
        adult = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'PDF test', race: 'Human', gender: 'Female', age_years: 25)
        adult['character_details'] = { 'homeland' => 'A' * 100 }
        app.instance_variable_set(:@character, adult)
        app.instance_variable_get(:@name).text = 'PDF test'
        ENV['FATAL_PDF_FONT'] = pdf_font
        ENV['FATAL_PDF_TEMPLATE'] = File.expand_path('../source/F.A.T.A.L. - Character Sheet.pdf', __dir__)
        Dir.mktmpdir('fatal-pdf-ui-', Dir.pwd) do |directory|
          pdf_path = File.join(directory, 'sheet.pdf')
          app.define_singleton_method(:choose_file) { |*_, **_| Struct.new(:path).new(pdf_path) }
          app.define_singleton_method(:show_pdf_warnings) { |issues| @pdf_test_issues = issues }
          stage.scene.lookup('#export-pdf-button').fire
          app.singleton_class.remove_method(:choose_file)
          app.singleton_class.remove_method(:show_pdf_warnings)
          raise 'PDF export missing' unless File.binread(pdf_path).start_with?('%PDF-')
          raise 'PDF warnings missing' unless app.instance_variable_get(:@pdf_test_issues).any? { |issue| issue['field'] == 'homeland' && issue['reason'] == 'overflow' }
          ENV['FATAL_PDF_TEMPLATE'] = File.join(directory, 'missing.pdf')
          app.define_singleton_method(:error) { |exception| @pdf_test_error = exception }
          app.define_singleton_method(:choose_file) { |*_, **_| raise 'missing template must be detected before choosing a destination' }
          stage.scene.lookup('#export-pdf-button').fire
          app.singleton_class.remove_method(:choose_file)
          app.singleton_class.remove_method(:error)
          raise 'missing PDF template not reported' unless app.instance_variable_get(:@pdf_test_error).is_a?(Fatal::Error) && app.instance_variable_get(:@pdf_test_error).key == 'errors.pdf_template_missing'
          raise 'failed PDF export modified existing file' unless File.binread(pdf_path).start_with?('%PDF-')
        end
        minor = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Minor', race: 'Human', gender: 'Female', age_years: 17)
        app.instance_variable_set(:@character, minor)
        app.instance_variable_get(:@name).text = 'Minor'
        ENV['FATAL_PDF_TEMPLATE'] = File.expand_path('../source/F.A.T.A.L. - Character Sheet.pdf', __dir__)
        Dir.mktmpdir('fatal-minor-pdf-ui-', Dir.pwd) do |directory|
          pdf_path = File.join(directory, 'sheet.pdf')
          app.define_singleton_method(:choose_file) { |*_, **_| Struct.new(:path).new(pdf_path) }
          app.define_singleton_method(:show_pdf_warnings) { |_| }
          stage.scene.lookup('#export-pdf-button').fire
          app.singleton_class.remove_method(:choose_file)
          app.singleton_class.remove_method(:show_pdf_warnings)
          raise 'minor PDF export missing' unless File.binread(pdf_path).start_with?('%PDF-')
        end
      ensure
        orig_pdf_font.nil? ? ENV.delete('FATAL_PDF_FONT') : ENV['FATAL_PDF_FONT'] = orig_pdf_font
        orig_pdf_template.nil? ? ENV.delete('FATAL_PDF_TEMPLATE') : ENV['FATAL_PDF_TEMPLATE'] = orig_pdf_template
      end
    end
    app.instance_variable_get(:@gender).selection_model.select(app.instance_variable_get(:@gender_keys).index('Male'))
    dwarf = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Existing', race: 'Dwarf, Black', gender: 'Male', age_years: 25)
    app.instance_variable_set(:@character, dwarf)
    app.instance_variable_get(:@name).text = 'Existing'
    app.send(:show_character)
    raise 'dwarven name button hidden' unless stage.scene.lookup('#name-roll-button').visible?
    stage.scene.lookup('#name-roll-button').fire
    name_event = app.instance_variable_get(:@character)['name_roll_history'].last
    raise 'name roll missing' unless name_event['roll'].is_a?(Integer)
    raise 'name result not reflected' if name_event['result'] && app.instance_variable_get(:@name).text != name_event['result']
    bugbear = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Existing', race: 'Bugbear', gender: 'Female', age_years: 25)
    app.instance_variable_set(:@character, bugbear)
    app.instance_variable_get(:@name).text = 'Existing'
    app.send(:show_character)
    raise 'bugbear name button hidden' unless stage.scene.lookup('#name-roll-button').visible?
    stage.scene.lookup('#name-roll-button').fire
    name_event = app.instance_variable_get(:@character)['name_roll_history'].last
    raise 'bugbear name rolls missing' unless name_event['rolls'].length == 4
    raise 'bugbear name not reflected' unless app.instance_variable_get(:@name).text == name_event['result']
    human = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Existing', race: 'Human', gender: 'Male', age_years: 25)
    name_random = Object.new
    name_values = [1, 120]
    name_random.define_singleton_method(:rand) { |_range| name_values.shift }
    human = Fatal::Names.roll(human, random: name_random)
    app.instance_variable_set(:@character, human)
    app.instance_variable_get(:@name).text = 'Existing'
    app.send(:show_character)
    raise 'surname conflict button hidden' unless stage.scene.lookup('#name-resolve-button').visible?
    raise 'surname conflict allowed a reroll' unless stage.scene.lookup('#name-roll-button').disabled?
    stage.scene.lookup('#name-resolve-button').fire
    name_window = app.instance_variable_get(:@name_resolution_window)
    name_window.scene.lookup('#name-surname-choice').selection_model.select(1)
    name_window.scene.lookup('#name-surname-apply').fire
    raise 'surname selection not applied' unless app.instance_variable_get(:@name).text == 'Abelot Brettingham'
    kobold = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Existing', race: 'Kobold', gender: 'Female', age_years: 25)
    app.instance_variable_set(:@character, kobold)
    app.instance_variable_get(:@name).text = 'Existing'
    app.send(:show_character)
    raise 'kobold name button hidden' unless stage.scene.lookup('#name-roll-button').visible?
    stage.scene.lookup('#name-roll-button').fire
    name_event = app.instance_variable_get(:@character)['name_roll_history'].last
    raise 'kobold name roll missing' unless (1..1000).cover?(name_event['roll'])
    raise 'kobold name not reflected' unless app.instance_variable_get(:@name).text == name_event['result']
    troll = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Existing', race: 'Troll, Subterranean', gender: 'Female', age_years: 25)
    troll_random = Object.new
    troll_random.define_singleton_method(:rand) { |_range| 192 }
    troll = Fatal::Names.roll(troll, random: troll_random)
    app.instance_variable_set(:@character, troll)
    app.instance_variable_get(:@name).text = 'Existing'
    app.send(:show_character)
    raise 'troll name button hidden' unless stage.scene.lookup('#name-roll-button').visible?
    raise 'troll conflict allowed a reroll' unless stage.scene.lookup('#name-roll-button').disabled?
    stage.scene.lookup('#name-resolve-button').fire
    name_window = app.instance_variable_get(:@name_resolution_window)
    name_window.scene.lookup('#name-surname-choice').selection_model.select(1)
    name_window.scene.lookup('#name-surname-apply').fire
    raise 'troll name choice not applied' unless app.instance_variable_get(:@name).text == 'Ekhidna'
    ogre = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Existing', race: 'Ogre, Cliff', gender: 'Male', age_years: 25)
    app.instance_variable_set(:@character, ogre)
    app.instance_variable_get(:@name).text = 'Existing'
    app.send(:show_character)
    raise 'ogre nickname button hidden' unless stage.scene.lookup('#name-roll-button').visible?
    stage.scene.lookup('#name-roll-button').fire
    nickname = app.instance_variable_get(:@character)['name_roll_history'].last
    raise 'ogre nickname rolls missing' unless nickname['rolls'].length == 2
    raise 'ogre nickname not reflected' unless app.instance_variable_get(:@name).text == nickname['result']
    ogress = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Existing', race: 'Ogre, Cliff', gender: 'Female', age_years: 25)
    app.instance_variable_set(:@character, ogress)
    app.send(:show_character)
    raise 'female ogre nickname table was guessed' if stage.scene.lookup('#name-roll-button').visible?
    [271, 753].each do |value|
      elf = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: 'Existing', race: 'Elf, Light', gender: 'Male', age_years: 25)
      random = Object.new
      random.define_singleton_method(:rand) { |_range| value }
      elf = Fatal::Names.roll(elf, random: random)
      app.instance_variable_set(:@character, elf)
      app.instance_variable_get(:@name).text = 'Existing'
      app.send(:show_character)
      raise 'elven name resolution hidden' unless stage.scene.lookup('#name-resolve-button').visible?
      raise 'elven conflict allowed a reroll' unless stage.scene.lookup('#name-roll-button').disabled?
      stage.scene.lookup('#name-resolve-button').fire
      name_window = app.instance_variable_get(:@name_resolution_window)
      if value == 271
        name_window.scene.lookup('#name-surname-choice').selection_model.select(1)
        expected = 'Ceoluulf'
      else
        name_window.scene.lookup('#name-manual-choice').text = 'Referee name'
        expected = 'Referee name'
      end
      name_window.scene.lookup('#name-surname-apply').fire
      raise 'elven name resolution not applied' unless app.instance_variable_get(:@name).text == expected
    end
    anakim = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    anakim['version'] = 31
    anakim['anakim_traits'] = [82]
    anakim.delete('anakim_wisdom_traits')
    app.instance_variable_set(:@character, anakim)
    app.instance_variable_get(:@name).text = ''
    app.send(:show_character)
    app.send(:open_ability_constructor)
    app.instance_variable_get(:@ability_constructor_window).scene.lookup('#anakim-wisdom-roll').fire
    raise 'anakim wisdom rolls missing' if Fatal::AnakimTraits.missing_wisdom?(app.instance_variable_get(:@character))
    raise 'anakim wisdom roll count wrong' unless app.instance_variable_get(:@character)['anakim_wisdom_traits'].first.size == 4
    anakim = app.instance_variable_get(:@character).dup
    anakim['anakim_traits'] = [21, 81]
    anakim.delete('anakim_wisdom_traits')
    anakim.delete('anakim_appearance_traits')
    app.instance_variable_set(:@character, anakim)
    app.send(:show_character)
    app.send(:open_ability_constructor)
    app.instance_variable_get(:@ability_constructor_window).scene.lookup('#anakim-appearance-roll').fire
    raise 'anakim appearance rolls missing' if Fatal::AnakimTraits.missing_appearance?(app.instance_variable_get(:@character))
    raise 'anakim appearance dice missing' unless app.instance_variable_get(:@character)['anakim_appearance_traits'].map(&:size) == [1, 2]
    anakim = app.instance_variable_get(:@character).dup
    anakim['anakim_traits'] = [65, 81]
    anakim.delete('anakim_appearance_traits')
    anakim.delete('anakim_natural_weapon_traits')
    app.instance_variable_set(:@character, anakim)
    app.send(:show_character)
    app.send(:open_body_constructor)
    app.instance_variable_get(:@body_height_choice).text = '77'
    app.instance_variable_get(:@body_constructor_window).scene.lookup('#anakim-natural-weapons-roll').fire
    raise 'natural weapon dice missing' if Fatal::AnakimTraits.missing_natural_weapons?(app.instance_variable_get(:@character))
    raise 'body input lost after roll' unless app.instance_variable_get(:@body_height_choice).text == '77'
    app.instance_variable_get(:@body_constructor_window).close
    anakim = app.instance_variable_get(:@character).dup
    anakim['anakim_traits'] = [84]
    %w[anakim_wisdom_traits anakim_appearance_traits anakim_natural_weapon_traits anakim_skill_traits].each { |key| anakim.delete(key) }
    app.instance_variable_set(:@character, anakim)
    app.send(:show_character)
    app.send(:open_skills)
    app.instance_variable_get(:@skill_points).text = '3'
    app.instance_variable_get(:@skill_window).scene.lookup('#anakim-skill-traits-roll').fire
    raise 'anakim skill roll missing' if Fatal::AnakimTraits.missing_skill_traits?(app.instance_variable_get(:@character))
    raise 'skill input lost after roll' unless app.instance_variable_get(:@skill_points).text == '3'
    app.instance_variable_get(:@skill_window).close
    anakim = app.instance_variable_get(:@character).dup
    anakim['anakim_traits'] = [62]
    anakim.delete('anakim_skill_traits')
    app.instance_variable_set(:@character, anakim)
    app.send(:show_character)
    app.send(:open_skills)
    app.instance_variable_get(:@skill_points).text = '3'
    app.instance_variable_get(:@skill_window).scene.lookup('#anakim-social-traits-roll').fire
    raise 'anakim social roll missing' if Fatal::AnakimTraits.missing_social?(app.instance_variable_get(:@character))
    raise 'skill input lost after social roll' unless app.instance_variable_get(:@skill_points).text == '3'
    app.instance_variable_get(:@skill_window).close
    anakim = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    anakim['version'] = 34
    anakim['anakim_traits'] = [37]
    %w[anakim_trait_details anakim_physical_traits anakim_misc_traits].each { |key| anakim[key] = [nil] }
    app.instance_variable_set(:@character, anakim)
    app.send(:show_character)
    app.send(:open_ability_constructor)
    app.instance_variable_get(:@ability_constructor_window).scene.lookup('#anakim-eyes-roll').fire
    raise 'anakim eye rolls missing' if Fatal::AnakimTraits.missing_eyes?(app.instance_variable_get(:@character))
    anakim = app.instance_variable_get(:@character).dup
    anakim['version'] = 33
    anakim['anakim_traits'] = [2, 88]
    anakim['anakim_trait_details'] = [nil, nil]
    anakim['anakim_physical_traits'] = [nil, nil]
    anakim.delete('anakim_eye_backfill')
    app.instance_variable_set(:@character, anakim)
    app.send(:show_character)
    app.send(:open_ability_constructor)
    app.instance_variable_get(:@ability_constructor_window).scene.lookup('#anakim-misc-roll').fire
    raise 'anakim trait rolls missing' if Fatal::AnakimTraits.missing_misc?(app.instance_variable_get(:@character))
    app.instance_variable_get(:@name).text = ''
    adult = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Female')
    adult['age']['years'] = 25
    adult['skill_point_rolls'] = Array.new(25, 1)
    adult['occupation_percent_rolls'] = Array.new(25, 50)
    adult['occupation'] = Fatal::Occupation.generate(adult, random: Random.new(1))
    adult.delete('sexuality')
    adult.delete('sexual_measurements')
    adult.delete('vaginal_circumference')
    adult.delete('anal_measurements')
    adult.delete('hymen_resistance_rolls')
    adult.delete('chest_measurements')
    adult.delete('marital_status')
    app.instance_variable_set(:@character, JSON.parse(JSON.generate(adult)))
    app.send(:show_character)
    original_body = JSON.generate(app.instance_variable_get(:@character)['body'])
    body_height = app.instance_variable_get(:@character)['body']['height_inches'] + 2
    stage.scene.lookup('#body-constructor-button').fire
    body_window = app.instance_variable_get(:@body_constructor_window)
    body_window.scene.lookup('#body-constructor-height').text = body_height.to_s
    body_window.scene.lookup('#body-constructor-weight').text = '180'
    body_window.scene.lookup('#body-constructor-save').fire
    raise 'manual body height was not applied' unless Fatal::Rules.domain_for(app.instance_variable_get(:@character)).anatomy.young_adult_body['height_inches'] == body_height
    raise 'original body was changed' unless JSON.generate(app.instance_variable_get(:@character)['body']) == original_body
    stage.scene.lookup('#body-constructor-button').fire
    body_window = app.instance_variable_get(:@body_constructor_window)
    raise 'manual body height was not restored' unless body_window.scene.lookup('#body-constructor-height').text == body_height.to_s
    body_window.scene.lookup('#body-constructor-height').text = ''
    body_window.scene.lookup('#body-constructor-weight').text = ''
    body_window.scene.lookup('#body-constructor-save').fire
    current_character = app.instance_variable_get(:@character)
    legacy_character = JSON.parse(JSON.generate(current_character))
    legacy_character.delete('body_rolls')
    app.instance_variable_set(:@character, legacy_character)
    app.send(:show_character)
    stage.scene.lookup('#body-constructor-button').fire
    body_window = app.instance_variable_get(:@body_constructor_window)
    body_window.scene.lookup('#body-constructor-height').text = body_height.to_s
    body_window.scene.lookup('#body-constructor-roll-foot').fire
    body_window = app.instance_variable_get(:@body_constructor_window)
    raise 'foot roll was not saved' unless app.instance_variable_get(:@character)['body_foot_roll'].is_a?(Integer)
    raise 'pending height was lost' unless body_window.scene.lookup('#body-constructor-height').text == body_height.to_s
    body_window.scene.lookup('#body-constructor-save').fire
    raise 'legacy height not applied' unless Fatal::Rules.domain_for(app.instance_variable_get(:@character)).anatomy.young_adult_body['height_inches'] == body_height
    app.instance_variable_set(:@character, current_character)
    app.send(:show_character)
    original_abilities = JSON.generate(app.instance_variable_get(:@character)['abilities'])
    original_rolls = JSON.generate(app.instance_variable_get(:@character)['ability_rolls'])
    stage.scene.lookup('#ability-constructor-button').fire
    constructor = app.instance_variable_get(:@ability_constructor_window)
    initial = Integer(constructor.scene.lookup('#ability-constructor-value').text.to_s, 10)
    replacement = initial == 100 ? 101 : 100
    constructor.scene.lookup('#ability-constructor-value').text = replacement.to_s
    constructor.scene.lookup('#ability-constructor-apply').fire
    raise 'manual ability not applied' unless constructor.scene.lookup('#ability-constructor-value').text == replacement.to_s
    raise 'original abilities were changed' unless JSON.generate(app.instance_variable_get(:@character)['abilities']) == original_abilities
    raise 'original ability rolls were changed' unless JSON.generate(app.instance_variable_get(:@character)['ability_rolls']) == original_rolls
    constructor.scene.lookup('#ability-constructor-undo').fire
    raise 'manual ability undo failed' unless constructor.scene.lookup('#ability-constructor-value').text == initial.to_s
    constructor.scene.lookup('#ability-constructor-redo').fire
    raise 'manual ability redo failed' unless constructor.scene.lookup('#ability-constructor-value').text == replacement.to_s
    constructor.scene.lookup('#ability-constructor-undo').fire
    constructor.close
    stage.scene.lookup('#creation-tasks-button').fire
    creation_window = app.instance_variable_get(:@creation_window)
    task_index = app.instance_variable_get(:@creation_decisions).index { |decision| decision.id == :native_language_pending }
    raise 'native language decision missing' unless task_index
    creation_window.scene.lookup('#creation-task-choice').selection_model.select(task_index)
    creation_window.scene.lookup('#creation-task-open').fire
    raise 'creation action did not open language form' unless app.instance_variable_get(:@native_language_window).showing?
    app.instance_variable_get(:@native_language_window).close
    previous_character = app.instance_variable_get(:@character)
    zero_weight = JSON.parse(JSON.generate(previous_character))
    zero_weight['body']['weight_pounds'] = 0
    zero_weight.delete('body_choices')
    app.instance_variable_set(:@character, zero_weight)
    stage.scene.lookup('#creation-tasks-button').fire
    creation_window = app.instance_variable_get(:@creation_window)
    task_index = app.instance_variable_get(:@creation_decisions).index { |decision| decision.id == :nonpositive_weight }
    raise 'body weight decision missing' unless task_index
    creation_window.scene.lookup('#creation-task-choice').selection_model.select(task_index)
    creation_window.scene.lookup('#creation-task-open').fire
    body_window = app.instance_variable_get(:@body_constructor_window)
    raise 'body weight decision did not open constructor' unless body_window.showing?
    body_window.scene.lookup('#body-constructor-weight').text = '180'
    body_window.scene.lookup('#body-constructor-save').fire
    raise 'body weight decision not resolved' if Fatal::Rules.domain_for(app.instance_variable_get(:@character)).anatomy.nonpositive_weight?
    weak_character = Fatal::Rules::Generator.new(random: Random.new(25)).generate(name: '', race: 'Human', gender: 'Female', age_years: 25)
    weak_character['abilities']['Physique']['Strength'] = 1
    weak_character['abilities']['Physique']['Health'] = 1
    weak_character['abilities']['Wisdom']['Drive'] = 2
    app.instance_variable_set(:@character, weak_character)
    stage.scene.lookup('#creation-tasks-button').fire
    creation_window = app.instance_variable_get(:@creation_window)
    task_index = app.instance_variable_get(:@creation_decisions).index { |decision| decision.id == :nonpositive_life_points }
    raise 'life points decision missing' unless task_index
    creation_window.scene.lookup('#creation-task-choice').selection_model.select(task_index)
    creation_window.scene.lookup('#creation-task-open').fire
    raise 'life points decision did not open constructor' unless app.instance_variable_get(:@ability_constructor_window).showing?
    app.instance_variable_get(:@ability_constructor_window).close
    mage = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male', age_years: 25)
    social_row = Fatal::Social.row(race: 'Human', roll: 81, birth_status: 'legitimate')
    mage['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 81,
                          'funds_rolls' => Array.new(social_row[1], 1), 'birthplace_roll' => 1)
    mage['occupation'] = { 'roll' => 406, 'choice' => nil }
    app.instance_variable_set(:@character, mage)
    stage.scene.lookup('#creation-tasks-button').fire
    creation_window = app.instance_variable_get(:@creation_window)
    task_index = app.instance_variable_get(:@creation_decisions).index { |decision| decision.id == :spell_book_pending }
    raise 'spell book decision missing' unless task_index
    creation_window.scene.lookup('#creation-task-choice').selection_model.select(task_index)
    creation_window.scene.lookup('#creation-task-open').fire
    raise 'spell book decision did not open editor' unless app.instance_variable_get(:@spell_book_window).showing?
    app.instance_variable_get(:@spell_book_window).close
    raise 'opening spell book modified saved data' if app.instance_variable_get(:@character).key?('known_spells')
    no_inventory = JSON.parse(JSON.generate(previous_character))
    no_inventory.delete('inventory')
    app.instance_variable_set(:@character, no_inventory)
    stage.scene.lookup('#creation-tasks-button').fire
    creation_window = app.instance_variable_get(:@creation_window)
    task_index = app.instance_variable_get(:@creation_decisions).index { |decision| decision.id == :inventory_pending }
    raise 'inventory decision missing' unless task_index
    creation_window.scene.lookup('#creation-task-choice').selection_model.select(task_index)
    creation_window.scene.lookup('#creation-task-open').fire
    raise 'inventory decision did not open editor' unless app.instance_variable_get(:@inventory_window).showing?
    app.instance_variable_get(:@inventory_window).close
    raise 'opening inventory modified saved data' if app.instance_variable_get(:@character).key?('inventory')
    hair_character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Female', age_years: 1)
    hair_character['hair_details']['type_roll'] = 1
    original_hair = JSON.generate(hair_character['hair_details'])
    app.instance_variable_set(:@character, hair_character)
    stage.scene.lookup('#creation-tasks-button').fire
    creation_window = app.instance_variable_get(:@creation_window)
    task_index = app.instance_variable_get(:@creation_decisions).index { |decision| decision.id == :hair_type_unresolved }
    raise 'hair type decision missing' unless task_index
    creation_window.scene.lookup('#creation-task-choice').selection_model.select(task_index)
    creation_window.scene.lookup('#creation-task-open').fire
    hair_window = app.instance_variable_get(:@hair_resolution_window)
    raise 'hair resolution did not open' unless hair_window.showing?
    hair_window.scene.lookup('#hair-resolution-choice').selection_model.select(1)
    hair_window.scene.lookup('#hair-resolution-apply').fire
    raise 'hair choice was not saved' unless app.instance_variable_get(:@character)['hair_type_choice'] == Fatal::Appearance::TYPES[1][1]
    raise 'hair rolls were modified' unless JSON.generate(app.instance_variable_get(:@character)['hair_details']) == original_hair
    app.instance_variable_set(:@character, previous_character)
    stage.scene.lookup('#character-details-button').fire
    details_window = app.instance_variable_get(:@details_window)
    details_window.scene.lookup('#character-details-player-name').text = 'Player'
    details_window.scene.lookup('#character-details-homeland').text = 'North'
    details_window.scene.lookup('#character-details-religion').text = 'Faith'
    details_window.scene.lookup('#character-details-notes').text = "First line\nSecond line"
    details_window.scene.lookup('#character-details-save').fire
    raise 'character details were not saved' unless app.instance_variable_get(:@character)['character_details']['homeland'] == 'North'
    stage.scene.lookup('#character-details-button').fire
    details_window = app.instance_variable_get(:@details_window)
    raise 'character details were not restored' unless details_window.scene.lookup('#character-details-notes').text == "First line\nSecond line"
    details_window.scene.lookup('#character-details-save').fire
    stage.scene.lookup('#agility-order-button').fire
    order_window = app.instance_variable_get(:@agility_order_window)
    order_window.scene.lookup('#agility-order-choice').selection_model.select(1)
    order_window.scene.lookup('#agility-stacking-choice').selection_model.select(2)
    order_window.scene.lookup('#agility-order-save').fire
    raise 'agility order was not saved' unless app.instance_variable_get(:@character)['agility_order'] == %w[armor injury load]
    raise 'agility stacking was not saved' unless app.instance_variable_get(:@character)['leg_agility_stacking'] == 'per_leg'
    stage.scene.lookup('#agility-order-button').fire
    order_window = app.instance_variable_get(:@agility_order_window)
    order_window.scene.lookup('#agility-order-choice').selection_model.select(0)
    order_window.scene.lookup('#agility-stacking-choice').selection_model.select(0)
    order_window.scene.lookup('#agility-order-save').fire
    stage.scene.lookup('#initiative-button').fire
    initiative_window = app.instance_variable_get(:@initiative_window)
    initiative_window.scene.lookup('#initiative-movement').text = '0'
    initiative_window.scene.lookup('#initiative-roll').fire
    raise 'initiative roll was not saved' unless app.instance_variable_get(:@character).fetch('initiative_checks').length == 1
    initiative_roll = app.instance_variable_get(:@character)['initiative_checks'].first['roll']
    stage.scene.lookup('#initiative-button').fire
    initiative_window = app.instance_variable_get(:@initiative_window)
    initiative_window.scene.lookup('#initiative-movement').text = '10'
    initiative_window.scene.lookup('#initiative-revise').fire
    raise 'initiative conditions were not updated' unless app.instance_variable_get(:@character)['initiative_checks'].first['sprint_percent'] == 10
    raise 'initiative was rerolled' unless app.instance_variable_get(:@character)['initiative_checks'].first['roll'] == initiative_roll
    stage.scene.lookup('#initiative-button').fire
    app.instance_variable_get(:@initiative_window).scene.lookup('#initiative-undo').fire
    raise 'initiative roll was not undone' unless app.instance_variable_get(:@character).fetch('initiative_checks').empty?
    original = app.instance_variable_get(:@character)
    helmet = { 'name' => 'Great helm', 'catalog_id' => 'armor_helm_great', 'quantity' => 1, 'weight' => 3, 'equipped' => true }
    armored = Fatal::Inventory.replace(original, [helmet])
    armored = Fatal::AttackCheck.record(armored, zone: 'head', type: 'hacking', total: 100, natural: 15)
    app.instance_variable_set(:@character, armored)
    app.send(:show_character)
    stage.scene.lookup('#wounds-button').fire
    wounds_window = app.instance_variable_get(:@wounds_window)
    wounds_window.scene.lookup('#armor-ip-attack').selection_model.select(1)
    wounds_window.scene.lookup('#armor-ip-item').selection_model.select(1)
    wounds_window.scene.lookup('#armor-ip-damage').text = '30'
    wounds_window.scene.lookup('#armor-ip-apply').fire
    raise 'armor integrity was not saved' unless app.instance_variable_get(:@character)['inventory'].first['integrity_damage'] == 25
    app.send(:open_inventory)
    app.instance_variable_get(:@inventory_window).scene.lookup('#inventory-save').fire
    raise 'inventory editor lost armor damage' unless app.instance_variable_get(:@character)['inventory'].first['integrity_damage'] == 25
    stage.scene.lookup('#wounds-button').fire
    wounds_window = app.instance_variable_get(:@wounds_window)
    wounds_window.scene.lookup('#armor-ip-attack').selection_model.select(1)
    wounds_window.scene.lookup('#armor-ip-undo').fire
    raise 'armor integrity was not restored' unless app.instance_variable_get(:@character)['inventory'].first['integrity_damage'] == 0
    bow = { 'name' => 'Shortbow', 'catalog_id' => 'missile_shortbow', 'quantity' => 1, 'weight' => 2 }
    app.instance_variable_set(:@character, Fatal::Inventory.replace(original, [bow]))
    app.send(:show_character)
    stage.scene.lookup('#initiative-button').fire
    initiative_window = app.instance_variable_get(:@initiative_window)
    initiative_window.scene.lookup('#initiative-kind').selection_model.select(2)
    initiative_window.scene.lookup('#initiative-weapon').selection_model.select(1)
    initiative_window.scene.lookup('#initiative-movement').text = '0'
    initiative_window.scene.lookup('#initiative-roll').fire
    selected = app.instance_variable_get(:@character)
    raise 'initiative weapon was not saved' unless selected['initiative_checks'].last['weapon_id'] == 'missile_shortbow'
    raise 'catalog penalty was not applied' unless Fatal::Initiative.result(selected, selected['initiative_checks'].last)['delivery'] == 20
    axe = { 'name' => 'Hand axe', 'catalog_id' => 'weapon_axe_hand_melee', 'quantity' => 1, 'weight' => 2 }
    app.instance_variable_set(:@character, Fatal::Inventory.replace(original, [axe]))
    app.send(:show_character)
    stage.scene.lookup('#initiative-button').fire
    initiative_window = app.instance_variable_get(:@initiative_window)
    initiative_window.scene.lookup('#initiative-kind').selection_model.select(1)
    initiative_window.scene.lookup('#melee-catalog').selection_model.select(1)
    initiative_window.scene.lookup('#melee-catalog-apply').fire
    raise 'catalog size missing' unless initiative_window.scene.lookup('#melee-size').text == '15'
    raise 'catalog weight missing' unless initiative_window.scene.lookup('#melee-weight').text == '200'
    raise 'catalog distribution missing' unless initiative_window.scene.lookup('#melee-distribution').text == '80'
    raise 'catalog range guessed' unless initiative_window.scene.lookup('#melee-fulcrum').text.empty?
    initiative_window.scene.lookup('#melee-motion').selection_model.select(1)
    initiative_window.scene.lookup('#melee-fulcrum').text = '10'
    initiative_window.scene.lookup('#initiative-movement').text = '0'
    initiative_window.scene.lookup('#initiative-roll').fire
    raise 'catalog weapon identity was not saved' unless app.instance_variable_get(:@character)['initiative_checks'].last['melee_weapon_id'] == 'axe_hand_melee'
    catalog_attacker = app.instance_variable_get(:@character)
    stage.scene.lookup('#initiative-button').fire
    initiative_window = app.instance_variable_get(:@initiative_window)
    raise 'catalog weapon identity was not restored' unless initiative_window.scene.lookup('#melee-catalog').selection_model.selected_index == 1
    initiative_window.scene.lookup('#initiative-undo').fire
    stage.scene.lookup('#initiative-button').fire
    initiative_window = app.instance_variable_get(:@initiative_window)
    initiative_window.scene.lookup('#initiative-kind').selection_model.select(1)
    initiative_window.scene.lookup('#melee-motion').selection_model.select(1)
    initiative_window.scene.lookup('#melee-class').selection_model.select(2)
    initiative_window.scene.lookup('#melee-size').text = '36'
    initiative_window.scene.lookup('#melee-weight').text = '10'
    initiative_window.scene.lookup('#melee-distribution').text = '80'
    initiative_window.scene.lookup('#melee-fulcrum').text = '10'
    initiative_window.scene.lookup('#melee-rounding').selection_model.select(1)
    initiative_window.scene.lookup('#initiative-movement').text = '0'
    initiative_window.scene.lookup('#initiative-roll').fire
    entry = app.instance_variable_get(:@character)['initiative_checks'].last
    raise 'melee parameters missing' unless entry['melee_parameters']['weight_hundredths'] == 10
    roll = entry['roll']
    stage.scene.lookup('#initiative-button').fire
    initiative_window = app.instance_variable_get(:@initiative_window)
    raise 'melee parameters not restored' unless initiative_window.scene.lookup('#melee-weight').text == '10'
    initiative_window.scene.lookup('#melee-weight').text = '20'
    initiative_window.scene.lookup('#initiative-revise').fire
    entry = app.instance_variable_get(:@character)['initiative_checks'].last
    raise 'melee parameters not revised' unless entry['melee_parameters']['weight_hundredths'] == 20 && entry['roll'] == roll
    attacker = app.instance_variable_get(:@character)
    app.instance_variable_set(:@character, original)
    app.send(:show_character)
    stage.scene.lookup('#attack-check-button').fire
    attack_window = app.instance_variable_get(:@attack_window)
    Tempfile.create(['attacker', '.json']) do |file|
      file.write(JSON.generate(catalog_attacker))
      file.flush
      path = file.path
      app.define_singleton_method(:choose_file) { |*_, **_| Struct.new(:path).new(path) }
      attack_window.scene.lookup('#attack-check-load-attacker').fire
      app.singleton_class.remove_method(:choose_file)
    end
    attack_window.scene.lookup('#attack-check-initiative').selection_model.select(1)
    app.instance_variable_get(:@attack_type).selection_model.select(1)
    attack_window.scene.lookup('#attack-check-roll').fire
    attack_dice = attack_window.scene.lookup('#attack-check-dice').text.to_s.split(',').map { |die| Integer(die.strip, 10) }
    attack_window.scene.lookup('#attack-check-total').text = '40'
    attack_window.scene.lookup('#attack-check-weapon-magic').selection_model.select(1)
    attack_window.scene.lookup('#attack-check-evaluate').fire
    raise 'attack check result missing' if attack_window.scene.lookup('#attack-check-result').text.to_s.empty?
    attack_window.scene.lookup('#attack-check-record').fire
    raise 'attack check was not saved' unless app.instance_variable_get(:@character).fetch('attack_checks').length == 1
    raise 'attack dice were not saved' unless app.instance_variable_get(:@character)['attack_checks'].first['dice'] == attack_dice
    raise 'attacker penalty was not saved' unless app.instance_variable_get(:@character)['attack_checks'].first.key?('melee_adjustment')
    raise 'weapon status was not saved' unless app.instance_variable_get(:@character)['attack_checks'].first['weapon_magic'] == 'nonmagical'
    stage.scene.lookup('#wounds-button').fire
    wounds_window = app.instance_variable_get(:@wounds_window)
    wounds_window.scene.lookup('#wounds-attack').selection_model.select(1)
    wounds_window.scene.lookup('#weapon-damage-rounding').selection_model.select(1)
    wounds_window.scene.lookup('#weapon-damage-edge').selection_model.select(1)
    wounds_window.scene.lookup('#weapon-damage-roll').fire
    raise 'weapon damage dice were not saved' unless app.instance_variable_get(:@character)['attack_checks'].first.key?('weapon_damage_dice')
    raise 'weapon damage was not transferred' if wounds_window.scene.lookup('#armor-damage-raw').text.empty?
    wounds_window.scene.lookup('#wounds-weapon-magic').selection_model.select(2)
    wounds_window.scene.lookup('#wounds-weapon-magic-save').fire
    raise 'weapon status was not updated' unless app.instance_variable_get(:@character)['attack_checks'].first['weapon_magic'] == 'magical'
    stage.scene.lookup('#wounds-button').fire
    wounds_window = app.instance_variable_get(:@wounds_window)
    wounds_window.scene.lookup('#wounds-attack').selection_model.select(1)
    raise 'weapon rounding was not restored' unless wounds_window.scene.lookup('#weapon-damage-rounding').selection_model.selected_index == 1
    raise 'weapon edge was not restored' unless wounds_window.scene.lookup('#weapon-damage-edge').selection_model.selected_index == 1
    wounds_window.scene.lookup('#armor-damage-raw').text = '1'
    wounds_window.scene.lookup('#armor-damage-preview').fire
    raise 'armor damage preview missing' if wounds_window.scene.lookup('#armor-damage-result').text.to_s.empty?
    wounds_window.scene.lookup('#armor-damage-apply').fire
    raise 'wound was not saved' unless app.instance_variable_get(:@character).fetch('wounds').length == 1
    raise 'wound was not linked' unless app.instance_variable_get(:@character)['wounds'].first['attack_index'] == 0
    raise 'damage trace was not saved' unless app.instance_variable_get(:@character)['wounds'].first.dig('armor_damage', 'raw_damage') == 1
    stage.scene.lookup('#wounds-button').fire
    app.instance_variable_get(:@wounds_window).scene.lookup('#wounds-undo').fire
    raise 'wound was not undone' unless app.instance_variable_get(:@character).fetch('wounds').empty?
    stage.scene.lookup('#attack-check-button').fire
    app.instance_variable_get(:@attack_window).scene.lookup('#attack-check-undo').fire
    raise 'attack check was not undone' unless app.instance_variable_get(:@character).fetch('attack_checks').empty?
    stage.scene.lookup('#wounds-button').fire
    wounds_window = app.instance_variable_get(:@wounds_window)
    wounds_window.scene.lookup('#wounds-limb-state').selection_model.select(1)
    wounds_window.scene.lookup('#wounds-damage').text = '100'
    wounds_window.scene.lookup('#wounds-apply').fire
    raise 'manual leg state was not saved' unless app.instance_variable_get(:@character)['wounds'].first['limb_state'] == 'attached'
    stage.scene.lookup('#game-time-button').fire
    app.instance_variable_get(:@game_time_window).scene.lookup('#game-time-start').fire
    stage.scene.lookup('#game-time-button').fire
    game_time_window = app.instance_variable_get(:@game_time_window)
    game_time_window.scene.lookup('#game-time-days').text = '1'
    game_time_window.scene.lookup('#game-time-advance').fire
    raise 'game time did not advance' unless app.instance_variable_get(:@character).dig('game_time', 'elapsed_days') == 1
    raise 'game time did not heal' unless app.instance_variable_get(:@character).dig('game_time', 'entries', 0, 'status') == 'healed'
    stage.scene.lookup('#game-time-button').fire
    app.instance_variable_get(:@game_time_window).scene.lookup('#game-time-undo').fire
    raise 'game time was not undone' unless app.instance_variable_get(:@character).dig('game_time', 'elapsed_days').zero?
    stage.scene.lookup('#wounds-button').fire
    wounds_window = app.instance_variable_get(:@wounds_window)
    wounds_window.scene.lookup('#healing-days').text = '1'
    wounds_window.scene.lookup('#healing-apply').fire
    raise 'natural healing was not saved' unless app.instance_variable_get(:@character).fetch('natural_healing').length == 1
    stage.scene.lookup('#wounds-button').fire
    app.instance_variable_get(:@wounds_window).scene.lookup('#healing-undo').fire
    raise 'natural healing was not undone' unless app.instance_variable_get(:@character).fetch('natural_healing').empty?
    stage.scene.lookup('#wounds-button').fire
    app.instance_variable_get(:@wounds_window).scene.lookup('#wounds-undo').fire
    unconscious = Fatal::Wounds.apply(adult, part: 'groin', damage: Fatal::Vitality.life(adult) - Fatal::Vitality.life(adult) / 5)
    app.instance_variable_set(:@character, unconscious)
    app.send(:show_character)
    stage.scene.lookup('#wounds-button').fire
    app.instance_variable_get(:@wounds_window).scene.lookup('#stabilization-roll').fire
    raise 'stabilization dice were not saved' unless app.instance_variable_get(:@character).dig('wounds', 0, 'stabilization', 'dice').length == 3
    stage.scene.lookup('#wounds-button').fire
    app.instance_variable_get(:@wounds_window).scene.lookup('#stabilization-undo').fire
    raise 'stabilization check was not undone' if app.instance_variable_get(:@character).dig('wounds', 0, 'stabilization')
    coma_random = Object.new
    coma_random.define_singleton_method(:rand) { |_range| 1 }
    app.instance_variable_set(:@character, Fatal::Wounds.record_stabilization(app.instance_variable_get(:@character), random: coma_random))
    app.send(:show_character)
    stage.scene.lookup('#wounds-button').fire
    app.instance_variable_get(:@wounds_window).scene.lookup('#coma-open').fire
    coma_window = app.instance_variable_get(:@coma_window)
    coma_window.scene.lookup('#coma-roll').fire
    raise 'coma rolls were not saved' unless app.instance_variable_get(:@character).dig('wounds', 0, 'stabilization', 'coma_rolls').length == 2
    raise 'coma duration was not displayed' if coma_window.scene.lookup('#coma-result').text.to_s.empty?
    coma_window.scene.lookup('#coma-undo').fire
    raise 'coma rolls were not undone' if app.instance_variable_get(:@character).dig('wounds', 0, 'stabilization', 'coma_rolls')
    coma_window.close
    app.instance_variable_get(:@wounds_window).scene.lookup('#bleeding-interval-roll').fire
    raise 'bleeding interval was not saved' unless app.instance_variable_get(:@character).dig('wounds', 0, 'stabilization', 'bleeding_interval')
    stage.scene.lookup('#wounds-button').fire
    app.instance_variable_get(:@wounds_window).scene.lookup('#bleeding-interval-undo').fire
    raise 'bleeding interval was not undone' if app.instance_variable_get(:@character).dig('wounds', 0, 'stabilization', 'bleeding_interval')
    stage.scene.lookup('#wounds-button').fire
    app.instance_variable_get(:@wounds_window).scene.lookup('#stabilization-retry').fire
    raise 'stabilization retry was not saved' unless app.instance_variable_get(:@character).dig('wounds', 0, 'stabilization', 'retries').length == 1
    stage.scene.lookup('#wounds-button').fire
    app.instance_variable_get(:@wounds_window).scene.lookup('#stabilization-undo-retry').fire
    raise 'stabilization retry was not undone' if app.instance_variable_get(:@character).dig('wounds', 0, 'stabilization', 'retries')
    stage.scene.lookup('#wounds-button').fire
    app.instance_variable_get(:@wounds_window).scene.lookup('#stabilization-undo').fire
    boundary = Fatal::Wounds.record_stabilization(unconscious, random: coma_random)
    boundary = Fatal::Wounds.roll_bleeding_interval(boundary, random: coma_random)
    19.times { boundary = Fatal::Wounds.retry_stabilization(boundary, random: coma_random) }
    before_life = Fatal::Wounds.state(boundary)['life']
    app.instance_variable_set(:@character, boundary)
    app.send(:show_character)
    stage.scene.lookup('#wounds-button').fire
    wounds_window = app.instance_variable_get(:@wounds_window)
    wounds_window.scene.lookup('#bleeding-order').selection_model.select(1)
    wounds_window.scene.lookup('#stabilization-retry').fire
    raise 'bleeding loss was not applied' unless Fatal::Wounds.state(app.instance_variable_get(:@character))['life'] == before_life - 1
    app.instance_variable_set(:@character, unconscious)
    app.send(:show_character)
    stage.scene.lookup('#game-time-button').fire
    app.instance_variable_get(:@game_time_window).scene.lookup('#game-time-start').fire
    stage.scene.lookup('#game-time-button').fire
    game_time_window = app.instance_variable_get(:@game_time_window)
    game_time_window.scene.lookup('#game-time-days').text = '1'
    game_time_window.scene.lookup('#game-time-stabilized').selected = true
    game_time_window.scene.lookup('#game-time-advance').fire
    raise 'stabilization was not saved' unless app.instance_variable_get(:@character).dig('natural_healing', 0, 'stabilized') == true
    skull = Fatal::Rules::Generator.new(random: Random.new(9)).generate(name: '', race: 'Anakim', gender: 'Male')
    skull['version'] = 31
    skull['anakim_traits'] = [73]
    skull['head_face_percent'] = 7
    skull = Fatal::AttackCheck.record(skull, zone: 'head', type: 'hacking', total: 100, natural: 15)
    app.instance_variable_set(:@character, skull)
    app.send(:show_character)
    app.send(:open_head_face)
    app.instance_variable_get(:@head_face_window).scene.lookup('#head-bpp-roll-missing').fire
    raise 'missing head BPP was not rolled' unless (1..4).cover?(app.instance_variable_get(:@character)['anakim_head_bpp_backfill'][0])
    stage.scene.lookup('#wounds-button').fire
    wounds_window = app.instance_variable_get(:@wounds_window)
    wounds_window.scene.lookup('#wounds-attack').selection_model.select(1)
    wounds_window.scene.lookup('#wounds-damage').text = '4'
    wounds_window.scene.lookup('#wounds-apply').fire
    raise 'skull protection was not applied' unless app.instance_variable_get(:@character).dig('wounds', 0, 'damage') == 2
    gladiator = JSON.parse(JSON.generate(adult))
    social = Fatal::Social.row(race: 'Human', roll: 40, birth_status: 'legitimate')
    gladiator['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 40,
                               'funds_rolls' => Array.new(social[1], 1), 'birthplace_roll' => 1)
    gladiator['occupation'] = { 'roll' => 751, 'choice' => nil }
    app.instance_variable_set(:@character, gladiator)
    app.send(:show_character)
    stage.scene.lookup('#gladiator-culture-button').fire
    app.instance_variable_get(:@gladiator_culture_window).scene.lookup('#gladiator-culture-choice').selection_model.select(1)
    app.instance_variable_get(:@gladiator_culture_window).scene.lookup('#gladiator-culture-save').fire
    raise 'gladiator culture was not saved' unless app.instance_variable_get(:@character)['gladiator_culture'] == 'human'
    chancellor = JSON.parse(JSON.generate(adult))
    social = Fatal::Social.row(race: 'Human', roll: 99, birth_status: 'legitimate')
    chancellor['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 99,
                                'funds_rolls' => Array.new(social[1], 1), 'birthplace_roll' => 1)
    chancellor['occupation'] = { 'roll' => 151, 'choice' => nil }
    app.instance_variable_set(:@character, chancellor)
    app.send(:show_character)
    app.send(:open_magic_points)
    app.instance_variable_get(:@magic_level).text = '2'
    app.send(:apply_magic_points)
    raise 'chancellor priest level was not saved' unless app.instance_variable_get(:@character).dig('magic_points', 'chancellor', 'level') == 2
    raise 'chancellor advancement was not saved' unless app.instance_variable_get(:@character)['chancellor_advancement'].length == 1
    stage.scene.lookup('#chancellor-priesthood-button').fire
    priest_window = app.instance_variable_get(:@chancellor_priesthood_window)
    priest_window.scene.lookup('#chancellor-priest-level').text = '2'
    priest_window.scene.lookup('#chancellor-priest-religion').text = 'Ael'
    priest_window.scene.lookup('#chancellor-led-religion').text = 'Ael'
    priest_window.scene.lookup('#chancellor-priesthood-save').fire
    raise 'chancellor priesthood was not saved' unless app.instance_variable_get(:@character).dig('chancellor_priesthood', 'level') == 2
    artist = JSON.parse(JSON.generate(adult))
    social = Fatal::Social.row(race: 'Human', roll: 90, birth_status: 'legitimate')
    artist['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 90,
                            'funds_rolls' => Array.new(social[1], 1), 'birthplace_roll' => 1)
    artist['occupation'] = { 'roll' => 21, 'choice' => nil }
    app.instance_variable_set(:@character, artist)
    app.send(:show_character)
    stage.scene.lookup('#artist-skill-button').fire
    app.instance_variable_get(:@artist_skill_window).scene.lookup('#artist-skill-choice').selection_model.select(1)
    app.instance_variable_get(:@artist_skill_window).scene.lookup('#artist-skill-save').fire
    raise 'artist skill was not saved' unless app.instance_variable_get(:@character)['occupation_artist_skill'] == 'painting'
    stage.scene.lookup('#artist-skill-button').fire
    skill_index = app.instance_variable_get(:@artist_skill_keys).index('musical_instrument')
    app.instance_variable_get(:@artist_skill_choice).selection_model.select(skill_index)
    app.instance_variable_get(:@artist_specialization).text = 'Lute'
    app.instance_variable_get(:@artist_skill_window).scene.lookup('#artist-skill-save').fire
    raise 'artist specialization was not saved' unless app.instance_variable_get(:@character)['occupation_artist_specialization'] == 'Lute'
    courtesan = JSON.parse(JSON.generate(adult))
    social = Fatal::Social.row(race: 'Human', roll: 90, birth_status: 'legitimate')
    courtesan['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 90,
                               'funds_rolls' => Array.new(social[1], 1), 'birthplace_roll' => 1)
    courtesan['occupation'] = { 'roll' => 191, 'choice' => nil }
    app.instance_variable_set(:@character, courtesan)
    app.send(:show_character)
    app.send(:open_skills)
    app.instance_variable_get(:@skill_choice).selection_model.select(app.instance_variable_get(:@skill_ids).index('music_theory'))
    app.instance_variable_get(:@skill_bonus_field).text = '3'
    app.instance_variable_get(:@skill_bonus_apply).fire
    raise 'courtesan music ruling was not saved' unless Fatal::OccupationSkills.bonus_ruling_for(app.instance_variable_get(:@character), 'music_theory', nil) == 3
    app.instance_variable_get(:@skill_window).close
    schoolmaster = JSON.parse(JSON.generate(adult))
    social = Fatal::Social.row(race: 'Human', roll: 90, birth_status: 'legitimate')
    schoolmaster['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 90,
                                  'funds_rolls' => Array.new(social[1], 1), 'birthplace_roll' => 1)
    schoolmaster['occupation'] = { 'roll' => 646, 'choice' => nil }
    app.instance_variable_set(:@character, schoolmaster)
    app.send(:show_character)
    app.send(:open_skills)
    app.instance_variable_get(:@skill_choice).selection_model.select(app.instance_variable_get(:@skill_ids).index('music_theory'))
    app.instance_variable_get(:@skill_bonus_field).text = '0'
    app.instance_variable_get(:@skill_bonus_apply).fire
    raise 'schoolmaster subject was not saved' unless Fatal::OccupationSkills.occupational_skill?(app.instance_variable_get(:@character), 'music_theory', nil)
    app.instance_variable_get(:@skill_window).close
    doctor = JSON.parse(JSON.generate(adult))
    social = Fatal::Social.row(race: 'Human', roll: 99, birth_status: 'legitimate')
    doctor['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 99,
                            'funds_rolls' => Array.new(social[1], 1), 'birthplace_roll' => 1)
    doctor['occupation'] = { 'roll' => 351, 'choice' => nil }
    doctor.delete('sense_rolls')
    app.instance_variable_set(:@character, doctor)
    app.send(:show_character)
    app.send(:open_skills)
    app.instance_variable_get(:@skill_window).scene.lookup('#skill-silence-rule').selection_model.select(3)
    app.instance_variable_get(:@skill_window).scene.lookup('#skill-silence-rule-save').fire
    raise 'silence rule was not saved' unless app.instance_variable_get(:@character)['silence_rule'] == 'moving'
    app.instance_variable_get(:@skill_window).scene.lookup('#skill-senses-roll').fire
    raise 'sense rolls were not saved' unless app.instance_variable_get(:@character)['sense_rolls'].size == 4
    app.instance_variable_get(:@skill_choice).selection_model.select(app.instance_variable_get(:@skill_ids).index('weapon_specific'))
    app.instance_variable_get(:@skill_specialty).text = 'Scalpel'
    app.instance_variable_get(:@skill_bonus_field).text = '5'
    app.instance_variable_get(:@skill_bonus_apply).fire
    raise 'doctor bonus ruling was not saved' unless app.instance_variable_get(:@character)['occupation_bonus_rulings'].first['bonus'] == 5
    app.instance_variable_get(:@skill_window).close
    app.send(:open_alternative_ability)
    app.instance_variable_get(:@alternative_window).scene.lookup('#alternative-ability-roll').fire
    raise 'alternative attempt was not saved' unless app.instance_variable_get(:@character)['alternative_ability_attempts'].length == 1
    app.instance_variable_get(:@alternative_window).close
    app.instance_variable_set(:@character, adult)
    app.send(:show_character)
    stage.scene.lookup('#marital-status-button').fire
    app.instance_variable_get(:@marital_window).scene.lookup('#marital-status-roll').fire
    raise 'marital status roll was not saved' unless app.instance_variable_get(:@character)['marital_status']['rolls'].length == 1
    stage.scene.lookup('#sexuality-button').fire
    app.instance_variable_get(:@sexuality_window).scene.lookup('#sexuality-roll').fire
    saved_roll = app.instance_variable_get(:@character).dig('sexuality', 'roll')
    cup_choice = app.instance_variable_get(:@sexuality_window).scene.lookup('#sexuality-cup-choice')
    cup_choice.selection_model.select(app.instance_variable_get(:@sexuality_cup_keys).index('a'))
    app.instance_variable_get(:@sexuality_window).scene.lookup('#sexuality-apply').fire
    raise 'sexuality roll or cup choice was not saved' unless app.instance_variable_get(:@character)['sexuality'] == { 'roll' => saved_roll, 'cup_size' => 'a' }
    app.send(:open_sexuality)
    cup_window = app.instance_variable_get(:@sexuality_window)
    if (roll_button = cup_window.scene.lookup('#cup-size-roll'))
      roll_button.fire
      cup_window = app.instance_variable_get(:@sexuality_window)
    end
    cup_window.scene.lookup('#cup-build-choice').selection_model.select(app.instance_variable_get(:@cup_build_keys).index('average'))
    cup_window.scene.lookup('#cup-pregnancy-choice').selection_model.select(0)
    cup_window.scene.lookup('#cup-factors-apply').fire
    raise 'cup-size factors were not saved' unless app.instance_variable_get(:@character)['cup_size_data'].values_at('build', 'pregnant') == ['average', false]
    app.send(:open_sexuality)
    adult_window = app.instance_variable_get(:@sexuality_window)
    if (roll_button = adult_window.scene.lookup('#debauchery-roll'))
      roll_button.fire
      adult_window = app.instance_variable_get(:@sexuality_window)
    end
    adult_window.scene.lookup('#debauchery-state').selection_model.select(app.instance_variable_get(:@debauchery_states).index('buzzing'))
    adult_window.scene.lookup('#debauchery-apply').fire
    debauchery = app.instance_variable_get(:@character)['debauchery']
    raise 'debauchery condition was not saved' unless debauchery['state'] == 'buzzing' && debauchery['state_rolls']['buzzing'].is_a?(Integer)
    app.send(:open_sexuality)
    app.instance_variable_get(:@sexuality_window).scene.lookup('#sexual-measurements-roll').fire
    measurements = app.instance_variable_get(:@character)['sexual_measurements']
    raise 'genital measurement rolls were not saved' unless measurements['depth_rolls'].length == 2
    app.instance_variable_get(:@sexuality_window).close
    app.send(:open_sexuality)
    app.instance_variable_get(:@sexuality_window).scene.lookup('#vaginal-circumference-roll').fire
    vaginal_window = app.instance_variable_get(:@sexuality_window)
    vaginal_window.scene.lookup('#vaginal-mother-choice').selection_model.select(0)
    vaginal_window.scene.lookup('#vaginal-condition-choice').selection_model.select(0)
    vaginal_window.scene.lookup('#vaginal-bonus').text = '0'
    vaginal_window.scene.lookup('#vaginal-factors-apply').fire
    raise 'circumference choices were not saved' unless app.instance_variable_get(:@character)['vaginal_circumference'].values_at('mother', 'condition', 'additional_bonus') == [false, false, 0]
    app.send(:open_sexuality)
    app.instance_variable_get(:@sexuality_window).scene.lookup('#anal-measurements-roll').fire
    anal_window = app.instance_variable_get(:@sexuality_window)
    anal_window.scene.lookup('#anal-condition-choice').selection_model.select(0)
    anal_window.scene.lookup('#anal-bonus').text = '0'
    anal_window.scene.lookup('#anal-factors-apply').fire
    raise 'anal measurement choices were not saved' unless app.instance_variable_get(:@character)['anal_measurements'].values_at('condition', 'additional_bonus') == [false, 0]
    app.send(:open_sexuality)
    app.instance_variable_get(:@sexuality_window).scene.lookup('#hymen-resistance-roll').fire
    raise 'resistance rolls were not saved' unless app.instance_variable_get(:@character)['hymen_resistance_rolls'].length == 5
    app.instance_variable_get(:@sexuality_window).close
    app.send(:open_sexuality)
    app.instance_variable_get(:@sexuality_window).scene.lookup('#chest-measurements-roll').fire
    raise 'chest measurement rolls were not saved' unless app.instance_variable_get(:@character)['chest_measurements'].is_a?(Hash)
    app.instance_variable_get(:@sexuality_window).scene.lookup('#mental-illness-add').fire
    raise 'mental illness roll was not saved' unless app.instance_variable_get(:@character)['mental_illnesses'].length == 1
    app.instance_variable_get(:@sexuality_window).scene.lookup('#mental-temperament-roll').fire
    raise 'mental temperament rolls were not saved' unless app.instance_variable_get(:@character).key?('mental_temperament_rolls')
    app.instance_variable_get(:@sexuality_window).close
    app.instance_variable_get(:@character)['mental_illnesses'] = [{ 'rolls' => [3] }]
    app.instance_variable_get(:@character).delete('mental_temperament_rolls')
    app.send(:open_sexuality)
    app.instance_variable_get(:@sexuality_window).scene.lookup('#anorexia-mortality-roll').fire
    raise 'anorexia mortality roll was not saved' unless app.instance_variable_get(:@character)['mental_anorexia_rolls'].length == 1
    app.instance_variable_get(:@sexuality_window).close
    previous = app.instance_variable_get(:@character)
    male = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    male['age']['years'] = 25
    male['skill_point_rolls'] = Array.new(25, 1)
    male['occupation_percent_rolls'] = Array.new(25, 50)
    male['occupation'] = Fatal::Occupation.generate(male, random: Random.new(1))
    male['sexual_measurements'] = { 'length_rolls' => Array.new(10, 58), 'circumference_rolls' => Array.new(10, 50),
                                    'depth_rolls' => nil, 'crotch_scope' => nil }
    app.instance_variable_set(:@character, male)
    app.send(:open_sexuality)
    window = app.instance_variable_get(:@sexuality_window)
    window.scene.lookup('#size-modifier-choice').selection_model.select(1)
    window.scene.lookup('#size-modifier-apply').fire
    raise 'measurement conflict ruling was not saved' unless app.instance_variable_get(:@character).dig('sexual_measurements', 'size_modifier_115') == 'example'
    app.instance_variable_set(:@character, previous)
    child = app.instance_variable_get(:@character)
    child['age']['years'] = 10
    child['skill_point_rolls'] = Array.new(10, 1)
    child['occupation_percent_rolls'] = Array.new(10, 50)
    child['occupation'] = Fatal::Occupation.generate(child, random: Random.new(1))
    app.send(:show_character)
    raise 'sexuality button is visible to a child' if stage.scene.lookup('#sexuality-button').visible
    raise 'sexuality shown for a child' if app.instance_variable_get(:@sheet).text.include?('Sexuality:')
    app.instance_variable_get(:@race).selection_model.select(app.instance_variable_get(:@race_keys).index('Human'))
    app.send(:generate_character)
    character = app.instance_variable_get(:@character)
    character['age']['years'] = 2
    character['skill_point_rolls'] = [6, 4]
    character['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 40, 'funds_rolls' => [], 'birthplace_roll' => 1)
    character['occupation'] = Fatal::Occupation.generate(character, random: Random.new(1))
    app.send(:open_carried_weight)
    app.instance_variable_get(:@load_field).text = '0'
    app.instance_variable_get(:@load_window).scene.root.children.get(2).children.get(0).fire
    raise 'carried weight was not saved' unless app.instance_variable_get(:@character)['carried_weight'] == 0
    raise 'loaded movement was not displayed' unless app.instance_variable_get(:@sheet).text.include?('100%')
    app.send(:open_inventory)
    app.instance_variable_get(:@equipment_choice).selection_model.select(app.instance_variable_get(:@equipment_ids).index('weapon_sword_broad'))
    app.instance_variable_get(:@inventory_window).scene.root.children.get(1).children.get(1).fire
    raise 'weapon weight or price was not added' unless app.instance_variable_get(:@inventory_field).text.include?('| 3 | 50')
    app.instance_variable_get(:@inventory_field).clear
    app.instance_variable_get(:@equipment_choice).selection_model.select(app.instance_variable_get(:@equipment_ids).index('armor_shield_heater_steel'))
    app.instance_variable_get(:@inventory_window).scene.root.children.get(1).children.get(1).fire
    shield_weight = Fatal::Armor.weight_for('armor_shield_heater_steel', race: character['race']).to_f
    raise 'shield weight or price was not added' unless app.instance_variable_get(:@inventory_field).text.include?("| #{shield_weight} | 100")
    app.instance_variable_get(:@inventory_field).clear
    app.instance_variable_get(:@equipment_choice).selection_model.select(app.instance_variable_get(:@equipment_ids).index('rope_50ft'))
    app.instance_variable_get(:@inventory_window).scene.root.children.get(1).children.get(1).fire
    raise 'catalog price was not added' unless app.instance_variable_get(:@inventory_field).text.include?('| 10 | 10')
    app.instance_variable_get(:@inventory_field).text = "#{app.send(:t, 'equipment.rope_50ft')} | 2 | 1.5 | 10"
    app.instance_variable_get(:@inventory_window).scene.root.children.get(3).children.get(0).fire
    raise 'inventory was not saved' unless app.instance_variable_get(:@character)['carried_weight'] == 3.0
    raise 'inventory catalog id was not saved' unless app.instance_variable_get(:@character)['inventory'][0]['catalog_id'] == 'rope_50ft'
    raise 'inventory was not displayed' unless app.instance_variable_get(:@sheet).text.include?(app.send(:t, 'equipment.rope_50ft'))
    app.send(:open_inventory)
    app.instance_variable_get(:@inventory_field).append_text("\n#{app.send(:t, 'equipment.armor_helm_conical')} | 1 | 2 | | | 1")
    app.instance_variable_get(:@inventory_field).append_text("\n#{app.send(:t, 'equipment.armor_articulated_arms')} | 1 | 2 | | | 1 | #{app.send(:t, 'ui.inventory.side.left')}")
    app.instance_variable_get(:@inventory_field).append_text("\n#{app.send(:t, 'equipment.armor_buckler_steel')} | 1 | 3 | | | 1 | #{app.send(:t, 'ui.inventory.side.right')} | #{app.send(:t, 'sheet.armor_zone.head')} | #{app.send(:t, 'ui.inventory.shield_mode.replace')}")
    app.instance_variable_get(:@inventory_window).scene.lookup('#inventory-save').fire
    raise 'equipped helmet was not saved' unless app.instance_variable_get(:@character)['inventory'][-3]['equipped']
    raise 'worn side was not saved' unless app.instance_variable_get(:@character)['inventory'][-2]['equipped_side'] == 'left'
    raise 'shield side was not saved' unless app.instance_variable_get(:@character)['inventory'].last['equipped_side'] == 'right'
    raise 'shield target was not saved' unless app.instance_variable_get(:@character)['inventory'].last.values_at('shield_target', 'shield_mode') == %w[head replace]
    raise 'helmet protection was not shown' unless app.instance_variable_get(:@sheet).text.include?('Head CA before proficiency')
    app.send(:open_skills)
    skill_ids = app.instance_variable_get(:@skill_ids)
    app.instance_variable_get(:@skill_choice).selection_model.select(skill_ids.index('balance'))
    app.instance_variable_get(:@skill_points).text = '5'
    app.instance_variable_get(:@skill_apply).fire
    raise 'invalid allocation was accepted' unless app.instance_variable_get(:@character)['skill_allocations'].empty?
    app.instance_variable_get(:@skill_points).text = '2'
    app.instance_variable_get(:@skill_apply).fire
    raise 'skill allocation was not saved' unless app.instance_variable_get(:@character)['skill_allocations'].first['points'] == 2
    app.instance_variable_get(:@skill_choice).selection_model.select(skill_ids.index('climb'))
    app.instance_variable_get(:@skill_points).text = '3'
    app.instance_variable_get(:@skill_apply).fire
    raise 'second skill allocation was not saved' unless app.instance_variable_get(:@character)['skill_allocations'].size == 2
    app.instance_variable_get(:@skill_year).selection_model.select(1)
    app.instance_variable_get(:@skill_choice).selection_model.select(skill_ids.index('weapon_specific'))
    app.instance_variable_get(:@skill_specialty).text = 'Sword'
    app.instance_variable_get(:@skill_points).text = '2'
    app.instance_variable_get(:@skill_apply).fire
    raise 'specialization was not saved' unless app.instance_variable_get(:@character)['skill_allocations'].last['specialization'] == 'Sword'
    app.instance_variable_get(:@skill_practice_choice).selection_model.select(1)
    app.instance_variable_get(:@skill_practice_apply).fire
    raise 'prior practice was not saved' unless app.instance_variable_get(:@character)['skill_practice'].first['practiced']
    app.instance_variable_get(:@quota_rounding_choice).selection_model.select(3)
    app.instance_variable_get(:@quota_rounding_apply).fire
    raise 'quota rounding was not saved' unless app.instance_variable_get(:@character)['occupation_quota_rounding'] == 'up'
    app.instance_variable_get(:@skill_choice).selection_model.select(skill_ids.index('weaving'))
    app.instance_variable_get(:@skill_learning_variant).selection_model.select(1)
    app.instance_variable_get(:@skill_learning_attempts).text = '3'
    app.instance_variable_get(:@skill_learning_apply).fire
    learning = app.instance_variable_get(:@character)['skill_learning'].find { |entry| entry['skill_id'] == 'weaving' }
    raise 'learning history was not saved' unless learning && learning['variant'] == 'hand' && learning['attempts'] == 3
    app.instance_variable_get(:@skill_window).close
    app.send(:open_occupation)
    occupation_ids = app.instance_variable_get(:@occupation_ids)
    app.instance_variable_get(:@occupation_choice).selection_model.select(occupation_ids.index('farmer'))
    raise 'occupation requirements were not shown' unless app.instance_variable_get(:@occupation_requirements).text.include?('80')
    app.instance_variable_get(:@occupation_apply).fire
    raise 'occupation was not saved' unless app.instance_variable_get(:@character)['occupation']['choice'] == 'farmer'
    app.instance_variable_set(:@character, Fatal::Occupation.choose(app.instance_variable_get(:@character), 'druid'))
    app.send(:open_magic_points)
    app.instance_variable_get(:@magic_level).text = '2'
    app.instance_variable_get(:@magic_apply).fire
    raise 'druid magic points were not saved' unless app.instance_variable_get(:@character).dig('magic_points', 'druid', 'level') == 2
    raise 'druid disciplines were not saved' unless app.instance_variable_get(:@character).dig('druid_magic', 'disciplines') == %w[air earth]
    raise 'druid recovery is incorrect' unless Fatal::MagicPoints.result(app.instance_variable_get(:@character))['asleep'] == 2
    app.send(:open_spell_book)
    app.instance_variable_get(:@druid_spell_generation_apply).fire
    raise 'druid spells were not generated' unless Fatal::SpellBook.entries(app.instance_variable_get(:@character)).any?
    app.instance_variable_get(:@spell_book_window).close
    app.send(:open_occupation_specialties)
    app.instance_variable_get(:@occupation_specialty_fields).fetch('musical_instrument').text = 'Harp'
    app.instance_variable_get(:@occupation_specialties_apply).fire
    raise 'druid instrument was not saved' unless Fatal::OccupationSkills.specialties(app.instance_variable_get(:@character))['musical_instrument'] == 'Harp'
    druid_intelligence = app.instance_variable_get(:@character)['abilities']['Intelligence'].dup
    druid_age = app.instance_variable_get(:@character)['age']['years']
    druid_skill_rolls = app.instance_variable_get(:@character)['skill_point_rolls'].dup
    app.instance_variable_get(:@character)['age']['years'] = 8
    app.instance_variable_get(:@character)['skill_point_rolls'] = druid_skill_rolls + Array.new(6, 1)
    app.instance_variable_get(:@character)['abilities']['Intelligence'].transform_values! { 150 }
    app.send(:open_native_language)
    app.instance_variable_get(:@druid_languages_field).text = "Sapian\nElven"
    app.instance_variable_get(:@native_language_apply).fire
    raise 'druid written languages were not saved' unless Fatal::Languages.druid_written(app.instance_variable_get(:@character)) == %w[Sapian Elven]
    app.instance_variable_get(:@character)['abilities']['Intelligence'] = druid_intelligence
    app.instance_variable_get(:@character)['age']['years'] = druid_age
    app.instance_variable_get(:@character)['skill_point_rolls'] = druid_skill_rolls
    app.instance_variable_set(:@character, Fatal::Occupation.choose(app.instance_variable_get(:@character), 'hierophant'))
    app.send(:open_magic_points)
    app.instance_variable_get(:@magic_level).text = '2'
    app.instance_variable_get(:@magic_apply).fire
    raise 'hierophant advancement was not saved' unless app.instance_variable_get(:@character)['hierophant_advancement'].length == 1
    app.send(:open_spell_book)
    app.instance_variable_get(:@spell_book_field).text = "Call Fog | #{Fatal::I18n.t(app.instance_variable_get(:@locale), 'magic.disciplines.air')} | 1"
    app.instance_variable_get(:@spell_book_apply).fire
    raise 'hierophant spell was not saved' unless Fatal::SpellBook.entries(app.instance_variable_get(:@character)).first['name'] == 'Call Fog'
    raise 'hierophant spell components were not saved' unless Fatal::ChaosRequirements.for_spell(app.instance_variable_get(:@character), Fatal::SpellBook.entries(app.instance_variable_get(:@character)).first)
    app.instance_variable_set(:@character, Fatal::Occupation.choose(app.instance_variable_get(:@character), 'mage'))
    app.send(:open_magic_points)
    app.instance_variable_get(:@magic_level).text = '2'
    app.instance_variable_get(:@mage_specialty).selection_model.select(1)
    app.instance_variable_get(:@magic_apply).fire
    raise 'magic level was not saved' unless app.instance_variable_get(:@character).dig('magic_points', 'mage', 'level') == 2
    raise 'mage specialty was not saved' unless app.instance_variable_get(:@character).dig('mage_magic', 'specialty') == 'air'
    magic = Fatal::MagicPoints.result(app.instance_variable_get(:@character))
    expected_magic = Fatal::I18n.t(app.instance_variable_get(:@locale), 'sheet.magic_points', level: magic['level'],
                                   maximum: magic['maximum'], awake: magic['awake'], asleep: magic['asleep'])
    raise 'magic points were not displayed' unless app.instance_variable_get(:@sheet).text.include?(expected_magic)
    app.send(:open_spell_book)
    app.instance_variable_get(:@spell_book_field).text = "Call Fog | #{Fatal::I18n.t(app.instance_variable_get(:@locale), 'magic.disciplines.air')} | 1"
    catalog_name = app.instance_variable_get(:@spell_catalog).first.fetch('name')
    app.send(:add_catalog_spell)
    app.instance_variable_get(:@spell_generation_apply).fire
    raise 'random spell selection was not saved' unless app.instance_variable_get(:@character).dig('known_spells', 'mage').size >= 2
    app.instance_variable_get(:@spell_book_apply).fire
    raise 'spell was not saved' unless app.instance_variable_get(:@character).dig('known_spells', 'mage', 0, 'name') == 'Call Fog'
    raise 'spell was not displayed' unless app.instance_variable_get(:@sheet).text.include?(Fatal::SpellBook.display_name('Call Fog', locale: app.instance_variable_get(:@locale)))
    raise 'catalog spell was not saved' unless app.instance_variable_get(:@character).dig('known_spells', 'mage').any? { |spell| spell['name'] == catalog_name }
    previous_character = app.instance_variable_get(:@character)
    learner = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    learner['age']['years'] = 20
    learner['skill_point_rolls'] = Array.new(20, 1)
    learner['occupation_percent_rolls'] = Array.new(20, 1)
    learner['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 81, 'funds_rolls' => [1], 'birthplace_roll' => 1)
    learner['occupation'] = { 'roll' => 406, 'choice' => nil }
    learner['abilities'].each_value { |group| group.transform_values! { 115 } }
    learner = Fatal::MagicPoints.set_level(learner, level: 1)
    learner = Fatal::MageMagic.configure(learner, specialty: 'air')
    learner = Fatal::WizardAdvancement.generate(learner)
    app.instance_variable_set(:@character, learner)
    app.send(:open_spell_book)
    choice = app.instance_variable_get(:@spell_catalog).index { |spell| spell['name'] == 'Evil Sleep I' }
    app.instance_variable_get(:@spell_catalog_choice).selection_model.select(choice)
    app.instance_variable_get(:@spell_learning_apply).fire
    raise 'spell study was not recorded' unless app.instance_variable_get(:@character)['mage_learning']&.length == 1
    app.instance_variable_get(:@spell_book_window).close
    app.instance_variable_set(:@character, previous_character)
    app.instance_variable_set(:@character, Fatal::Occupation.choose(app.instance_variable_get(:@character), 'sorcerer'))
    app.send(:open_magic_points)
    app.instance_variable_get(:@magic_level).text = '2'
    app.instance_variable_get(:@magic_apply).fire
    sorcery = Fatal::Sorcery.result(app.instance_variable_get(:@character))
    raise 'sorcerer rolls were not saved' unless sorcery['disciplines'] && sorcery['known_spells'].between?(2, 12)
    raise 'sorcerer disciplines were not displayed' unless app.instance_variable_get(:@sheet).text.include?(Fatal::I18n.t(app.instance_variable_get(:@locale), "magic.disciplines.#{sorcery['disciplines'].first}"))
    app.instance_variable_set(:@character, Fatal::Occupation.choose(app.instance_variable_get(:@character), 'acrobat'))
    app.send(:open_skills)
    raise 'early occupational allocation warning missing' unless app.instance_variable_get(:@skill_remaining).text.include?(Fatal::I18n.t(app.instance_variable_get(:@locale), 'ui.skills.early_occupation_warning'))
    app.instance_variable_get(:@skill_window).close
    app.send(:open_occupation_specialties)
    app.instance_variable_get(:@occupation_specialty_fields).fetch('aim').text = 'Bow'
    app.instance_variable_get(:@occupation_specialties_apply).fire
    raise 'professional aim specialty was not saved' unless app.instance_variable_get(:@character)['occupation_specialties']['choices']['aim'] == 'Bow'
    app.instance_variable_set(:@character, Fatal::Occupation.choose(app.instance_variable_get(:@character), 'bandit'))
    app.send(:open_occupation_weapon)
    app.instance_variable_get(:@occupation_weapon_field).text = 'Dagger, Bow'
    app.instance_variable_get(:@occupation_weapon_apply).fire
    raise 'occupation weapons were not saved' unless app.instance_variable_get(:@character)['occupation_weapons']['weapons'] == %w[Dagger Bow]
    raise 'occupation weapon was not displayed' unless app.instance_variable_get(:@sheet).text.include?('Dagger')
    raise 'second occupation weapon was not displayed' unless app.instance_variable_get(:@sheet).text.include?('Bow')
    app.instance_variable_set(:@character, Fatal::Occupation.choose(app.instance_variable_get(:@character), 'knight'))
    app.send(:open_occupation_specialties)
    fields = app.instance_variable_get(:@occupation_specialty_fields)
    fields.fetch('armor_specific').text = 'Chainmail'
    fields.fetch('weapon_general_type').text = 'Swords'
    app.instance_variable_get(:@occupation_specialties_apply).fire
    raise 'occupation specializations were not saved' unless app.instance_variable_get(:@character)['occupation_specialties']['choices']['armor_specific'] == 'Chainmail'
    raise 'occupation specialization was not displayed' unless app.instance_variable_get(:@sheet).text.include?('Chainmail')
    original = app.instance_variable_get(:@character).dup

    %w[ru en].each do |locale|
      choices = app.instance_variable_get(:@locale_keys)
      app.instance_variable_get(:@language).selection_model.select(choices.index(locale))
      raise "locale #{locale} not selected" unless app.instance_variable_get(:@locale) == locale

      rendered = app.instance_variable_get(:@sheet).text
      expected = Fatal::I18n.name(locale, 'Dexterity')
      raise "missing #{expected}" unless rendered.include?(expected.upcase)
      expected_skill = Fatal::I18n.t(locale, 'skills.balance')
      raise "missing #{expected_skill}" unless rendered.include?(expected_skill)
      raise 'character changed during language switch' unless app.instance_variable_get(:@character) == original
    end
    app.instance_variable_set(:@character, Fatal::Rules::Generator.new(random: Random.new(8)).generate(name: '', race: 'Bugbear', gender: 'Male'))
    app.send(:open_racial_weapon)
    app.instance_variable_get(:@racial_weapon_field).text = 'Sword'
    app.instance_variable_get(:@racial_weapon_apply).fire
    raise 'racial weapon was not saved' unless app.instance_variable_get(:@character)['racial_weapon'] == 'Sword'
    raise 'racial weapon was not displayed' unless app.instance_variable_get(:@sheet).text.include?('Sword')
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 11
    character['skill_point_rolls'] = Array.new(11, 1)
    character['occupation_percent_rolls'] = Array.new(11, 50)
    character['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 40, 'funds_rolls' => [], 'birthplace_roll' => 1)
    character['occupation'] = { 'roll' => 201, 'choice' => nil }
    app.instance_variable_set(:@character, character)
    app.send(:open_skills)
    app.instance_variable_get(:@skill_year).selection_model.select(10)
    raise 'occupational roll was not displayed' unless app.instance_variable_get(:@skill_remaining).text.include?('50%')
    app.instance_variable_get(:@skill_window).close
    character['version'] = 16
    character.delete('occupation_percent_rolls')
    app.instance_variable_set(:@character, character)
    app.send(:open_skills)
    app.instance_variable_get(:@skill_year).selection_model.select(10)
    app.instance_variable_get(:@quota_roll_button).fire
    raise 'missing occupational rolls not generated' unless app.instance_variable_get(:@character)['occupation_percent_rolls'].size == 11
    raise 'generated occupational roll not displayed' unless app.instance_variable_get(:@skill_remaining).text.include?('%')
    app.instance_variable_get(:@skill_window).close
    character = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male')
    character['age']['years'] = 20
    character['skill_point_rolls'] = Array.new(20, 1)
    character['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 40, 'funds_rolls' => [], 'birthplace_roll' => 1)
    character['occupation'] = { 'roll' => 201, 'choice' => nil }
    character['abilities']['Physique']['Health'] = 50
    character['allergy_rolls'][0] = { 'type_roll' => 3, 'mammal_scope_roll' => 90, 'distance_roll' => 12 }
    app.instance_variable_set(:@character, character)
    app.send(:open_allergy_species)
    app.instance_variable_get(:@allergy_species_fields).fetch('0').text = 'Cat'
    app.instance_variable_get(:@allergy_species_apply).fire
    raise 'allergy species was not saved' unless app.instance_variable_get(:@character)['allergy_species']['0'] == 'Cat'
    raise 'allergy species was not displayed' unless app.instance_variable_get(:@sheet).text.include?('Cat')
    app.send(:open_head_face)
    app.instance_variable_get(:@head_face_field).text = '8'
    app.instance_variable_get(:@head_face_apply).fire
    raise 'head/face proportion was not saved' unless app.instance_variable_get(:@character)['head_face_percent'] == 8
    raise 'head/face proportion was not displayed' unless app.instance_variable_get(:@sheet).text.include?('head and face (shared)')
    app.send(:open_native_language)
    app.instance_variable_get(:@native_language_field).text = 'Sapian'
    app.instance_variable_get(:@native_language_apply).fire
    raise 'native language was not saved' unless app.instance_variable_get(:@character)['native_language'] == 'Sapian'
    raise 'native language was not displayed' unless app.instance_variable_get(:@sheet).text.include?('Native language: Sapian')
    app.send(:open_weapon_attack_type)
    app.instance_variable_get(:@weapon_reference).selection_model.select(app.instance_variable_get(:@weapon_reference_keys).index('sword_broad'))
    raise 'book weapon type was not filled' unless app.instance_variable_get(:@weapon_attack_type).selection_model.selected_index == 2
    raise 'book weapon category was not filled' unless app.instance_variable_get(:@weapon_general_type_keys)[app.instance_variable_get(:@weapon_general_type).selection_model.selected_index] == 'swords'
    raise 'book weapon name was not filled' unless app.instance_variable_get(:@weapon_attack_name).text == app.send(:t, 'weapons.sword_broad')
    app.instance_variable_get(:@weapon_reference).selection_model.select(app.instance_variable_get(:@weapon_reference_keys).index('sword_zweihander'))
    raise 'book weapon name was not updated' unless app.instance_variable_get(:@weapon_attack_name).text == app.send(:t, 'weapons.sword_zweihander')
    app.instance_variable_get(:@weapon_reference).selection_model.select(app.instance_variable_get(:@weapon_reference_keys).index('flail_foot_military'))
    category_index = app.instance_variable_get(:@weapon_general_type).selection_model.selected_index
    raise 'unverified weapon category was guessed' unless app.instance_variable_get(:@weapon_general_type_keys)[category_index].nil?
    app.instance_variable_get(:@weapon_attack_name).text = 'Custom sword'
    app.instance_variable_get(:@weapon_reference).selection_model.select(app.instance_variable_get(:@weapon_reference_keys).index('sword_broad'))
    raise 'custom weapon name was overwritten' unless app.instance_variable_get(:@weapon_attack_name).text == 'Custom sword'
    app.instance_variable_get(:@weapon_attack_name).text = 'Sword'
    app.instance_variable_get(:@weapon_attack_type).selection_model.select(2)
    app.instance_variable_get(:@weapon_general_type).selection_model.select(5)
    app.instance_variable_get(:@weapon_attack_apply).fire
    raise 'weapon attack type was not saved' unless app.instance_variable_get(:@character)['weapon_attack_types']['Sword'] == 'SA'
    raise 'weapon category was not saved' unless app.instance_variable_get(:@character)['weapon_general_types']['Sword'] == 'swords'
    app.send(:open_weapon_attack_type)
    app.instance_variable_get(:@weapon_attack_name).text = 'sword'
    raise 'existing attack type was not restored' unless app.instance_variable_get(:@weapon_attack_type).selection_model.selected_index == 2
    raise 'existing weapon category was not restored' unless app.instance_variable_get(:@weapon_general_type).selection_model.selected_index == 5
    app.instance_variable_get(:@weapon_attack_apply).fire
    raise 'existing attack type was lost' unless app.instance_variable_get(:@character)['weapon_attack_types']['sword'] == 'SA'
    cliff = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Ogre, Cliff', gender: 'Male')
    app.instance_variable_set(:@character, cliff)
    app.send(:open_racial_weapon)
    app.instance_variable_get(:@racial_weapon_field).text = 'Rock'
    app.instance_variable_get(:@racial_weapon_apply).fire
    raise 'racial hurl choice was not saved' unless app.instance_variable_get(:@character)['racial_hurl_weapon'] == 'Rock'
    app.send(:open_occupation_source)
    app.instance_variable_get(:@occupation_source_choice).selection_model.select(1)
    app.instance_variable_get(:@occupation_source_apply).fire
    raise 'occupation source was not saved' unless app.instance_variable_get(:@character)['occupation_source'] == 'racial'
    legacy = app.instance_variable_get(:@character).dup
    legacy['version'] = 26
    legacy.delete('racial_occupation_roll')
    legacy.delete('occupation_source')
    app.instance_variable_set(:@character, legacy)
    app.send(:open_occupation_source)
    app.instance_variable_get(:@occupation_source_roll).fire
    raise 'legacy racial occupation roll was not saved' unless app.instance_variable_get(:@character)['racial_occupation_roll'].is_a?(Integer)
    app.instance_variable_get(:@occupation_source_choice).selection_model.select(1)
    app.instance_variable_get(:@occupation_source_apply).fire
    raise 'legacy racial occupation source was not saved' unless app.instance_variable_get(:@character)['occupation_source'] == 'racial'

    scene = app.instance_variable_get(:@stage).scene
    tab_pane = scene.lookup('#workspace-tabs')
    raise 'workspace tab count mismatch' unless tab_pane.tabs.size == 15
    tab_lookup = lambda do |tab_id, ctrl_id|
      content = tab_pane.tabs.find { |tb| tb.id == tab_id }.content
      root_node = content.respond_to?(:content) ? content.content : content
      root_node.lookup(ctrl_id)
    end

    tab_lookup.call('tab-compendium', '#compendium-query').text = 'trebuchet'
    tab_lookup.call('tab-compendium', '#compendium-search').fire
    raise 'compendium search failed' unless tab_lookup.call('tab-compendium', '#compendium-results').text.include?('Trebuchet')

    tab_lookup.call('tab-dice', '#dice-expr').text = '3d10+5'
    tab_lookup.call('tab-dice', '#dice-seed').text = '42'
    tab_lookup.call('tab-dice', '#dice-roll-button').fire
    raise 'dice roller failed' unless tab_lookup.call('tab-dice', '#dice-output').text.include?('3d10+5')

    tab_lookup.call('tab-generator', '#gen-seed').text = '77'
    tab_lookup.call('tab-generator', '#gen-run-button').fire
    raise 'generator tab failed' unless tab_lookup.call('tab-generator', '#gen-output').text.include?('seed 77')

    raise 'dashboard abilities table not populated' unless tab_lookup.call('tab-dashboard', '#dashboard-abilities-grid').children.size >= 105

    tab_lookup.call('tab-skills', '#skill-check-roll').fire
    raise 'skill check failed' unless tab_lookup.call('tab-skills', '#adv-output').text.include?('Skill check')

    before_inv = app.instance_variable_get(:@character).fetch('inventory', []).size
    tab_lookup.call('tab-equipment', '#econ-add-item').fire
    raise 'equipment add item failed' unless app.instance_variable_get(:@character).fetch('inventory', []).size == before_inv + 1
    tab_lookup.call('tab-equipment', '#econ-toggle-equip').fire
    raise 'equipment toggle equip failed' unless app.instance_variable_get(:@character).fetch('inventory', []).first['equipped'] == true

    tab_lookup.call('tab-equipment', '#econ-roll-treasure').fire
    raise 'treasure roll failed' unless tab_lookup.call('tab-equipment', '#econ-output').text.include?('Individual treasure')

    tab_lookup.call('tab-magic', '#magic-roll-chaos').fire
    raise 'chaos roll failed' unless tab_lookup.call('tab-magic', '#magic-output').text.include?('Chaos requirements')

    tab_lookup.call('tab-combat', '#combat-add-pc').fire
    tab_lookup.call('tab-combat', '#combat-add-foe').fire
    tab_lookup.call('tab-combat', '#combat-roll-init').fire
    tab_lookup.call('tab-combat', '#combat-next-turn').fire
    raise 'combat tracker grid empty' unless tab_lookup.call('tab-combat', '#combat-tracker-grid').children.size >= 18
    tab_lookup.call('tab-combat', '#combat-resolve-attack').fire
    raise 'inline attack resolver failed' unless tab_lookup.call('tab-combat', '#combat-output').text.include?('pp. 474-475')
    tab_lookup.call('tab-combat', '#combat-fumble-roll').fire
    raise 'fumble roll failed' unless tab_lookup.call('tab-combat', '#combat-output').text.include?('Combat fumble')

    falling_combo = tab_lookup.call('tab-settings', '#setting-falling')
    raise 'settings option not localized' if falling_combo.items[0].to_s.include?('table_8d8')
    coin_wt_combo = tab_lookup.call('tab-settings', '#setting-coin-weight')
    raise 'coin weight policy combo missing' unless coin_wt_combo && coin_wt_combo.items.size == 2
    saved_settings_path = File.join(app.instance_variable_get(:@workspace_tabs).store.root_dir, 'settings.json')
    settings_existed = File.exist?(saved_settings_path)
    settings_backup = settings_existed ? File.read(saved_settings_path, encoding: 'UTF-8') : nil
    falling_combo.selection_model.select(1)
    coin_wt_combo.selection_model.select(1)
    tab_lookup.call('tab-settings', '#settings-apply-rules').fire
    raise 'rule settings toggle failed' unless app.instance_variable_get(:@workspace_tabs).rule_settings.falling_human_terminal == :example_8d20
    raise 'coin weight toggle failed' unless app.instance_variable_get(:@workspace_tabs).rule_settings.coin_weight_policy == :eighth_ounce_128_per_lb
    raise 'rule settings not persisted to disk' unless File.exist?(saved_settings_path)
    settings_info_texts = tab_lookup.call('tab-settings', '#settings-info').children.map { |n| n.respond_to?(:children) ? n.children.map { |c| c.respond_to?(:text) ? c.text.to_s : '' }.join(' ') : (n.respond_to?(:text) ? n.text.to_s : '') }.join("\n")
    raise 'code artifact leaked into settings panel' if settings_info_texts.include?('=>') || settings_info_texts.include?('years >=')
    tab_lookup.call('tab-combat', '#combat-falling-ft').text = '6'
    tab_lookup.call('tab-combat', '#combat-falling-roll').fire
    raise 'falling 8d20 override not applied' unless tab_lookup.call('tab-combat', '#combat-output').text.include?('8d20')
    raise 'campaign notes field missing' unless tab_lookup.call('tab-campaigns', '#camp-notes')
    raise 'aedile npc race combo missing' unless tab_lookup.call('tab-aedile', '#aedile-npc-race')
    raise 'combat attack mod field missing' unless tab_lookup.call('tab-combat', '#combat-atk-mod')
    if settings_existed
      File.write(saved_settings_path, settings_backup, encoding: 'UTF-8')
    elsif File.exist?(saved_settings_path)
      File.delete(saved_settings_path)
    end

    tab_lookup.call('tab-combat', '#warfare-resolve').fire
    raise 'warfare resolve failed' unless tab_lookup.call('tab-combat', '#combat-output').text.include?('Battle resolution')

    tab_lookup.call('tab-campaigns', '#clock-adv-hour').fire
    camp_txt = tab_lookup.call('tab-campaigns', '#camp-output').text
    raise 'clock advance failed' unless camp_txt.include?('1 hours') || camp_txt.include?('1 часов') || camp_txt.include?('1 ч')

    tab_lookup.call('tab-aedile', '#aedile-roll-ability').fire
    raise 'aedile roll failed' unless tab_lookup.call('tab-aedile', '#aedile-output').text.include?('Quick ability')

    tab_lookup.call('tab-health', '#alchemy-apply').fire
    raise 'alchemy apply failed' if tab_lookup.call('tab-health', '#alchemy-output').text.to_s.empty?
    tab_lookup.call('tab-health', '#health-roll-disease').fire
    raise 'disease roll failed' unless tab_lookup.call('tab-health', '#alchemy-output').text.include?('Disease (p.')
    tab_lookup.call('tab-health', '#health-roll-alcohol').fire
    raise 'alcohol check failed' unless tab_lookup.call('tab-health', '#alchemy-output').text.include?('Alcohol check')

    tab_lookup.call('tab-equipment', '#econ-roll-gem').fire
    raise 'gem roll failed' unless tab_lookup.call('tab-equipment', '#econ-output').text.include?('Gem')

    abilities_grid = tab_lookup.call('tab-dashboard', '#dashboard-abilities-grid')
    first_ability_roll = abilities_grid.children.find { |n| n.respond_to?(:children) && n.children.any? { |c| c.is_a?(Java::JavafxSceneControl::Button) } }
    raise 'dashboard ability roll button missing' unless first_ability_roll
    first_ability_roll.children.find { |c| c.is_a?(Java::JavafxSceneControl::Button) }.fire
    raise 'dashboard ability roll failed' unless tab_lookup.call('tab-dashboard', '#dash-ability-output').text.include?('3d10 =')

    tab_lookup.call('tab-dashboard', '#dash-roll-init').fire
    raise 'dashboard init roll did not reach dice tray' if scene.lookup('#tray-spotlight-total').text == '-'

    scene.lookup('#tray-expr').text = '2d10+3'
    scene.lookup('#tray-roll-btn').fire
    raise 'dice tray roll failed' unless scene.lookup('#tray-spotlight-source').text == '2d10+3'
    raise 'dice tray feed empty' if scene.lookup('#tray-feed').children.empty?

    scene.lookup('#nav-tab-skills').fire
    raise 'left nav rail did not select skills tab' unless tab_pane.selection_model.selected_index == 2
    raise 'left nav active class missing' unless scene.lookup('#nav-tab-skills').style_class.contains('active')

    tab_lookup.call('tab-skills', '#skills-scope-toggle').fire
    raise 'skills all-scope toggle failed' unless tab_lookup.call('tab-skills', '#skills-grid').children.size > 50

    scene.lookup('#editors-drawer-toggle').fire
    drawer = scene.lookup('#editors-drawer-body')
    raise 'editors drawer did not expand' unless drawer.visible?
    scene.root.apply_css
    scene.root.layout
    raise "editors drawer overflowed vertically (#{drawer.height}px)" unless drawer.height.positive? && drawer.height < 320.0
    scene.lookup('#editors-drawer-toggle').fire
    raise 'editors drawer did not collapse' if drawer.visible?

    prev_char = app.instance_variable_get(:@character)
    slave_child = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male', age_years: 5)
    slave_row = Fatal::Social.row(race: 'Human', roll: 10, birth_status: 'legitimate')
    slave_child['social'].merge!('birth_status' => 'legitimate', 'class_roll' => 10, 'funds_rolls' => Array.new(slave_row[1], 1), 'birthplace_roll' => 1)
    slave_child['occupation'] = Fatal::Occupation.generate(slave_child, random: Random.new(1))
    app.instance_variable_set(:@character, slave_child)
    app.send(:show_character)
    app.send(:open_occupation)
    occ_ids = app.instance_variable_get(:@occupation_ids)
    raise 'minor slave occupation list leaked adult occupation' if occ_ids.include?('whore')
    raise 'minor slave occupation list missing baker' unless occ_ids.include?('baker')
    app.instance_variable_get(:@occupation_choice).selection_model.select(occ_ids.index('baker'))
    app.instance_variable_get(:@occupation_apply).fire
    raise 'manual occupation override was not saved' unless Fatal::Occupation.result(app.instance_variable_get(:@character))['id'] == 'baker'
    app.send(:open_occupation)
    reset_btn = app.instance_variable_get(:@occupation_reset)
    raise 'occupation override reset button missing' unless reset_btn
    reset_btn.fire
    raise 'occupation override did not reset to slave' unless Fatal::Occupation.result(app.instance_variable_get(:@character))['id'] == 'slave'
    app.instance_variable_set(:@character, prev_char)
    app.send(:show_character)

    scene.lookup('#dice-tray-toggle').fire
    raise 'dice tray did not hide' if scene.lookup('#dice-tray').visible?
    scene.lookup('#dice-tray-toggle').fire
    raise 'dice tray did not show' unless scene.lookup('#dice-tray').visible?

    scene.lookup('#nav-collapse-toggle').fire
    raise 'nav rail did not collapse' unless scene.lookup('#nav-tab-skills').style_class.contains('icon-only')
    scene.lookup('#nav-collapse-toggle').fire
    raise 'nav rail did not expand' if scene.lookup('#nav-tab-skills').style_class.contains('icon-only')

    scene.lookup('#quick-create-toggle').fire
    raise 'quick create strip did not hide' if scene.lookup('#quick-create-strip').visible?
    scene.lookup('#quick-create-toggle').fire
    raise 'quick create strip did not show' unless scene.lookup('#quick-create-strip').visible?

    scene.lookup('#theme-toggle-button').fire
    raise 'dark theme did not activate' unless scene.root.style_class.contains('theme-dark')
    scene.lookup('#theme-toggle-button').fire
    raise 'light theme did not restore' if scene.root.style_class.contains('theme-dark')

    scene.lookup('#command-palette-button').fire
    palette_win = app.instance_variable_get(:@command_palette_window)
    raise 'command palette did not open' unless palette_win && palette_win.showing?
    palette_win.scene.lookup('#cmd-palette-input').text = '2d10+4'
    raise 'command palette did not offer inline dice roll' unless palette_win.scene.lookup('#cmd-palette-list').items.first[:title].include?('2d10+4')
    palette_win.close

    # Verify occupation-specific editors appear in the command palette only when matching.
    palette_prev_char = app.instance_variable_get(:@character)
    [
      ['gladiator', 'ui.gladiator_culture.title'],
      ['chancellor', 'ui.chancellor_priesthood.title'],
      ['artist', 'ui.artist_skill.title']
    ].each do |occ_id, title_key|
      occ_char = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male', age_years: 25)
      occ_char['occupation_override'] = occ_id
      app.instance_variable_set(:@character, occ_char)
      titles = app.send(:build_palette_commands).map { |cmd| cmd[:title] }
      raise "command palette missing #{occ_id} editor" unless titles.include?(Fatal::I18n.t('en', title_key))
    end
    non_occ = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male', age_years: 25)
    non_occ['occupation_override'] = 'baker'
    app.instance_variable_set(:@character, non_occ)
    baker_titles = app.send(:build_palette_commands).map { |cmd| cmd[:title] }
    %w[ui.gladiator_culture.title ui.chancellor_priesthood.title ui.artist_skill.title].each do |title_key|
      raise "command palette leaked #{title_key} for baker" if baker_titles.include?(Fatal::I18n.t('en', title_key))
    end

    # Verify open_spell_book hides adult-tagged spells for underage casters.
    minor_mage = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male', age_years: 16)
    minor_mage['occupation_override'] = 'mage'
    app.instance_variable_set(:@character, minor_mage)
    app.send(:open_spell_book)
    minor_spells = app.instance_variable_get(:@spell_catalog)
    raise 'adult spell leaked into minor spell book combo box' if minor_spells.any? { |entry| entry['adult'] }
    app.instance_variable_get(:@spell_book_window).close
    app.instance_variable_set(:@character, palette_prev_char)
    app.send(:show_character)

    tab_lookup.call('tab-history', '#history-filter-rolls').fire
    raise 'history active filter class missing' unless tab_lookup.call('tab-history', '#history-filter-rolls').style_class.contains('active-filter')

    tab_lookup.call('tab-compendium', '#compendium-clear').fire
    raise 'compendium clear did not reset query' unless tab_lookup.call('tab-compendium', '#compendium-query').text.empty?

    raise 'default role should be aedile' unless scene.lookup('#role-aedile-btn').style_class.contains('active')
    app.instance_variable_get(:@workspace_tabs).select_tab(11)
    scene.lookup('#role-player-btn').fire
    raise 'player mode button not active' unless scene.lookup('#role-player-btn').style_class.contains('active')
    raise 'player mode did not redirect off aedile tab' unless tab_pane.selection_model.selected_index == 0
    raise 'campaigns nav button visible in player mode' if scene.lookup('#nav-tab-campaigns').visible?
    raise 'aedile nav button visible in player mode' if scene.lookup('#nav-tab-aedile').visible?
    raise 'player nav header not updated' unless scene.lookup('#nav-header-world').text == Fatal::I18n.t('en', 'ui.nav.group.world_player')
    raise 'gm-only combat foe button visible in player mode' if tab_lookup.call('tab-combat', '#combat-add-foe').visible?
    raise 'gm-only warfare button visible in player mode' if tab_lookup.call('tab-combat', '#warfare-resolve').visible?
    raise 'gm-only treasure button visible in player mode' if tab_lookup.call('tab-equipment', '#econ-roll-treasure').visible?
    raise 'gm-only rme button visible in player mode' if tab_lookup.call('tab-magic', '#magic-roll-rme').visible?
    raise 'gm-only settings rules box visible in player mode' if tab_lookup.call('tab-settings', '#settings-rules-box').visible?
    raise 'player settings note hidden in player mode' unless tab_lookup.call('tab-settings', '#settings-player-note').visible?
    palette_ids = app.instance_variable_get(:@workspace_tabs).nav_destinations.map { |d| d[:id] }
    raise 'hidden gm tab leaked into player command palette' if palette_ids.include?('tab-campaigns') || palette_ids.include?('tab-aedile')

    collect_texts = lambda do |node|
      texts = []
      texts << node.text.to_s if node.respond_to?(:text) && node.text
      node.children.each { |child| texts.concat(collect_texts.call(child)) } if node.respond_to?(:children)
      texts
    end

    # Verify corrupt saved JSON renders a corrupt badge in the Characters roster.
    ws_tabs = app.instance_variable_get(:@workspace_tabs)
    play_tabs = ws_tabs.instance_variable_get(:@play_tabs)
    orig_store = play_tabs.instance_variable_get(:@store)
    Dir.mktmpdir('fatal-corrupt-roster-', Dir.pwd) do |ws_dir|
      temp_store = Fatal::Persistence::WorkspaceStore.new(ws_dir)
      chars_dir = File.join(ws_dir, 'characters')
      Dir.mkdir(chars_dir) unless Dir.exist?(chars_dir)
      File.write(File.join(chars_dir, 'corrupt_smoke.json'), '{not valid json', encoding: 'UTF-8')
      play_tabs.instance_variable_set(:@store, temp_store)
      tab_lookup.call('tab-characters', '#workspace-refresh-chars').fire
      corrupt_label = Fatal::I18n.t('en', 'ui.workspace.characters.corrupt')
      roster_texts = collect_texts.call(tab_lookup.call('tab-characters', '#workspace-chars-grid'))
      raise 'corrupt save badge missing from roster' unless roster_texts.include?(corrupt_label)
    ensure
      play_tabs.instance_variable_set(:@store, orig_store)
      play_tabs.instance_variable_get(:@roster_cache).clear
      tab_lookup.call('tab-characters', '#workspace-refresh-chars').fire
    end

    # Verify Toggle Equip with no row selected displays the honest prompt instead of mutating.
    play_tabs.instance_variable_set(:@econ_selected_inv_index, nil)
    tab_lookup.call('tab-equipment', '#econ-toggle-equip').fire
    expected_no_item = Fatal::I18n.t('en', 'ui.workspace.equipment.no_item_selected')
    raise 'toggle equip without selection did not report prompt' unless tab_lookup.call('tab-equipment', '#econ-output').text == expected_no_item

    # Verify underage gating across Generator, Magic, and Compendium tabs.
    minor_smoke_prev = app.instance_variable_get(:@character)
    gen_age_field = tab_lookup.call('tab-generator', '#gen-age')
    gen_age_field.text = '16'
    gen_occ_items = tab_lookup.call('tab-generator', '#gen-occupation').items.to_a
    adult_occ_labels = Fatal::Occupation::ADULT_ONLY.map { |id| Fatal::I18n.t('en', "occupations.#{id}") }
    raise 'adult occupation leaked into underage generator dropdown' if gen_occ_items.any? { |lbl| adult_occ_labels.include?(lbl) }
    raise 'generator adult-hidden note missing for minor' unless tab_lookup.call('tab-generator', '#gen-adult-occ-note').visible?
    gen_age_field.text = ''

    minor_caster = Fatal::Rules::Generator.new(random: Random.new(31)).generate(name: '', race: 'Human', gender: 'Male', age_years: 16)
    minor_caster['occupation_override'] = 'mage'
    app.instance_variable_set(:@character, minor_caster)
    app.send(:show_character)
    magic_spell_items = tab_lookup.call('tab-magic', '#magic-spell-select').items.to_a
    adult_spell_names = Fatal::SpellBook.catalog.select { |s| s['adult'] }.map { |s| Fatal::SpellBook.display_name(s['name'], locale: 'en') }
    raise 'adult spell leaked into minor magic tab dropdown' if magic_spell_items.any? { |lbl| adult_spell_names.any? { |an| lbl.include?(an) } }
    raise 'magic adult-hidden note missing for minor' unless tab_lookup.call('tab-magic', '#magic-adult-note').visible?

    tab_lookup.call('tab-compendium', '#compendium-kind').selection_model.select(0)
    tab_lookup.call('tab-compendium', '#compendium-query').text = 'Develop Breasts'
    tab_lookup.call('tab-compendium', '#compendium-search').fire
    comp_texts = collect_texts.call(tab_lookup.call('tab-compendium', '#compendium-grid'))
    raise 'adult spell leaked into minor compendium search' if comp_texts.any? { |txt| txt.include?('Develop Breasts') }
    tab_lookup.call('tab-compendium', '#compendium-clear').fire

    app.instance_variable_set(:@character, minor_smoke_prev)
    app.send(:show_character)

    # Seed non-empty dice history and unsaved character id before switching language mid-edit.
    tab_lookup.call('tab-dice', '#dice-roll-button').fire
    dice_rows_before = tab_lookup.call('tab-dice', '#dice-history-grid').children.size
    raise 'dice history grid empty before language switch' unless dice_rows_before > 4
    tab_lookup.call('tab-characters', '#workspace-char-id').text = 'unsaved_smoke_id'

    app.instance_variable_get(:@workspace_tabs).select_tab(10)
    scene.lookup('#command-palette-button').fire
    open_modal = app.instance_variable_get(:@command_palette_window)
    raise 'modal should be showing before language switch' unless open_modal && open_modal.showing?
    app.instance_variable_get(:@language).selection_model.select(app.instance_variable_get(:@locale_keys).index('ru'))
    raise 'open modal was not closed on language switch' if open_modal.showing?
    ru_scene = app.instance_variable_get(:@stage).scene
    new_tab_pane = ru_scene.lookup('#workspace-tabs')
    raise 'tab selection not preserved across language switch' unless new_tab_pane.selection_model.selected_index == 10
    ru_tab_lookup = ->(tab_id, sel) { new_tab_pane.tabs.find { |tb| tb.id == tab_id }.content.lookup(sel) }
    raise 'history filter state lost on language switch' unless ru_tab_lookup.call('tab-history', '#history-filter-rolls').style_class.contains('active-filter')
    raise 'skills show-all state lost on language switch' unless ru_tab_lookup.call('tab-skills', '#skills-grid').children.size > 50
    raise 'tray expression lost on language switch' unless ru_scene.lookup('#tray-expr').text == '2d10+3'
    raise 'dice history lost on language switch' unless ru_tab_lookup.call('tab-dice', '#dice-history-grid').children.size == dice_rows_before
    raise 'unsaved char id lost on language switch' unless ru_tab_lookup.call('tab-characters', '#workspace-char-id').text == 'unsaved_smoke_id'
    raise 'ru locale tab title missing' unless new_tab_pane.tabs[10].text == Fatal::I18n.t('ru', 'ui.workspace.tabs.compendium')
    raise 'player mode lost on language switch' unless app.instance_variable_get(:@workspace_tabs).player_mode?
    raise 'ru player role label missing' unless ru_scene.lookup('#role-player-btn').text == Fatal::I18n.t('ru', 'ui.role.player')
    raise 'ru aedile role label missing' unless ru_scene.lookup('#role-aedile-btn').text == Fatal::I18n.t('ru', 'ui.role.aedile')
    raise 'ru player nav header missing' unless ru_scene.lookup('#nav-header-world').text == Fatal::I18n.t('ru', 'ui.nav.group.world_player')
    raise 'ru campaigns nav button leaked in player mode' if ru_scene.lookup('#nav-tab-campaigns').visible?
    ru_scene.lookup('#role-aedile-btn').fire
    raise 'aedile mode did not restore nav button' unless ru_scene.lookup('#nav-tab-aedile').visible?
    raise 'aedile mode did not restore world header' unless ru_scene.lookup('#nav-header-world').text == Fatal::I18n.t('ru', 'ui.nav.group.world')
    puts 'JavaFX skill allocation, occupation, weapon choices, 15 workspace tabs, player/aedile modes and locale switching: OK'
  rescue Exception => e # Ensure the JavaFX thread can signal failure to the caller.
    failure = e
  ensure
    stage.close if stage
    finished.count_down
  end
end

raise 'JavaFX smoke test timed out' unless finished.await(180, TimeUnit::SECONDS)
Platform.exit
raise failure if failure
