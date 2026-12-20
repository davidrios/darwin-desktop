//! The display mode while the compositor is full screen.
//!
//! macOS's default mode on a Retina panel is scaled: the MacBook Air's
//! 2560x1600 panel "looks like" 1440x900, drawn at 2880x1800 and resampled
//! down by the window server. An output scale of our own (`hl.monitor`'s
//! 1.6) on top would be resampled twice. While full screen with a configured
//! scale, the compositor switches its screen to the native HiDPI mode, the
//! one whose pixels are the panel's (1280x800 points at 2x here), so the
//! scale applies to real panel pixels, as it does under Hyprland on Linux.
//!
//! The switch is `kCGConfigureForAppOnly`: macOS restores the mode when the
//! compositor exits, crashes included; leaving full screen restores it too.

use objc2::rc::Retained;
use objc2_app_kit::NSScreen;
use objc2_core_foundation::{CFRetained, Type};
use objc2_core_graphics::{
    CGBeginDisplayConfiguration, CGCompleteDisplayConfiguration, CGConfigureDisplayWithDisplayMode, CGConfigureOption,
    CGDirectDisplayID, CGDisplayConfigRef, CGDisplayCopyAllDisplayModes, CGDisplayCopyDisplayMode, CGDisplayMode,
    CGError, CGRestorePermanentDisplayConfiguration,
};
use objc2_foundation::{NSNumber, ns_string};

/// IOKit's `kDisplayModeNativeFlag`: the mode at the panel's own resolution.
const NATIVE_FLAG: u32 = 0x0200_0000;

/// The CoreGraphics display behind a screen.
pub fn display_id(screen: &NSScreen) -> Option<CGDirectDisplayID> {
    let description = screen.deviceDescription();
    let number = description.objectForKey(ns_string!("NSScreenNumber"))?;
    let number: Retained<NSNumber> = number.downcast().ok()?;
    Some(number.unsignedIntValue())
}

/// The native HiDPI mode: flagged native, two pixels per point.
fn native_hidpi_mode(display: CGDirectDisplayID) -> Option<CFRetained<CGDisplayMode>> {
    // SAFETY: no options dictionary.
    let modes = unsafe { CGDisplayCopyAllDisplayModes(display, None) }?;
    (0..modes.count()).find_map(|i| {
        // SAFETY: the index is in range, and the array holds CGDisplayModes.
        let mode = unsafe { &*(modes.value_at_index(i) as *const CGDisplayMode) };
        let native = CGDisplayMode::io_flags(Some(mode)) & NATIVE_FLAG != 0;
        let hidpi = CGDisplayMode::pixel_width(Some(mode)) == 2 * CGDisplayMode::width(Some(mode));
        (native && hidpi).then(|| mode.retain())
    })
}

/// Switches the display to its native HiDPI mode for this app. Returns
/// whether the mode changed (false when already native or none found).
pub fn use_native_mode(id: CGDirectDisplayID) -> bool {
    let Some(mode) = native_hidpi_mode(id) else {
        tracing::info!("display {id}: no native HiDPI mode; keeping the current one");
        return false;
    };
    let current = CGDisplayCopyDisplayMode(id);
    let same = |a: &CGDisplayMode, b: &CGDisplayMode| {
        CGDisplayMode::pixel_width(Some(a)) == CGDisplayMode::pixel_width(Some(b))
            && CGDisplayMode::width(Some(a)) == CGDisplayMode::width(Some(b))
    };
    if current.as_deref().is_some_and(|c| same(c, &mode)) {
        return false;
    }
    let mut config: CGDisplayConfigRef = std::ptr::null_mut();
    // SAFETY: `config` is a valid out pointer; it's completed or cancelled below.
    unsafe {
        if CGBeginDisplayConfiguration(&mut config) != CGError::Success {
            return false;
        }
        let configured = CGConfigureDisplayWithDisplayMode(config, id, Some(&mode), None);
        let done = CGCompleteDisplayConfiguration(config, CGConfigureOption::ForAppOnly);
        if configured != CGError::Success || done != CGError::Success {
            tracing::warn!("display {id}: switching to the native mode failed ({configured:?}, {done:?})");
            return false;
        }
    }
    tracing::info!(
        "display {id}: native mode {}x{} points, {}x{} pixels, while full screen",
        CGDisplayMode::width(Some(&mode)),
        CGDisplayMode::height(Some(&mode)),
        CGDisplayMode::pixel_width(Some(&mode)),
        CGDisplayMode::pixel_height(Some(&mode)),
    );
    true
}

/// Back to the user's own display modes.
pub fn restore() {
    CGRestorePermanentDisplayConfiguration();
}
