# couple-server: couple/family chat PoC with a per-member AI agent
# (~/src/poc-couple, flake input `poc-couple`). Listens on 127.0.0.1:8095 and is
# reached only through Tailscale Service svc:couple (modules/reverse-proxy.nix).
# Deploy notes: ~/src/poc-couple/docs/deploy.md. Pick up app changes with
#   nix flake update poc-couple   (after committing in ~/src/poc-couple)
# To disable: set enable = false (the module stays imported).
{ inputs, ... }:
{
  imports = [ inputs.poc-couple.nixosModules.default ];

  services.couple-server = {
    enable = true;
    # Already resident in llama-swap: "chat" (ternary-bonsai-2.5-27b) could evict other models
    # from the shared GPUs. Switch only after checking what else is loaded.
    llmModel = "ternary-bonsai-2.5-27b";
  };
}
