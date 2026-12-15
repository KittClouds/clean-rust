//! Credential-free stdio adapter to kammid's owner-SID protected local pipe.

use std::io::{self, BufRead, Write};

#[cfg(windows)]
fn main() {
    let pipe = std::env::args()
        .skip(1)
        .collect::<Vec<_>>()
        .windows(2)
        .find(|pair| pair[0] == "--pipe")
        .map(|pair| pair[1].clone())
        .unwrap_or_else(|| r"\\.\pipe\kammi-v3-local-research".into());
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .unwrap_or_else(|error| {
            eprintln!("could not start local MCP runtime: {error}");
            std::process::exit(2);
        });
    let client = match runtime.block_on(connect(&pipe)) {
        Ok(client) => client,
        Err(error) => {
            eprintln!("{error}");
            std::process::exit(2);
        }
    };
    #[cfg(windows)]
    if let Err(error) = verify_server(&client) {
        eprintln!("local Library server verification failed: {error}");
        std::process::exit(2);
    }
    let (read_half, mut write_half) = tokio::io::split(client);
    let mut reader = tokio::io::BufReader::new(read_half);
    let stdin = io::stdin();
    let mut stdout = io::stdout();
    for line in stdin.lock().lines() {
        let Ok(line) = line else { break };
        if line.trim().is_empty() {
            continue;
        }
        let parsed = serde_json::from_str::<serde_json::Value>(&line).ok();
        let is_valid_notification = parsed
            .as_ref()
            .and_then(serde_json::Value::as_object)
            .is_some_and(|object| {
                object.get("jsonrpc").and_then(serde_json::Value::as_str) == Some("2.0")
                    && object
                        .get("method")
                        .and_then(serde_json::Value::as_str)
                        .is_some()
                    && !object.contains_key("id")
            });
        let parsed_id = parsed
            .as_ref()
            .and_then(|request| request.get("id").cloned())
            .unwrap_or(serde_json::Value::Null);
        let exchange_result = if is_valid_notification {
            runtime.block_on(send_notification(&mut write_half, &line))
        } else {
            runtime.block_on(exchange(&mut reader, &mut write_half, &line))
        };
        match exchange_result {
            Ok(response) if !response.is_empty() => {
                if writeln!(stdout, "{response}").is_err() || stdout.flush().is_err() {
                    break;
                }
            }
            Ok(_) => {}
            Err(error) if is_valid_notification => {
                eprintln!("local MCP notification failed: {error}");
                break;
            }
            Err(error) => {
                let response = serde_json::json!({
                    "jsonrpc":"2.0",
                    "id":parsed_id,
                    "error":{"code":-32000,"message":error}
                });
                let _ = writeln!(stdout, "{response}");
                let _ = stdout.flush();
            }
        }
    }
}

#[cfg(windows)]
async fn connect(pipe: &str) -> Result<tokio::net::windows::named_pipe::NamedPipeClient, String> {
    use std::time::Duration;
    let deadline = tokio::time::Instant::now() + Duration::from_secs(15);
    if !pipe
        .to_ascii_lowercase()
        .starts_with(r"\\.\pipe\kammi-v3-local-research")
    {
        return Err("refusing an unexpected local Library pipe name".into());
    }
    loop {
        match open_pipe(pipe) {
            Ok(client) => return Ok(client),
            Err(error)
                if error.raw_os_error() == Some(231) && tokio::time::Instant::now() < deadline =>
            {
                tokio::time::sleep(Duration::from_millis(40)).await;
            }
            Err(error) => {
                return Err(format!("cannot connect to local Library pipe: {error}"));
            }
        }
    }
}

