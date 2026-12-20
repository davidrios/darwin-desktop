# Darwin userland for the Wayland desktop.
#
# Everything lives in the `darwinWayland` scope instead of overriding top-level
# attributes. nixpkgs marks `wayland` as a bad platform on Darwin on purpose:
# enabling it globally flips Wayland support on in packages such as qtbase and
# breaks them. Inside this scope, `callPackage` resolves `wayland` to the
# patched build, so packages added here link against it without touching the
# rest of nixpkgs (and the public binary cache stays usable for everything else).
final: prev: {
  darwinWayland = final.lib.makeScope final.newScope (self: {
    wayland = self.callPackage ./pkgs/wayland.nix { inherit (prev) wayland; };

    # Unpatched nixpkgs builds already work on Darwin; re-exported for one place to look.
    inherit (prev) wayland-scanner wayland-protocols;

    linux-input-headers = self.callPackage ./pkgs/linux-input-headers.nix { };
    # Imported, not callPackage'd: gtk4 calls libepoxy.override { x11Support = ...; },
    # which must stay nixpkgs' own override.
    libepoxy = import ./pkgs/libepoxy.nix { inherit (prev) libepoxy libglvnd; };
    gtk4 = self.callPackage ./pkgs/gtk4.nix { inherit (prev) gtk4; };
    gtk4-demos = self.callPackage ./pkgs/gtk4-demos.nix { };
    # GTK 3, for waybar.
    gtk3 = self.callPackage ./pkgs/gtk3.nix { inherit (prev) gtk3; };
    gtkmm3 = prev.gtkmm3.override { inherit (self) gtk3 libepoxy; };
    # The layer-shell protocol for GTK 3 apps (waybar), with its demo app.
    gtk-layer-shell =
      (prev.gtk-layer-shell.override { inherit (self) gtk3 wayland; }).overrideAttrs
        (old: {
          mesonFlags = [
            "-Ddocs=false"
            "-Dexamples=true"
          ];
          outputs = [
            "out"
            "dev"
          ];
          outputBin = "dev";
          meta = old.meta // {
            platforms = old.meta.platforms ++ [ "aarch64-darwin" ];
          };
        });

    compositor = self.callPackage ./pkgs/compositor.nix { };
    session = self.callPackage ./pkgs/session.nix { };

    # Wayland clients for the session.
    waybar = self.callPackage ./pkgs/waybar.nix { inherit (prev) waybar; };
    # VTE (GNOME's terminal widget) on our Wayland GTK 4, with its sample terminal app.
    vte =
      (prev.vte.override {
        gtkVersion = "4";
        gtk4 = self.gtk4;
        withApp = true;
      }).overrideAttrs
        (old: {
          patches = (old.patches or [ ]) ++ [ ../patches/vte/001-darwin-fdwalk-stack.patch ];
        });

    # wl-copy / wl-paste (data-control). Builds unpatched against our wayland.
    wl-clipboard = (prev.wl-clipboard.override { inherit (self) wayland; }).overrideAttrs (old: {
      meta = old.meta // {
        platforms = old.meta.platforms ++ [ "aarch64-darwin" ];
        badPlatforms = [ ];
      };
    });

    # The session's sound server, on CoreAudio. Only the daemon is patched;
    # clients use nixpkgs' libpulseaudio from the cache.
    pulseaudio = prev.pulseaudio.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ../patches/pulseaudio/001-coreaudio-detect-skip-unused-devices.patch ];
    });
    # Volume keys in the owner's config. Plain libpulse; nixpkgs marks it Linux-only.
    pamixer = prev.pamixer.overrideAttrs (old: {
      meta = old.meta // {
        platforms = old.meta.platforms ++ [ "aarch64-darwin" ];
      };
    });

    # Notification daemon (owner, 2026-11-25: dunst rather than mako, whose
    # sd-bus library has no Darwin build). Wayland only; systemd is only
    # there to find the user unit directory.
    dunst =
      (prev.dunst.override {
        inherit (self) wayland;
        withX11 = false;
        systemdLibs = null;
      }).overrideAttrs
        (old: {
          nativeBuildInputs = builtins.filter (p: p != null) old.nativeBuildInputs;
          buildInputs = old.buildInputs ++ [ self.linux-input-headers ];
          patches = (old.patches or [ ]) ++ [ ../patches/dunst/001-darwin.patch ];
          meta = old.meta // {
            platforms = old.meta.platforms ++ [ "aarch64-darwin" ];
          };
        });

    # Firefox on the GTK 3 Wayland-only toolkit (M3; docs/firefox-port.md).
    firefox-unwrapped = self.callPackage ./pkgs/firefox.nix { inherit (prev) firefox-unwrapped; };

    wl-spike = self.callPackage ../spikes/m0-wayland { };
    wl-spike-test = self.callPackage ../spikes/m0-wayland/test.nix { };
  });
}
