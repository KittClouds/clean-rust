use std::{
    env,
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

use anyhow::{Context, Result, bail};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use reqwest::{Client, Url};
use serde::{Deserialize, Serialize};
use serde_json::json;
use sha2::{Digest, Sha256};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::TcpListener,
    time::{Duration, timeout},
};

const EXPECTED_HOST: &str = "kammi-link.kittcloudworx.dpdns.org";
const REDIRECT_PORT: u16 = 43821;
const EXPECTED_AGENT: &str = "l0_readonly_probe";
const REQUIRED_SCOPE: &str = "board:read";
const ENTROPY: &[u8] = b"LAMPlight-01 OAuth cache v1";

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TokenBundle {
    pub client_id: String,
    pub access_token: String,
    pub refresh_token: String,
    pub token_endpoint: String,
    pub expires_at_unix: u64,
    pub agent_id: String,
    pub connection_id: String,
    pub scopes: Vec<String>,
}

#[derive(Clone, Debug, Deserialize)]
struct TokenResponse {
    access_token: String,
    refresh_token: String,
    #[serde(default)]
    expires_in: u64,
    #[serde(default)]
    scope: String,
    #[serde(default)]
    kammi_agent_id: String,
    #[serde(default)]
    kammi_connection_id: String,
}

#[derive(Debug, Deserialize)]
struct OAuthMetadata {
    issuer: String,
    authorization_endpoint: String,
    token_endpoint: String,
    registration_endpoint: String,
}

#[derive(Debug, Deserialize)]
struct ClientRegistration {
    client_id: String,
    #[serde(default)]
    client_secret: Option<String>,
}

pub fn default_token_path() -> PathBuf {
    let root = env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(env::temp_dir);
    root.join("LAMPlight-01").join("library-oauth.dpapi")
}

pub fn expected_agent() -> &'static str {
    EXPECTED_AGENT
}

pub fn validate_resource_endpoint(endpoint: &str) -> Result<()> {
    let resource = Url::parse(endpoint).context("parse Library MCP endpoint")?;
    if resource.scheme() != "https"
        || resource.host_str() != Some(EXPECTED_HOST)
        || resource.path() != "/mcp/library/v1"
        || resource.query().is_some()
        || resource.fragment().is_some()
        || !resource.username().is_empty()
        || resource.password().is_some()
    {
        bail!("LAMPlight authorization is pinned to the verified permanent Library MCP endpoint")
    }
    Ok(())
}

pub fn load(path: &Path) -> Result<TokenBundle> {
    let ciphertext = std::fs::read(path)
        .with_context(|| format!("read encrypted local authorization file {}", path.display()))?;
    let plaintext = dpapi_unprotect(&ciphertext)
        .context("decrypt local authorization with this Windows user")?;
    let bundle: TokenBundle = serde_json::from_slice(&plaintext)
        .context("decode encrypted local authorization record")?;
    validate_bundle(&bundle)?;
    Ok(bundle)
}

pub async fn access_bundle(path: &Path) -> Result<TokenBundle> {
    let mut bundle = load(path)?;
    let now = unix_seconds();
    if bundle.expires_at_unix > now.saturating_add(90) {
        return Ok(bundle);
    }

    let client = Client::builder()
        .timeout(Duration::from_secs(30))
        .redirect(reqwest::redirect::Policy::none())
        .build()?;
    let response = client
        .post(&bundle.token_endpoint)
        .form(&[
            ("grant_type", "refresh_token"),
            ("refresh_token", bundle.refresh_token.as_str()),
            ("client_id", bundle.client_id.as_str()),
        ])
        .send()
        .await
        .context("refresh local Library authorization")?;
    if !response.status().is_success() {
        bail!("Library authorization expired; rerun LAMPlight-01 --authorize")
    }
    let token: TokenResponse = response
        .json()
        .await
        .context("decode refreshed authorization")?;
    apply_token_response(&mut bundle, token)?;
    save(path, &bundle)?;
    Ok(bundle)
}

