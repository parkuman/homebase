{
  pkgs,
  ...
}:
{
  imports = [ ../../../modules/darwin ];
  system.stateVersion = 5;
  programs.rex = {
    client.enable = true;
    server.enable = true;
  };
  environment.systemPackages = [
    (pkgs.callPackage ../../../modules/apps/fluxer/package-darwin.nix { })
  ];
}
