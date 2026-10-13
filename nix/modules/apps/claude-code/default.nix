# Claude Code: Anthropic's agentic coding CLI (`claude`), from the
# claude-code-nix flake (github:sadjow/claude-code-nix), which tracks upstream
# releases hourly and ships a self-contained native binary.
#
# Requires `claude-code` in home-manager extraSpecialArgs. Because the flake
# instantiates the package with `allowUnfree = true` itself, this does not need
# an entry in the host's `unfreePackages` list (unlike the nixpkgs build).
{ pkgs, claude-code, ... }:

{
  home.packages = [ claude-code.packages.${pkgs.stdenv.hostPlatform.system}.default ];
}
