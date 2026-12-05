# Rex terminal multiplexer (https://www.superlogical.com/rex), unfree binaries.
#
# TEMP: packages come from nixpkgs PR #597185 (rex-server, rex-terminal), pinned
# via the `nixpkgs-rex` flake input. Remove this indirection and use pkgs.rex-*
# directly once the PR lands in nixos-unstable.
#
#   rex-server   CLI + server (darwin, linux, ...), also provides xterm-rex terminfo
#   rex-terminal macOS client app (Rex.app)
#
# Works on both nix-darwin and NixOS (only touches environment.systemPackages).
# Enable per host:
#   programs.rex.client.enable = true;   # macOS only
#   programs.rex.server.enable = true;
#
# The PR ships no NixOS service units (shared/login server). On Linux hosts run
# a personal server with `rex server start`, or add a systemd unit later.
# Don't use `rex server install`; nix owns the store.
{ nixpkgs-rex }:
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.rex;
  rexPkgs = import nixpkgs-rex {
    inherit (pkgs.stdenv.hostPlatform) system;
    # Scoped to just these two; independent of the host's allowUnfreePredicate.
    config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) [ "rex-server" "rex-terminal" ];
  };
in
{
  options.programs.rex = {
    client.enable = lib.mkEnableOption "Rex macOS client app (rex-terminal)";
    server.enable = lib.mkEnableOption "Rex server and CLI (rex-server)";
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.server.enable {
      environment.systemPackages = [ rexPkgs.rex-server ];
    })
    (lib.mkIf cfg.client.enable {
      assertions = [
        {
          assertion = pkgs.stdenv.hostPlatform.isDarwin;
          message = "programs.rex.client is only available on macOS";
        }
      ];
      environment.systemPackages = [ rexPkgs.rex-terminal ];
    })
  ];
}
