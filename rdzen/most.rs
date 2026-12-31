// Device-o-matic: most C do rdzenia RustDeska. Układ sesji wzorowany na Kagami (akioruri/kagami, AGPL-3.0).
use std::{
    collections::HashMap,
    ffi::{c_char, CStr, CString},
    panic::{catch_unwind, AssertUnwindSafe},
    sync::{
        atomic::{AtomicBool, AtomicI32, AtomicU8, Ordering},
        Arc, LazyLock, Mutex, RwLock,
    },
    time::{Duration, Instant},
};

use base::{fs::*, message_proto::*};
use hbb_common::{
    config::{keys, APP_NAME, OVERWRITE_SETTINGS},
    rendezvous_proto::ConnType,
};
use serde_json::{json, Value};

use crate::{
    client::QualityStatus,
    ui_session_interface::{io_loop, InvokeUiSession, Session},
};

type Zdarzenie = extern "C" fn(u64, *const c_char);
type Obraz = extern "C" fn(u64, *const u8, usize, usize, usize);

// Numer rezerwujemy przed startem. Pod tą blokadą nie wołamy ani RustDeska, ani aplikacji.
static SESJE: LazyLock<Mutex<HashMap<u64, Option<Arc<Session<Most>>>>>> = LazyLock::new(Default::default);

#[derive(Clone, Default)]
struct Most {
    sesja: u64,
    zdarzenie: Option<Zdarzenie>,
    obraz: Option<Obraz>,
    gotowe: Arc<AtomicBool>,
    koniec: Arc<AtomicBool>, // użytkownik się rozłączył
    wznow: Arc<AtomicU8>,    // czym skończyła się runda: NIE, JAK_RUSTDESK albo PO_OBRAZIE
    poczatek: Arc<Mutex<(i32, i32)>>,
    ekran: Arc<AtomicI32>,
}

const NIE: u8 = 0;
const JAK_RUSTDESK: u8 = 1; // RustDesk sam uznaje ten błąd za chwilowy
const PO_OBRAZIE: u8 = 2; // np. „serwer nie odpowiada”: chwilowe tylko wtedy, gdy przed chwilą działało

fn czy_wznowic(rodzaj: &str, tytul: &str, tekst: &str, rustdesk: bool) -> u8 {
    if rustdesk {
        return JAK_RUSTDESK;
    }
    let t = tekst.to_lowercase();
    let ostateczne = ["manually", "not allowed", "restricted", "mismatch", "incoming only", "not exist"];
    if rodzaj == "error" && tytul == "Connection Error" && !ostateczne.iter().any(|x| t.contains(x)) {
        PO_OBRAZIE
    } else {
        NIE
    }
}

/// Za ile sekund ponowić; None = poddajemy się. Bez obrazu trzy próby, po zerwaniu do trzech minut.
fn za_ile(powod: u8, byl_obraz: bool, proba: u32, od_zerwania: Duration) -> Option<u64> {
    let wolno = match powod {
        NIE => false,
        PO_OBRAZIE if !byl_obraz => false,
        _ if byl_obraz => od_zerwania < Duration::from_secs(180),
        _ => proba <= 3,
    };
    wolno.then(|| [1, 2, 4, 8].get(proba as usize - 1).copied().unwrap_or(10))
}

impl Most {
    fn zglos(&self, v: Value) {
        if let (Some(f), Ok(s)) = (self.zdarzenie, CString::new(v.to_string())) {
            f(self.sesja, s.as_ptr());
        }
    }
}