#[cfg(windows)]
fn open_pipe(pipe: &str) -> std::io::Result<tokio::net::windows::named_pipe::NamedPipeClient> {
    use std::ptr::{null, null_mut};
    use tokio::net::windows::named_pipe::NamedPipeClient;
    use windows_sys::Win32::Foundation::INVALID_HANDLE_VALUE;
    use windows_sys::Win32::Storage::FileSystem::{
        CreateFileW, FILE_APPEND_DATA, FILE_FLAG_OVERLAPPED, FILE_GENERIC_READ, FILE_GENERIC_WRITE,
        OPEN_EXISTING, SECURITY_IDENTIFICATION, SECURITY_SQOS_PRESENT,
    };

    let name: Vec<u16> = pipe.encode_utf16().chain(Some(0)).collect();
    // FILE_APPEND_DATA on a pipe would also grant creation of a server instance.
    let access = (FILE_GENERIC_READ | FILE_GENERIC_WRITE) & !FILE_APPEND_DATA;
    let handle = unsafe {
        CreateFileW(
            name.as_ptr(),
            access,
            0,
            null(),
            OPEN_EXISTING,
            FILE_FLAG_OVERLAPPED | SECURITY_SQOS_PRESENT | SECURITY_IDENTIFICATION,
            null_mut(),
        )
    };
    if handle == INVALID_HANDLE_VALUE {
        return Err(std::io::Error::last_os_error());
    }
    // Tokio takes ownership of the overlapped handle, including on error.
    unsafe { NamedPipeClient::from_raw_handle(handle) }
}

#[cfg(windows)]
fn verify_server(client: &tokio::net::windows::named_pipe::NamedPipeClient) -> Result<(), String> {
    use std::os::windows::io::AsRawHandle;
    use windows_sys::Win32::Foundation::{CloseHandle, HANDLE};
    use windows_sys::Win32::System::Pipes::GetNamedPipeServerProcessId;
    use windows_sys::Win32::System::Threading::{
        OpenProcess, QueryFullProcessImageNameW, PROCESS_QUERY_LIMITED_INFORMATION,
    };

    let adapter = std::env::current_exe()
        .map_err(|_| "could not determine local adapter installation path".to_string())?;
    let pin = adapter.with_file_name("pipe-server-sid.txt");
    match std::fs::read_to_string(pin) {
        Ok(sid) => return verify_pipe_owner(client.as_raw_handle() as HANDLE, sid.trim()),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
        Err(error) => {
            return Err(format!(
                "could not read the installed pipe owner pin: {error}"
            ))
        }
    }

    let mut pid = 0u32;
    if unsafe { GetNamedPipeServerProcessId(client.as_raw_handle() as HANDLE, &mut pid) } == 0 {
        return Err("could not identify the local Library server process".into());
    }
    let process = unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid) };
    if process.is_null() {
        return Err("could not inspect the local Library server process".into());
    }
    let mut path = vec![0u16; 32_768];
    let mut length = path.len() as u32;
    let result = unsafe { QueryFullProcessImageNameW(process, 0, path.as_mut_ptr(), &mut length) };
    unsafe { CloseHandle(process) };
    if result == 0 || length == 0 {
        return Err("could not read the local Library server image name".into());
    }
    let full_path = String::from_utf16_lossy(&path[..length as usize]);
    let image_name = std::path::Path::new(&full_path)
        .file_name()
        .and_then(|name| name.to_str())
        .unwrap_or_default();
    if !image_name.eq_ignore_ascii_case("kammid.exe") {
        return Err("named pipe is not served by the expected kammid.exe process".into());
    }
    let mut expected_server = adapter;
    expected_server.set_file_name("kammid.exe");
    let actual = std::path::Path::new(&full_path)
        .canonicalize()
        .map_err(|_| "could not canonicalize local Library server path".to_string())?;
    let expected = expected_server
        .canonicalize()
        .map_err(|_| "expected sibling kammid.exe is missing".to_string())?;
    if !actual
        .to_string_lossy()
        .eq_ignore_ascii_case(&expected.to_string_lossy())
    {
        return Err("named pipe is served by a different kammid.exe installation".into());
    }
    Ok(())
}

