//! Conservative early start for a single narrator on a proven fast GPU worker.

#[derive(Default)]
pub(super) struct StartupBuffer {
    first_generation_seen: bool,
    samples: u32,
    generated_seconds: f64,
    source_seconds: f64,
    longest_job_seconds: f64,
}

impl StartupBuffer {
    pub(super) fn observe(&mut self, seconds: f64, frames: u64) {
        // The first synthesis may include a cold worker launch. Count only
        // subsequent work when predicting whether playback can be sustained.
        if !self.first_generation_seen {
            self.first_generation_seen = true;
            return;
        }
        self.samples += 1;
        self.generated_seconds += seconds;
        self.source_seconds += frames as f64 / 24_000.0;
        self.longest_job_seconds = self.longest_job_seconds.max(seconds);
    }

    pub(super) fn target_seconds(&self, speed: f64) -> f64 {
        const STANDARD_SECONDS: f64 = 24.0;
        const MIN_LEAD_SECONDS: f64 = 6.5;
        // Reserve at least 20% of each second for synthesis variability.
        const MAX_PLAYBACK_LOAD: f64 = 0.80;
        if self.samples < 2
            || self.generated_seconds * speed > self.source_seconds * MAX_PLAYBACK_LOAD
        {
            return STANDARD_SECONDS;
        }

        // Retain headroom for a slower upcoming passage and controller/device
        // handoff. The normal reservoir starts filling as soon as playback does.
        (self.longest_job_seconds * 1.8 + 0.75).clamp(MIN_LEAD_SECONDS, STANDARD_SECONDS)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn needs_two_sustained_samples_after_cold_generation() {
        let mut buffer = StartupBuffer::default();
        buffer.observe(24.0, 24_000);
        buffer.observe(2.9, 4_560 * 24);
        assert_eq!(buffer.target_seconds(1.0), 24.0);
        buffer.observe(1.25, 1_920 * 24);
        assert_eq!(buffer.target_seconds(1.0), 6.5);
        assert_eq!(buffer.target_seconds(1.3), 24.0);
    }

    #[test]
    fn slower_burst_raises_the_minimum_even_when_average_is_fast() {
        let mut buffer = StartupBuffer::default();
        buffer.observe(20.0, 24_000);
        buffer.observe(6.0, 10 * 24_000);
        buffer.observe(2.0, 9 * 24_000);
        assert!((buffer.target_seconds(1.3) - 11.55).abs() < 0.000_001);
        buffer.observe(11.0, 2 * 24_000);
        assert_eq!(buffer.target_seconds(1.3), 24.0);
    }

    #[test]
    fn starts_with_headroom_even_when_a_clip_takes_several_seconds() {
        let mut buffer = StartupBuffer::default();
        buffer.observe(20.0, 24_000);
        buffer.observe(3.5, 109_440);
        buffer.observe(1.4, 46_080);
        assert!((buffer.target_seconds(1.0) - 7.05).abs() < 0.000_001);
        assert_eq!(buffer.target_seconds(1.3), 24.0);
    }
}
