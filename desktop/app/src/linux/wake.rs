use rustix::event::{poll, PollFd, PollFlags, Timespec};
use std::io::{Read, Write};
use std::os::fd::AsFd;
use std::os::unix::net::UnixStream;
use std::time::Duration;

/// Lets another thread interrupt a wait on the display connection.
pub struct Waiter {
    receiver: UnixStream,
}

pub fn pair() -> std::io::Result<(Waiter, impl Fn() + Send + 'static)> {
    let (receiver, sender) = UnixStream::pair()?;
    receiver.set_nonblocking(true)?;
    Ok((Waiter { receiver }, move || {
        let _ = (&sender).write_all(&[1]);
    }))
}

impl Waiter {
    /// Waits until the display has something to read, another thread wakes us, or time runs out.
    pub fn wait(&mut self, display: impl AsFd, timeout: Duration) {
        let mut fds = [PollFd::new(&display, PollFlags::IN), PollFd::new(&self.receiver, PollFlags::IN)];
        let limit = Timespec { tv_sec: timeout.as_secs() as i64, tv_nsec: timeout.subsec_nanos() as _ };
        let _ = poll(&mut fds, Some(&limit));
        let mut buffer = [0; 16];
        while matches!(self.receiver.read(&mut buffer), Ok(count) if count > 0) {}
    }
}
