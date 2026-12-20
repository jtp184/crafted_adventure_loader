require "open3"
require "securerandom"

module CraftedAdventureLoader
  class NetworkSetup
    Error = Class.new(StandardError)
    BUS = "org.freedesktop.NetworkManager"
    PATH = "/org/freedesktop/NetworkManager"
    ROLLBACK_SECONDS = 120

    def initialize(interface:, command: Open3.method(:capture3), clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      @interface = interface
      @command = command
      @clock = clock
      @lock = Mutex.new
    end

    def pending?
      @lock.synchronize { !!pending_checkpoint }
    end

    def switch(mode:, ssid:, password:)
      unless %w[wifi access_point].include?(mode) && ssid.bytesize.between?(1, 32) &&
             !ssid.include?("\0") && (password.empty? || password.bytesize.between?(8, 63)) &&
             !password.include?("\0") && (mode != "access_point" || !password.empty?)
        raise ArgumentError, "Invalid Wi-Fi mode, SSID or WPA password"
      end

      @lock.synchronize do
        raise Error, "A network change is already awaiting confirmation" if pending_checkpoint

        device = bus_path(call_bus("GetDeviceByIpIface", "s", @interface))
        checkpoint = bus_path(call_bus("CheckpointCreate", "aouu", "1", device, ROLLBACK_SECONDS.to_s, "2"))
        @deadline = @clock.call + ROLLBACK_SECONDS
        begin
          configure(mode, ssid, password)
          @checkpoint = checkpoint
        rescue Error
          begin
            call_bus("CheckpointRollback", "o", checkpoint)
          rescue Error
            # NetworkManager still owns the timeout if the immediate rollback fails.
          end
          raise
        end
      end
    end

    def confirm
      @lock.synchronize do
        checkpoint = pending_checkpoint
        raise Error, "No network change is awaiting confirmation" unless checkpoint

        call_bus("CheckpointDestroy", "o", checkpoint)
        @checkpoint = nil
      end
    end

    private

    def configure(mode, ssid, password)
      uuid = SecureRandom.uuid
      ap = mode == "access_point"
      custom = ["802-11-wireless.mode", ap ? "ap" : "infrastructure",
                "ipv4.method", ap ? "shared" : "auto"]
      custom += ["wifi-sec.key-mgmt", "wpa-psk", "wifi-sec.psk", password] unless password.empty?
      run("nmcli", "connection", "add", "type", "wifi", "ifname", @interface,
          "con-name", "Crafted Adventure #{uuid}", "connection.uuid", uuid,
          "ssid", ssid, "connection.autoconnect", "no", *custom)
      run("nmcli", "--wait", "25", "connection", "up", "uuid", uuid, "ifname", @interface)
      run("nmcli", "connection", "modify", "uuid", uuid, "connection.autoconnect", "yes")
    end

    def pending_checkpoint
      @checkpoint = nil if @checkpoint && @deadline <= @clock.call
      @checkpoint
    end

    def call_bus(method, signature, *args)
      run("busctl", "--system", "call", BUS, PATH, BUS, method, signature, *args)
    end

    def bus_path(output)
      output.match(/\Ao "(\/org\/freedesktop\/NetworkManager\/[\w\/]+)"\s*\z/)&.[](1) ||
        raise(Error, "NetworkManager returned an invalid object path")
    end

    def run(*args)
      output, _, status = @command.call(*args)
      raise Error, "NetworkManager could not apply the requested network change" unless status.success?

      output
    rescue Errno::ENOENT
      raise Error, "NetworkManager tooling is unavailable"
    end
  end
end
