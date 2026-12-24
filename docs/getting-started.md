# Getting Started

## Requirements

- Ruby >= 4.0.9
- The `robot_lab` gem (provides `RobotLab::Robot` and `RobotLab::Network`)
- Bundler

## Installation

### As a gem dependency

Add to your `Gemfile`:

```ruby
gem "robot_lab-a2a"
```

Then run:

```bash
bundle install
```

### As a local path dependency (for development)

If you are working directly in this repo or have a local checkout of `robot_lab-a2a`:

```ruby
# Gemfile
gem "robot_lab-a2a", path: "../robot_lab-a2a"
```

The gem also depends on `simple_a2a` 1.0 or newer, which implements A2A 1.0. To work against a local checkout of it, use a path dependency for that too:

```ruby
gem "simple_a2a", path: "../simple_a2a"
```

## Sync Robot (5 minutes)

### 1. Define your robot

```ruby
# my_robot.rb
require "robot_lab"

class GreeterRobot < RobotLab::Robot
  def initialize
    super(
      name: "Greeter",
      description: "Returns a greeting for any input",
      model: "gpt-4o-mini"
    )
  end

  # robot_lab-a2a calls run(text) and expects a result with a .reply method
end
```

### 2. Start the server

```ruby
# server.rb
require "robot_lab/a2a"
require_relative "my_robot"

robot = GreeterRobot.new

RobotLab::A2A::Server.new(port: 9292)
  .add_robot(robot, name: "Greeter", description: "Returns a greeting")
  .run
```

```bash
bundle exec ruby server.rb
# serves http://localhost:9292 until interrupted (the server prints nothing on startup)
```

### 3. Send a task

The server exposes each robot at its DNS-label path. `GreeterRobot` registered as `"Greeter"` becomes `/greeter`.

Requests are JSON-RPC 2.0 POSTs to that path; the A2A method name goes in the body:

```bash
curl -X POST http://localhost:9292/greeter \
  -H "Content-Type: application/json" \
  -H "A2A-Version: 1.0" \
  -d '{"jsonrpc": "2.0", "id": "1", "method": "SendMessage",
       "params": {"message": {"messageId": "m1", "role": "ROLE_USER", "parts": [{"text": "Hello!"}]}}}'
```

`SendMessage` returns a single JSON-RPC response whose `result.task` is the task: `result.task.status.state` is `"TASK_STATE_COMPLETED"` and the robot's reply is the text part of `result.task.artifacts[0]` (the artifact is named `"reply"`). To receive SSE events instead, use the `SendStreamingMessage` method with the same `params`; the reply arrives as an `artifactUpdate` event just before the final `statusUpdate`.

A request without an `A2A-Version` header is treated as A2A 0.3, as the specification requires. Clients of that version are served too, with the 0.3 method and state names (`message/send`, `"completed"`).

### 4. Inspect the agent card

Every registered agent exposes its agent card at `.well-known/agent-card.json` under its path (via `simple_a2a`):

```bash
curl -H "A2A-Version: 1.0" http://localhost:9292/greeter/.well-known/agent-card.json
```

## What's next

- [Interactive Modes](interactive-modes.md) — enable multi-turn conversations with `:a2a_tool` or `:io_bridge`
- [Server API](server-api.md) — full reference for `Server.new`, `add_robot`, `add_network`, `run`, and `to_app`
