# frozen_string_literal: true
# pattern: Functional Core
# Reason: Classifies already-adjusted disposition rolls without changing them.

module Fatal
  DispositionProfile = Data.define(:ethicality, :morality, :grid_code)

  # Disposition and tendencies for each axis and 7x7 combined grid (pp. 103-108).
  class Disposition
    BOUNDS = [5, 15, 30, 70, 85, 95, 100].freeze
    ETHICALITY = %w[unethical unethical_neutral neutral_unethical neutral neutral_ethical ethical_neutral ethical].freeze
    MORALITY = %w[immoral immoral_neutral neutral_immoral neutral neutral_moral moral_neutral moral].freeze

    ETHICAL_CODE = {
      'ethical' => 'E', 'ethical_neutral' => 'E w/N', 'neutral_ethical' => 'N w/E',
      'neutral' => 'N', 'neutral_unethical' => 'N w/U', 'unethical_neutral' => 'U w/N',
      'unethical' => 'U'
    }.freeze

    MORAL_CODE = {
      'moral' => 'M', 'moral_neutral' => 'M w/N', 'neutral_moral' => 'N w/M',
      'neutral' => 'N', 'neutral_immoral' => 'N w/I', 'immoral_neutral' => 'I w/N',
      'immoral' => 'I'
    }.freeze

    # Verified from Corebook p. 105 matrix (rows: moral -> immoral, cols: ethical -> unethical).
    GRID_ROWS = {
      'moral' => ['EM', 'EM w/NM', 'NM w/EM', 'NM', 'NM w/UM', 'UM w/NM', 'UM'].freeze,
      'moral_neutral' => ['EM w/EN', 'EM w/NN', 'NM w/EN', 'NM w/NN', 'NM w/UN', 'UM w/NN', 'UM w/UN'].freeze,
      'neutral_moral' => ['EN w/EM', 'EN w/NM', 'NN w/EM', 'NN w/NM', 'NN w/UM', 'UN w/NM', 'UN w/UM'].freeze,
      'neutral' => ['EN', 'EN w/NN', 'NN w/EN', 'NN', 'NN w/UN', 'UN w/NN', 'UN'].freeze,
      'neutral_immoral' => ['EN w/EI', 'EN w/NI', 'NN w/EI', 'NN w/NI', 'NN w/UI', 'UN w/NI', 'UN w/UI'].freeze,
      'immoral_neutral' => ['EI w/EN', 'EI w/NN', 'NI w/EN', 'NI w/NN', 'NI w/UN', 'UI w/NN', 'UI w/UN'].freeze,
      'immoral' => ['EI', 'EI w/NI', 'NI w/EI', 'NI', 'NI w/UI', 'UI w/NI', 'UI'].freeze
    }.freeze

    ETHICAL_COLS = %w[ethical ethical_neutral neutral_ethical neutral neutral_unethical unethical_neutral unethical].freeze

    def self.result(scores)
      return nil unless scores.is_a?(Hash)

      ethicality = classify(scores['Ethicality'], ETHICALITY)
      morality = classify(scores['Morality'], MORALITY)
      return nil unless ethicality && morality

      DispositionProfile.new(
        ethicality: ethicality,
        morality: morality,
        grid_code: grid_code(ethicality, morality)
      )
    end

    def self.grid_code(ethicality, morality)
      row = GRID_ROWS[morality]
      col = ETHICAL_COLS.index(ethicality)
      return nil unless row && col

      row.fetch(col)
    end

    # Changing to an unfamiliar disposition requires (3 + 1d4) months at 50% AP (p. 108).
    def self.change_adjustment(prior_familiar: false, random: Random.new)
      return { 'months' => 0, 'ap_multiplier' => 1.0, 'source_page' => 108 }.freeze if prior_familiar

      months = 3 + random.rand(1..4)
      { 'months' => months, 'ap_multiplier' => 0.5, 'source_page' => 108 }.freeze
    end

    def self.classify(score, labels)
      return nil unless score.is_a?(Integer) && (1..100).cover?(score)

      labels.fetch(BOUNDS.index { |maximum| score <= maximum })
    end

    private_class_method :classify
  end
end
