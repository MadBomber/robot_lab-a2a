#!/usr/bin/env ruby
# frozen_string_literal: true

# Usage: bundle exec ruby examples/02_interactive_a2a_tool/client.rb
#
# Start the server first:
#   bundle exec ruby examples/02_interactive_a2a_tool/server.rb
#
# Or run both together:
#   bundle exec ruby examples/run 02_interactive_a2a_tool
#
# What this demo shows:
#
#   Turn 1 — client sends an initial topic.
#             The robot calls AskUserTool with question:, choices:, and default:,
#             which suspends the robot thread and returns an input_required task.
#             The status message contains the formatted prompt — question text,
#             a numbered choice list, and the default value.
#
#   Turn 2 — client reads the prompt and sends a follow-up with task_id: pointing
#             at the same task. The adapter resumes the robot thread with the
#             answer, the robot completes, and the task reaches "completed".

require_relative '../common_config'

URL = 'http://localhost:9292/personal-greeter'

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
    Sending topic: 'the A2A protocol'

HEREDOC

task1 = client.send_task(message: A2A::Models::Message.user('the A2A protocol'))

state1   = task1.status.state
question = task1.status.message&.parts&.first&.text

puts "  Task ID: #{task1.id}"
puts "  State:   #{state1}"
puts "  Question: #{question}" if question
puts

if state1 != A2A::Models::Types::TaskState::INPUT_REQUIRED
  puts "Expected input_required — got #{state1.inspect}."
  puts 'The robot may not have an AskUserTool injected (check server interactive: mode).'
  exit 1
end

divider

# ---------------------------------------------------------------------------
# Turn 2 — answer the robot's question using the same task ID
# ---------------------------------------------------------------------------
puts <<~HEREDOC

  === Turn 2: Answer ===
    Answering: 'Alice'

HEREDOC

begin
  task2 = client.send_task(
    message: A2A::Models::Message.user('Alice'),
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
  turn1_ok   = state1 == A2A::Models::Types::TaskState::INPUT_REQUIRED
  turn2_ok   = state2 == A2A::Models::Types::TaskState::COMPLETED
  reply_ok   = reply&.include?('Alice')
  choices_ok = question&.include?('1. Alice')
  default_ok = question&.include?('Default: Friend')

  puts <<~HEREDOC
      Turn 1 returned input_required   : #{turn1_ok   ? 'PASS' : 'FAIL'}
      Prompt contains numbered choices : #{choices_ok ? 'PASS' : 'FAIL'}
      Prompt shows default value       : #{default_ok ? 'PASS' : 'FAIL'}
      Turn 2 completed after answer    : #{turn2_ok   ? 'PASS' : 'FAIL'}
      Reply mentions the caller name   : #{reply_ok   ? 'PASS' : 'FAIL'}

  HEREDOC

  all_ok = turn1_ok && turn2_ok && reply_ok && choices_ok && default_ok
  puts(all_ok ? 'All assertions passed.' : 'One or more assertions failed.')
rescue A2A::Error => e
  puts <<~HEREDOC
      A2A error on Turn 2: #{e.message}

    === Verification ===
      Turn 1 returned input_required : #{state1 == A2A::Models::Types::TaskState::INPUT_REQUIRED ? 'PASS' : 'FAIL'}
      Turn 2 completed after answer  : FAIL
  HEREDOC
end
