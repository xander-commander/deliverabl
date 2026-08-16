# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "timeout"
require "rails_live_reload"

RailsLiveReload::Watcher.prepend(RailsLiveReloadSocketCleanup) unless RailsLiveReload::Watcher < RailsLiveReloadSocketCleanup

class RailsLiveReloadTest < ActiveSupport::TestCase
  test "socket watcher shuts down cleanly when its socket was already removed" do
    Dir.mktmpdir("rails-live-reload-test-", "/tmp") do |directory|
      config = RailsLiveReload.config
      original_root_path = config.instance_variable_get(:@root_path)
      config.instance_variable_set(:@root_path, Pathname.new(directory))
      socket_path = config.socket_path
      FileUtils.mkdir_p(socket_path.dirname)
      watcher = RailsLiveReload::Watcher.allocate
      watcher.instance_variable_set(:@sockets, [])

      thread = watcher.send(:start_socket)

      Timeout.timeout(1) { Thread.pass until socket_path.socket? }
      File.unlink(socket_path)
      thread.kill

      assert_nil thread.value
    ensure
      thread&.kill
      thread&.join
      config&.instance_variable_set(:@root_path, original_root_path)
    end
  end
end
