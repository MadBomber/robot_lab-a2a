# frozen_string_literal: true

require 'test_helper'
require 'async'
require 'json'
require 'rack/mock_request'

module RobotLab
  module A2A
    # Drives Server#to_app through the real simple_a2a stack, so a change in the
    # protocol surface shows up here rather than being hidden by task doubles.
    class ProtocolTest < Minitest::Test
      State  = ::A2A::Models::Types::TaskState
      Result = Struct.new(:reply)

      class EchoRobot
        def name        = 'echo'
        def description = 'Echoes'
        def run(input)  = Result.new("echo: #{input}")
      end

      class AskingRobot
        attr_reader :local_tools

        def initialize  = (@local_tools = [])
        def name        = 'asker'
        def description = 'Asks for a name'

        def run(_input)
          Result.new("Hello, #{@local_tools.last.execute(question: 'Your name?')}")
        end
      end

      class FailingRobot
        def name        = 'failing'
        def description = 'Always fails'
        def run(_input) = raise('boom')
      end

      # Never finishes by itself; records whether its run was stopped.
      class BusyRobot
        attr_reader :local_tools, :started, :stopped
        attr_accessor :input, :output

        def initialize  = (@local_tools = [])
        def name        = 'busy'
        def description = 'Works for a long time'

        def run(*, **)
          @started = true
          sleep
        ensure
          @stopped = true
        end
      end

      def setup    = Registry.clear
      def teardown = Registry.clear

      # --- agent card ---

      def test_agent_card_satisfies_the_protocol
        card = card_for(EchoRobot.new, 'HTTP_A2A_VERSION' => '1.0')

        assert_predicate card, :valid?
        assert(card.skills.all?(&:valid?))
        assert card.capabilities.streaming
        assert_equal ['http://localhost:9292/echo'], card.supported_interfaces.map(&:url)
        assert_equal ['1.0'], card.supported_interfaces.map(&:protocol_version)
      end

      # --- SendMessage ---

      def test_send_message_returns_a_completed_task
        task = send_message(app_for(EchoRobot.new), '/echo', 'hi')

        assert_equal State::COMPLETED, task.state
        assert_equal 'echo: hi', reply_of(task)
      end

      def test_send_message_from_a_0_3_client
        params = { message: { kind: 'message', messageId: 'm1', role: 'user', parts: [{ kind: 'text', text: 'hi' }] } }
        result = rpc(app_for(EchoRobot.new), '/echo', 'message/send', params, version: '0.3')['result']

        assert_equal 'completed', result.dig('status', 'state')
        assert_equal 'echo: hi', result.dig('artifacts', 0, 'parts', 0, 'text')
      end

      def test_interactive_task_resumes_when_the_message_names_it
        app   = app_for(AskingRobot.new, interactive: :a2a_tool)
        asked = send_message(app, '/asker', 'greet me')

        assert_equal State::INPUT_REQUIRED, asked.state
        assert_equal 'Your name?', asked.status.message.text_content

        done = send_message(app, '/asker', 'Ada', taskId: asked.id)

        assert_equal asked.id, done.id
        assert_equal State::COMPLETED, done.state
        assert_equal 'Hello, Ada', reply_of(done)
      end

      # --- SendStreamingMessage ---

      def test_stream_delivers_the_reply_before_the_final_status
        events = stream_message(app_for(EchoRobot.new), '/echo', 'hi')

        assert_equal %w[task statusUpdate artifactUpdate statusUpdate], events.flat_map(&:keys)
        assert_equal 'echo: hi', events[2].dig('artifactUpdate', 'artifact', 'parts', 0, 'text')
        assert_equal State::COMPLETED, events.last.dig('statusUpdate', 'status', 'state')
      end

      def test_interactive_task_resumes_over_a_stream
        app   = app_for(AskingRobot.new, interactive: :a2a_tool)
        asked = stream_message(app, '/asker', 'greet me')

        assert_equal State::INPUT_REQUIRED, asked.last.dig('statusUpdate', 'status', 'state')

        done = stream_message(app, '/asker', 'Ada', taskId: asked.first.dig('task', 'id'))

        assert_equal 'Hello, Ada', done[-2].dig('artifactUpdate', 'artifact', 'parts', 0, 'text')
        assert_equal State::COMPLETED, done.last.dig('statusUpdate', 'status', 'state')
      end

      # --- failure and cancellation ---

      def test_a_raising_robot_leaves_its_task_failed
        storage = ::A2A::Storage::Memory.new
        app     = app_for(FailingRobot.new, storage: storage)
        body    = rpc(app, '/failing', 'SendMessage', { message: user_message('hi') })

        assert body['error']
        assert_equal State::FAILED, storage.list.first.state
      end

      def test_cancel_ends_a_task_waiting_for_input
        app      = app_for(AskingRobot.new, interactive: :a2a_tool)
        asked    = send_message(app, '/asker', 'greet me')
        canceled = rpc(app, '/asker', 'CancelTask', { id: asked.id })['result']

        assert_equal State::CANCELED, canceled.dig('status', 'state')
        assert_nil Registry.fetch(asked.id)
      end

      %i[none a2a_tool io_bridge].each do |mode|
        define_method(:"test_cancel_stops_a_working_robot_in_#{mode}_mode") do
          robot   = BusyRobot.new
          storage = ::A2A::Storage::Memory.new

          assert_cancel_stops robot, Server.new(interactive: mode, storage: storage).add_robot(robot), storage
        end
      end

      def test_cancel_stops_a_working_network
        network = BusyRobot.new
        storage = ::A2A::Storage::Memory.new

        assert_cancel_stops network, Server.new(storage: storage).add_network(network, name: 'busy'), storage
      end

      private

      def app_for(robot, **) = Server.new(**).add_robot(robot).to_app

      def card_for(robot, headers)
        response = Rack::MockRequest.new(app_for(robot)).get("/#{robot.name}/.well-known/agent-card.json", headers)
        ::A2A::Models::AgentCard.from_hash(JSON.parse(response.body))
      end

      # Cancels while the original SendMessage is still waiting for its answer.
      def assert_cancel_stops(runner, server, storage)
        app = server.to_app
        Sync do |reactor|
          reactor.with_timeout(5) do
            sender = reactor.async { send_message(app, '/busy', 'work') }
            sleep 0.005 until runner.started
            task_id = storage.list.first.id
            rpc(app, '/busy', 'CancelTask', { id: task_id })

            assert_equal State::CANCELED, sender.wait.state
            assert_equal State::CANCELED, storage.find(task_id).state
            assert_nil Registry.fetch(task_id)
          ensure
            sender&.stop
          end
        end
        wait_until { runner.stopped }
      end

      def user_message(text, **ids) = ::A2A::Models::Message.user(text).to_h.merge(ids)

      def post(app, path, method, params, version)
        body = JSON.generate(jsonrpc: '2.0', id: '1', method: method, params: params)
        env  = Rack::MockRequest.env_for(path, method: 'POST', input: body, 'HTTP_A2A_VERSION' => version)
        app.call(env).last
      end

      def rpc(app, path, method, params, version: '1.0')
        JSON.parse(post(app, path, method, params, version).each.to_a.join)
      end

      def send_message(app, path, text, **ids)
        result = rpc(app, path, 'SendMessage', { message: user_message(text, **ids) })['result']
        ::A2A::Models::Task.from_hash(result['task'])
      end

      def reply_of(task) = task.artifacts.first.parts.first.text

      # Streaming needs a reactor. Returns each event's JSON-RPC result.
      def stream_message(app, path, text, **ids)
        frames = Sync { post(app, path, 'SendStreamingMessage', { message: user_message(text, **ids) }, '1.0').join }
        frames.scan(/^data: (.+)$/).map { |(json)| JSON.parse(json)['result'] }
      end
    end
  end
end