pub async fn authorize(endpoint: &str, token_path: &Path) -> Result<()> {
    validate_resource_endpoint(endpoint)?;
    let resource = Url::parse(endpoint).context("parse Library MCP endpoint")?;
    let origin = resource.origin().ascii_serialization();
    let metadata_url = format!("{origin}/.well-known/oauth-authorization-server");
    let client = Client::builder()
        .timeout(Duration::from_secs(30))
        .redirect(reqwest::redirect::Policy::none())
        .build()?;
    let metadata: OAuthMetadata = client
        .get(metadata_url)
        .send()
        .await
        .context("read existing Library OAuth metadata")?
        .error_for_status()?
        .json()
        .await
        .context("decode Library OAuth metadata")?;
    for (candidate, expected_path) in [
        (metadata.issuer.as_str(), "/"),
        (metadata.authorization_endpoint.as_str(), "/oauth/authorize"),
        (metadata.token_endpoint.as_str(), "/oauth/token"),
        (metadata.registration_endpoint.as_str(), "/oauth/register"),
    ] {
        let parsed = Url::parse(candidate).context("parse OAuth metadata URL")?;
        if parsed.scheme() != "https"
            || parsed.host_str() != Some(EXPECTED_HOST)
            || parsed.path() != expected_path
            || parsed.query().is_some()
        {
            bail!("Library OAuth metadata points outside the verified permanent host")
        }
    }

    let listener = TcpListener::bind(("127.0.0.1", REDIRECT_PORT))
        .await
        .with_context(|| format!("bind local OAuth callback on 127.0.0.1:{REDIRECT_PORT}"))?;
    let redirect_uri = format!("http://127.0.0.1:{REDIRECT_PORT}/callback");
    let registration: ClientRegistration = client
        .post(&metadata.registration_endpoint)
        .json(&json!({
            "client_name": "LAMPlight-01 local read-only Library explorer",
            "redirect_uris": [redirect_uri],
            "token_endpoint_auth_method": "none"
        }))
        .send()
        .await
        .context("register LAMPlight local public OAuth client")?
        .error_for_status()?
        .json()
        .await
        .context("decode local OAuth client registration")?;
    if registration.client_id.is_empty() || registration.client_secret.is_some() {
        bail!("server did not return a public OAuth client without a secret")
    }

    let verifier = random_b64(48)?;
    let state = random_b64(32)?;
    let challenge = URL_SAFE_NO_PAD.encode(Sha256::digest(verifier.as_bytes()));
    let mut authorization = Url::parse(&metadata.authorization_endpoint)?;
    authorization
        .query_pairs_mut()
        .append_pair("response_type", "code")
        .append_pair("client_id", &registration.client_id)
        .append_pair("redirect_uri", &redirect_uri)
        .append_pair("scope", REQUIRED_SCOPE)
        .append_pair("state", &state)
        .append_pair("code_challenge", &challenge)
        .append_pair("code_challenge_method", "S256");

    println!("Opening the existing Kammi authorization page.");
    println!(
        "In the browser, select {EXPECTED_AGENT} (Read-Only Probe), keep scope {REQUIRED_SCOPE}, and enter the Owner PIN there. Do not paste the PIN into this terminal or chat."
    );
    open_browser(authorization.as_str())?;
    let callback = timeout(Duration::from_secs(300), receive_callback(listener))
        .await
        .context("timed out waiting for the local authorization response")??;
    if callback.state != state {
        bail!("OAuth state mismatch; no token was saved")
    }
    if let Some(error) = callback.error {
        bail!("authorization was not completed: {error}")
    }

    let response = client
        .post(&metadata.token_endpoint)
        .form(&[
            ("grant_type", "authorization_code"),
            ("code", callback.code.as_str()),
            ("redirect_uri", redirect_uri.as_str()),
            ("client_id", registration.client_id.as_str()),
            ("code_verifier", verifier.as_str()),
        ])
        .send()
        .await
        .context("exchange the one-time authorization code")?
        .error_for_status()
        .context("authorization code exchange rejected")?;
    let token: TokenResponse = response
        .json()
        .await
        .context("decode Library token response")?;
    let mut bundle = TokenBundle {
        client_id: registration.client_id,
        access_token: String::new(),
        refresh_token: String::new(),
        token_endpoint: metadata.token_endpoint,
        expires_at_unix: 0,
        agent_id: String::new(),
        connection_id: String::new(),
        scopes: Vec::new(),
    };
    if let Err(rejection) = apply_token_response(&mut bundle, token.clone()) {
        match revoke_access_token(&client, &origin, &token.access_token).await {
            Ok(()) => bail!("{rejection}; rejected OAuth token was revoked"),
            Err(cleanup) => bail!("{rejection}; automatic token revocation failed: {cleanup}"),
        }
    }
    if let Err(save_error) = save(token_path, &bundle) {
        match revoke_access_token(&client, &origin, &bundle.access_token).await {
            Ok(()) => {
                return Err(
                    save_error.context("authorization was not saved; issued token was revoked")
                );
            }
            Err(cleanup) => {
                return Err(save_error.context(format!(
                    "authorization was not saved and automatic token revocation failed: {cleanup}"
                )));
            }
        }
    }
    println!(
        "Authorized local identity: {} · {} · connection {}",
        bundle.agent_id,
        bundle.scopes.join(" "),
        bundle.connection_id
    );
    println!(
        "Authorization is encrypted for this Windows user at {}",
        token_path.display()
    );
    Ok(())
}

