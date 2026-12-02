use std::{future::Future, time::Duration};

const LOCK_ATTEMPTS: u32 = 2;
const LOCK_WAIT: Duration = Duration::from_secs(2);
const LOCK_POLL: Duration = Duration::from_millis(100);

/// Turning privacy mode off brings the physical displays back, so a session that owns it and
/// ends on an unlocked desktop shows that desktop to whoever sits at the controlled machine.
/// With `allow-lock-before-privacy-off`, every close of such a session locks the screen and
/// waits for the OS to report it locked before turning privacy mode off, whatever the close
/// reason and whether or not the controller asked to lock after the session.
#[cfg(any(windows, target_os = "macos"))]
pub async fn lock_before_turn_off(conn_id: i32) {
    use base::config::keys;
    use hbb_common::{config::Config, log, tokio};

    if super::get_privacy_mode_conn_id() != Some(conn_id)
        || !Config::get_bool_option(keys::OPTION_ALLOW_LOCK_BEFORE_PRIVACY_OFF)
    {
        return;
    }
    let locked = lock_then_turn_off(
        || async {
            tokio::task::spawn_blocking(crate::platform::is_locked)
                .await
                .unwrap_or(false)
        },
        crate::server::input_service::lock_screen,
        || {
            if let Some(Err(e)) = super::turn_off_privacy(conn_id, None) {
                log::error!("Failed to turn off privacy mode after locking: {}", e);
            }
        },
    )
    .await;
    if !locked {
        log::error!(
            "Screen not confirmed locked before turning off privacy mode of conn {}",
            conn_id
        );
    }
}

/// Presses the lock (up to `LOCK_ATTEMPTS` times, since a macOS lock shortcut can be lost)
/// and calls `turn_off` once the screen reports locked. If it never does, `turn_off` still
/// runs, as on master: keeping privacy mode on would leave the machine black with its input
/// blocked and the mode owned by a closed connection. Returns whether the lock was confirmed.
async fn lock_then_turn_off<IsLocked, IsLockedFut, Lock, LockFut>(
    mut is_locked: IsLocked,
    mut lock: Lock,
    turn_off: impl FnOnce(),
) -> bool
where
    IsLocked: FnMut() -> IsLockedFut,
    IsLockedFut: Future<Output = bool>,
    Lock: FnMut() -> LockFut,
    LockFut: Future<Output = ()>,
{
    use hbb_common::tokio::time::{sleep, Instant};

    let mut locked = is_locked().await;
    let mut attempts = 0;
    while !locked && attempts < LOCK_ATTEMPTS {
        attempts += 1;
        lock().await;
        let deadline = Instant::now() + LOCK_WAIT;
        while !locked && Instant::now() < deadline {
            sleep(LOCK_POLL).await;
            locked = is_locked().await;
        }
    }
    turn_off();
    locked
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::{
        atomic::{AtomicBool, AtomicU32, Ordering},
        Arc, Mutex,
    };

    #[tokio::test(start_paused = true)]
    async fn privacy_mode_turns_off_only_after_the_screen_reports_locked() {
        let events = Arc::new(Mutex::new(Vec::new()));
        let os_locked = Arc::new(AtomicBool::new(false));
        let polls = Arc::new(AtomicU32::new(0));
        let (e1, e2, e3) = (events.clone(), events.clone(), events.clone());
        let (l1, l2) = (os_locked.clone(), os_locked.clone());
        let confirmed = lock_then_turn_off(
            move || {
                let (l, n) = (l1.clone(), polls.clone());
                async move {
                    // The OS reports the lock a few polls after it was requested.
                    if n.fetch_add(1, Ordering::SeqCst) == 5 {
                        l.store(true, Ordering::SeqCst);
                    }
                    l.load(Ordering::SeqCst)
                }
            },
            move || {
                e1.lock().unwrap().push("lock");
                async {}
            },
            move || {
                let locked_now = l2.load(Ordering::SeqCst);
                e3.lock().unwrap().push(if locked_now {
                    "turn off (locked)"
                } else {
                    "turn off (unlocked)"
                });
            },
        )
        .await;
        assert!(confirmed);
        assert_eq!(*e2.lock().unwrap(), vec!["lock", "turn off (locked)"]);
    }

    #[tokio::test(start_paused = true)]
    async fn privacy_mode_still_turns_off_when_the_lock_is_never_confirmed() {
        let presses = Arc::new(AtomicU32::new(0));
        let turned_off = Arc::new(AtomicBool::new(false));
        let (p, t) = (presses.clone(), turned_off.clone());
        let confirmed = lock_then_turn_off(
            || async { false },
            move || {
                p.fetch_add(1, Ordering::SeqCst);
                async {}
            },
            move || t.store(true, Ordering::SeqCst),
        )
        .await;
        assert!(!confirmed);
        assert_eq!(presses.load(Ordering::SeqCst), LOCK_ATTEMPTS);
        assert!(turned_off.load(Ordering::SeqCst));
    }
}
