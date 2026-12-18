#[derive(Clone, Copy)]
#[repr(usize)]
pub enum Phase {
    Moves,
    Evaluation,
    Playout,
    Encoding,
    Inference,
    Bookkeeping,
}

#[cfg(feature = "profile")]
mod measured {
    use super::Phase;
    use std::{cell::Cell, time::Instant};

    thread_local! {
        static TOTALS: Cell<[u64;6]> = const { Cell::new([0;6]) };
    }

    pub struct Span(Instant, usize, u64);

    pub fn measure(stage: Phase) -> Span {
        Span(Instant::now(), stage as usize, TOTALS.get().iter().sum())
    }

    impl Drop for Span {
        fn drop(&mut self) {
            let nanos = self.0.elapsed().as_nanos() as u64;
            let mut totals = TOTALS.get();
            let nested = totals.iter().sum::<u64>() - self.2;
            totals[self.1] += nanos.saturating_sub(nested);
            TOTALS.set(totals);
        }
    }

    pub fn take() -> [u64; 6] {
        TOTALS.take()
    }
}

#[cfg(feature = "profile")]
pub use measured::{measure, take};

#[cfg(not(feature = "profile"))]
pub struct Disabled;

#[cfg(not(feature = "profile"))]
#[inline(always)]
pub fn measure(_phase: Phase) -> Disabled {
    Disabled
}

#[cfg(not(feature = "profile"))]
pub fn take() -> [u64; 6] {
    [0; 6]
}
