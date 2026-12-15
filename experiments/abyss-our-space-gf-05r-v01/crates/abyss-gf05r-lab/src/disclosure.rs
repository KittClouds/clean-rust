use std::sync::{RwLock, TryLockError};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Permit {
    epoch: u64,
    enabled: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DisclosureError {
    RevokedOrStale,
    Busy,
    Poisoned,
}

/// Synthetic final-delivery gate. A read guard spans the authorized sink call,
/// giving delivery and revocation a single lock-defined linearization order.
#[derive(Debug)]
pub struct DisclosureGate {
    permit: RwLock<Permit>,
}

impl DisclosureGate {
    pub fn new(epoch: u64) -> Self {
        Self {
            permit: RwLock::new(Permit {
                epoch,
                enabled: true,
            }),
        }
    }

    pub fn deliver<T>(
        &self,
        expected_epoch: u64,
        payload: &[u8],
        sink: impl FnOnce(&[u8]) -> T,
    ) -> Result<T, DisclosureError> {
        let guard = self.permit.read().map_err(|_| DisclosureError::Poisoned)?;
        if !guard.enabled || guard.epoch != expected_epoch {
            return Err(DisclosureError::RevokedOrStale);
        }
        Ok(sink(payload))
    }

    pub fn revoke(&self) -> Result<u64, DisclosureError> {
        let mut guard = self.permit.write().map_err(|_| DisclosureError::Poisoned)?;
        guard.epoch = guard
            .epoch
            .checked_add(1)
            .ok_or(DisclosureError::Poisoned)?;
        guard.enabled = false;
        Ok(guard.epoch)
    }

    pub fn try_revoke(&self) -> Result<u64, DisclosureError> {
        let mut guard = match self.permit.try_write() {
            Ok(guard) => guard,
            Err(TryLockError::WouldBlock) => return Err(DisclosureError::Busy),
            Err(TryLockError::Poisoned(_)) => return Err(DisclosureError::Poisoned),
        };
        guard.epoch = guard
            .epoch
            .checked_add(1)
            .ok_or(DisclosureError::Poisoned)?;
        guard.enabled = false;
        Ok(guard.epoch)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::{mpsc, Arc};
    use std::thread;

    #[test]
    fn revocation_before_delivery_fails_closed_without_emitting() {
        let gate = DisclosureGate::new(7);
        assert_eq!(gate.revoke().unwrap(), 8);
        let mut delivered = Vec::new();
        let result = gate.deliver(7, b"classified fixture", |b| delivered.extend_from_slice(b));
        assert_eq!(result, Err(DisclosureError::RevokedOrStale));
        assert!(delivered.is_empty());
    }

    #[test]
    fn revocation_cannot_pass_a_delivery_holding_the_read_epoch() {
        let gate = Arc::new(DisclosureGate::new(11));
        let (entered_tx, entered_rx) = mpsc::channel();
        let (release_tx, release_rx) = mpsc::channel();
        let worker_gate = Arc::clone(&gate);
        let worker = thread::spawn(move || {
            worker_gate
                .deliver(11, b"permitted", |payload| {
                    entered_tx.send(()).unwrap();
                    release_rx.recv().unwrap();
                    payload.to_vec()
                })
                .unwrap()
        });
        entered_rx.recv().unwrap();
        assert_eq!(gate.try_revoke(), Err(DisclosureError::Busy));
        release_tx.send(()).unwrap();
        assert_eq!(worker.join().unwrap(), b"permitted");
        assert_eq!(gate.try_revoke(), Ok(12));
        assert_eq!(
            gate.deliver(11, b"stale", |p| p.to_vec()),
            Err(DisclosureError::RevokedOrStale)
        );
    }

    #[test]
    fn concurrent_readers_complete_before_serialized_revocation() {
        let gate = Arc::new(DisclosureGate::new(3));
        let mut workers = Vec::new();
        for _ in 0..8 {
            let gate = Arc::clone(&gate);
            workers.push(thread::spawn(move || {
                gate.deliver(3, b"ok", |p| p.len()).unwrap()
            }));
        }
        for worker in workers {
            assert_eq!(worker.join().unwrap(), 2);
        }
        assert_eq!(gate.revoke(), Ok(4));
        assert_eq!(gate.try_revoke(), Ok(5));
    }
}