impl InvokeUiSession for Most {
    fn set_connection_type(&self, secured: bool, direct: bool, stream: &str) {
        self.zglos(json!({"co": "polaczenie", "szyfrowane": secured, "bezposrednie": direct, "droga": stream}));
    }
    fn msgbox(&self, kind: &str, title: &str, text: &str, _: &str, retry: bool) {
        if kind == "error" {
            self.wznow.store(czy_wznowic(kind, title, text, retry), Ordering::Release);
        }
        self.zglos(json!({"co": "komunikat", "rodzaj": kind, "tytul": title, "tekst": text, "ponowi": retry}));
    }
    fn on_rgba(&self, ekran: usize, image: &mut scrap::ImageRgb) {
        let Some(f) = self.obraz else { return };
        // Przy kilku ekranach pokazujemy tylko wybrany.
        let wybrany = self.ekran.load(Ordering::Acquire);
        if wybrany >= 0 && ekran != wybrany as usize {
            return;
        }
        let Some(krok) = image.raw.len().checked_div(image.h) else { return };
        if image.w == 0 || krok < image.w.saturating_mul(4) {
            return;
        }
        if !self.gotowe.swap(true, Ordering::AcqRel) {
            self.zglos(json!({"co": "gotowe", "szer": image.w, "wys": image.h}));
        }
        f(self.sesja, image.raw.as_ptr(), image.w, image.h, krok);
    }
    fn set_display(&self, x: i32, y: i32, _: i32, _: i32, _: bool, _: f64) {
        *self.poczatek.lock().unwrap() = (x, y);
    }
    fn switch_display(&self, d: &SwitchDisplay) {
        self.ekran.store(d.display, Ordering::Release);
    }
    fn set_peer_info(&self, p: &PeerInfo) {
        self.ekran.store(p.current_display, Ordering::Release);
        self.zglos(json!({"co": "komputer", "system": p.platform, "nazwa": p.hostname, "wersja": p.version,
            "ekrany": p.displays.len(), "ekran": p.current_display}));
    }
    fn set_permission(&self, name: &str, enabled: bool) {
        self.zglos(json!({"co": "uprawnienie", "nazwa": name, "jest": enabled}));
    }
    fn update_quality_status(&self, s: QualityStatus) {
        self.zglos(json!({"co": "jakosc", "fps": s.fps.values().max(), "opoznienie_ms": s.delay,
            "kbps": s.target_bitrate, "predkosc": s.speed}));
    }
    fn on_connected(&self, _: ConnType) {
        self.zglos(json!({"co": "zalogowane"}));
    }
    fn set_cursor_data(&self, _: CursorData) {}
    fn set_cursor_id(&self, _: String) {}
    fn set_cursor_position(&self, _: CursorPosition) {}
    fn set_displays(&self, _: &Vec<DisplayInfo>) {}
    fn set_platform_additions(&self, _: &str) {}
    fn update_privacy_mode(&self) {}
    fn close_success(&self) {}
    fn set_fingerprint(&self, _: String) {}
    fn job_error(&self, _: i32, _: String, _: i32) {}
    fn job_done(&self, _: i32, _: i32) {}
    fn clear_all_jobs(&self) {}
    fn new_message(&self, _: String) {}
    fn update_transfer_list(&self) {}
    fn load_last_job(&self, _: i32, _: &str, _: bool) {}
    fn update_folder_files(&self, _: i32, _: &Vec<FileEntry>, _: String, _: bool, _: bool) {}
    fn confirm_delete_files(&self, _: i32, _: i32, _: String) {}
    fn override_file_confirm(&self, _: i32, _: i32, _: String, _: bool, _: bool) {}
    fn update_block_input_state(&self, _: bool) {}
    fn job_progress(&self, _: i32, _: i32, _: f64, _: f64) {}
    fn adapt_size(&self) {}
    fn cancel_msgbox(&self, _: &str) {}
    fn switch_back(&self, _: &str) {}
    fn portable_service_running(&self, _: bool) {}
    fn on_voice_call_started(&self) {}
    fn on_voice_call_closed(&self, _: &str) {}
    fn on_voice_call_waiting(&self) {}
    fn on_voice_call_incoming(&self) {}
    fn get_rgba(&self, _: usize) -> *const u8 {
        std::ptr::null()
    }
    fn next_rgba(&self, _: usize) {}
    fn set_multiple_windows_session(&self, _: Vec<WindowsSession>) {}
    fn set_current_display(&self, _: i32) {}
    fn update_record_status(&self, _: bool) {}
    fn printer_request(&self, _: i32, _: String) {}
    fn handle_screenshot_resp(&self, _: String, _: String) {}
    fn handle_terminal_response(&self, _: TerminalResponse) {}
}