#[cfg(windows)]
fn verify_pipe_owner(
    handle: windows_sys::Win32::Foundation::HANDLE,
    expected: &str,
) -> Result<(), String> {
    use std::ptr::null_mut;
    use windows_sys::Win32::Foundation::LocalFree;
    use windows_sys::Win32::Security::Authorization::{
        ConvertSidToStringSidW, GetSecurityInfo, SE_FILE_OBJECT,
    };
    use windows_sys::Win32::Security::OWNER_SECURITY_INFORMATION;

    let mut descriptor = null_mut();
    let mut owner = null_mut();
    let status = unsafe {
        GetSecurityInfo(
            handle,
            SE_FILE_OBJECT,
            OWNER_SECURITY_INFORMATION,
            &mut owner,
            null_mut(),
            null_mut(),
            null_mut(),
            &mut descriptor,
        )
    };
    if status != 0 {
        return Err(format!(
            "cannot read the connected pipe owner (Windows error {status})"
        ));
    }
    let mut owner_text = null_mut();
    let converted =
        !owner.is_null() && unsafe { ConvertSidToStringSidW(owner, &mut owner_text) } != 0;
    let matches = converted && {
        let length = (0..)
            .take_while(|&i| unsafe { *owner_text.add(i) } != 0)
            .count();
        let observed =
            String::from_utf16_lossy(unsafe { std::slice::from_raw_parts(owner_text, length) });
        observed.eq_ignore_ascii_case(expected)
    };
    unsafe {
        LocalFree(owner_text.cast());
        LocalFree(descriptor);
    }
    if matches {
        Ok(())
    } else {
        Err("connected pipe is not owned by the configured Library daemon account".into())
    }
}

#[cfg(windows)]
async fn exchange(
    reader: &mut tokio::io::BufReader<
        tokio::io::ReadHalf<tokio::net::windows::named_pipe::NamedPipeClient>,
    >,
    writer: &mut tokio::io::WriteHalf<tokio::net::windows::named_pipe::NamedPipeClient>,
    request: &str,
) -> Result<String, String> {
    use tokio::io::AsyncWriteExt;

    writer
        .write_all(format!("{request}\n").as_bytes())
        .await
        .map_err(|error| format!("local Library pipe write failed: {error}"))?;
    writer
        .flush()
        .await
        .map_err(|error| format!("local Library pipe flush failed: {error}"))?;
    read_local_response(reader).await
}

#[cfg(windows)]
async fn read_local_response<R>(reader: &mut R) -> Result<String, String>
where
    R: tokio::io::AsyncBufRead + Unpin,
{
    use std::time::Duration;
    use tokio::io::AsyncBufReadExt;

    let mut response = String::new();
    let bytes = tokio::time::timeout(Duration::from_secs(15), reader.read_line(&mut response))
        .await
        .map_err(|_| "local Library pipe response timed out".to_string())?
        .map_err(|error| format!("local Library pipe read failed: {error}"))?;
    if bytes == 0 {
        return Err("local Library pipe closed before returning a response".into());
    }
    Ok(response.trim_end().to_owned())
}

#[cfg(windows)]
async fn send_notification(
    writer: &mut tokio::io::WriteHalf<tokio::net::windows::named_pipe::NamedPipeClient>,
    request: &str,
) -> Result<String, String> {
    use tokio::io::AsyncWriteExt;
    writer
        .write_all(format!("{request}\n").as_bytes())
        .await
        .map_err(|error| format!("local Library pipe write failed: {error}"))?;
    writer
        .flush()
        .await
        .map_err(|error| format!("local Library pipe flush failed: {error}"))?;
    Ok(String::new())
}

#[cfg(all(test, windows))]
mod tests {
    use super::read_local_response;

    #[tokio::test]
    async fn closed_pipe_is_an_error_instead_of_an_empty_response() {
        let input: &[u8] = b"";
        let mut reader = tokio::io::BufReader::new(input);
        let error = read_local_response(&mut reader).await.unwrap_err();
        assert!(error.contains("closed before returning a response"));
    }
}

#[cfg(not(windows))]
fn main() {
    eprintln!("kammi-local-mcp is supported on Windows only");
    std::process::exit(2);
}
