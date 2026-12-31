// Device-o-matic — interfejs C rdzenia (RustDesk). Wspólny dla Swift i C#.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// JSON w UTF-8; wskaźnik ważny tylko w trakcie wywołania. Wołane z wątku rdzenia.
typedef void (*dom_zdarzenie)(uint64_t sesja, const char *json);
// Klatka BGRA; bufor ważny tylko w trakcie wywołania.
typedef void (*dom_obraz)(uint64_t sesja, const uint8_t *bajty, size_t szer, size_t wys, size_t krok);

// {"serwer","relay","klucz","socks","socks_login","socks_haslo"} — tylko w pamięci, nic nie trafia na dysk.
bool dom_konfiguruj(const char *json);
// {"id","haslo","relay":true,"schowek":false}. Blokuje do końca sesji: 0 = był obraz, 1 = złe dane, 3 = błąd rdzenia, 4 = bez obrazu.
// Zerwane połączenie wznawia się samo (do 3 minut): zdarzenie {"co":"ponawiam","proba","za_s"}, a po powrocie znowu "gotowe".
int32_t dom_polacz(uint64_t sesja, const char *json, dom_zdarzenie zdarzenie, dom_obraz obraz);
void dom_rozlacz(uint64_t sesja);
bool dom_odswiez(uint64_t sesja);

// maska: rodzaj (0 ruch, 1 wciśnięcie, 2 puszczenie, 3 kółko) | przycisk << 3 (1 lewy, 2 prawy, 4 środkowy).
// modyfikatory: 1 alt, 2 ctrl, 4 shift, 8 command/win.
bool dom_mysz(uint64_t sesja, int32_t maska, int32_t x, int32_t y, uint8_t modyfikatory);
// kod: natywny kod klawisza systemu, na którym działa aplikacja (Mac: keyCode, Windows: scancode z 0xE0xx, Linux: X keycode).
bool dom_klawisz(uint64_t sesja, uint32_t kod, bool wcisniety, bool caps);
// Tekst wprost (polskie znaki niezależnie od układu klawiatury po drugiej stronie).
bool dom_tekst(uint64_t sesja, const char *utf8);
bool dom_ctrl_alt_del(uint64_t sesja);
const char *dom_wersja(void);
