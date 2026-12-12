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
}
