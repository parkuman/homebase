{
  config,
  pkgs,
  user,
  ...
}:

let
  dotfiles_config = "${config.home.homeDirectory}/homebase/dotfiles/.config";
  create_symlink = path: config.lib.file.mkOutOfStoreSymlink path;
  configs = {
    nvim = "nvim";
    ghostty = "ghostty";
    opencode = "opencode";
    rex = "rex";
  };
in

{
  imports = [
    ../../../modules/apps/claude-code
    ../../../modules/apps/fluxer
    ../../../modules/apps/gale
    ../../../modules/apps/gpg
    ../../../modules/apps/gpu-screen-recorder
    ../../../modules/apps/pi
    ../../../modules/apps/r2modman
    ../../../modules/apps/t3code
    ../../../modules/apps/tmux
  ];
  home = {
    stateVersion = "25.11";

    username = user.username;
    homeDirectory = "/home/${user.username}";

    sessionVariables = {
      # proton pass cli won't start without this as it tries to use the native keyright
      PROTON_PASS_KEY_PROVIDER = "fs";
    };

    packages = with pkgs; [
      # gaming
      discord
      mangohud
      heroic
      mgba

      # other
      obsidian
      proton-pass-cli # not in 25.11
      wl-clipboard # for programmatically copying to clipboard

      # audio
      easyeffects

      proton-vpn
      qbittorrent
    ];
  };

  programs.git = {
    enable = true;
    settings = {
      user = {
        email = user.email;
        name = user.name;
        signingKey = user.gpgKey;
      };
      commit.gpgSign = true;
      tag.gpgSign = true;
    };
  };
  programs.lazygit.enable = true;
  programs.zsh = {
    enable = true;
    autosuggestion.enable = true;
    enableCompletion = true;
    initContent = /* bash */ ''
      # this is a weird hack so I can still use my zshrc on other machines but also on nix
      source "${config.home.homeDirectory}/homebase/dotfiles/.zshrc"
    '';
  };
  programs.starship = {
    enable = true;
    settings = pkgs.lib.importTOML ../../../../dotfiles/.config/starship.toml;
  };
  programs.zoxide.enable = true;

  xdg.configFile =
    (builtins.mapAttrs (name: subpath: {
      source = create_symlink "${dotfiles_config}/${subpath}";
      recursive = true;
    }) configs)
    // {
      # KDE's file indexer re-indexed ~65 GB of games and thrashed swap on the
      # same NVMe Steam downloads to -> download sawtooth. Matches what
      # `balooctl6 disable` writes.
      "baloofilerc".text = ''
        [Basic Settings]
        Indexing-Enabled=false

        [General]
        dbVersion=2
      '';
    };
}
