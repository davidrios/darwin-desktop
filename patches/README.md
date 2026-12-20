# Patch queues

Every change this project makes to someone else's code, one directory per upstream project, applied in filename order. File names carry three digits (`001-…`) so the glob sorts correctly past 9 and 99. Most patches carry a paragraph of what and why above the first diff header, which `git apply` and `patch` ignore.

There are two ways a queue gets applied:

| Queue | Upstream | Applied by |
|---|---|---|
| `smithay/` | `third_party/smithay` submodule, Smithay master `a38bb709` (2026-11-19) | `scripts/prepare-third-party.sh` |
| `reis/` | `third_party/reis` submodule, reis 0.7.1 (`02bc1b5`) | `scripts/prepare-third-party.sh` |
| `wayland/` | libwayland 1.26.0 release tarball | Nix, `nix/pkgs/wayland.nix` |
| `libepoxy/` | libepoxy 1.5.10 (nixpkgs) | Nix, `nix/pkgs/libepoxy.nix` |
| `gtk4/` | GTK 4.24.0 (nixpkgs) | Nix, `nix/pkgs/gtk4.nix` |
| `gtk3/` | GTK 3.24.52 (nixpkgs) | Nix, `nix/pkgs/gtk3.nix` |
| `waybar/` | Waybar 0.16.0 (nixpkgs) | Nix, `nix/pkgs/waybar.nix` |
| `vte/` | VTE 0.84.1 (nixpkgs) | Nix, `nix/overlay.nix` |
| `pulseaudio/` | PulseAudio 17.0 (nixpkgs) | Nix, `nix/overlay.nix` |
| `dunst/` | dunst 1.13.2 (nixpkgs) | Nix, `nix/overlay.nix` |
| `firefox/` | Firefox 162.0.1 release tarball (ahead of the pinned nixpkgs, which has 160.0.1) | Nix, `nix/pkgs/firefox.nix` |

## Submodule queues: `scripts/prepare-third-party.sh`

The Rust crates are built from patched copies. The submodules `third_party/<name>` stay pristine at the commit the superproject pins; prepare, per queue:

1. Checks that the submodule sits at the pinned commit (a queue written for one commit says nothing about another).
2. Exports that commit with `git archive` into `build/third_party/<name>` (gitignored), so stray edits in the submodule can't leak in.
3. Applies the queue in filename order with `patch -p1`, dry-running each patch first. A patch that doesn't apply stops the run and prints why.
4. Writes a stamp (commit + patch hashes). The next run skips a tree whose stamp matches, so Cargo doesn't rebuild the crate for nothing; `-f` forces a rebuild.

`compositor/Cargo.toml` points at `build/third_party/`. The Nix package (`nix/pkgs/compositor.nix`) reads the pristine submodules from the flake source (`inputs.self.submodules = true`) and makes the same copies with the same queues.

**Don't edit `build/third_party/` or the submodules by hand**; change the patch and rerun.

After cloning: `git submodule update --init && scripts/prepare-third-party.sh`.

