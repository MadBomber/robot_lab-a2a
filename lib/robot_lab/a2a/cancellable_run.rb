# frozen_string_literal: true

module RobotLab
  module A2A
    # Lets an A2A client stop a run that is in progress.
    #
    # Shared by RobotAdapter and NetworkAdapter. Each run has a thread of its
    # own, listed in Registry under the task ID, for #cancel to kill.
    module CancellableRun
      # Stops the task's run, if there is one, and marks the task canceled.
      # :reek:FeatureEnvy -- tears down the registry entry it looked up.
      def cancel(context)
        task_id = context.task.id
        entry   = Registry.fetch(task_id)
        if entry
          entry.thread.kill
          Registry.delete(task_id)
          # Wakes a request waiting for the thread's next event. The thread cannot
          # do it: killed before it first runs, it never reaches an ensure block.
          entry.event_queue&.push({ type: :stopped })
        end
        super
      end

      private

      # Runs the block on its own thread and completes the task with the text
      # it returns, unless the task is canceled first. Raises what the block raises.
      # :reek:FeatureEnvy -- drives the task lifecycle on the given context.
      # :reek:TooManyStatements -- linear: spawn, register, wait, settle, clean up.
      def run_to_completion(context)
        finished = false
        task_id  = context.task.id
        thread   = Thread.new { yield.tap { finished = true } }
        thread.report_on_exception = false # raised to the caller by #value
        Registry.register(task_id, Registry::Entry.new(thread: thread, event_queue: nil, answer_queue: nil))

        reply = thread.value
        finished ? complete_with_reply(context, reply) : settle_canceled(context.task)
      ensure
        thread&.kill
        Registry.delete(task_id)
      end

      # #cancel normally marks the task itself. A storage backend that hands out
      # copies leaves this run's own copy untouched, so mark that one too.
      # :reek:UtilityFunction -- pure transition on the given task.
      def settle_canceled(task)
        task.cancel! unless task.terminal?
      end
    end
  end
end
