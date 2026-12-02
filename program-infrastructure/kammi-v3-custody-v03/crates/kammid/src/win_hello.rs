//! Native Windows Hello FIDO2 platform authenticator bridge (`webauthn.dll`).
//!
//! Offers both ECDSA P-256 (`-7`) and RSASSA-PKCS1-v1_5 SHA-256 (`-257`) with
//! non-resident platform attachment so Windows Hello succeeds on BOTH TPM-backed
//! containers (`ES256`) and Windows Software Passport containers (`RS256`).

#[cfg(windows)]
mod imp {
    use anyhow::{anyhow, Result};
    use kammi_v3_core::grants::{extract_attested_key_from_auth_data, WebAuthnPublicKey};
    use std::ffi::c_void;
    use std::ptr::{null, null_mut};
    use windows_sys::Win32::Foundation::{FreeLibrary, HMODULE, HWND};
    use windows_sys::Win32::System::Console::GetConsoleWindow;
    use windows_sys::Win32::System::LibraryLoader::{GetProcAddress, LoadLibraryW};
    use windows_sys::Win32::UI::WindowsAndMessaging::GetForegroundWindow;

    const WEBAUTHN_RP_ENTITY_INFORMATION_VERSION_1: u32 = 1;
    const WEBAUTHN_USER_ENTITY_INFORMATION_VERSION_1: u32 = 1;
    const WEBAUTHN_CLIENT_DATA_CURRENT_VERSION: u32 = 1;
    const WEBAUTHN_COSE_CREDENTIAL_PARAMETER_CURRENT_VERSION: u32 = 1;
    const WEBAUTHN_CREDENTIAL_CURRENT_VERSION: u32 = 1;
    const WEBAUTHN_COSE_ALGORITHM_ECDSA_P256_WITH_SHA256: i32 = -7;
    const WEBAUTHN_COSE_ALGORITHM_RSASSA_PKCS1_V1_5_WITH_SHA256: i32 = -257;
    const WEBAUTHN_AUTHENTICATOR_ATTACHMENT_PLATFORM: u32 = 1;
    const WEBAUTHN_USER_VERIFICATION_REQUIREMENT_REQUIRED: u32 = 1;
    const WEBAUTHN_ATTESTATION_CONVEYANCE_PREFERENCE_NONE: u32 = 1;
    const WEBAUTHN_AUTHENTICATOR_MAKE_CREDENTIAL_OPTIONS_VERSION_3: u32 = 3;
    const WEBAUTHN_AUTHENTICATOR_GET_ASSERTION_OPTIONS_VERSION_1: u32 = 1;

    #[repr(C)]
    struct Guid {
        data1: u32,
        data2: u16,
        data3: u16,
        data4: [u8; 8],
    }

    #[repr(C)]
    struct WebauthnRpEntityInformation {
        dw_version: u32,
        pwsz_id: *const u16,
        pwsz_name: *const u16,
        pwsz_icon: *const u16,
    }

    #[repr(C)]
    struct WebauthnUserEntityInformation {
        dw_version: u32,
        cb_id: u32,
        pb_id: *mut u8,
        pwsz_name: *const u16,
        pwsz_icon: *const u16,
        pwsz_display_name: *const u16,
    }

    #[repr(C)]
    struct WebauthnClientData {
        dw_version: u32,
        cb_client_data_json: u32,
        pb_client_data_json: *mut u8,
        pwsz_hash_alg_id: *const u16,
    }

    #[repr(C)]
    struct WebauthnCoseCredentialParameter {
        dw_version: u32,
        pwsz_credential_type: *const u16,
        l_alg: i32,
    }

    #[repr(C)]
    struct WebauthnCoseCredentialParameters {
        c_credential_parameters: u32,
        p_credential_parameters: *mut WebauthnCoseCredentialParameter,
    }

    #[repr(C)]
    struct WebauthnCredential {
        dw_version: u32,
        cb_id: u32,
        pb_id: *mut u8,
        pwsz_credential_type: *const u16,
    }

    #[repr(C)]
    struct WebauthnCredentials {
        c_credentials: u32,
        p_credentials: *mut WebauthnCredential,
    }

    #[repr(C)]
    struct WebauthnExtension {
        pwsz_extension_identifier: *const u16,
        cb_extension: u32,
        pv_extension: *mut c_void,
    }

    #[repr(C)]
    struct WebauthnExtensions {
        c_extensions: u32,
        p_extensions: *mut WebauthnExtension,
    }