**Writing or refreshing a patch.** Edit in the submodule (it's a normal git checkout), then write the diff of just your files and put the submodule back:

```
git -C third_party/smithay diff -- src/utils/sealed_file.rs > patches/smithay/00N-what.patch
git -C third_party/smithay checkout .
scripts/prepare-third-party.sh
```

With earlier patches in the queue touching the same file, apply them in the submodule first (`git -C third_party/<name> apply ../../patches/<name>/00[1-M]*.patch`), make your change, and diff against that state (`git -C third_party/<name> stash` the result, or diff two copies). Add the what/why paragraph at the top. The check that proves a patch is prepare applying the whole queue to the pristine export. New files need a `--- /dev/null` header (`git add -N` makes `git diff` produce one).

**Moving the pin.** `git -C third_party/<name> checkout <new>`, run prepare, fix or drop what no longer applies, review the Drop column, commit the new pin together with the queue.

## Nix queues

The C libraries come from nixpkgs and are patched in their derivation's `patches` (`nix/pkgs/*.nix`), applied with `patch -p1` to the release source. Editing a patch rebuilds that package and everything above it on the next `nix build`. Write them as git-format diffs (`a/` and `b/` prefixes) against the release tarball.

## smithay

| Patch | What / why | Drop when |
|---|---|---|
| `001-darwin-sealed-file` | `SealedFile` (keymaps for `wl_keyboard`) on Apple platforms: an unlinked `0600` temporary file behind a read-only fd. The upstream fallback, a POSIX shm object, can't be written with `write(2)` on macOS (`ENXIO`) and can't be mapped `MAP_PRIVATE` (`EINVAL`), which clients must use for keymaps; without this no client gets a keyboard. `docs/smithay-notes.md` | Smithay handles Apple platforms upstream |

## reis

| Patch | What / why | Drop when |
|---|---|---|
| `001-darwin-socket-flags` | Build on Darwin: no `MSG_NOSIGNAL` (set `SO_NOSIGPIPE` on the socket instead) and no `MSG_CMSG_CLOEXEC` (set `FD_CLOEXEC` on received fds). Smithay master depends on reis unconditionally | reis builds on Darwin upstream, or Smithay makes it optional |

## wayland

| Patch | What / why | Drop when |
|---|---|---|
| `001-darwin` | The Darwin series from `barracuda156/wayland-mac` (branch `1.26.0-mac`, commit `eb50623f`), as MacPorts ships it: owl-compositor's fixes (peer credentials, CLOEXEC fallbacks, epoll-shim, shm without memfd/`posix_fallocate`/`mremap`, `TMPDIR` fallback). Regenerate from `https://github.com/barracuda156/wayland-mac/compare/87cc8a87...<rev>.diff`. The nix package also unregisters one test, `send_overflow_disconnection` (`docs/m0-notes.md`) | libwayland supports Darwin upstream |

## libepoxy

| Patch | What / why | Drop when |
|---|---|---|
| `001-egl-on-darwin` | Upstream commit 47d975d (2025-10-29), `src/` hunks only: EGL dispatch on Apple, loading `libEGL.dylib`. GTK's Wayland backend includes `<epoxy/egl.h>` | libepoxy releases past 1.5.10 |

## gtk4

| Patch | What / why | Drop when |
|---|---|---|
| `001-no-gdesktopappinfo-on-darwin` | Guard `GDesktopAppInfo` in the Wayland launch context; GLib on Darwin has none (only used for a Flatpak app-id lookup) | GLib on Darwin provides desktop app info (also an M3 need) |
| `002-color-picker-by-backend` | Choose the Quartz color picker by `GDK_WINDOWING_MACOS`, not `__APPLE__`; otherwise GTK fails to link without the macOS backend | Upstream makes the same change |
| `003-mac-bindings-by-backend` | Mac-style key bindings (Meta+C/Z/A…, Ctrl+click as secondary click) only with the macOS backend, so apps use Linux bindings (`decisions.md`, 2026-11-20). 31 blocks in 13 files | Upstream ties these to the backend |

The nix package also removes upstream's "no Wayland on Darwin" line from GTK's `meson.build` (`nix/pkgs/gtk4.nix`, a one-line substitution rather than a patch).

## gtk3

| Patch | What / why | Drop when |
|---|---|---|
| `001-no-gdesktopappinfo-on-darwin` | Guard the unused `<gio/gdesktopappinfo.h>` include in the Wayland launch context; GLib on Darwin has none (`docs/waybar-notes.md`) | GLib on Darwin provides desktop app info |

The nix package also removes the "no Wayland on Darwin" line from `meson.build`, and compiles with `-DWL_EGL_PLATFORM` so `EGLNativeDisplayType` is a `wl_display *` rather than Apple's `int` (`nix/pkgs/gtk3.nix`).

## waybar

| Patch | What / why | Drop when |
|---|---|---|
| `001-darwin` | Build on Darwin: `include/util/darwin_compat.hpp` (`pipe2` from `pipe` + `fcntl`, `SOCK_CLOEXEC` and `MSG_NOSIGNAL` as 0); a variable for `WEXITSTATUS` (Darwin's macro takes its argument's address); build the `cffi` module, which the factory always refers to | Waybar builds on Darwin upstream |
| `002-desktop-app-info` | A Darwin stand-in for `Gio::DesktopAppInfo` (reads `Name`/`Icon`/`StartupWMClass` with `Glib::KeyFile`, no fuzzy search), which the icon loader for the taskbar and Hyprland workspace icons is built on (`docs/waybar-notes.md`) | GLib on Darwin provides desktop app info |

## vte

| Patch | What / why | Drop when |
|---|---|---|
| `001-darwin-fdwalk-stack` | Darwin `fdwalk()` sized its `proc_pidinfo(PROC_PIDLISTFDS)` buffer, a stack VLA, from `RLIMIT_NOFILE`; with a high limit (1048576, common in shells) that's 8 MiB and the app crashed spawning its shell. Now sized from the fds actually open (a NULL-buffer call returns the size), still without malloc, so still safe after fork | Upstream fixes it |

## pulseaudio

| Patch | What / why | Drop when |
|---|---|---|
| `001-coreaudio-detect-skip-unused-devices` | With `record=no`, `module-coreaudio-detect` still loaded the device module for input-only devices (the built-in microphone). Its IOProc there made CoreAudio check the microphone permission, blocking the daemon's startup until the prompt was answered, or for about a minute with no prompt. Devices with no streams in an enabled direction are now skipped | Upstream skips them, or the session opens the microphone with permission granted up front |

## dunst

| Patch | What / why | Drop when |
|---|---|---|
| `001-darwin` | Build on Darwin: `st_mtimespec` for `st_mtim`; dunstify's global `wait` renamed (it collides with libc's `wait()`); no `-lrt`. `linux/input-event-codes.h` comes from `linux-input-headers` | dunst builds on Darwin upstream |
## firefox

