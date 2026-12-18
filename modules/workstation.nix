{ config, pkgs, lib, inputs, ... }:
let
  # Firefox that always launches inside Mullvad's split-tunnel cgroup via
  # `mullvad-exclude`, so its traffic bypasses the VPN. Used for geo-locked
  # streaming (e.g. F1 TV). Keeps the `firefox` binary name, icon, and
  # firefox.desktop id, so it also covers the app launcher and the
  # default-browser / xdg-open path — every way Firefox gets started.
  # If the Mullvad daemon is down, `mullvad-exclude` refuses to launch
  # rather than leak un-excluded — intentional.
  #
  # The launcher must call the setuid wrapper at ${config.security.wrapperDir}
  # (from services.mullvad-vpn.enableExcludeWrapper), NOT pkgs.mullvad's plain
  # mullvad-exclude — the store binary can't write
  # /sys/fs/cgroup/net_cls/mullvad-exclusions/cgroup.procs as a normal user and
  # exits without launching anything (symptom: "nothing happens").
  firefox-st-launcher = pkgs.writeShellScript "firefox-split-tunnel-launcher" ''
    exec ${config.security.wrapperDir}/mullvad-exclude ${pkgs.firefox}/bin/firefox "$@"
  '';
  firefox-split-tunnel = pkgs.runCommand "firefox-split-tunnel"
    {
      nativeBuildInputs = [ pkgs.xorg.lndir ];
      meta = pkgs.firefox.meta // { mainProgram = "firefox"; };
    } ''
    mkdir -p $out
    lndir -silent ${pkgs.firefox} $out

    rm $out/bin/firefox
    cp ${firefox-st-launcher} $out/bin/firefox
    chmod +x $out/bin/firefox

    rm $out/share/applications/firefox.desktop
    substitute ${pkgs.firefox}/share/applications/firefox.desktop \
      $out/share/applications/firefox.desktop \
      --replace-fail "Exec=firefox" "Exec=$out/bin/firefox"
  '';

  # Signal, pinned to the gnome-libsecret password-store backend.
  # Chromium/Electron's safeStorage picks a keyring backend by sniffing
  # desktop-environment env vars at launch and persists the choice in
  # ~/.config/Signal/config.json (safeStorageBackend); if the next launch's
  # guess differs, it refuses to open with "the OS encryption keyring
  # backend has changed from X to Y" instead of silently losing data.
  # On this machine Signal's very first run apparently guessed "kwallet6"
  # (no KWallet daemon is or has ever been configured here — see
  # modules/hardware/*, home/profiles/contexts/workstation — just Dolphin/
  # breeze Qt theming, which was apparently enough to trip Chromium's KDE
  # heuristic once). Every later launch under Hyprland (XDG_CURRENT_DESKTOP
  # unconditionally "Hyprland", no KDE markers) no longer matches that
  # stored guess, so it errors instead of just using the real, working
  # Secret Service provider (services.gnome.gnome-keyring, confirmed live
  # on the session bus as org.freedesktop.secrets). Pass
  # --password-store=gnome-libsecret explicitly so the backend is fixed
  # and stops flip-flopping with env-var guessing on every launch.
  signal-desktop-launcher = pkgs.writeShellScript "signal-desktop-launcher" ''
    exec ${pkgs.signal-desktop}/bin/signal-desktop --password-store=gnome-libsecret "$@"
  '';
  signal-desktop-fixed = pkgs.runCommand "signal-desktop-fixed"
    {
      nativeBuildInputs = [ pkgs.xorg.lndir ];
      meta = pkgs.signal-desktop.meta // { mainProgram = "signal-desktop"; };
    } ''
    mkdir -p $out
    lndir -silent ${pkgs.signal-desktop} $out

    rm $out/bin/signal-desktop
    cp ${signal-desktop-launcher} $out/bin/signal-desktop
    chmod +x $out/bin/signal-desktop

    rm $out/share/applications/signal.desktop
    substitute ${pkgs.signal-desktop}/share/applications/signal.desktop \
      $out/share/applications/signal.desktop \
      --replace-fail "Exec=signal-desktop %U" "Exec=$out/bin/signal-desktop %U"
  '';

  # Chromium with WebGPU on the real GPU over Vulkan, for WebGPU games
  # (e.g. Azeroth Survivors). A separate launcher + profile so Brave and plain
  # Chromium keep their normal Wayland/GL setup. Verified on desktop
  # (RTX 3070, 2026-10-30) via chrome://gpu → Dawn Info: "Vulkan backend -
  # NVIDIA GeForce RTX 3070: Available".
  # - Stock Chromium/Brave only give WebGPU an ANGLE-OpenGL "Compatibility
  #   Mode" adapter (plus a blocklisted SwiftShader CPU one); the game needs
  #   core WebGPU, so it fell back to CPU rendering (lag, CPU overheating).
  # - Dawn only exposes the GPU adapter matching the compositor's backend, so
  #   the compositor itself must run on Vulkan (--use-angle=vulkan +
  #   Vulkan features).
  # - Vulkan compositing on native Wayland renders an empty transparent window
  #   (tried in Brave), hence --ozone-platform=x11 (XWayland).
  chromium-webgpu = pkgs.writeShellScriptBin "chromium-webgpu" ''
    exec ${pkgs.chromium}/bin/chromium \
      --user-data-dir="''${XDG_CONFIG_HOME:-$HOME/.config}/chromium-webgpu" \
      --ozone-platform=x11 \
      --use-angle=vulkan --use-vulkan=native \
      --enable-unsafe-webgpu --ignore-gpu-blocklist \
      --enable-features=Vulkan,VulkanFromANGLE,DefaultANGLEVulkan \
      "$@"
  '';
  chromium-webgpu-desktop = pkgs.makeDesktopItem {
    name = "chromium-webgpu";
    desktopName = "Chromium (WebGPU)";
    exec = "${chromium-webgpu}/bin/chromium-webgpu %U";
    icon = "chromium";
    categories = [ "Network" "WebBrowser" "Game" ];
  };