    #[repr(C)]
    struct WebauthnMakeCredentialOptionsV3 {
        dw_version: u32,
        dw_timeout_milliseconds: u32,
        credential_list: WebauthnCredentials,
        extensions: WebauthnExtensions,
        dw_authenticator_attachment: u32,
        b_require_resident_key: i32,
        dw_user_verification_requirement: u32,
        dw_attestation_conveyance_preference: u32,
        dw_flags: u32,
        p_cancellation_id: *mut Guid,
        p_exclude_credential_list: *mut c_void,
    }

    #[repr(C)]
    struct WebauthnGetAssertionOptionsV1 {
        dw_version: u32,
        dw_timeout_milliseconds: u32,
        credential_list: WebauthnCredentials,
        extensions: WebauthnExtensions,
        dw_authenticator_attachment: u32,
        dw_user_verification_requirement: u32,
        dw_flags: u32,
    }

    #[repr(C)]
    struct WebauthnCredentialAttestationPrefix {
        dw_version: u32,
        pwsz_format_type: *const u16,
        cb_authenticator_data: u32,
        pb_authenticator_data: *mut u8,
        cb_attestation: u32,
        pb_attestation: *mut u8,
        dw_attestation_decode_type: u32,
        pv_attestation_decode: *mut c_void,
        cb_attestation_object: u32,
        pb_attestation_object: *mut u8,
        cb_credential_id: u32,
        pb_credential_id: *mut u8,
    }

    #[repr(C)]
    struct WebauthnAssertionPrefix {
        dw_version: u32,
        cb_authenticator_data: u32,
        pb_authenticator_data: *mut u8,
        cb_signature: u32,
        pb_signature: *mut u8,
        credential: WebauthnCredential,
        cb_user_id: u32,
        pb_user_id: *mut u8,
    }

    type FnIsPlatformAvail = unsafe extern "system" fn(*mut i32) -> i32;
    type FnMakeCredential = unsafe extern "system" fn(
        HWND,
        *const WebauthnRpEntityInformation,
        *const WebauthnUserEntityInformation,
        *const WebauthnCoseCredentialParameters,
        *const WebauthnClientData,
        *const WebauthnMakeCredentialOptionsV3,
        *mut *mut WebauthnCredentialAttestationPrefix,
    ) -> i32;
    type FnGetAssertion = unsafe extern "system" fn(
        HWND,
        *const u16,
        *const WebauthnClientData,
        *const WebauthnGetAssertionOptionsV1,
        *mut *mut WebauthnAssertionPrefix,
    ) -> i32;
    type FnFreeAttestation = unsafe extern "system" fn(*mut WebauthnCredentialAttestationPrefix);
    type FnFreeAssertion = unsafe extern "system" fn(*mut WebauthnAssertionPrefix);

    struct WebAuthnLib {
        module: HMODULE,
    }

    impl WebAuthnLib {
        fn load() -> Result<Self> {
            let wide = to_wide("webauthn.dll");
            let module = unsafe { LoadLibraryW(wide.as_ptr()) };
            if module.is_null() {
                return Err(anyhow!("failed to load Windows webauthn.dll"));
            }
            Ok(Self { module })
        }

        fn sym<T>(&self, name: &[u8]) -> Result<T> {
            assert_eq!(name.last(), Some(&0));
            let ptr = unsafe { GetProcAddress(self.module, name.as_ptr()) }
                .ok_or_else(|| anyhow!("missing symbol in webauthn.dll"))?;
            Ok(unsafe { std::mem::transmute_copy(&ptr) })
        }
    }

    impl Drop for WebAuthnLib {
        fn drop(&mut self) {
            unsafe {
                let _ = FreeLibrary(self.module);
            }
        }
    }

