# frozen_string_literal: true
# pattern: Functional Core
# Reason: Manages immutable campaign state, party membership, world clock, encounters, and adventure log purely.

require_relative '../core/error'
require_relative '../time/world_clock'

module Fatal
  # Campaign workspace model combining WorldClock, party character IDs, NPCs, encounters, and notes.
  module Campaign
    CampaignState = Data.define(:id, :name, :world_clock, :party_ids, :npc_ids, :encounters, :treasure_log, :notes, :tracker) do
      def initialize(id:, name:, world_clock: Time::WorldClock.new, party_ids: [], npc_ids: [], encounters: [], treasure_log: [], notes: '', tracker: nil)
        super(
          id: id.to_s.freeze,
          name: name.to_s.freeze,
          world_clock: world_clock,
          party_ids: party_ids.map(&:to_s).freeze,
          npc_ids: npc_ids.map(&:to_s).freeze,
          encounters: encounters.freeze,
          treasure_log: treasure_log.freeze,
          notes: notes.to_s.freeze,
          tracker: tracker
        )
      end

      def add_party_member(char_id)
        id_s = char_id.to_s
        return self if party_ids.include?(id_s)

        with(party_ids: party_ids + [id_s])
      end

      def remove_party_member(char_id)
        with(party_ids: party_ids - [char_id.to_s])
      end

      def add_npc_member(npc_id)
        id_s = npc_id.to_s
        return self if npc_ids.include?(id_s)

        with(npc_ids: npc_ids + [id_s])
      end

      def remove_npc_member(npc_id)
        with(npc_ids: npc_ids - [npc_id.to_s])
      end

      def advance_time(rounds: 0, minutes: 0, hours: 0, days: 0, months: 0, rule_settings: Core::RuleSettings.default)
        res = world_clock.advance(rounds: rounds, minutes: minutes, hours: hours, days: days, months: months, rule_settings: rule_settings)
        with(world_clock: res.clock)
      end

      def log_treasure(entry)
        with(treasure_log: treasure_log + [entry.freeze])
      end

      def to_h
        data = {
          'id' => id,
          'name' => name,
          'world_clock' => world_clock.to_h,
          'party_ids' => party_ids,
          'npc_ids' => npc_ids,
          'encounters' => encounters,
          'treasure_log' => treasure_log,
          'notes' => notes
        }
        data['tracker'] = tracker if tracker
        data
      end

      def self.from_h(data)
        raise Error.new('errors.invalid_campaign') unless data.is_a?(Hash) && %w[id name].all? { |k| data.key?(k) }

        new(
          id: data.fetch('id'),
          name: data.fetch('name'),
          world_clock: data['world_clock'] ? Time::WorldClock.from_h(data['world_clock']) : Time::WorldClock.new,
          party_ids: data.fetch('party_ids', []),
          npc_ids: data.fetch('npc_ids', []),
          encounters: data.fetch('encounters', []),
          treasure_log: data.fetch('treasure_log', []),
          notes: data.fetch('notes', ''),
          tracker: data['tracker']
        )
      end
    end
  end
end
