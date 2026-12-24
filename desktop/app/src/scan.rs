//! Runs the scanner in the background, so a slow app never freezes the overlay.

use crate::platform::{Error, Scanner};
use auphen_core::Target;
use std::sync::mpsc::{channel, Receiver, RecvTimeoutError, Sender};
use std::time::Duration;

enum Request {
    Scan,
    Press { scan: u64, index: usize },
}

enum Reply {
    Scanned(u64, Result<Vec<Target>, Error>),
    Pressed(bool),
}

pub struct ScanThread {
    requests: Sender<Request>,
    replies: Receiver<Reply>,
    waiting: bool,
    current: u64,
}

impl ScanThread {
    pub fn start(make: fn() -> Result<Box<dyn Scanner>, Error>) -> Self {
        let (requests, inbox) = channel();
        let (outbox, replies) = channel();
        std::thread::spawn(move || {
            let mut scanner: Option<Box<dyn Scanner>> = None;
            let mut number = 0;
            for request in inbox {
                let reply = match request {
                    Request::Scan => {
                        number += 1;
                        let result = match &mut scanner {
                            Some(ready) => ready.scan(),
                            None => make().and_then(|made| scanner.insert(made).scan()),
                        };
                        if result.is_err() {
                            // Connect again next time, in case the accessibility service restarted.
                            scanner = None;
                        }
                        Reply::Scanned(number, result)
                    }
                    Request::Press { scan, index } => Reply::Pressed(scan == number && scanner.as_mut().is_some_and(|s| s.press(index))),
                };
                if outbox.send(reply).is_err() {
                    return;
                }
            }
        });
        Self { requests, replies, waiting: false, current: 0 }
    }

    /// Asks for a scan unless one is already running.
    pub fn request(&mut self) {
        if !self.waiting {
            self.waiting = self.requests.send(Request::Scan).is_ok();
        }
    }

    /// The newest result, if one arrived.
    pub fn take(&mut self) -> Option<Result<Vec<Target>, Error>> {
        let mut newest = None;
        while let Ok(reply) = self.replies.try_recv() {
            if let Reply::Scanned(number, result) = reply {
                self.waiting = false;
                self.current = number;
                newest = Some(result);
            }
        }
        newest
    }

    pub fn is_scanning(&self) -> bool {
        self.waiting
    }

    /// Presses a target from the newest result. Do not call while a scan is running.
    pub fn press(&mut self, index: usize) -> bool {
        if self.requests.send(Request::Press { scan: self.current, index }).is_err() {
            return false;
        }
        loop {
            match self.replies.recv_timeout(Duration::from_secs(2)) {
                Ok(Reply::Pressed(done)) => return done,
                Ok(Reply::Scanned(..)) => self.waiting = false,
                // The app may be busy because the press worked, so do not click a second time.
                Err(RecvTimeoutError::Timeout) => return true,
                Err(RecvTimeoutError::Disconnected) => return false,
            }
        }
    }
}
