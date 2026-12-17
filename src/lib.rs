use reqwest::{Client, ClientBuilder, cookie::Jar};
use serde::{Deserialize, Serialize};
use std::sync::Arc;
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
    #[error("Maintenance or server error")]
    Maintenance,
}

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

    /// Logs in using Librus Synergia credentials, bypassing the mobile paywall
    /// by using the web/OAuth flow (`client_id=46`) and refreshing the gateway session.
    pub async fn login(&self, login: &str, pass: &str) -> Result<(), LibrusError> {
        // Step 1: Initialize portal session
        let _ = self.client.get("https://synergia.librus.pl/loguj/portalRodzina")
            .send()
            .await?;

        // Step 2: OAuth Login POST
        let params = [
            ("action", "login"),
            ("login", login),
            ("pass", pass),
        ];
        let resp = self.client.post("https://api.librus.pl/OAuth/Authorization?client_id=46")
            .form(&params)
            .header("X-Requested-With", "XMLHttpRequest")
            .send()
            .await?;

        let text = resp.text().await?;
        if text.contains("error") || text.contains("Nieprawidłowy") {
            return Err(LibrusError::InvalidCredentials);
        }

        // Step 3: 2FA / redirect handling
        let _ = self.client.get("https://api.librus.pl/OAuth/Authorization/2FA?client_id=46")
            .send()
            .await?;

        // Step 4: Refresh gateway token (sets oauth_token cookie)
        let token_resp = self.client.get("https://synergia.librus.pl/refreshToken")
            .send()
            .await?;

        if token_resp.status() != 200 {
            return Err(LibrusError::Api("Failed to acquire gateway token".into()));
        }

        Ok(())
    }

    /// Fetches user info
    pub async fn get_me(&self) -> Result<serde_json::Value, LibrusError> {
        let resp = self.client.get("https://synergia.librus.pl/gateway/api/2.0/Me")
            .header("Accept", "application/json")
            .send()
            .await?;
        Ok(resp.json::<serde_json::Value>().await?)
    }

    /// Fetches all grades from the internal API 2.0 (full features, no paywall).
    pub async fn get_grades(&self) -> Result<serde_json::Value, LibrusError> {
        let resp = self.client.get("https://synergia.librus.pl/gateway/api/2.0/Grades")
            .header("Accept", "application/json")
            .send()
            .await?;

        if resp.status() == 401 {
            return Err(LibrusError::Api("Unauthorized / Session expired".into()));
        }

        let json = resp.json::<serde_json::Value>().await?;
        Ok(json)
    }

    /// Fetches timetable
    pub async fn get_timetable(&self, week_start: &str) -> Result<serde_json::Value, LibrusError> {
        let resp = self.client.get(format!("https://synergia.librus.pl/gateway/api/2.0/Timetables?weekStart={}", week_start))
            .header("Accept", "application/json")
            .send()
            .await?;

        let json = resp.json::<serde_json::Value>().await?;
        Ok(json)
    }

    /// Fetches attendances
    pub async fn get_attendances(&self) -> Result<serde_json::Value, LibrusError> {
        let resp = self.client.get("https://synergia.librus.pl/gateway/api/2.0/Attendances")
            .header("Accept", "application/json")
            .send()
            .await?;

        let json = resp.json::<serde_json::Value>().await?;
        Ok(json)
    }

    /// Fetches lucky number
    pub async fn get_lucky_number(&self) -> Result<serde_json::Value, LibrusError> {
        let resp = self.client.get("https://synergia.librus.pl/gateway/api/2.0/LuckyNumbers")
            .header("Accept", "application/json")
            .send()
            .await?;

        let json = resp.json::<serde_json::Value>().await?;
        Ok(json)
    }

    /// Fetches school notices / announcements
    pub async fn get_school_notices(&self) -> Result<serde_json::Value, LibrusError> {
        let resp = self.client.get("https://synergia.librus.pl/gateway/api/2.0/SchoolNotices")
            .header("Accept", "application/json")
            .send()
            .await?;

        let json = resp.json::<serde_json::Value>().await?;
        Ok(json)
    }
}

// ---------------------------------------------------------------------------
// JNI INTERFACE FOR ANDROID INTEGRATION
// ---------------------------------------------------------------------------

