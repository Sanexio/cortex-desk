//! Update commands outside macOS.
//!
//! The private release channel ships signed and notarized macOS packages only.
//! There is no signed Windows package in that channel yet, so on Windows the
//! three update commands keep their names (the frontend stays unchanged) but
//! report the channel as not set up and refuse checking/installing with a
//! clear message. New Windows versions are installed by running a new
//! installer (see docs/WINDOWS_BUILD.md).

use cortex_app_updates::UpdateStatus;

pub const HINWEIS: &str = "Updates sind unter Windows noch nicht eingerichtet. \
Neue Versionen bitte mit dem neuen Installer einspielen.";

#[tauri::command]
pub fn update_status() -> UpdateStatus {
    UpdateStatus::NichtEingerichtet
}

#[tauri::command]
pub fn update_pruefen() -> Result<UpdateStatus, String> {
    Err(HINWEIS.into())
}

#[tauri::command]
pub fn update_installieren() -> Result<(), String> {
    Err(HINWEIS.into())
}
