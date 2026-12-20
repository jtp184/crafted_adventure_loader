module CraftedAdventureLoader
  # Runs transport events against the same journal used by the portal.
  class Replay
    def initialize(store, session_id)
      @store = store
      @session_id = session_id
    end

    def run(events)
      events.map do |entry|
        event = entry.fetch(:event).to_sym
        args = entry.except(:event)
        case event
        when :offer then @store.propose(@session_id, **args)
        when :cancel then @store.cancel(@session_id, **args)
        when :confirm then @store.confirm(@session_id, **args)
        when :complete then @store.complete(@session_id, **args)
        when :disconnect then @store.disconnect(@session_id, **args)
        else raise ArgumentError, "Unknown replay event #{event}"
        end
      end
    end
  end
end
