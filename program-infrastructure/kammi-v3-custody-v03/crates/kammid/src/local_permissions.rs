//! Windows named-pipe admission and low-retention process attribution.
//!
//! The Windows SID is the authorization fact. Application names and image hashes are
//! provenance only; a name match never grants additional authority.

#[cfg(windows)]
mod windows {
    use anyhow::{anyhow, Result};
    use serde::Serialize;
    use sha2::{Digest, Sha256};
    use std::collections::HashMap;
    use std::ffi::c_void;
    use std::fs::{File, Metadata};
    use std::io::{BufReader, Read};
    use std::mem::size_of;
    use std::os::windows::io::AsRawHandle;
    use std::path::Path;
    use std::ptr::{null_mut, read_unaligned};
    use std::sync::{Mutex, OnceLock};
    use std::time::UNIX_EPOCH;
    use tokio::net::windows::named_pipe::{NamedPipeServer, ServerOptions};
    use windows_sys::Win32::Foundation::{CloseHandle, LocalFree, HANDLE};
    use windows_sys::Win32::Security::Authorization::{
        ConvertSidToStringSidW, ConvertStringSecurityDescriptorToSecurityDescriptorW,
        SDDL_REVISION_1,
    };
    use windows_sys::Win32::Security::{
        GetTokenInformation, RevertToSelf, TokenUser, SECURITY_ATTRIBUTES, TOKEN_QUERY, TOKEN_USER,
    };
    use windows_sys::Win32::Storage::FileSystem::{
        GetFileInformationByHandle, BY_HANDLE_FILE_INFORMATION,
    };
    use windows_sys::Win32::System::Pipes::{
        GetNamedPipeClientProcessId, ImpersonateNamedPipeClient,
    };
    use windows_sys::Win32::System::Threading::{
        GetCurrentProcess, GetCurrentThread, GetProcessTimes, OpenProcess, OpenProcessToken,
        OpenThreadToken, QueryFullProcessImageNameW, PROCESS_QUERY_LIMITED_INFORMATION,
    };

    const MAX_PARENT_DEPTH: usize = 8;

    #[derive(Clone, Debug, Serialize)]
    pub struct ObservedProcess {
        pub pid: u32,
        pub parent_pid: u32,
        pub process_created_filetime: Option<u64>,
        pub executable_name: String,
        #[serde(skip_serializing_if = "Option::is_none")]
        pub image_sha256: Option<String>,
    }

    pub struct ClientFingerprint {
        pub pid: u32,
        pub sid: String,
        pub executable_name: String,
        pub image_sha256: Option<String>,
        pub app_family: &'static str,
        pub app_build_fingerprint: Option<String>,
        pub attribution_basis: &'static str,
        pub confidence: &'static str,
        pub(crate) process_chain: Vec<ObservedProcess>,
    }

    #[derive(Clone)]
    struct ProcessEntry {
        parent_pid: u32,
        snapshot_name: String,
    }

    #[derive(Clone, Hash, PartialEq, Eq)]
    struct ImageCacheKey {
        path_lower: String,
        volume_serial: Option<u32>,
        file_index: Option<u64>,
        len: u64,
        modified_nanos: u128,
    }

    static IMAGE_HASH_CACHE: OnceLock<Mutex<HashMap<ImageCacheKey, String>>> = OnceLock::new();
    static DAEMON_SID: OnceLock<String> = OnceLock::new();