async fn revoke_access_token(client: &Client, origin: &str, access_token: &str) -> Result<()> {
    if access_token.is_empty() {
        bail!("no access token was returned for cleanup")
    }
    let response = client
        .post(format!("{origin}/oauth/revoke"))
        .form(&[("token", access_token)])
        .send()
        .await
        .context("send OAuth token revocation to the pinned Library host")?;
    if !response.status().is_success() {
        bail!(
            "Library token revocation returned HTTP {}",
            response.status()
        )
    }
    Ok(())
}

fn apply_token_response(bundle: &mut TokenBundle, token: TokenResponse) -> Result<()> {
    let scopes: Vec<String> = token
        .scope
        .split_ascii_whitespace()
        .map(str::to_owned)
        .collect();
    if token.kammi_agent_id != EXPECTED_AGENT
        || scopes.len() != 1
        || scopes.first().map(String::as_str) != Some(REQUIRED_SCOPE)
    {
        bail!(
            "authorization rejected without saving credentials: server bound identity '{}' with scopes [{}]; expected '{}' with only '{}'",
            token.kammi_agent_id,
            scopes.join(" "),
            EXPECTED_AGENT,
            REQUIRED_SCOPE
        )
    }
    if token.access_token.is_empty()
        || token.refresh_token.is_empty()
        || token.kammi_connection_id.is_empty()
    {
        bail!("authorization response omitted required token metadata")
    }
    bundle.access_token = token.access_token;
    bundle.refresh_token = token.refresh_token;
    bundle.expires_at_unix = unix_seconds().saturating_add(token.expires_in);
    bundle.agent_id = token.kammi_agent_id;
    bundle.connection_id = token.kammi_connection_id;
    bundle.scopes = scopes;
    Ok(())
}

fn validate_bundle(bundle: &TokenBundle) -> Result<()> {
    if bundle.agent_id != EXPECTED_AGENT
        || bundle.scopes.len() != 1
        || bundle.scopes.first().map(String::as_str) != Some(REQUIRED_SCOPE)
        || bundle.access_token.is_empty()
        || bundle.refresh_token.is_empty()
    {
        bail!("local authorization is not the expected read-only Library identity")
    }
    let token_endpoint =
        Url::parse(&bundle.token_endpoint).context("parse saved OAuth token endpoint")?;
    if token_endpoint.scheme() != "https"
        || token_endpoint.host_str() != Some(EXPECTED_HOST)
        || token_endpoint.path() != "/oauth/token"
        || token_endpoint.query().is_some()
    {
        bail!("saved OAuth token endpoint is outside the verified permanent host")
    }
    Ok(())
}

fn save(path: &Path, bundle: &TokenBundle) -> Result<()> {
    validate_bundle(bundle)?;
    let parent = path
        .parent()
        .context("authorization file has no parent directory")?;
    std::fs::create_dir_all(parent)
        .with_context(|| format!("create local authorization folder {}", parent.display()))?;
    let plaintext = serde_json::to_vec(bundle)?;
    let ciphertext =
        dpapi_protect(&plaintext).context("encrypt local authorization for this Windows user")?;
    let temporary = path.with_extension("dpapi.tmp");
    std::fs::write(&temporary, ciphertext).context("write encrypted local authorization")?;
    atomic_replace(&temporary, path).context("atomically save encrypted local authorization")?;
    Ok(())
}

#[cfg(windows)]
fn atomic_replace(source: &Path, destination: &Path) -> std::io::Result<()> {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Storage::FileSystem::{
        MOVEFILE_REPLACE_EXISTING, MOVEFILE_WRITE_THROUGH, MoveFileExW,
    };
    let source: Vec<u16> = source.as_os_str().encode_wide().chain(Some(0)).collect();
    let destination: Vec<u16> = destination
        .as_os_str()
        .encode_wide()
        .chain(Some(0))
        .collect();
    let ok = unsafe {
        MoveFileExW(
            source.as_ptr(),
            destination.as_ptr(),
            MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH,
        )
    };
    if ok == 0 {
        Err(std::io::Error::last_os_error())
    } else {
        Ok(())
    }
}

#[cfg(not(windows))]
fn atomic_replace(source: &Path, destination: &Path) -> std::io::Result<()> {
    std::fs::rename(source, destination)
}

fn unix_seconds() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}

