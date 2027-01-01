# Play this host's audio on another PC: pick the "Snapcast" output, then run there
#   snapclient.exe tcp://<this host's Tailscale name>:1704
{ ... }:
{
  # No openFirewall: only tailscale0 (trusted) reaches it; snapserver's control ports have no auth.
  services.snapserver = {
    enable = true;
    settings = {
      stream = {
        # TCP, not a FIFO: snapserver (DynamicUser) and the user's PipeWire need no shared file,
        # and either side can restart without the other.
        source = "tcp://127.0.0.1:4711?name=Snapcast&mode=client";
        sampleformat = "48000:16:2";
        codec = "pcm";
        chunk_ms = 10;
        buffer = 150; # default 1000; raise to 200+ if it drops out over Wi-Fi
      };
      http.enabled = true; # web UI on :1780
      tcp-control.enabled = true;
    };
  };

  # The sink is the sender itself. pipewire-pulse's simple-protocol-tcp with source=Snapcast.monitor
  # fell back to the default output's monitor. The sink exists only while snapserver is connected.
  # shortcut: any local user can read port 4711 (the audio sent to this sink); fine on a one-user laptop.
  services.pipewire.extraConfig.pipewire."40-snapcast-sink"."context.modules" = [
    {
      name = "libpipewire-module-protocol-simple";
      args = {
        capture = true;
        "audio.rate" = 48000;
        "audio.format" = "S16LE";
        "audio.channels" = 2;
        "audio.position" = [ "FL" "FR" ];
        "server.address" = [ "tcp:127.0.0.1:4711" ];
        "capture.props" = {
          "media.class" = "Audio/Sink";
          # Stable name: WirePlumber restores a selected output by node.name after reconnects.
          "node.name" = "Snapcast";
          "node.description" = "Snapcast";
          # Send silence while idle: a restarted snapserver is noticed at once, not left as a second "Snapcast".
          "node.always-process" = true;
        };
      };
    }
  ];
}
