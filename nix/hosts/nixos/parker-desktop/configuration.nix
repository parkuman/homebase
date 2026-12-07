{
  config,
  lib,
  pkgs,
  user,
  ...
}:

{
  imports = [
    ./hardware-configuration.nix
    ../../../modules/shared/unfree.nix
    ../../../modules/services/sabnzbd
  ];

  # Use the systemd-boot EFI boot loader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.hostName = "parker-desktop-nixos";

  # Configure network connections interactively with nmcli or nmtui.
  networking.networkmanager.enable = true;

  time.timeZone = "America/Toronto";

  services.xserver.enable = true;
  services.xserver.xkb.layout = "us";

  services.displayManager.sddm = {
    enable = true;
    wayland.enable = true;
  };
  services.desktopManager.plasma6.enable = true;

  # Enable CUPS to print documents.
  # services.printing.enable = true;

  # Enable sound.
  services.pulseaudio.enable = false;
  # hands out realtime scheduling priority to user processes on demand, used by Pipewire to prioritise audio
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    pulse.enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
  };

  services.tailscale.enable = true;

  # Publish the loopback-bound T3 Code server (modules/apps/t3code) over
  # Tailscale HTTPS, so tailnet devices reach it at
  #   https://parker-desktop-nixos.<tailnet>.ts.net/
  # Remote clients pair once with a code from `t3 pair`. No firewall holes
  # needed: Tailscale Serve terminates TLS and forwards to 127.0.0.1:3773.
  systemd.services.tailscale-serve-t3code = {
    description = "Publish T3 Code over Tailscale Serve (HTTPS)";
    after = [
      "tailscaled.service"
      "tailscaled-autoconnect.service"
    ];
    wants = [ "tailscaled.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      # tailscaled may not be logged in yet at boot, and Tailscale Serve must
      # be enabled once for the tailnet (Tailscale prints the enable URL).
      # Bound each attempt so a not-yet-enabled Serve doesn't hang the unit;
      # after enabling Serve, run: systemctl restart tailscale-serve-t3code
      attempt=0
      while [ "$attempt" -lt 20 ]; do
        if ${pkgs.coreutils}/bin/timeout 30 \
          ${pkgs.tailscale}/bin/tailscale serve --bg --https=443 http://127.0.0.1:3773; then
          exit 0
        fi
        attempt=$((attempt + 1))
        sleep 5
      done
      echo "timed out configuring Tailscale Serve for T3 Code" >&2
      exit 1
    '';
  };

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };

  hardware.bluetooth = {
    enable = true;
  };

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users.${user.username} = {
    isNormalUser = true;
    extraGroups = [ "wheel" ]; # Enable ‘sudo’ for the user.
    shell = pkgs.zsh;
    # Keep the user systemd manager (and its services, e.g. t3code) running at
    # boot, without requiring an interactive login.
    linger = true;
  };

  programs.zsh.enable = true;
  programs.firefox.enable = true;

  # to get tree-sitter working inside nvim, we do the non-nix way
  programs.nix-ld.enable = true;
  programs.nix-ld.libraries = with pkgs; [
    tree-sitter
  ];

  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true;
    dedicatedServer.openFirewall = true;
    extraCompatPackages = with pkgs; [
      proton-ge-bin
    ];
  };

  unfreePackages = [
    "discord"
    # in current nixpkgs `discord` is a wrapper; the unfree license sits on
    # the inner derivation, which is what allowUnfreePredicate sees
    "discord-unwrapped"
    "obsidian"
    "proton-pass-cli"
    "steam"
    "steam-unwrapped"
  ];

  # Steam downloads: Linux resets cwnd to the initial window after an idle gap,
  # which turns Steam's bursty chunk downloader into a sawtooth on Wi-Fi.
  boot.kernelModules = [ "tcp_bbr" ];
  boot.kernel.sysctl = {
    "net.ipv4.tcp_congestion_control" = "bbr";
    "net.core.default_qdisc" = "fq";
    "net.ipv4.tcp_slow_start_after_idle" = 0;
    "net.ipv4.tcp_reordering" = 12;
    "net.ipv4.tcp_mtu_probing" = 1;
    "net.core.rmem_max" = 33554432;
    "net.core.wmem_max" = 33554432;
    "net.ipv4.tcp_rmem" = "4096 131072 33554432";
    "net.ipv4.tcp_wmem" = "4096 65536 33554432";
    "vm.swappiness" = 10; # keep anon memory out of the 4 G swap
  };

  # 4 G swap partition sits on the same NVMe as / and was thrashing at 65-90 MB/s.
  zramSwap = {
    enable = true;
    memoryPercent = 50;
    priority = 100;
  };

  networking.networkmanager.wifi.powersave = false;

  environment.systemPackages =
    with pkgs;
    [
      ghostty
    ]
    ++ (import ../../../modules/shared/packages.nix { inherit pkgs; });

  # fonts.packages = with pkgs; [
  #       nerd-fronts.jetbrains-mono
  # ];

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  fileSystems."/data" = {
    device = "/dev/disk/by-uuid/c8810592-a7e6-45f6-9906-2f45aaf94fdf";
    fsType = "ext4";
    options = [ "nofail" ];
  };

  # DO NOT CHANGE. Installed April 2nd 2026
  system.stateVersion = "25.11";

}