fn random_b64(len: usize) -> Result<String> {
    let mut bytes = vec![0u8; len];
    getrandom::fill(&mut bytes)
        .map_err(|error| anyhow::anyhow!("generate OAuth PKCE randomness: {error:?}"))?;
    Ok(URL_SAFE_NO_PAD.encode(bytes))
}

struct Callback {
    code: String,
    state: String,
    error: Option<String>,
}

async fn receive_callback(listener: TcpListener) -> Result<Callback> {
    let (mut stream, _) = listener
        .accept()
        .await
        .context("accept local OAuth callback")?;
    let mut request = vec![0u8; 4096];
    let count = timeout(Duration::from_secs(10), stream.read(&mut request))
        .await
        .context("local OAuth callback read timed out")??;
    let request = std::str::from_utf8(&request[..count]).context("callback was not UTF-8")?;
    let target = request
        .lines()
        .next()
        .and_then(|line| line.split_whitespace().nth(1))
        .unwrap_or_default();
    let callback_url = Url::parse(&format!("http://127.0.0.1:{REDIRECT_PORT}{target}"))?;
    if callback_url.path() != "/callback" {
        bail!("unexpected local OAuth callback path")
    }
    let mut code = None;
    let mut state = None;
    let mut error = None;
    for (key, value) in callback_url.query_pairs() {
        match key.as_ref() {
            "code" => code = Some(value.into_owned()),
            "state" => state = Some(value.into_owned()),
            "error" => error = Some(value.into_owned()),
            _ => {}
        }
    }
    let body = "Authorization response received. You may close this tab.";
    let response = format!(
        "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
        body.len()
    );
    stream.write_all(response.as_bytes()).await?;
    stream.shutdown().await?;
    Ok(Callback {
        code: code.unwrap_or_default(),
        state: state.unwrap_or_default(),
        error,
    })
}

#[cfg(windows)]
fn open_browser(url: &str) -> Result<()> {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::{
        Foundation::HWND,
        UI::{Shell::ShellExecuteW, WindowsAndMessaging::SW_SHOWNORMAL},
    };
    let operation: Vec<u16> = std::ffi::OsStr::new("open")
        .encode_wide()
        .chain(Some(0))
        .collect();
    let url: Vec<u16> = std::ffi::OsStr::new(url)
        .encode_wide()
        .chain(Some(0))
        .collect();
    let result = unsafe {
        ShellExecuteW(
            0 as HWND,
            operation.as_ptr(),
            url.as_ptr(),
            std::ptr::null(),
            std::ptr::null(),
            SW_SHOWNORMAL,
        )
    };
    if result as isize <= 32 {
        bail!("Windows could not open the browser authorization page")
    }
    Ok(())
}

#[cfg(not(windows))]
fn open_browser(_url: &str) -> Result<()> {
    bail!("LAMPlight-01 authorization currently requires Windows DPAPI")
}

#[cfg(windows)]
fn dpapi_protect(input: &[u8]) -> Result<Vec<u8>> {
    use windows_sys::Win32::{
        Foundation::LocalFree,
        Security::Cryptography::{CRYPT_INTEGER_BLOB, CRYPTPROTECT_UI_FORBIDDEN, CryptProtectData},
    };
    let entropy = CRYPT_INTEGER_BLOB {
        cbData: ENTROPY.len() as u32,
        pbData: ENTROPY.as_ptr() as *mut u8,
    };
    let input_blob = CRYPT_INTEGER_BLOB {
        cbData: input.len() as u32,
        pbData: input.as_ptr() as *mut u8,
    };
    let mut output = CRYPT_INTEGER_BLOB {
        cbData: 0,
        pbData: std::ptr::null_mut(),
    };
    let success = unsafe {
        CryptProtectData(
            &input_blob,
            std::ptr::null(),
            &entropy,
            std::ptr::null(),
            std::ptr::null(),
            CRYPTPROTECT_UI_FORBIDDEN,
            &mut output,
        )
    };
    if success == 0 {
        bail!("Windows DPAPI encryption failed")
    }
    let bytes =
        unsafe { std::slice::from_raw_parts(output.pbData, output.cbData as usize).to_vec() };
    unsafe { LocalFree(output.pbData.cast()) };
    Ok(bytes)
}