unsafe fn tekst(p: *const c_char) -> Option<String> {
    if p.is_null() {
        return None;
    }
    CStr::from_ptr(p).to_str().ok().map(str::to_owned)
}

unsafe fn dane(p: *const c_char) -> Option<Value> {
    serde_json::from_str(&tekst(p)?).ok()
}

fn pole(v: &Value, k: &str) -> String {
    v[k].as_str().unwrap_or_default().to_owned()
}

#[no_mangle]
pub unsafe extern "C" fn dom_konfiguruj(p: *const c_char) -> bool {
    let Some(v) = dane(p) else { return false };
    let (serwer, klucz) = (pole(&v, "serwer"), pole(&v, "klucz"));
    if serwer.is_empty() || klucz.is_empty() {
        return false;
    }
    *APP_NAME.write().unwrap() = "Deviceomatic".into();
    let mut u = OVERWRITE_SETTINGS.write().unwrap();
    u.insert("custom-rendezvous-server".into(), serwer);
    u.insert("relay-server".into(), pole(&v, "relay"));
    u.insert("key".into(), klucz);
    for (nasz, ich) in [
        ("socks", keys::OPTION_PROXY_URL),
        ("socks_login", keys::OPTION_PROXY_USERNAME),
        ("socks_haslo", keys::OPTION_PROXY_PASSWORD),
    ] {
        if pole(&v, "socks").is_empty() {
            u.remove(ich);
        } else {
            u.insert(ich.into(), pole(&v, nasz));
        }
    }
    true
}

#[no_mangle]
pub unsafe extern "C" fn dom_polacz(
    sesja: u64,
    p: *const c_char,
    zdarzenie: Option<Zdarzenie>,
    obraz: Option<Obraz>,
) -> i32 {
    let Some(v) = dane(p) else { return 1 };
    let (id, haslo) = (pole(&v, "id"), pole(&v, "haslo"));
    // Bez serwera w konfiguracji RustDesk poszedłby na swoje publiczne serwery.
    let skonfigurowany = OVERWRITE_SETTINGS.read().unwrap().contains_key("custom-rendezvous-server");
    if id.is_empty() || haslo.is_empty() || !skonfigurowany || hbb_common::sodiumoxide::init().is_err() {
        return 1;
    }
    {
        let mut s = SESJE.lock().unwrap();
        if s.contains_key(&sesja) {
            return 1;
        }
        s.insert(sesja, None);
    }
    let relay = v["relay"].as_bool().unwrap_or(true);
    let schowek = v["schowek"].as_bool().unwrap_or(false);
    let wynik = catch_unwind(AssertUnwindSafe(|| {
        let session = Session {
            password: haslo,
            ui_handler: Most {
                sesja,
                zdarzenie,
                obraz,
                ..Default::default()
            },
            server_keyboard_enabled: Arc::new(RwLock::new(true)),
            server_clipboard_enabled: Arc::new(RwLock::new(schowek)),
            server_file_transfer_enabled: Arc::new(RwLock::new(false)),
            ..Default::default()
        };
        {
            let mut lc = session.lc.write().unwrap();
            lc.initialize(id, ConnType::DEFAULT_CONN, None, relay, None, None, None, "");
            if lc.get_toggle_option("disable-clipboard") == schowek {
                let _ = lc.toggle_option("disable-clipboard".into());
            }
            if !lc.get_toggle_option("disable-audio") {
                let _ = lc.toggle_option("disable-audio".into());
            }
            lc.get_config().enable_file_copy_paste.v = false;
        }
        SESJE.lock().unwrap().insert(sesja, Some(Arc::new(session.clone())));
        let most = session.ui_handler.clone();
        let (mut byl_obraz, mut proba, mut zerwanie) = (false, 0, Instant::now());
        loop {
            most.wznow.store(NIE, Ordering::Release);
            session.lc.write().unwrap().peer_info = None;
            let runda = session.connection_round_state.lock().unwrap().new_round();
            io_loop(session.clone(), runda);
            // Od tej chwili klawisze i mysz są wstrzymane aż do nowego obrazu.
            if most.gotowe.swap(false, Ordering::AcqRel) {
                (byl_obraz, proba, zerwanie) = (true, 0, Instant::now());
            }
            proba += 1;
            let powod = most.wznow.load(Ordering::Acquire);
            let Some(za) = za_ile(powod, byl_obraz, proba, zerwanie.elapsed()) else { break };
            if most.koniec.load(Ordering::Acquire) {
                break;
            }
            most.zglos(json!({"co": "ponawiam", "proba": proba, "za_s": za}));
            let do_kiedy = Instant::now() + Duration::from_secs(za);
            while Instant::now() < do_kiedy && !most.koniec.load(Ordering::Acquire) {
                std::thread::sleep(Duration::from_millis(100));
            }
            if most.koniec.load(Ordering::Acquire) {
                break;
            }
        }
        if byl_obraz {
            0
        } else {
            4
        }
    }));
    SESJE.lock().unwrap_or_else(|e| e.into_inner()).remove(&sesja);
    wynik.unwrap_or(3)
}

