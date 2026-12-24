#!/usr/bin/env ruby
# frozen_string_literal: true

# Usage: bundle exec ruby examples/04_io_bridge/client.rb
#
# Start the server first:
#   bundle exec ruby examples/04_io_bridge/server.rb
#
# Or run both together:
#   bundle exec ruby examples/run 04_io_bridge
#
# What this demo shows:
#
#   Turn 1 — client sends a topic ('stoicism').
#             QuoteRobot writes the prompt to @output (buffered by IoBridge)
#             then calls @input.gets. IoBridge flushes the buffer as the
#             input_required message and blocks. The A2A task enters the
#             input_required state with the prompt as its status message.
#
#   Turn 2 — client sends a follow-up with task_id: pointing at the same task.
#             IoBridge pushes the answer to the robot thread, unblocking gets.
#             The robot completes and the task reaches the "completed" state.

require_relative '../common_config'

URL = 'http://localhost:9292/quote-robot'

client = A2A.client(url: URL)

def divider = puts('─' * 60)

# ---------------------------------------------------------------------------
# Discover the agent
# ---------------------------------------------------------------------------
puts
puts '=== Agent Card ==='
card = client.agent_card
puts <<~HEREDOC
    Name:        #{card.name}
    Description: #{card.description}

HEREDOC

divider

# ---------------------------------------------------------------------------
# Turn 1 — initial request; expect input_required
# ---------------------------------------------------------------------------
puts <<~HEREDOC

  === Turn 1: Initial request ===
    Sending topic: 'stoicism'

HEREDOC

task1 = client.send_task(message: A2A::Models::Message.user('stoicism'))

state1  = task1.status.state
prompt  = task1.status.message&.parts&.first&.text

puts "  Task ID: #{task1.id}"
puts "  State:   #{state1}"
puts "  Prompt:  #{prompt}" if prompt
puts

if state1 != A2A::Models::Types::TaskState::INPUT_REQUIRED
  puts "Expected input_required — got #{state1.inspect}."
  puts 'Check that the server is running with interactive: :io_bridge.'
  exit 1
end

divider

# ---------------------------------------------------------------------------
# Turn 2 — answer the robot's question using the same task ID
# ---------------------------------------------------------------------------
puts <<~HEREDOC

  === Turn 2: Answer ===
    Answering: 'Ada'

HEREDOC

begin
  task2 = client.send_task(
    message: A2A::Models::Message.user('Ada'),
    task_id: task1.id
  )

  state2 = task2.status.state
  reply  = task2.artifacts&.first&.parts&.first&.text

  puts "  Task ID: #{task2.id}"
  puts "  State:   #{state2}"
  puts "  Reply:   #{reply}" if reply
  puts

  divider
  puts

  puts '=== Verification ==='
  turn1_ok = state1 == A2A::Models::Types::TaskState::INPUT_REQUIRED
  turn2_ok = state2 == A2A::Models::Types::TaskState::COMPLETED
  reply_ok = reply&.include?('Ada')

  puts <<~HEREDOC
      Turn 1 returned input_required : #{turn1_ok ? 'PASS' : 'FAIL'}
      Turn 2 completed after answer  : #{turn2_ok ? 'PASS' : 'FAIL'}
      Reply addresses the caller     : #{reply_ok ? 'PASS' : 'FAIL'}

  HEREDOC

  all_ok = turn1_ok && turn2_ok && reply_ok
  puts(all_ok ? 'All assertions passed.' : 'One or more assertions failed.')
rescue A2A::Error => e
  puts <<~HEREDOC
      A2A error on Turn 2: #{e.message}

    === Verification ===
      Turn 1 returned input_required : #{state1 == A2A::Models::Types::TaskState::INPUT_REQUIRED ? 'PASS' : 'FAIL'}
      Turn 2 completed after answer  : FAIL
  HEREDOC
end