#[cfg(windows)]
fn dpapi_unprotect(input: &[u8]) -> Result<Vec<u8>> {
    use windows_sys::Win32::{
        Foundation::LocalFree,
        Security::Cryptography::{
            CRYPT_INTEGER_BLOB, CRYPTPROTECT_UI_FORBIDDEN, CryptUnprotectData,
        },
    };
    let entropy = CRYPT_INTEGER_BLOB {
        cbData: ENTROPY.len() as u32,
        pbData: ENTROPY.as_ptr() as *mut u8,
    };
    let input_blob = CRYPT_INTEGER_BLOB {
        cbData: input.len() as u32,
        pbData: input.as_ptr() as *mut u8,
    };
    let mut output = CRYPT_INTEGER_BLOB {
        cbData: 0,
        pbData: std::ptr::null_mut(),
    };
    let success = unsafe {
        CryptUnprotectData(
            &input_blob,
            std::ptr::null_mut(),
            &entropy,
            std::ptr::null(),
            std::ptr::null(),
            CRYPTPROTECT_UI_FORBIDDEN,
            &mut output,
        )
    };
    if success == 0 {
        bail!("Windows DPAPI decryption failed")
    }
    let bytes =
        unsafe { std::slice::from_raw_parts(output.pbData, output.cbData as usize).to_vec() };
    unsafe { LocalFree(output.pbData.cast()) };
    Ok(bytes)
}

#[cfg(not(windows))]
fn dpapi_protect(_input: &[u8]) -> Result<Vec<u8>> {
    bail!("Windows DPAPI is unavailable")
}

#[cfg(not(windows))]
fn dpapi_unprotect(_input: &[u8]) -> Result<Vec<u8>> {
    bail!("Windows DPAPI is unavailable")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn blank_bundle() -> TokenBundle {
        TokenBundle {
            client_id: "synthetic-client".to_owned(),
            access_token: String::new(),
            refresh_token: String::new(),
            token_endpoint: "https://kammi-link.kittcloudworx.dpdns.org/oauth/token".to_owned(),
            expires_at_unix: 0,
            agent_id: String::new(),
            connection_id: String::new(),
            scopes: Vec::new(),
        }
    }

    #[test]
    fn endpoint_is_exactly_the_existing_library_resource() {
        assert!(
            validate_resource_endpoint("https://kammi-link.kittcloudworx.dpdns.org/mcp/library/v1")
                .is_ok()
        );
        assert!(
            validate_resource_endpoint("http://kammi-link.kittcloudworx.dpdns.org/mcp/library/v1")
                .is_err()
        );
        assert!(validate_resource_endpoint("https://example.com/mcp/library/v1").is_err());
        assert!(
            validate_resource_endpoint("https://kammi-link.kittcloudworx.dpdns.org/mcp/v1")
                .is_err()
        );
        assert!(
            validate_resource_endpoint(
                "https://kammi-link.kittcloudworx.dpdns.org/mcp/library/v1?redirect=evil.test"
            )
            .is_err()
        );
    }

    #[test]
    fn token_response_rejects_wrong_identity_or_any_write_scope() {
        let mut bundle = blank_bundle();
        let valid = TokenResponse {
            access_token: "synthetic-access".to_owned(),
            refresh_token: "synthetic-refresh".to_owned(),
            expires_in: 3600,
            scope: "board:read".to_owned(),
            kammi_agent_id: EXPECTED_AGENT.to_owned(),
            kammi_connection_id: "conn_synthetic".to_owned(),
        };
        assert!(apply_token_response(&mut bundle, valid).is_ok());
        assert!(validate_bundle(&bundle).is_ok());

        let wrong_identity = TokenResponse {
            access_token: "a".to_owned(),
            refresh_token: "r".to_owned(),
            expires_in: 3600,
            scope: "board:read".to_owned(),
            kammi_agent_id: "scientist_1_chatgpt".to_owned(),
            kammi_connection_id: "conn_wrong".to_owned(),
        };
        let error = apply_token_response(&mut blank_bundle(), wrong_identity).unwrap_err();
        assert!(error.to_string().contains("scientist_1_chatgpt"));
        assert!(error.to_string().contains("board:read"));

        let write_scope = TokenResponse {
            access_token: "a".to_owned(),
            refresh_token: "r".to_owned(),
            expires_in: 3600,
            scope: "board:read board:write".to_owned(),
            kammi_agent_id: EXPECTED_AGENT.to_owned(),
            kammi_connection_id: "conn_wrong".to_owned(),
        };
        let error = apply_token_response(&mut blank_bundle(), write_scope).unwrap_err();
        assert!(error.to_string().contains("l0_readonly_probe"));
        assert!(error.to_string().contains("board:read board:write"));
    }

    #[cfg(windows)]
    #[test]
    fn dpapi_round_trip_uses_current_windows_user_context() {
        let sample = b"synthetic test only; no credential";
        let encrypted = dpapi_protect(sample).unwrap();
        assert_ne!(encrypted, sample);
        assert_eq!(dpapi_unprotect(&encrypted).unwrap(), sample);
    }
}
