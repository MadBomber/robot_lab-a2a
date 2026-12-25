# frozen_string_literal: true

module RobotLab
  module A2A
    # Publishes a finished run's reply text on its A2A task.
    #
    # Shared by RobotAdapter and NetworkAdapter.
    module TaskReply
      private

      # Does nothing if the task was canceled in the meantime.
      #
      # The artifact is emitted before the final status: a completed status ends
      # an A2A 1.0 stream, so a client may stop reading once it arrives.
      # :reek:UtilityFunction -- drives the task lifecycle on the given context.
      # :reek:FeatureEnvy -- the context is the subject of the A2A executor protocol.
      def complete_with_reply(context, reply)
        return if context.task.terminal?

        artifact = ::A2A::Models::Artifact.new(
          parts: [::A2A::Models::Part.text(reply.to_s)],
          name: 'reply'
        )
        context.emit_artifact(artifact, last_chunk: true)
        context.task.complete!(artifacts: [artifact])
        context.emit_status
      end
    end
  end
end
