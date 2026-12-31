# Device-o-matic — aplikacja

Aplikacja do zarządzania komputerami: natywne okna (Mac: Swift, Windows: C# i WinUI 3), wspólny rdzeń i wbudowany Tailscale.
Stan: **próba E0** (samo okno pulpitu).

| Katalog | Zawartość |
|---|---|
| `rdzen/` | most C do niezmienionego RustDeska (`dom.h`), skrypt budowy |
| `lacznik/` | mały program Go z `tsnet`: lokalny SOCKS5 do sieci Tailscale |
| `mac/`, `windows/` | okna |
| `proby/` | próbnik bez okna: mierzy obraz i zapisuje zrzut |
| `silniki.json` | przypięte wersje silników |

Adresy, klucze i hasła nie są częścią repozytorium: aplikacja czyta je z pliku `proba.json` w swoim katalogu danych.

## Licencja
AGPL-3.0 (`LICENSE`). Używa [RustDesk](https://github.com/rustdesk/rustdesk) (AGPL-3.0) i [Tailscale](https://github.com/tailscale/tailscale)
(BSD-3-Clause). Układ mostu wzorowany na [Kagami](https://github.com/akioruri/kagami) (AGPL-3.0). Projekt nie jest powiązany z tymi firmami.