    pub fn create_owner_pipe(name: &str, owner_sid: &str, first: bool) -> Result<NamedPipeServer> {
        let daemon_sid = match DAEMON_SID.get() {
            Some(sid) => sid,
            None => {
                let mut token = null_mut();
                if unsafe { OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token) } == 0 {
                    return Err(anyhow!("could not inspect the daemon account token"));
                }
                let sid = token_user_sid(token)?;
                DAEMON_SID.get_or_init(|| sid)
            }
        };
        // The caller receives only duplex data access; it cannot create another server instance.
        let sddl = format!(
            "O:{daemon_sid}D:P(A;;GA;;;SY)(A;;GA;;;{daemon_sid})(A;;0x12019B;;;{owner_sid})"
        );
        let mut wide_sddl: Vec<u16> = sddl.encode_utf16().chain(Some(0)).collect();
        let mut descriptor: *mut c_void = null_mut();
        let ok = unsafe {
            ConvertStringSecurityDescriptorToSecurityDescriptorW(
                wide_sddl.as_mut_ptr(),
                SDDL_REVISION_1,
                &mut descriptor,
                null_mut(),
            )
        };
        if ok == 0 {
            return Err(anyhow!("could not create local pipe security descriptor"));
        }
        let mut attributes = SECURITY_ATTRIBUTES {
            nLength: size_of::<SECURITY_ATTRIBUTES>() as u32,
            lpSecurityDescriptor: descriptor,
            bInheritHandle: 0,
        };
        let mut options = ServerOptions::new();
        options
            .first_pipe_instance(first)
            .reject_remote_clients(true);
        let pipe = unsafe {
            options
                .create_with_security_attributes_raw(name, &mut attributes as *mut _ as *mut c_void)
        };
        unsafe {
            LocalFree(descriptor);
        }
        Ok(pipe?)
    }

    pub fn inspect_client(pipe: &NamedPipeServer, expected_sid: &str) -> Result<ClientFingerprint> {
        let handle = pipe.as_raw_handle() as HANDLE;
        let sid = impersonated_client_sid(handle)?;
        if !sid.eq_ignore_ascii_case(expected_sid) {
            return Err(anyhow!("local owner SID admission denied"));
        }

        let mut pid = 0u32;
        if unsafe { GetNamedPipeClientProcessId(handle, &mut pid) } == 0 || pid == 0 {
            return Err(anyhow!("could not identify local pipe client process"));
        }
        let (
            executable_name,
            image_sha256,
            app_family,
            app_build_fingerprint,
            attribution_basis,
            confidence,
            process_chain,
        ) = {
            let mut process_chain = process_parent_map()
                .and_then(|parents| observe_process_chain(pid, &parents))
                .unwrap_or_default();
            let executable_name = process_chain
                .first()
                .map(|p| p.executable_name.clone())
                .unwrap_or_else(|| "unknown".into());
            let image_sha256 = process_chain.first().and_then(|p| p.image_sha256.clone());

            let matched = process_chain
                .iter_mut()
                .enumerate()
                .find_map(|(index, process)| {
                    let family = app_family(&process.executable_name);
                    if family == "application_unknown" || family == "kammi_local_mcp" {
                        return None;
                    }
                    Some((index, family, process.image_sha256.clone()))
                });
            let (app_family, app_build_fingerprint, attribution_basis, confidence) = match matched {
                Some((0, family, hash)) => (family, hash, "process_name_rule", "low_name_only"),
                Some((_, family, hash)) => (
                    family,
                    hash,
                    "launcher_ancestry_name_rule",
                    "inferred_name_only",
                ),
                None => (
                    "application_unknown",
                    None,
                    "process_chain_unresolved",
                    "unresolved",
                ),
            };
            (
                executable_name,
                image_sha256,
                app_family,
                app_build_fingerprint,
                attribution_basis,
                confidence,
                process_chain,
            )
        };

        Ok(ClientFingerprint {
            pid,
            sid,
            executable_name,
            image_sha256,
            app_family,
            app_build_fingerprint,
            attribution_basis,
            confidence,
            process_chain,
        })
    }

    fn app_family(executable_name: &str) -> &'static str {
        match executable_name {
            "codex.exe" | "chatgpt.exe" => "codex",
            "claude.exe" | "claude-code.exe" | "claude code.exe" => "claude_code",
            "opencode.exe" => "opencode",
            "antigravity.exe" => "antigravity",
            "t3.exe" | "t3-code.exe" => "t3_code",
            "kammi-local-mcp.exe" => "kammi_local_mcp",
            _ => "application_unknown",
        }
    }

    fn observe_process_chain(
        client_pid: u32,
        parents: &HashMap<u32, ProcessEntry>,
    ) -> Result<Vec<ObservedProcess>> {
        let mut chain = Vec::with_capacity(MAX_PARENT_DEPTH);
        let mut seen = std::collections::HashSet::with_capacity(MAX_PARENT_DEPTH);
        let mut pid = client_pid;

        for _ in 0..MAX_PARENT_DEPTH {
            if pid == 0 || !seen.insert(pid) {
                break;
            }
            let Some(entry) = parents.get(&pid) else {
                break;
            };
            let path = process_image(pid).ok();
            let name = path
                .as_deref()
                .and_then(|path| {
                    Path::new(path)
                        .file_name()
                        .and_then(|part| part.to_str())
                        .map(str::to_ascii_lowercase)
                })
                .unwrap_or_else(|| entry.snapshot_name.clone());
            // PID reuse or a changing process table must not be mistaken for the original peer.
            if !name.eq_ignore_ascii_case(&entry.snapshot_name) {
                if chain.is_empty() {
                    return Err(anyhow!("pipe client PID changed during attribution"));
                }
                break;
            }
            let created = process_creation_filetime(pid).ok();
            if chain
                .last()
                .and_then(|child: &ObservedProcess| child.process_created_filetime)
                .zip(created)
                .is_some_and(|(child, parent)| parent > child)
            {
                // A parent process cannot start after its child. This catches a recycled PID
                // that appeared in the process snapshot after the original parent exited.
                break;
            }
            let hash = path.as_deref().and_then(|path| {
                (chain.is_empty() || app_family(&name) != "application_unknown")
                    .then(|| hash_image(path).ok())
                    .flatten()
            });
            chain.push(ObservedProcess {
                pid,
                parent_pid: entry.parent_pid,
                process_created_filetime: created,
                executable_name: name,
                image_sha256: hash,
            });
            pid = entry.parent_pid;
        }

        if chain.is_empty() {
            return Err(anyhow!(
                "no stable process identity available for pipe client"
            ));
        }
        Ok(chain)
    }

    fn process_parent_map() -> Result<HashMap<u32, ProcessEntry>> {
        use windows_sys::Win32::System::Diagnostics::ToolHelp::{
            CreateToolhelp32Snapshot, Process32FirstW, Process32NextW, PROCESSENTRY32W,
            TH32CS_SNAPPROCESS,
        };

        let snapshot = unsafe { CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) };
        if snapshot.is_null() || snapshot as isize == -1 {
            return Err(anyhow!("could not snapshot local process ancestry"));
        }
        let mut entry = PROCESSENTRY32W {
            dwSize: size_of::<PROCESSENTRY32W>() as u32,
            ..Default::default()
        };
        let mut rows = HashMap::new();
        let mut ok = unsafe { Process32FirstW(snapshot, &mut entry) };
        while ok != 0 {
            let end = entry
                .szExeFile
                .iter()
                .position(|unit| *unit == 0)
                .unwrap_or(entry.szExeFile.len());
            let name = String::from_utf16_lossy(&entry.szExeFile[..end]).to_ascii_lowercase();
            rows.insert(
                entry.th32ProcessID,
                ProcessEntry {
                    parent_pid: entry.th32ParentProcessID,
                    snapshot_name: name,
                },
            );
            ok = unsafe { Process32NextW(snapshot, &mut entry) };
        }
        unsafe {
            CloseHandle(snapshot);
        }
        Ok(rows)
    }

    struct RevertPipeClientOnDrop;

    impl Drop for RevertPipeClientOnDrop {
        fn drop(&mut self) {
            unsafe {
                if RevertToSelf() == 0 {
                    std::process::abort();
                }
            }
        }
    }

    fn with_pipe_client_impersonation<T>(
        pipe: HANDLE,
        action: impl FnOnce() -> Result<T>,
    ) -> Result<T> {
        if unsafe { ImpersonateNamedPipeClient(pipe) } == 0 {
            return Err(anyhow!(
                "could not identify local pipe client: {}",
                std::io::Error::last_os_error()
            ));
        }
        let _revert = RevertPipeClientOnDrop;
        action()
    }

    fn impersonated_client_sid(pipe: HANDLE) -> Result<String> {
        with_pipe_client_impersonation(pipe, || {
            let mut token: HANDLE = null_mut();
            if unsafe { OpenThreadToken(GetCurrentThread(), TOKEN_QUERY, 1, &mut token) } == 0 {
                return Err(anyhow!("could not inspect local pipe client token"));
            }
            token_user_sid(token)
        })
    }

    fn token_user_sid(token: HANDLE) -> Result<String> {
        unsafe {
            let mut needed = 0u32;
            let _ = GetTokenInformation(token, TokenUser, null_mut(), 0, &mut needed);
            if needed == 0 {
                CloseHandle(token);
                return Err(anyhow!("local pipe client token has no user SID"));
            }
            let mut buffer = vec![0u8; needed as usize];
            let ok = GetTokenInformation(
                token,
                TokenUser,
                buffer.as_mut_ptr() as *mut c_void,
                needed,
                &mut needed,
            );
            CloseHandle(token);
            if ok == 0 {
                return Err(anyhow!("could not read local pipe client SID"));
            }
            let user: TOKEN_USER = read_unaligned(buffer.as_ptr() as *const TOKEN_USER);
            let mut sid_string: *mut u16 = null_mut();
            if ConvertSidToStringSidW(user.User.Sid, &mut sid_string) == 0 {
                return Err(anyhow!("could not format local pipe client SID"));
            }
            let mut len = 0usize;
            while *sid_string.add(len) != 0 {
                len += 1;
            }
            let value = String::from_utf16_lossy(std::slice::from_raw_parts(sid_string, len));
            LocalFree(sid_string as *mut c_void);
            Ok(value)
        }
    }

    fn process_image(pid: u32) -> Result<String> {
        let process = unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid) };
        if process.is_null() {
            return Err(anyhow!("could not open local pipe client process"));
        }
        let mut buffer = vec![0u16; 32_768];
        let mut len = buffer.len() as u32;
        let ok = unsafe { QueryFullProcessImageNameW(process, 0, buffer.as_mut_ptr(), &mut len) };
        unsafe {
            CloseHandle(process);
        }
        if ok == 0 || len == 0 {
            return Err(anyhow!("could not read local pipe client image path"));
        }
        Ok(String::from_utf16_lossy(&buffer[..len as usize]))
    }

    fn process_creation_filetime(pid: u32) -> Result<u64> {
        use windows_sys::Win32::Foundation::FILETIME;
        let process = unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid) };
        if process.is_null() {
            return Err(anyhow!("could not open process for creation-time check"));
        }
        let mut created = FILETIME::default();
        let mut exited = FILETIME::default();
        let mut kernel = FILETIME::default();
        let mut user = FILETIME::default();
        let ok =
            unsafe { GetProcessTimes(process, &mut created, &mut exited, &mut kernel, &mut user) };
        unsafe {
            CloseHandle(process);
        }
        if ok == 0 {
            return Err(anyhow!("could not read process creation time"));
        }
        Ok(((created.dwHighDateTime as u64) << 32) | created.dwLowDateTime as u64)
    }

    fn hash_image(path: &str) -> Result<String> {
        let canonical = std::fs::canonicalize(path)?;
        let mut file = File::open(&canonical)?;
        let before = file.metadata()?;
        let key = image_cache_key(&canonical, &before, &file)?;
        let cache = IMAGE_HASH_CACHE.get_or_init(|| Mutex::new(HashMap::new()));
        if let Some(cached) = cache
            .lock()
            .map_err(|_| anyhow!("image hash cache lock poisoned"))?
            .get(&key)
            .cloned()
        {
            return Ok(cached);
        }

        let mut reader = BufReader::with_capacity(64 * 1024, &mut file);
        let mut hasher = Sha256::new();
        let mut buffer = [0u8; 64 * 1024];
        loop {
            let count = reader.read(&mut buffer)?;
            if count == 0 {
                break;
            }
            hasher.update(&buffer[..count]);
        }
        let after = file.metadata()?;
        if before.len() != after.len() || modified_nanos(&before) != modified_nanos(&after) {
            return Err(anyhow!("client image changed while it was fingerprinted"));
        }
        let digest = format!("{:x}", hasher.finalize());
        let mut guard = cache
            .lock()
            .map_err(|_| anyhow!("image hash cache lock poisoned"))?;
        if guard.len() >= 64 {
            guard.clear();
        }
        guard.insert(key, digest.clone());
        Ok(digest)
    }

    fn image_cache_key(path: &Path, metadata: &Metadata, file: &File) -> Result<ImageCacheKey> {
        let mut information = BY_HANDLE_FILE_INFORMATION::default();
        if unsafe { GetFileInformationByHandle(file.as_raw_handle() as HANDLE, &mut information) }
            == 0
        {
            return Err(anyhow!("could not read client image file identity"));
        }
        Ok(ImageCacheKey {
            path_lower: path.to_string_lossy().to_ascii_lowercase(),
            volume_serial: Some(information.dwVolumeSerialNumber),
            file_index: Some(
                ((information.nFileIndexHigh as u64) << 32) | information.nFileIndexLow as u64,
            ),
            len: metadata.len(),
            modified_nanos: modified_nanos(metadata),
        })
    }

    fn modified_nanos(metadata: &Metadata) -> u128 {
        metadata
            .modified()
            .ok()
            .and_then(|modified| modified.duration_since(UNIX_EPOCH).ok())
            .map(|duration| duration.as_nanos())
            .unwrap_or_default()
    }
}

#[cfg(windows)]
pub use windows::{create_owner_pipe, inspect_client, ClientFingerprint};