Firefox on Darwin with the GTK 3 Wayland-only toolkit (`docs/firefox-port.md`; findings in `docs/firefox-notes.md`, "Port log"). The convention: `XP_DARWIN`/`XP_MACOSX` keep meaning the Darwin OS and its non-AppKit frameworks, `MOZ_WIDGET_COCOA` means AppKit UI; where a branch also serves iOS, `XP_DARWIN && !MOZ_WIDGET_GTK`. Patches apply after nixpkgs' own two (`136-no-buildconfig`, `133-env-var-for-system-dir`) and the revert of Firefox's macOS 27.2 SDK requirement (commit `4452f4cd`, fetched in `nix/pkgs/firefox.nix` as nixpkgs-unstable does), and are MPL 2.0, as upstream.

**Workflow.** The queue is developed in `build/firefox/` (gitignored), a git repository of the release source: the pristine tarball is one commit, branch `base162` adds nixpkgs' patches and the SDK revert, and each queue patch is one commit on `main162` after it (`main160`/`base` keep the 160.0.1 queue). Build there with `./mach` inside `nix develop .#firefox` (the mozconfig is `nix build .#firefox.mozconfig`); export with `git format-patch -1 --zero-commit --no-signature` per commit, named `NNN-<area>.patch` after the subject's prefix. Every patch has a paragraph of what and why in its commit message.