#[cfg(feature = "jni")]
use jni::JNIEnv;
#[cfg(feature = "jni")]
use jni::objects::{JClass, JString};
#[cfg(feature = "jni")]
use jni::sys::jstring;

static mut GLOBAL_CLIENT: Option<Arc<LibrusClient>> = None;
static mut RUNTIME: Option<Runtime> = None;

fn get_rt() -> &'static Runtime {
    unsafe {
        if RUNTIME.is_none() {
            RUNTIME = Some(Runtime::new().unwrap());
        }
        RUNTIME.as_ref().unwrap()
    }
}

fn get_client() -> &'static Arc<LibrusClient> {
    unsafe {
        if GLOBAL_CLIENT.is_none() {
            GLOBAL_CLIENT = Some(Arc::new(LibrusClient::new()));
        }
        GLOBAL_CLIENT.as_ref().unwrap()
    }
}

#[no_mangle]
pub extern "system" fn Java_com_example_librusek_LibrusBridge_login(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    login: jni::objects::JString,
    pass: jni::objects::JString,
) -> jni::sys::jstring {
    let login_str: String = env.get_string(&login).expect("Couldn't get java string!").into();
    let pass_str: String = env.get_string(&pass).expect("Couldn't get java string!").into();

    let rt = get_rt();
    let client = get_client();

    let result = rt.block_on(async {
        client.login(&login_str, &pass_str).await
    });

    let res_json = match result {
        Ok(_) => serde_json::json!({ "success": true }),
        Err(e) => serde_json::json!({ "success": false, "error": e.to_string() }),
    };

    let output = env.new_string(res_json.to_string()).expect("Couldn't create java string!");
    output.into_raw()
}

#[no_mangle]
pub extern "system" fn Java_com_example_librusek_LibrusBridge_getGrades(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
) -> jni::sys::jstring {
    let rt = get_rt();
    let client = get_client();

    let result = rt.block_on(async {
        client.get_grades().await
    });

    let res_json = match result {
        Ok(v) => serde_json::json!({ "success": true, "data": v }),
        Err(e) => serde_json::json!({ "success": false, "error": e.to_string() }),
    };

    let output = env.new_string(res_json.to_string()).expect("Couldn't create java string!");
    output.into_raw()
}

#[no_mangle]
pub extern "system" fn Java_com_example_librusek_LibrusBridge_getTimetable(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    week_start: jni::objects::JString,
) -> jni::sys::jstring {
    let week_start_str: String = env.get_string(&week_start).expect("Couldn't get java string!").into();
    let rt = get_rt();
    let client = get_client();

    let result = rt.block_on(async {
        client.get_timetable(&week_start_str).await
    });

    let res_json = match result {
        Ok(v) => serde_json::json!({ "success": true, "data": v }),
        Err(e) => serde_json::json!({ "success": false, "error": e.to_string() }),
    };

    let output = env.new_string(res_json.to_string()).expect("Couldn't create java string!");
    output.into_raw()
}

#[no_mangle]
pub extern "system" fn Java_com_example_librusek_LibrusBridge_getAttendances(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
) -> jni::sys::jstring {
    let rt = get_rt();
    let client = get_client();

    let result = rt.block_on(async {
        client.get_attendances().await
    });

    let res_json = match result {
        Ok(v) => serde_json::json!({ "success": true, "data": v }),
        Err(e) => serde_json::json!({ "success": false, "error": e.to_string() }),
    };

    let output = env.new_string(res_json.to_string()).expect("Couldn't create java string!");
    output.into_raw()
}

#[no_mangle]
pub extern "system" fn Java_com_example_librusek_LibrusBridge_getLuckyNumber(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
) -> jni::sys::jstring {
    let rt = get_rt();
    let client = get_client();

    let result = rt.block_on(async {
        client.get_lucky_number().await
    });

    let res_json = match result {
        Ok(v) => serde_json::json!({ "success": true, "data": v }),
        Err(e) => serde_json::json!({ "success": false, "error": e.to_string() }),
    };

    let output = env.new_string(res_json.to_string()).expect("Couldn't create java string!");
    output.into_raw()
}
