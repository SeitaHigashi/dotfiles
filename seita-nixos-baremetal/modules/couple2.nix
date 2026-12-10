# couple2-server: couple/family chat PoC with a room agent (~/src/poc-couple2,
# flake input `poc-couple2`), plus self-hosted ntfy for its push notifications.
# couple2 listens on 127.0.0.1:8096 (svc:couple2), ntfy on 127.0.0.1:2586 (svc:ntfy);
# both reached only through Tailscale Services (modules/reverse-proxy.nix).
# Deploy notes: ~/src/poc-couple2/docs/deploy.md. Pick up app changes with
#   nix flake update poc-couple2   (after committing in ~/src/poc-couple2)
# To disable: set enable = false on either service (the modules stay imported).
{ inputs, ... }:
{
  imports = [
    inputs.poc-couple2.nixosModules.default
    inputs.poc-couple2.nixosModules.ntfy
  ];

  services.couple2-server = {
    enable = true;
    # Usually resident in llama-swap already; another model could evict others from the GPUs.
    llmModel = "ternary-bonsai-2.5-27b";
  };

  services.couple2-ntfy.enable = true;
}
