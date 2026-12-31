// Łącznik: wbudowany Tailscale (tsnet) dla Device-o-matic. Działa w przestrzeni użytkownika, obok zwykłego Tailscale.
//
// Wejście: jedna linia JSON na stdin; zamknięcie stdin kończy program (łącznik nie przeżyje aplikacji).
// Wyjście: linie JSON na stdout. Hasło SOCKS idzie tylko tym potokiem.
package main

import (
	"bufio"
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net"
	"net/netip"
	"os"
	"slices"
	"time"

	"tailscale.com/client/local"
	"tailscale.com/net/socks5"
	"tailscale.com/tsnet"
)

type konfiguracja struct {
	Katalog  string   `json:"katalog"` // stan węzła (klucze) — katalog danych aplikacji
	Nazwa    string   `json:"nazwa"`
	Klucz    string   `json:"klucz"` // opcjonalny, jednorazowy; bez niego logowanie w przeglądarce
	Tagi     []string `json:"tagi"`  // wymagane: bez znacznika węzeł miałby pełny dostęp konta, które się zalogowało
	Dziennik bool     `json:"dziennik"`
}

func powiedz(v map[string]any) {
	b, _ := json.Marshal(v)
	fmt.Println(string(b))
}

func blad(etap string, err error) {
	powiedz(map[string]any{"co": "blad", "etap": etap, "tekst": err.Error()})
	os.Exit(1)
}

// socks otwiera lokalny SOCKS5 tylko do komputerów widocznych w sieci Tailscale. Gotowy tsnet.Loopback po cichu
// łączy się zwykłą siecią komputera, gdy celu nie widać — ukryłoby to błąd reguł i ominęło tunel.
func socks(s *tsnet.Server, lc *local.Client) (adres, haslo string, err error) {
	los := make([]byte, 16)
	if _, err = rand.Read(los); err != nil {
		return
	}
	haslo = hex.EncodeToString(los)
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return
	}
	srv := &socks5.Server{Username: "tsnet", Password: haslo, Logf: func(string, ...any) {},
		Dialer: func(ctx context.Context, siec, cel string) (net.Conn, error) {
			ap, err := netip.ParseAddrPort(cel)
			if err != nil {
				return nil, fmt.Errorf("dozwolone tylko adresy IP: %w", err)
			}
			st, err := lc.Status(ctx)
			if err != nil {
				return nil, err
			}
			for _, p := range st.Peer {
				if slices.Contains(p.TailscaleIPs, ap.Addr()) {
					return s.Dial(ctx, siec, cel)
				}
			}
			return nil, fmt.Errorf("%s nie jest widoczny w sieci Tailscale", ap.Addr())
		}}
	go func() { blad("socks", srv.Serve(ln)) }()
	return ln.Addr().String(), haslo, nil
}

// maZnaczniki: węzeł ma dokładnie te znaczniki, o które prosił program (nie więcej i nie mniej).
func maZnaczniki(ma, chce []string) bool {
	ma, chce = slices.Clone(ma), slices.Clone(chce)
	slices.Sort(ma)
	slices.Sort(chce)
	return slices.Equal(ma, chce)
}

func main() {
	we := bufio.NewReader(os.Stdin)
	linia, err := we.ReadBytes('\n')
	if err != nil {
		blad("wejscie", err)
	}
	var k konfiguracja
	if err := json.Unmarshal(linia, &k); err != nil {
		blad("wejscie", err)
	}
	if k.Katalog == "" || k.Nazwa == "" {
		blad("wejscie", fmt.Errorf("brak pola katalog albo nazwa"))
	}
	if len(k.Tagi) == 0 {
		blad("wejscie", fmt.Errorf("brak pola tagi"))
	}
	if err := os.MkdirAll(k.Katalog, 0o700); err != nil {
		blad("katalog", err)
	}

	s := &tsnet.Server{Dir: k.Katalog, Hostname: k.Nazwa, AuthKey: k.Klucz, AdvertiseTags: k.Tagi,
		UserLogf: func(string, ...any) {}} // adres logowania zgłaszamy sami, z odczytu stanu
	if k.Dziennik {
		s.Logf = log.Printf
	}
	if err := s.Start(); err != nil {
		blad("start", err)
	}
	go func() { // rodzic zamknął potok
		io.Copy(io.Discard, we)
		s.Close()
		os.Exit(0)
	}()

	lc, err := s.LocalClient()
	if err != nil {
		blad("start", err)
	}
	ctx := context.Background()
	stan, adres, zgloszony := "", "", false
	for {
		st, err := lc.Status(ctx)
		if err == nil {
			if st.BackendState != stan {
				stan = st.BackendState
				powiedz(map[string]any{"co": "stan", "stan": stan})
			}
			if st.AuthURL != "" && st.AuthURL != adres {
				adres = st.AuthURL
				powiedz(map[string]any{"co": "logowanie", "adres": adres})
			}
			if stan == "Running" && !zgloszony {
				if st.Self == nil || st.Self.Tags == nil || !maZnaczniki(st.Self.Tags.AsSlice(), k.Tagi) {
					s.Close()
					blad("znacznik", fmt.Errorf("węzeł nie ma wymaganego znacznika %v", k.Tagi))
				}
				gdzie, haslo, err := socks(s, lc)
				if err != nil {
					blad("socks", err)
				}
				ip4, _ := s.TailscaleIPs()
				powiedz(map[string]any{"co": "gotowy", "socks": gdzie, "login": "tsnet", "haslo": haslo, "ip": ip4.String()})
				zgloszony = true
			}
		}
		time.Sleep(time.Second)
	}
}