| Patch | What / why | Drop when |
|---|---|---|
| `001-configure` | pkg-config on OSX (GTK, glib, pango, fontconfig, xkbcommon are found through it); `cairo-gtk3-wayland-only` offered on OSX; VAAPI, Vulkan video and V4L2 gated to Linux; no remoting yet (X11 needs X, D-Bus a session bus, the Mac one a CFRunLoop GTK never runs) | Never upstream as is (Mozilla dropped non-Cocoa Mac); carried |
| `002-wl-shm` | `SHMBufSurfaceRGBA` passed a Mach send right to `wl_shm_create_pool()` as a file descriptor (compiled, sent garbage). On Darwin it now maps an unlinked POSIX shm object (`shm_open`/`shm_unlink`, `ftruncate`, `MAP_SHARED`) | Carried |
| `003-chains` | The 19 `#if XP_DARWIN … #elif MOZ_WIDGET_GTK` chains, read one by one: GTK key tables (every key was "Unidentified"), `gfxPlatformGtk`, the Wayland WebRender compositors, RFP system font, GPU process default off | Carried |
| `004-fonts` | Page fonts stay on Core Text (owner, 2026-11-24): the Mac font sources (162 dropped the Core Text shaper: HarfBuzz shapes Mac fonts too), Skia's Core Text ports and cairo's Quartz backend (printing) are built on Darwin; `gfxPlatformGtk` uses `gfxMacPlatformFontList`, the Mac fallback list and variation check; the fontconfig font list and `ScaledFontFontconfig` aren't built; shared-font-list bitmap sizes, oblique skew and Skia's FreeType gamma follow the font backend; `gfxMacFont` no longer casts `gfxPlatformGtk` to `gfxPlatformMac` | Carried |
| `005-link` | Darwin helpers and frameworks built and linked by OS rather than toolkit: macOS frameworks (and IOSurface) in libxul, `MacHelpers`/`nsMacUtilsImpl`, `nsILocalFileMac`/`CocoaFileUtils`, `nsCocoaFeatures`, `MacAutoreleasePool`, the kqueue timer monitor, `ProcInfo.mm`, the Mac `PoisonIOInterposer`, the network link service, cubeb's CoreAudio run loop and `cubeb_coreaudio_rust`, xpcshell's pool helpers; CGL is the default GL provider only for Cocoa | Carried |
| `006-gio` | GLib on Darwin has no `GDesktopAppInfo`: its uses are guarded (icon by desktop id, handler app by desktop id, desktop entry status, an app built from a chosen executable) | GLib on Darwin provides desktop app info |
| `007-startup` | No NSApplication: the AppKit app lifecycle in `nsAppRunner`/`nsEmbedFunctions` (InitializeMacApp, Apple Events, process transform, App Nap, autorelease pools, hidden window, Option-key safe mode, Launch Services process names) moves to `MOZ_WIDGET_COCOA`. Profile and cache in the Linux locations (`decisions.md`, 2026-11-24) | Carried |
| `008-shortcuts` | Linux keyboard and UI conventions: accel fallback, Alt semantics, F10/Alt menus, Ctrl+click, popup rules; unix `platformKeys`; Fluent `PLATFORM()` is "linux" (via a new `mozbuild::config::MOZ_WIDGET_TOOLKIT`); preprocessed XHTML keysets and menus, the startup components manifest and jar lists; UI prefs in `firefox.js` | Carried |
| `009-widget` | Shared widget code that meant Cocoa: the generic `CompositorWidget::CreateLocal` (GTK has its own), text recognition, compositor tracking, file-picker access, pinch deltas | Carried |
| `010-surfaces` | MacIOSurface and everything on it (IOSurface images and textures, NativeLayerCA, CGL, WebGPU IOSurface textures, Metal, VR surfaces) is built for Cocoa only; the guards around its uses follow the toolkit (`XP_DARWIN && !MOZ_WIDGET_GTK`, `MOZ_WIDGET_COCOA`) | Carried; revisit with M4's IOSurface protocol |
| `011-appkit-services` | The macOS WebAuthn platform authenticator needs an NSWindow anchor: Cocoa-only (authenticator-rs is used, as on Linux); Entra SSO copies strings with MacStringHelpers; `nsLocalHandlerAppMac` is Cocoa's | Carried |
| `012-wayland-proxy` | `third_party/wayland-proxy` on Darwin: SOCK_CLOEXEC/SOCK_NONBLOCK, `accept4` and MSG_CMSG_CLOEXEC emulated with `fcntl` | Upstream builds it on Darwin |
| `013-ipc` | Child processes: the parent's Mach `bootstrap_check_in` and the child bundle resolution were Cocoa-keyed (every child failed `bootstrap_look_up`, 0x44e); the browser binary no longer runs as a content process on macOS (the child's GRE dir is derived from the plugin-container.app path) | Carried |
| `014-ffmpeg` | `IsLinuxHDR()` defined under the same guard as its declaration (needs `MOZ_USE_HWDECODE`, off without VAAPI) | Upstream fixes it (latent for Linux without VAAPI) |
| `015-bundle` | The macOS `.app` layout is kept (owner's decision): XUL.framework, the child process bundles, the Info.plist bundle, packaging defines and `dependentlibs.list` follow the OS; ChannelPrefs and the DMG helper stay Cocoa's | Carried |
| `016-buffersurface` | `widget/gtk/BufferSurface.cpp` (new in 162) calls `GdkIsWaylandDisplay()` without including `WidgetUtilsGtk.h`; it only built where unified compilation happened to include it first | Upstream adds the include |
