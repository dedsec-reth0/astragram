#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod account;
mod app;
mod errors;
mod phone;
mod release;
mod renew;
mod secrets;
mod settings;
mod words;

fn main() {
    app::run();
}