fn z_sesja(id: u64, wymagaj_obrazu: bool, f: impl FnOnce(&Session<Most>) -> bool) -> bool {
    catch_unwind(AssertUnwindSafe(|| {
        let s = SESJE.lock().unwrap().get(&id).cloned().flatten();
        s.is_some_and(|s| {
            if wymagaj_obrazu
                && (!s.gotowe.load(Ordering::Acquire) || !*s.server_keyboard_enabled.read().unwrap())
            {
                return false;
            }
            f(&s)
        })
    }))
    .unwrap_or(false)
}

#[no_mangle]
pub extern "C" fn dom_rozlacz(id: u64) {
    let Some(s) = SESJE.lock().unwrap_or_else(|e| e.into_inner()).get(&id).cloned().flatten() else { return };
    s.koniec.store(true, Ordering::Release);
    s.close();
    // Zamknięcie wysłane dokładnie na początku ponownej próby trafiłoby w próżnię — powtarzamy aż do końca sesji.
    std::thread::spawn(move || {
        for _ in 0..120 {
            std::thread::sleep(Duration::from_millis(250));
            match SESJE.lock().unwrap_or_else(|e| e.into_inner()).get(&id) {
                Some(Some(t)) if Arc::ptr_eq(t, &s) => {}
                _ => return,
            }
            s.close();
        }
    });
}

#[no_mangle]
pub extern "C" fn dom_odswiez(id: u64) -> bool {
    z_sesja(id, false, |s| {
        s.refresh_video(s.ekran.load(Ordering::Acquire));
        true
    })
}

#[no_mangle]
pub extern "C" fn dom_mysz(id: u64, maska: i32, x: i32, y: i32, m: u8) -> bool {
    use crate::common::input::{MOUSE_TYPE_MASK, MOUSE_TYPE_WHEEL};
    z_sesja(id, true, |s| {
        let (px, py) = *s.poczatek.lock().unwrap();
        let (x, y) = if maska & MOUSE_TYPE_MASK == MOUSE_TYPE_WHEEL {
            (x, y)
        } else {
            (x.saturating_add(px), y.saturating_add(py))
        };
        s.send_mouse(maska, x, y, m & 1 != 0, m & 2 != 0, m & 4 != 0, m & 8 != 0);
        true
    })
}

