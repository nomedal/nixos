{ nome, ... }: {
  imports = nome.lib.mkHome {
    context  = "workstation";
    identity = "private";
    sets     = [ "coding" "hardware" "media" ];
  };

  home.file.".config/gtk-3.0/bookmarks".text = ''
    file:///mnt/4TB-HDD0 4TB-HDD0
    file:///mnt/4TB-HDD1 4TB-HDD1
  '';

  wayland.windowManager.hyprland.extraConfig =
    builtins.readFile ./hypr/desktop.lua;

  # EasyEffects 8.x reads presets from $XDG_DATA_HOME, not $XDG_CONFIG_HOME.
  # Deploying to ~/.config/easyeffects/ makes EE try (and fail, on the
  # read-only nix-store symlink) to migrate them on every startup.
  xdg.dataFile."easyeffects/output/990DT.json".source =
    ../configs/990DT.json;
  xdg.dataFile."easyeffects/input/SM58-Disco.json".source =
    ../configs/SM58-Disco.json;
}
