# Changelog — deviceomatic_app

## 0.0.1 — próba E0 (31.12.2026)
- Rdzeń: most C do niezmienionego RustDeska 1.5.5; konfiguracja i hasła tylko w pamięci.
- Łącznik: wbudowany Tailscale (`tsnet` 1.106.8) z lokalnym SOCKS5.
- Surowe okna pulpitu na Maca (Swift, AppKit) i Windows (C#, WinUI 3); próbnik bez okna.
- Mac: pierwsza udana budowa (Apple Silicon). Rdzeń i kodeki działają od macOS 14 (wcześniej wymagały systemu z komputera budującego); budowa przerywa się, gdy plik wymaga nowszego.
- Mac: podpis przed nadaniem nazwy `.app`; menu z ⌘Q i wklejaniem w polach; ponowne „Połącz” po nieudanym starcie łącznika nie przerywa programu.
- Wbudowany Tailscale działa tylko ze znacznikiem `tag:deviceomatic-app`; SOCKS przepuszcza wyłącznie adresy widoczne w Tailscale.
- Mac: po wyjściu z obrazu lub z okna (także ⌘Tab) wszystkie wciśnięte klawisze są puszczane na zdalnym komputerze; stan klawiszy ⌘, ⌥, ⌃, ⇧ czytany z systemu zamiast zgadywany naprzemiennie.
- Mac: próba z prawdziwym komputerem udana (obraz, polskie litery, Enter, Tab, Ctrl+C). Po starcie obrazu opis stanu pokazuje jego rozmiar; róg okna nie ucina już napisu.
- Mac: czas do obrazu w opisie stanu; dziennik próby `proba.log` (komunikaty i liczba klatek na minutę, bez haseł i wpisywanego tekstu).
- Windows: złe hasło kończy próbę połączenia i pokazuje okienko z powodem (wcześniej program czekał bez końca); tak samo, gdy komputer wymaga hasła albo kodu drugiego składnika.
- Zerwane połączenie wznawia się samo (do 3 minut), a nieudany początek ponawia się do trzech razy.
