#!/usr/bin/env python3
"""Próbnik bez okna: łączy się rdzeniem z komputerem, mierzy obraz i zapisuje zrzuty.

Dane w JSON na stdin (nie w argumentach): {"serwer","relay","klucz","id","haslo",
  "lacznik": {"program","katalog","nazwa","klucz"}?, "socks": "host:port"?, "socks_login"?, "socks_haslo"?}
proba.py <biblioteka> --sekundy 30 --zrzut wynik.png [--tekst "zażółć"]
"""
import argparse, ctypes as C, json, struct, subprocess, sys, threading, time, zlib

ap = argparse.ArgumentParser()
ap.add_argument("biblioteka")
ap.add_argument("--sekundy", type=int, default=30)
ap.add_argument("--zrzut", default="")
ap.add_argument("--tekst", default="")
ap.add_argument("--klawisze", default="", help="kody klawiszy; + łączy w skrót: 108+38,65")
ap.add_argument("--klik", default="", help="x,y przed wpisaniem tekstu")
a = ap.parse_args()
d = json.load(sys.stdin)

L = C.CDLL(a.biblioteka)
ZD = C.CFUNCTYPE(None, C.c_uint64, C.c_char_p)
OB = C.CFUNCTYPE(None, C.c_uint64, C.POINTER(C.c_uint8), C.c_size_t, C.c_size_t, C.c_size_t)
L.dom_konfiguruj.argtypes = [C.c_char_p]; L.dom_konfiguruj.restype = C.c_bool
L.dom_polacz.argtypes = [C.c_uint64, C.c_char_p, ZD, OB]; L.dom_polacz.restype = C.c_int32
L.dom_rozlacz.argtypes = [C.c_uint64]
L.dom_mysz.argtypes = [C.c_uint64, C.c_int32, C.c_int32, C.c_int32, C.c_uint8]; L.dom_mysz.restype = C.c_bool
L.dom_tekst.argtypes = [C.c_uint64, C.c_char_p]; L.dom_tekst.restype = C.c_bool
L.dom_klawisz.argtypes = [C.c_uint64, C.c_uint32, C.c_bool, C.c_bool]; L.dom_klawisz.restype = C.c_bool
L.dom_wersja.restype = C.c_char_p
print("rdzeń:", L.dom_wersja().decode(), flush=True)

konf = {k: d[k] for k in ("serwer", "relay", "klucz")}
lacznik = None
if "lacznik" in d:
    w = d["lacznik"]
    lacznik = subprocess.Popen([w.pop("program")], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    lacznik.stdin.write(json.dumps(w) + "\n"); lacznik.stdin.flush()
    for linia in lacznik.stdout:
        z = json.loads(linia)
        print("łącznik:", {k: v for k, v in z.items() if k != "haslo"}, flush=True)
        if z["co"] == "gotowy":
            konf |= {"socks": "socks5://" + z["socks"], "socks_login": z["login"], "socks_haslo": z["haslo"]}
            break
        if z["co"] == "blad":
            sys.exit(2)
elif d.get("socks"):
    konf |= {"socks": "socks5://" + d["socks"], "socks_login": d.get("socks_login", ""), "socks_haslo": d.get("socks_haslo", "")}
assert L.dom_konfiguruj(json.dumps(konf).encode()), "zła konfiguracja"

start = time.time(); klatki = []; ostatnia = {}; opoznienia = []

@ZD
def zdarzenie(_, s):
    z = json.loads(s)
    if z["co"] == "jakosc":
        if z.get("opoznienie_ms") is not None:
            opoznienia.append(int(z["opoznienie_ms"]))
        return
    print(f"{time.time()-start:6.1f}s", z, flush=True)

@OB
def obraz(_, p, w, h, krok):
    klatki.append(time.time())
    if a.zrzut:
        ostatnia.update(b=C.string_at(p, krok * h), w=w, h=h, k=krok)

def png(o):
    w, h, k, b = o["w"], o["h"], o["k"], o["b"]
    wiersze = bytearray()
    for y in range(h):
        r = b[y * k:y * k + w * 4]; rgb = bytearray(w * 3)
        rgb[0::3], rgb[1::3], rgb[2::3] = r[2::4], r[1::4], r[0::4]
        wiersze += b"\0" + rgb
    def kaw(t, x): return struct.pack(">I", len(x)) + t + x + struct.pack(">I", zlib.crc32(t + x))
    return b"\x89PNG\r\n\x1a\n" + kaw(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + kaw(b"IDAT", zlib.compress(bytes(wiersze), 6)) + kaw(b"IEND", b"")

wynik = {}
def lacz():
    wynik["kod"] = L.dom_polacz(1, json.dumps({"id": d["id"], "haslo": d["haslo"], "relay": True}).encode(), zdarzenie, obraz)
t = threading.Thread(target=lacz, daemon=True); t.start()

wpisane = False
while t.is_alive() and time.time() - start < a.sekundy:
    time.sleep(0.5)
    if klatki and not wpisane and time.time() - klatki[0] > 3 and (a.tekst or a.klik or a.klawisze):
        wpisane = True
        if a.klik:
            x, y = map(int, a.klik.split(","))
            for m in (0, 9, 10): L.dom_mysz(1, m, x, y, 0)
            time.sleep(0.5)
        for skrot in filter(None, a.klawisze.split(",")):
            kody = [int(k) for k in skrot.split("+")]
            for k in kody: L.dom_klawisz(1, k, True, False)
            for k in reversed(kody): L.dom_klawisz(1, k, False, False)
            time.sleep(0.05)
        if a.tekst:
            print("tekst wysłany:", L.dom_tekst(1, a.tekst.encode()), flush=True)
sam = not t.is_alive()
L.dom_rozlacz(1); t.join(10)
if lacznik: lacznik.stdin.close()
if a.zrzut and ostatnia:
    open(a.zrzut, "wb").write(png(ostatnia))
przerwy = [b - x for x, b in zip(klatki, klatki[1:])]
print(json.dumps({"kod": wynik.get("kod"), "zerwane_samo": sam, "klatki": len(klatki),
    "pierwsza_s": round(klatki[0] - start, 2) if klatki else None, "najdluzsza_przerwa_s": round(max(przerwy), 2) if przerwy else None,
    "opoznienie_ms_mediana": sorted(opoznienia)[len(opoznienia) // 2] if opoznienia else None,
    "obraz": [ostatnia.get("w"), ostatnia.get("h")] if ostatnia else None}, ensure_ascii=False), flush=True)
sys.exit(0 if klatki else 1)
