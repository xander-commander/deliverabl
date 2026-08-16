# frozen_string_literal: true

# rails_live_reload 0.5.0 uses Socket.unix_server_socket with a block. Ruby
# removes the socket when that block exits, but the socket may already have
# disappeared while Rails is shutting down. In that case Ruby raises ENOENT
# from the watcher's background thread even though shutdown was successful.
module RailsLiveReloadSocketCleanup
  def start_socket
    Thread.new do
      socket_path = RailsLiveReload.config.socket_path.to_s
      server = Socket.unix_server_socket(socket_path)

      begin
        loop do
          socket, = server.accept
          sockets << socket

          Thread.new do
            begin
              socket.eof
            ensure
              socket.close
              sockets.delete socket
            end
          end
        end
      ensure
        server.close
        begin
          File.unlink(socket_path)
        rescue Errno::ENOENT
          # Another shutdown hook already removed the socket.
        end
      end
    end
  end
end

if defined?(RailsLiveReload::Watcher) && RailsLiveReload::VERSION == "0.5.0"
  RailsLiveReload::Watcher.prepend(RailsLiveReloadSocketCleanup)
end

RailsLiveReload.configure do |config|
  # config.url = "/rails/live/reload"

  # Default watched folders & files
  # config.watch %r{app/views/.+\.(erb|haml|slim)$}
  # config.watch %r{(app|vendor)/(assets|javascript)/\w+/(.+\.(css|js|html|png|jpg|ts|jsx)).*}, reload: :always

  # More examples:
  # config.watch %r{app/helpers/.+\.rb}, reload: :always
  # config.watch %r{config/locales/.+\.yml}, reload: :always

  # Ignored folders & files
  # config.ignore %r{node_modules/}

  # config.enabled = Rails.env.development?
end if defined?(RailsLiveReload)