// Tłumaczenie kodu klawisza: system aplikacji → system sterowanego komputera (jak keyboard.rs, tryb „map”).
#[cfg(target_os = "macos")]
fn przetlumacz(cel: &str, kod: u32) -> Option<u32> {
    Some(match cel {
        "windows" => rdev::macos_code_to_win_scancode(kod as _)? as u32,
        "mac os" => kod,
        _ => rdev::macos_code_to_linux_code(kod as _)? as u32,
    })
}
#[cfg(target_os = "windows")]
fn przetlumacz(cel: &str, kod: u32) -> Option<u32> {
    if kod > 255 && (kod >> 8) != 0xE0 {
        return None;
    }
    Some(match cel {
        "windows" => kod,
        "mac os" => rdev::win_scancode_to_macos_code(kod as _)? as u32,
        _ => rdev::win_scancode_to_linux_code(kod as _)? as u32,
    })
}
#[cfg(target_os = "linux")]
fn przetlumacz(cel: &str, kod: u32) -> Option<u32> {
    Some(match cel {
        "windows" => rdev::linux_code_to_win_scancode(kod as _)? as u32,
        "mac os" => rdev::linux_code_to_macos_code(kod as _)? as u32,
        _ => kod,
    })
}

#[no_mangle]
pub extern "C" fn dom_klawisz(id: u64, kod: u32, wcisniety: bool, caps: bool) -> bool {
    z_sesja(id, true, |s| {
        let Some(k) = przetlumacz(&s.peer_platform().to_lowercase(), kod) else {
            return false;
        };
        let mut e = KeyEvent::new();
        e.mode = KeyboardMode::Map.into();
        e.set_chr(k);
        e.down = wcisniety;
        e.modifiers.push(ControlKey::NumLock.into());
        if caps {
            e.modifiers.push(ControlKey::CapsLock.into());
        }
        s.send_key_event(&e);
        true
    })
}

#[no_mangle]
pub unsafe extern "C" fn dom_tekst(id: u64, p: *const c_char) -> bool {
    let Some(t) = tekst(p).filter(|t| !t.is_empty()) else { return false };
    z_sesja(id, true, |s| {
        s.input_string(&t);
        true
    })
}

#[no_mangle]
pub extern "C" fn dom_ctrl_alt_del(id: u64) -> bool {
    z_sesja(id, true, |s| {
        s.ctrl_alt_del();
        true
    })
}

#[no_mangle]
pub extern "C" fn dom_wersja() -> *const c_char {
    concat!("0.0.1 (RustDesk ", env!("CARGO_PKG_VERSION"), ")\0").as_ptr() as _
}

#[cfg(test)]
mod testy {
    use super::*;

    #[test]
    fn wznawianie() {
        let (blad, tytul, chwila) = ("error", "Connection Error", Duration::from_secs(5));
        assert_eq!(czy_wznowic(blad, tytul, "Timeout", true), JAK_RUSTDESK);
        assert_eq!(czy_wznowic(blad, tytul, "Failed to connect to rendezvous server", false), PO_OBRAZIE);
        assert_eq!(czy_wznowic(blad, tytul, "Closed manually by the peer", false), NIE);
        assert_eq!(czy_wznowic("re-input-password", "Wrong Password", "", false), NIE);
        assert_eq!(za_ile(PO_OBRAZIE, false, 1, chwila), None);
        assert_eq!(za_ile(JAK_RUSTDESK, false, 3, chwila), Some(4));
        assert_eq!(za_ile(JAK_RUSTDESK, false, 4, chwila), None);
        assert_eq!(za_ile(PO_OBRAZIE, true, 9, chwila), Some(10));
        assert_eq!(za_ile(PO_OBRAZIE, true, 9, Duration::from_secs(200)), None);
        assert_eq!(za_ile(NIE, true, 1, chwila), None);
    }
}
