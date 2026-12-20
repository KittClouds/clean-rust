//! Four-valued evidence status (contract section 12).
//!
//! `pos` is positive support, `neg` is negative support. The four values are
//! UNKNOWN (0,0), SUPPORTED (1,0), REFUTED (0,1), BOTH (1,1). There is no classical inference.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Status {
    pub pos: bool,
    pub neg: bool,
}

impl Status {
    pub const UNKNOWN: Status = Status {
        pos: false,
        neg: false,
    };
    pub const SUPPORTED: Status = Status {
        pos: true,
        neg: false,
    };
    pub const REFUTED: Status = Status {
        pos: false,
        neg: true,
    };
    pub const BOTH: Status = Status {
        pos: true,
        neg: true,
    };

    pub const fn not(self) -> Status {
        Status {
            pos: self.neg,
            neg: self.pos,
        }
    }

    pub const fn and(self, other: Status) -> Status {
        Status {
            pos: self.pos && other.pos,
            neg: self.neg || other.neg,
        }
    }

    pub const fn or(self, other: Status) -> Status {
        Status {
            pos: self.pos || other.pos,
            neg: self.neg && other.neg,
        }
    }

    pub const fn label(self) -> &'static str {
        match (self.pos, self.neg) {
            (false, false) => "UNKNOWN",
            (true, false) => "SUPPORTED",
            (false, true) => "REFUTED",
            (true, true) => "BOTH",
        }
    }
}