in
{
  imports = [
    inputs.dms.nixosModules.dank-material-shell
    inputs.sysc-greet.nixosModules.default
    inputs.nix-flatpak.nixosModules.nix-flatpak
    ./mullvad-tailscale.nix
  ];

  # Boot (EFI/x86 — not for ARM hosts)
  boot.loader = {
    systemd-boot = {
      enable = true;
      configurationLimit = 5;
      # Memtest86+ boot entry — test new RAM without booting the OS
      memtest86.enable = true;
    };
    efi.canTouchEfiVariables = true;
  };

  boot.kernelPackages = pkgs.linuxPackages_latest;

  # Networking via NetworkManager
  networking.networkmanager.enable = true;

  # Audio
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    jack.enable = true;
    wireplumber.enable = true;
  };

  # Bluetooth
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
  };
  services.blueman.enable = true;

  # Hyprland compositor
  programs.hyprland = {
    enable = true;
    package = pkgs.hyprland;
    portalPackage = pkgs.xdg-desktop-portal-hyprland;
    xwayland.enable = true;
  };

  # DMS — system-level integration
  programs.dank-material-shell.enable = true;

  # Greeter (sysc-greet — TUI with aquarium animation)
  # To revert: git revert this commit, nfi sysc-greet removed, nrs
  services.sysc-greet = {
    enable = true;
    compositor = "hyprland";
  };

  # sysc-greet 1.3.0's checkPhase is flaky: wall-clock micro-benchmark budgets
  # (TestBorderShimmerOverheadWithinBudget) and time-dependent shimmer golden
  # renders (TestBorderGolden) fail on the laptop. The upstream module builds
  # the package internally (no `package` option), so skip checks by wrapping
  # buildGo126Module for that one pname only — other Go packages are unchanged.
  nixpkgs.overlays = [
    (final: prev: {
      buildGo126Module = args:
        let
          noCheck = a:
            a // lib.optionalAttrs ((a.pname or "") == "sysc-greet") { doCheck = false; };
        in
        prev.buildGo126Module (
          if lib.isFunction args then (finalAttrs: noCheck (args finalAttrs)) else noCheck args
        );
    })
  ];

  # PAM for DMS lock screen
  security.pam.services.hyprlock = {};

  # gnome-keyring — Secret Service provider (org.freedesktop.secrets).
  # Apps that store credentials/sessions there (Bitwarden desktop, VS Code,
  # etc.) otherwise fail with "org.freedesktop.zbus.Error: The name is not
  # activatable" and cannot stay logged in across restarts. The PAM line
  # unlocks the login keyring with the greeter password at login.
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.greetd.enableGnomeKeyring = true;

  # Desktop services
  services.upower.enable = true;
  services.power-profiles-daemon.enable = true;
  services.printing.enable = true;
  services.gvfs.enable = true;
  services.udisks2.enable = true;
  services.mullvad-vpn.enable = true;
  virtualisation.docker.enable = true;
  programs.dconf.enable = true;
  services.flatpak = {
    enable = true;
    # Managed by nix-flatpak: installed system-wide on switch, flathub remote
    # added automatically. Brave lives here because it was removed from
    # nixpkgs (2026-11, no committer among its maintainers to ship security
    # fixes). Flathub's com.brave.Browser is published by Brave Software.
    # Profile: ~/.var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser
    # Flags:   ~/.var/app/com.brave.Browser/config/brave-flags.conf (home/profiles/contexts/workstation)
    # GPU on NVIDIA needs the Flathub extension org.freedesktop.Platform.GL.nvidia-<driver version>
    # to exist for the exact host driver version, else Brave falls back to software rendering.
    packages = [ "com.brave.Browser" ];
    # Cookies/saved logins are encrypted with the "Brave Safe Storage" key in
    # gnome-keyring — make sure the sandbox can always reach it.
    overrides."com.brave.Browser"."Session Bus Policy"."org.freedesktop.secrets" = "talk";
    update.auto = {
      enable = true;
      onCalendar = "daily";
    };
  };

  # Fonts
  fonts = {
    enableDefaultPackages = true;
    packages = with pkgs; [
      nerd-fonts.jetbrains-mono
      nerd-fonts.fira-code
      dejavu_fonts
      liberation_ttf
      noto-fonts
      noto-fonts-color-emoji
      noto-fonts-cjk-sans
      corefonts
      vista-fonts
      font-awesome
      cantarell-fonts
      source-han-sans
      roboto
      open-sans
    ];
    fontconfig.defaultFonts = {
      monospace = [ "JetBrainsMono Nerd Font Mono" ];
      sansSerif = [ "Noto Sans" ];
      serif     = [ "Noto Serif" ];
      emoji     = [ "Noto Color Emoji" ];
    };
  };

  # Desktop packages
  environment.systemPackages = with pkgs; [
    hyprlock
    # Clipboard CLI (wl-copy/wl-paste) — Claude Code reads pasted images
    # from the Wayland clipboard via wl-paste (Ctrl+V in the prompt)
    wl-clipboard

    # Filesystem
    ntfs3g
    exfatprogs
    btrfs-progs
    gparted
    kdePackages.dolphin
    kdePackages.kio-extras
    kdePackages.kservice
    kdePackages.breeze-gtk

    # Networking
    networkmanager
    bind

    # Hardware
    smartmontools
    nvme-cli

    # Development
    neovim
    vscode
    nodejs
    python3
    python3Packages.pip
    dotnet-sdk_8
    gcc
    gnumake
    cmake

    # AI coding assistants
    claude-code
    opencode

    # Cloud sync
    megasync

    # Mullvad GUI (service enabled via mullvad-tailscale.nix)
    mullvad-vpn

    # Privacy
    tor-browser

    # Applications
    chromium
    chromium-webgpu          # Chromium with Vulkan WebGPU for browser games (see let-block)
    chromium-webgpu-desktop
    firefox-split-tunnel   # Firefox, always launched via `mullvad-exclude` (see let-block)
    bitwarden-desktop
    obsidian
    libreoffice-fresh
    inkscape
    vlc
    qbittorrent
    haruna

    # Communication
    discord
    vesktop
    signal-desktop-fixed  # Signal, always launched with --password-store=gnome-libsecret (see let-block)
    telegram-desktop

    # Gaming
    steam
    bolt-launcher

    # Terminals
    wezterm
    kitty

    # Multimedia
    ffmpeg
    pavucontrol
    easyeffects
    obs-studio
    gpu-screen-recorder
    kooha

    # System tools
    timeshift
    veracrypt
    wireshark

    # Misc
    figlet
    unrar
    wlr-randr
  ];

  # Fix Dolphin file associations on non-Plasma desktops
  environment.etc."xdg/menus/applications.menu".text = ''
    <!DOCTYPE Menu PUBLIC "-//freedesktop//DTD Menu 1.0//EN"
      "http://www.freedesktop.org/standards/menu-spec/menu-1.0.dtd">
    <Menu>
      <Name>Applications</Name>
      <DefaultAppDirs/>
      <DefaultMergeDirs/>
    </Menu>
  '';
}
