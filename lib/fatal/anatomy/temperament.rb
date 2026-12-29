# frozen_string_literal: true
# pattern: Functional Core
# Reason: Evaluates temperament rolls, modifiers, and rankings purely.

module Fatal
  # Highest and second-highest temperaments are interpreted together (pp. 125, 129).
  class Temperament
    def self.ranking(scores)
      maximum = scores.values.max
      dominant = scores.select { |_name, value| value == maximum }.keys
      if dominant.length > 1
        { 'dominant' => dominant, 'secondary' => dominant, 'top_tie' => true }
      else
        second = scores.reject { |name, _| name == dominant.first }.values.max
        { 'dominant' => dominant, 'secondary' => scores.select { |_name, value| value == second }.keys,
          'top_tie' => false }
      end
    end
  end
end
