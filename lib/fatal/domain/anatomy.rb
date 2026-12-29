# frozen_string_literal: true
# pattern: Functional Core
# Reason: Derives anatomy and vitality from an immutable character snapshot.

module Fatal
  module Domain
    # Age stage, body measurements, vitality, appearance, allergies, and demonic ancestry (pp. 12-58).
    class Anatomy
      def original_rolls
        @snapshot.roll(:body_rolls)
      end

      CHILD_CATEGORIES = %w[infant child puberty].freeze

      def initialize(character)
        @character = character
        @snapshot = character.snapshot
      end

      def has_body?
        @snapshot.supports?(:body)
      end

      def has_age?
        @snapshot.supports?(:age)
      end

      def age_data
        @snapshot.roll(:age)
      end

      def original_age_rolls
        @snapshot.roll(:age_rolls)
      end

      def age_years
        has_age? ? age_data.fetch('years') : nil
      end

      def lifespan_extension_percent
        has_age? ? age_data.fetch('lifespan_extension_percent') : 0
      end

      def elf_forest_roll
        has_age? ? age_data['elf_forest_roll'] : nil
      end

      def elf_lifespan
        return @elf_lifespan if defined?(@elf_lifespan)

        @elf_lifespan = has_age? && elf_forest_roll ? Age.elf_lifespan(age_data) : nil
      end

      def age_category
        return @age_category if defined?(@age_category)

        @age_category = has_age? ? Age.category(age_data, race: @snapshot.race) : nil
      end

      # Canonical repository adulthood gate (18+ years and past puberty).
      def adult?
        return @adult if defined?(@adult)

        @adult = has_age? && age_years >= 18 && !CHILD_CATEGORIES.include?(age_category)
      end

      def young_adult_body
        Body.with_choices(@snapshot.raw_data)
      end

      def cup_size
        return @cup_size if defined?(@cup_size)
        return @cup_size = nil unless adult? && @snapshot.gender == 'Female'

        @cup_size = CupSize.result(@snapshot.raw_data)
      end

      def sexual_measurements
        return @sexual_measurements if defined?(@sexual_measurements)
        return @sexual_measurements = nil unless adult?

        @sexual_measurements = SexualMeasurements.result(@snapshot.raw_data)
      end

      def vaginal_circumference
        return @vaginal_circumference if defined?(@vaginal_circumference)
        return @vaginal_circumference = nil unless adult? && @snapshot.gender == 'Female'

        @vaginal_circumference = VaginalCircumference.result(@snapshot.raw_data)
      end

      def anal_measurements
        return @anal_measurements if defined?(@anal_measurements)
        return @anal_measurements = nil unless adult?

        @anal_measurements = AnalMeasurements.result(@snapshot.raw_data)
      end

      def hymen_resistance
        return @hymen_resistance if defined?(@hymen_resistance)
        return @hymen_resistance = nil unless adult? && @snapshot.gender == 'Female'

        @hymen_resistance = HymenResistance.result(@snapshot.raw_data)
      end

      def chest_measurements
        return @chest_measurements if defined?(@chest_measurements)
        return @chest_measurements = nil unless adult?

        @chest_measurements = ChestMeasurements.result(@snapshot.raw_data)
      end

      def current_body
        return @current_body if defined?(@current_body)
        return @current_body = nil unless has_body?

        body = has_age? ? Body.at_age(young_adult_body, category: age_category, years: age_years) : young_adult_body
        body = body.merge('weight_pounds' => body.fetch('weight_pounds') * Rational(3, 4)) if MentalIllnesses.anorexia?(@snapshot.raw_data)
        @current_body = body.freeze
      end

      def breadth
        return @breadth if defined?(@breadth)

        @breadth = has_body? ? Body.breadth(current_body, race: @snapshot.race) : nil
      end

      def bmi
        return @bmi if defined?(@bmi)

        @bmi = has_body? ? Body.bmi(current_body) : nil
      end

      def nonpositive_weight?
        has_body? && !current_body.fetch('weight_pounds').positive?
      end

      def life_points
        return @life_points if defined?(@life_points)

        @life_points = has_body? ? Vitality.life(@snapshot.raw_data) : nil
      end

      def unconscious_threshold
        return nil unless life_points&.positive?

        life_points / 5
      end

      def body_parts
        return @body_parts if defined?(@body_parts)

        @body_parts = has_body? ? Vitality.body_parts(@snapshot.raw_data) : nil
      end

      def head_face_percent
        @snapshot.choice(:head_face_percent)
      end

      def effective_vision_roll
        return nil unless @snapshot.supports?(:vision)

        Vision.effective_roll(@snapshot.raw_data)
      end

      def vision
        return @vision if defined?(@vision)
        return @vision = nil unless @snapshot.supports?(:vision)

        @vision = Vision.for_roll(effective_vision_roll) if effective_vision_roll
      end

      def supernatural_vision?
        @snapshot.supports?(:vision) && Vision.supernatural?(@snapshot.raw_data)
      end

      def low_light_vision?
        Vision.low_light?(@snapshot.race)
      end

      def skin_color
        return nil unless @snapshot.supports?(:appearance)

        return 'very_pale' if @snapshot.supports?(:anakim_traits) && @snapshot.roll(:anakim_traits).include?(21)

        Appearance.skin(race: @snapshot.race, roll: @snapshot.roll(:appearance).fetch('skin_roll'))
      end

      def hair_color
        return nil unless @snapshot.supports?(:appearance)

        Appearance.hair(race: @snapshot.race, roll: @snapshot.roll(:appearance).fetch('hair_roll'))
      end

      def aged_hair_color
        return nil unless @snapshot.supports?(:hair_details) && has_age?

        Appearance.age_hair_color(age_category)
      end

      def hair_length
        return @hair_length if defined?(@hair_length)
        return @hair_length = nil unless @snapshot.supports?(:hair_details) && has_age?

        @hair_length = Appearance.length(@snapshot.roll(:hair_details), race: @snapshot.race, age: age_years, category: age_category)
      end

      def hair_type
        return @hair_type if defined?(@hair_type)
        return @hair_type = nil unless @snapshot.supports?(:hair_details)

        @hair_type = Appearance.hair_type(@snapshot.roll(:hair_details), race: @snapshot.race, gender: @snapshot.gender,
                                          category: age_category, choice: @snapshot.raw_data['hair_type_choice'])
      end

      def eye_color
        return nil unless @snapshot.supports?(:eye_roll)

        Appearance.eyes(race: @snapshot.race, roll: @snapshot.roll(:eye_roll))
      end

      def facial_feature
        return @facial_feature if defined?(@facial_feature)
        return @facial_feature = nil unless @snapshot.supports?(:facial_feature)

        @facial_feature = FacialFeature.result(@snapshot.roll(:facial_feature), gender: @snapshot.gender)
      end

      def body_features
        @snapshot.supports?(:body_features) ? @snapshot.roll(:body_features) : nil
      end

      def tongue_length
        return @tongue_length if defined?(@tongue_length)
        return @tongue_length = nil unless @snapshot.supports?(:tongue_roll)

        length = Tongue.length(race: @snapshot.race, category: age_category, roll: @snapshot.roll(:tongue_roll))
        if @snapshot.supports?(:anakim_physical_traits)
          length *= AnakimTraits.tongue_multiplier(@snapshot.roll(:anakim_physical_traits))
        end
        @tongue_length = length
      end

      def allergies
        return @allergies if defined?(@allergies)
        return @allergies = nil unless @snapshot.supports?(:allergies)

        @allergies = Allergies.results(@snapshot.raw_data)
      end

      def anakim_traits
        @snapshot.supports?(:anakim_traits) ? @snapshot.roll(:anakim_traits) : [].freeze
      end
    end
  end
end