    fn to_wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(std::iter::once(0)).collect()
    }

    fn active_hwnd() -> HWND {
        let fg = unsafe { GetForegroundWindow() };
        if !fg.is_null() {
            return fg;
        }
        unsafe { GetConsoleWindow() }
    }

    pub struct EnrolledHelloCredential {
        pub credential_id: Vec<u8>,
        pub public_key: WebAuthnPublicKey,
    }

    pub struct HelloAssertionOutput {
        pub authenticator_data: Vec<u8>,
        pub signature: Vec<u8>,
    }

    pub fn make_hello_credential(rp_id: &str, user_name: &str) -> Result<EnrolledHelloCredential> {
        let lib = WebAuthnLib::load()?;
        let is_avail: FnIsPlatformAvail =
            lib.sym(b"WebAuthNIsUserVerifyingPlatformAuthenticatorAvailable\0")?;
        let make_cred: FnMakeCredential = lib.sym(b"WebAuthNAuthenticatorMakeCredential\0")?;
        let free_att: FnFreeAttestation = lib.sym(b"WebAuthNFreeCredentialAttestation\0")?;

        let mut avail: i32 = 0;
        let hr = unsafe { is_avail(&mut avail) };
        if hr < 0 || avail == 0 {
            return Err(anyhow!(
                "Windows Hello platform authenticator is not available on this host (hr=0x{hr:08x}, avail={avail})"
            ));
        }

        let rp_id_w = to_wide(rp_id);
        let rp_name_w = to_wide("Kammi V3 Owner Custody");
        let user_w = to_wide(user_name);
        let sha256_w = to_wide("SHA-256");
        let cred_type_w = to_wide("public-key");
        let mut user_id_bytes = user_name.as_bytes().to_vec();
        let mut client_json = serde_json::json!({
            "type": "webauthn.create",
            "challenge": "kammi-v3-hello-enroll",
            "origin": format!("https://{rp_id}"),
            "crossOrigin": false,
        })
        .to_string()
        .into_bytes();

        let rp = WebauthnRpEntityInformation {
            dw_version: WEBAUTHN_RP_ENTITY_INFORMATION_VERSION_1,
            pwsz_id: rp_id_w.as_ptr(),
            pwsz_name: rp_name_w.as_ptr(),
            pwsz_icon: null(),
        };
        let user = WebauthnUserEntityInformation {
            dw_version: WEBAUTHN_USER_ENTITY_INFORMATION_VERSION_1,
            cb_id: user_id_bytes.len() as u32,
            pb_id: user_id_bytes.as_mut_ptr(),
            pwsz_name: user_w.as_ptr(),
            pwsz_icon: null(),
            pwsz_display_name: user_w.as_ptr(),
        };
        let mut cred_params_vec = vec![
            WebauthnCoseCredentialParameter {
                dw_version: WEBAUTHN_COSE_CREDENTIAL_PARAMETER_CURRENT_VERSION,
                pwsz_credential_type: cred_type_w.as_ptr(),
                l_alg: WEBAUTHN_COSE_ALGORITHM_ECDSA_P256_WITH_SHA256,
            },
            WebauthnCoseCredentialParameter {
                dw_version: WEBAUTHN_COSE_CREDENTIAL_PARAMETER_CURRENT_VERSION,
                pwsz_credential_type: cred_type_w.as_ptr(),
                l_alg: WEBAUTHN_COSE_ALGORITHM_RSASSA_PKCS1_V1_5_WITH_SHA256,
            },
        ];
        let params = WebauthnCoseCredentialParameters {
            c_credential_parameters: cred_params_vec.len() as u32,
            p_credential_parameters: cred_params_vec.as_mut_ptr(),
        };
        let client_data = WebauthnClientData {
            dw_version: WEBAUTHN_CLIENT_DATA_CURRENT_VERSION,
            cb_client_data_json: client_json.len() as u32,
            pb_client_data_json: client_json.as_mut_ptr(),
            pwsz_hash_alg_id: sha256_w.as_ptr(),
        };
        let opts = WebauthnMakeCredentialOptionsV3 {
            dw_version: WEBAUTHN_AUTHENTICATOR_MAKE_CREDENTIAL_OPTIONS_VERSION_3,
            dw_timeout_milliseconds: 120_000,
            credential_list: WebauthnCredentials {
                c_credentials: 0,
                p_credentials: null_mut(),
            },
            extensions: WebauthnExtensions {
                c_extensions: 0,
                p_extensions: null_mut(),
            },
            dw_authenticator_attachment: WEBAUTHN_AUTHENTICATOR_ATTACHMENT_PLATFORM,
            b_require_resident_key: 0,
            dw_user_verification_requirement: WEBAUTHN_USER_VERIFICATION_REQUIREMENT_REQUIRED,
            dw_attestation_conveyance_preference: WEBAUTHN_ATTESTATION_CONVEYANCE_PREFERENCE_NONE,
            dw_flags: 0,
            p_cancellation_id: null_mut(),
            p_exclude_credential_list: null_mut(),
        };

        let mut out_ptr: *mut WebauthnCredentialAttestationPrefix = null_mut();
        let hr = unsafe {
            make_cred(
                active_hwnd(),
                &rp,
                &user,
                &params,
                &client_data,
                &opts,
                &mut out_ptr,
            )
        };
        if hr < 0 || out_ptr.is_null() {
            return Err(anyhow!(
                "Windows Hello enrollment failed or cancelled (HRESULT 0x{hr:08x})"
            ));
        }
        let result = unsafe {
            let att = &*out_ptr;
            let auth_data = std::slice::from_raw_parts(
                att.pb_authenticator_data,
                att.cb_authenticator_data as usize,
            );
            let extracted = extract_attested_key_from_auth_data(auth_data);
            free_att(out_ptr);
            extracted
        }?;

        Ok(EnrolledHelloCredential {
            credential_id: result.0,
            public_key: result.1,
        })
    }

    pub fn assert_hello_signature(
        rp_id: &str,
        credential_id: &[u8],
        client_data_json_utf8: &str,
    ) -> Result<HelloAssertionOutput> {
        let lib = WebAuthnLib::load()?;
        let get_assertion: FnGetAssertion = lib.sym(b"WebAuthNAuthenticatorGetAssertion\0")?;
        let free_assertion: FnFreeAssertion = lib.sym(b"WebAuthNFreeAssertion\0")?;

        let rp_id_w = to_wide(rp_id);
        let sha256_w = to_wide("SHA-256");
        let cred_type_w = to_wide("public-key");
        let mut cred_id_buf = credential_id.to_vec();
        let mut client_json = client_data_json_utf8.as_bytes().to_vec();

        let client_data = WebauthnClientData {
            dw_version: WEBAUTHN_CLIENT_DATA_CURRENT_VERSION,
            cb_client_data_json: client_json.len() as u32,
            pb_client_data_json: client_json.as_mut_ptr(),
            pwsz_hash_alg_id: sha256_w.as_ptr(),
        };
        let mut cred = WebauthnCredential {
            dw_version: WEBAUTHN_CREDENTIAL_CURRENT_VERSION,
            cb_id: cred_id_buf.len() as u32,
            pb_id: cred_id_buf.as_mut_ptr(),
            pwsz_credential_type: cred_type_w.as_ptr(),
        };
        let opts = WebauthnGetAssertionOptionsV1 {
            dw_version: WEBAUTHN_AUTHENTICATOR_GET_ASSERTION_OPTIONS_VERSION_1,
            dw_timeout_milliseconds: 120_000,
            credential_list: WebauthnCredentials {
                c_credentials: 1,
                p_credentials: &mut cred,
            },
            extensions: WebauthnExtensions {
                c_extensions: 0,
                p_extensions: null_mut(),
            },
            dw_authenticator_attachment: WEBAUTHN_AUTHENTICATOR_ATTACHMENT_PLATFORM,
            dw_user_verification_requirement: WEBAUTHN_USER_VERIFICATION_REQUIREMENT_REQUIRED,
            dw_flags: 0,
        };

        let mut out_ptr: *mut WebauthnAssertionPrefix = null_mut();
        let hr = unsafe {
            get_assertion(
                active_hwnd(),
                rp_id_w.as_ptr(),
                &client_data,
                &opts,
                &mut out_ptr,
            )
        };
        if hr < 0 || out_ptr.is_null() {
            return Err(anyhow!(
                "Windows Hello signature consent failed or cancelled (HRESULT 0x{hr:08x})"
            ));
        }

        let (authenticator_data, signature) = unsafe {
            let asrt = &*out_ptr;
            let ad = std::slice::from_raw_parts(
                asrt.pb_authenticator_data,
                asrt.cb_authenticator_data as usize,
            )
            .to_vec();
            let sig =
                std::slice::from_raw_parts(asrt.pb_signature, asrt.cb_signature as usize).to_vec();
            free_assertion(out_ptr);
            (ad, sig)
        };

        Ok(HelloAssertionOutput {
            authenticator_data,
            signature,
        })
    }
}

#[cfg(not(windows))]
mod imp {
    use anyhow::{anyhow, Result};
    use kammi_v3_core::grants::WebAuthnPublicKey;

    pub struct EnrolledHelloCredential {
        pub credential_id: Vec<u8>,
        pub public_key: WebAuthnPublicKey,
    }

    pub struct HelloAssertionOutput {
        pub authenticator_data: Vec<u8>,
        pub signature: Vec<u8>,
    }

    pub fn make_hello_credential(
        _rp_id: &str,
        _user_name: &str,
    ) -> Result<EnrolledHelloCredential> {
        Err(anyhow!(
            "Windows Hello WebAuthn is only supported on Windows"
        ))
    }

    pub fn assert_hello_signature(
        _rp_id: &str,
        _credential_id: &[u8],
        _client_data_json_utf8: &str,
    ) -> Result<HelloAssertionOutput> {
        Err(anyhow!(
            "Windows Hello WebAuthn is only supported on Windows"
        ))
    }
}

pub use imp::{assert_hello_signature, make_hello_credential};
