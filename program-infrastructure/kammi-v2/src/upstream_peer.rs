//! Bind an upstream socket to a Windows process instance selected by the trusted launcher.

use serde::{Deserialize, Serialize};
use std::io;
use std::net::TcpStream;

#[derive(Clone, Copy, Debug, Deserialize, Serialize)]
pub struct UpstreamProcessIdentity {
    pub pid: u32,
    pub creation_filetime: u64,
}

#[cfg(windows)]
mod platform {
    use super::*;
    use std::ffi::c_void;
    use std::net::{SocketAddr, SocketAddrV4, SocketAddrV6};
    use std::os::windows::io::{AsRawHandle, FromRawHandle, OwnedHandle};

    const PROCESS_QUERY_LIMITED_INFORMATION: u32 = 0x1000;
    const ERROR_INSUFFICIENT_BUFFER: u32 = 122;
    const TCP_TABLE_OWNER_PID_CONNECTIONS: u32 = 4;
    const ESTABLISHED: u32 = 5;
    const AF_INET: u32 = 2;
    const AF_INET6: u32 = 23;
    const MAX_TABLE_BYTES: usize = 16 * 1024 * 1024;

    #[repr(C)]
    #[derive(Default)]
    struct FileTime {
        low: u32,
        high: u32,
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn OpenProcess(access: u32, inherit: i32, pid: u32) -> *mut c_void;
        fn GetProcessTimes(
            process: *mut c_void,
            creation: *mut FileTime,
            exit: *mut FileTime,
            kernel: *mut FileTime,
            user: *mut FileTime,
        ) -> i32;
    }

    #[link(name = "iphlpapi")]
    extern "system" {
        fn GetExtendedTcpTable(
            table: *mut c_void,
            size: *mut u32,
            order: i32,
            family: u32,
            class: u32,
            reserved: u32,
        ) -> u32;
    }

    fn open_process(pid: u32) -> io::Result<OwnedHandle> {
        let handle = unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid) };
        if handle.is_null() {
            return Err(io::Error::last_os_error());
        }
        Ok(unsafe { OwnedHandle::from_raw_handle(handle) })
    }

    fn creation_filetime(process: &OwnedHandle) -> io::Result<u64> {
        let mut creation = FileTime::default();
        let mut exit = FileTime::default();
        let mut kernel = FileTime::default();
        let mut user = FileTime::default();
        if unsafe {
            GetProcessTimes(
                process.as_raw_handle(),
                &mut creation,
                &mut exit,
                &mut kernel,
                &mut user,
            )
        } == 0
        {
            return Err(io::Error::last_os_error());
        }
        Ok(u64::from(creation.high) << 32 | u64::from(creation.low))
    }

    pub struct BoundUpstreamPeer {
        pid: u32,
        // Keep the process object alive so Windows cannot reuse its PID while this binding exists.
        _process: OwnedHandle,
    }

    impl BoundUpstreamPeer {
        pub fn bind(identity: UpstreamProcessIdentity) -> io::Result<Self> {
            let process = open_process(identity.pid)?;
            if creation_filetime(&process)? != identity.creation_filetime {
                return Err(io::Error::new(
                    io::ErrorKind::PermissionDenied,
                    "upstream process identity mismatch",
                ));
            }
            Ok(Self {
                pid: identity.pid,
                _process: process,
            })
        }

        pub fn verify(&self, stream: &TcpStream) -> io::Result<()> {
            let client = stream.local_addr()?;
            let server = stream.peer_addr()?;
            if !client.ip().is_loopback() || !server.ip().is_loopback() {
                return Err(io::Error::new(
                    io::ErrorKind::PermissionDenied,
                    "upstream must use loopback",
                ));
            }
            let (family, row_words) = if server.is_ipv4() {
                (AF_INET, 6)
            } else {
                (AF_INET6, 14)
            };
            let mut stack = [0; 1024];
            let mut grown = Vec::new();
            let mut buffer = stack.as_mut_slice();
            for _ in 0..3 {
                let mut bytes = (std::mem::size_of_val(buffer)) as u32;
                let status = unsafe {
                    GetExtendedTcpTable(
                        buffer.as_mut_ptr().cast(),
                        &mut bytes,
                        0,
                        family,
                        TCP_TABLE_OWNER_PID_CONNECTIONS,
                        0,
                    )
                };
                if status == ERROR_INSUFFICIENT_BUFFER && (bytes as usize) <= MAX_TABLE_BYTES {
                    grown.resize((bytes as usize).div_ceil(4), 0);
                    buffer = &mut grown;
                    continue;
                }
                if status != 0 {
                    return Err(io::Error::from_raw_os_error(status as i32));
                }
                let count = buffer[0] as usize;
                let rows = buffer[1..].chunks_exact(row_words);
                if count > rows.len() {
                    return Err(io::Error::new(
                        io::ErrorKind::InvalidData,
                        "invalid TCP owner table",
                    ));
                }
                // Match the server-side row for this connection, reversing local/remote.
                if rows
                    .take(count)
                    .any(|row| self.matches(row, server, client))
                {
                    return Ok(());
                }
                return Err(io::Error::new(
                    io::ErrorKind::PermissionDenied,
                    "upstream connection owner mismatch",
                ));
            }
            Err(io::Error::other("TCP owner table changed during lookup"))
        }

        fn matches(&self, row: &[u32], server: SocketAddr, client: SocketAddr) -> bool {
            match (server, client) {
                (SocketAddr::V4(server), SocketAddr::V4(client)) => {
                    row[0] == ESTABLISHED
                        && row[5] == self.pid
                        && ipv4(row[1], row[2]) == server
                        && ipv4(row[3], row[4]) == client
                }
                (SocketAddr::V6(server), SocketAddr::V6(client)) => {
                    row[12] == ESTABLISHED
                        && row[13] == self.pid
                        && ipv6(&row[..6]) == server
                        && ipv6(&row[6..12]) == client
                }
                _ => false,
            }
        }
    }

    fn ipv4(address: u32, port: u32) -> SocketAddrV4 {
        SocketAddrV4::new(address.to_ne_bytes().into(), u16::from_be(port as u16))
    }

    fn ipv6(words: &[u32]) -> SocketAddrV6 {
        let mut address = [0; 16];
        for (bytes, word) in address.chunks_exact_mut(4).zip(words) {
            bytes.copy_from_slice(&word.to_ne_bytes());
        }
        SocketAddrV6::new(address.into(), u16::from_be(words[5] as u16), 0, words[4])
    }

    impl UpstreamProcessIdentity {
        /// Called by a trusted launcher after it has identified the accepted writer.
        pub fn capture(pid: u32) -> io::Result<Self> {
            Ok(Self {
                pid,
                creation_filetime: creation_filetime(&open_process(pid)?)?,
            })
        }
    }
}

#[cfg(not(windows))]
mod platform {
    use super::*;

    pub struct BoundUpstreamPeer;
    impl BoundUpstreamPeer {
        pub fn bind(_: UpstreamProcessIdentity) -> io::Result<Self> {
            Err(io::Error::new(
                io::ErrorKind::Unsupported,
                "upstream process binding requires Windows",
            ))
        }
        pub fn verify(&self, _: &TcpStream) -> io::Result<()> {
            Err(io::ErrorKind::Unsupported.into())
        }
    }
}

pub(crate) use platform::BoundUpstreamPeer;
