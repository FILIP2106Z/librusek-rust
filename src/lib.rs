use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::sync::{Arc, OnceLock};

use reqwest::{cookie::Jar, Client, ClientBuilder};
use thiserror::Error;
use tokio::runtime::Runtime;

#[derive(Error, Debug)]
pub enum LibrusError {
    #[error("Network error: {0}")]
    Network(#[from] reqwest::Error),
    #[error("Invalid login or password")]
    InvalidCredentials,
    #[error("API error: {0}")]
    Api(String),
}

#[derive(Default)]
pub struct LibrusClient {
    client: Client,
}

impl LibrusClient {
    pub fn new() -> Self {
        let jar = Arc::new(Jar::default());
        let client = ClientBuilder::new()
            .cookie_provider(jar)
            .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36")
            .build()
            .unwrap();
        Self { client }
    }

    pub async fn login(&self, login: &str, pass: &str) -> Result<(), LibrusError> {
        let _ = self
            .client
            .get("https://synergia.librus.pl/loguj/portalRodzina")
            .send()
            .await?;

        let params = [("action", "login"), ("login", login), ("pass", pass)];
        let resp = self
            .client
            .post("https://api.librus.pl/OAuth/Authorization?client_id=46")
            .form(&params)
            .header("X-Requested-With", "XMLHttpRequest")
            .send()
            .await?;

        let text = resp.text().await?;
        if text.contains("error") || text.contains("Nieprawidłowy") {
            return Err(LibrusError::InvalidCredentials);
        }

        let _ = self
            .client
            .get("https://api.librus.pl/OAuth/Authorization/2FA?client_id=46")
            .send()
            .await?;

        let token_resp = self
            .client
            .get("https://synergia.librus.pl/refreshToken")
            .send()
            .await?;
        if token_resp.status() != 200 {
            return Err(LibrusError::Api("Failed to acquire gateway token".into()));
        }

        Ok(())
    }

    pub async fn get_grades(&self) -> Result<serde_json::Value, LibrusError> {
        let resp = self
            .client
            .get("https://synergia.librus.pl/gateway/api/2.0/Grades")
            .header("Accept", "application/json")
            .send()
            .await?;
        if resp.status() == 401 {
            return Err(LibrusError::Api("Unauthorized / Session expired".into()));
        }
        Ok(resp.json::<serde_json::Value>().await?)
    }

    pub async fn get_lucky_number(&self) -> Result<serde_json::Value, LibrusError> {
        let resp = self
            .client
            .get("https://synergia.librus.pl/gateway/api/2.0/LuckyNumbers")
            .header("Accept", "application/json")
            .send()
            .await?;
        Ok(resp.json::<serde_json::Value>().await?)
    }
}

// ---------------------------------------------------------------------------
// GLOBAL STATE (Safe)
// ---------------------------------------------------------------------------

static RUNTIME: OnceLock<Runtime> = OnceLock::new();
static CLIENT: OnceLock<Arc<LibrusClient>> = OnceLock::new();

fn get_rt() -> &'static Runtime {
    RUNTIME.get_or_init(|| Runtime::new().expect("Failed to create Tokio runtime"))
}

fn get_client() -> &'static Arc<LibrusClient> {
    CLIENT.get_or_init(|| Arc::new(LibrusClient::new()))
}

// ---------------------------------------------------------------------------
// C-FFI INTERFACE
// ---------------------------------------------------------------------------
//
// Returns a heap-allocated C string (JSON). The caller MUST free it with
// `librus_free_string`. Never free with the platform default free().

/// Logs in to Librus Synergia with the given credentials.
///
/// # Safety
///
/// `login` and `pass` must be valid, non-null, NUL-terminated C strings.
/// The returned string must be freed with [`librus_free_string`].
#[no_mangle]
pub unsafe extern "C" fn librus_login(login: *const c_char, pass: *const c_char) -> *mut c_char {
    let login_str = unsafe { CStr::from_ptr(login).to_string_lossy().into_owned() };
    let pass_str = unsafe { CStr::from_ptr(pass).to_string_lossy().into_owned() };

    let res = get_rt().block_on(async { get_client().login(&login_str, &pass_str).await });

    let json = match res {
        Ok(_) => serde_json::json!({ "success": true }),
        Err(e) => serde_json::json!({ "success": false, "error": e.to_string() }),
    };

    CString::new(json.to_string()).unwrap().into_raw()
}

/// Fetches the user's grades from the API.
///
/// # Safety
///
/// Requires a prior successful call to [`librus_login`].
/// The returned string must be freed with [`librus_free_string`].
#[no_mangle]
pub unsafe extern "C" fn librus_get_grades() -> *mut c_char {
    let res = get_rt().block_on(async { get_client().get_grades().await });

    let json = match res {
        Ok(v) => serde_json::json!({ "success": true, "data": v }),
        Err(e) => serde_json::json!({ "success": false, "error": e.to_string() }),
    };

    CString::new(json.to_string()).unwrap().into_raw()
}

/// Fetches the user's lucky number from the API.
///
/// # Safety
///
/// Requires a prior successful call to [`librus_login`].
/// The returned string must be freed with [`librus_free_string`].
#[no_mangle]
pub unsafe extern "C" fn librus_get_lucky_number() -> *mut c_char {
    let res = get_rt().block_on(async { get_client().get_lucky_number().await });

    let json = match res {
        Ok(v) => serde_json::json!({ "success": true, "data": v }),
        Err(e) => serde_json::json!({ "success": false, "error": e.to_string() }),
    };

    CString::new(json.to_string()).unwrap().into_raw()
}

/// Frees a string previously returned by this library.
///
/// # Safety
///
/// `s` must be either null or a pointer previously returned by one of the
/// `librus_*` functions and not yet freed.
#[no_mangle]
pub unsafe extern "C" fn librus_free_string(s: *mut c_char) {
    if !s.is_null() {
        unsafe { drop(CString::from_raw(s)) };
    }
}

// ---------------------------------------------------------------------------
// TESTS
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;

    #[test]
    fn client_builds() {
        let _client = LibrusClient::new();
    }

    #[test]
    fn error_display_messages() {
        assert_eq!(
            LibrusError::InvalidCredentials.to_string(),
            "Invalid login or password"
        );
        assert_eq!(
            LibrusError::Api("boom".into()).to_string(),
            "API error: boom"
        );
    }

    #[test]
    fn ffi_free_string_accepts_null() {
        // Must not crash or leak.
        unsafe { librus_free_string(std::ptr::null_mut()) };
    }

    #[test]
    fn ffi_free_string_roundtrip() {
        let s = CString::new("hello").unwrap();
        let raw = CString::new("hello").unwrap().into_raw();
        unsafe {
            assert_eq!(std::ffi::CStr::from_ptr(raw).to_str().unwrap(), "hello");
            librus_free_string(raw);
        }
        drop(s);
    }
}
