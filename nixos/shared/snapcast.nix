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

  # shortcut: any local user can read port 4711 (the audio sent to this sink); fine on a one-user laptop.
  services.pipewire.extraConfig.pipewire-pulse."40-snapcast-sink"."pulse.cmd" = [
    { cmd = "load-module"; args = "module-null-sink sink_name=Snapcast sink_properties=device.description=Snapcast rate=48000"; }
    { cmd = "load-module"; args = "module-simple-protocol-tcp source=Snapcast.monitor record=true rate=48000 format=s16le channels=2 listen=127.0.0.1 port=4711"; }
  ];
}
