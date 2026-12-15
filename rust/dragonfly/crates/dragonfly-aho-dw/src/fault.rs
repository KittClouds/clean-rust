//! Controlled-fault hooks (verification only).
//!
//! The DW-01 fault suite sets one mode and checks that the independent instruments detect it. Production
//! builds never enable the `fault-injection` feature, and then every hook compiles to mode 0, so the
//! production paths carry no test state.
//!
//! Modes (contract DW-00 section 12):
//! - 1 BASE reuse: construction skips the uniqueness check of bases.
//! - 2 CHECK ignored: a scan accepts any child slot regardless of its label.
//! - 3 Occupancy not recorded: construction does not mark placed children as occupied.
//! - 4 Failure links remapped to the root.
//! - 5 Output chain truncated after the head.
//! - 6 Head taken from the state's own terminal only.
//! - 7 Shortest instead of longest for an equal leftmost start.
//! - 8 Match identifier off by one.
//! - 9 Byte endpoint off by one.

#[cfg(feature = "fault-injection")]
static MODE: std::sync::atomic::AtomicU8 = std::sync::atomic::AtomicU8::new(0);

/// Sets the fault mode for subsequent builds and scans. Mode 0 is production behaviour.
#[cfg(feature = "fault-injection")]
pub fn set_fault_mode(mode: u8) {
    MODE.store(mode, std::sync::atomic::Ordering::SeqCst);
}

/// The current fault mode.
#[inline(always)]
pub(crate) fn mode() -> u8 {
    #[cfg(feature = "fault-injection")]
    {
        MODE.load(std::sync::atomic::Ordering::Relaxed)
    }
    #[cfg(not(feature = "fault-injection"))]
    {
        0
    }
}
