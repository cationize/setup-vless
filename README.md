# setup-vless

Skrip untuk memasang proxy VLESS (WebSocket + TLS) di VPS Ubuntu/Debian. Xray
jalan di belakang nginx, sertifikat dari Let's Encrypt, firewall pakai ufw dan
fail2ban. Dibuat supaya kalau pindah VPS tinggal clone lalu jalankan.

## Pakai

Arahkan A record domain ke IP server dulu (kalau di Cloudflare, biarkan awan
abu-abu sampai sertifikat terbit), pastikan port 80 dan 443 terbuka di firewall
penyedia VPS, lalu:

```
git clone https://github.com/cationize/setup-vless.git
cd setup-vless
sudo ./setup.sh -d domain.kamu -e email@kamu
```

Kalau `-d` atau `-e` tidak diisi, skrip akan menanyakannya.

UUID dan path WebSocket dibuat acak. Di akhir skrip mencetak link `vless://`
untuk diimpor ke client, dan menyimpannya di `/root/.vless-info` (hanya bisa
dibaca root).

## Pindah VPS

Supaya client tidak perlu diubah, pakai UUID dan path yang lama:

```
sudo ./setup.sh -d domain.kamu -e email@kamu -u UUID-LAMA -p /path-lama
```

Nilainya ada di `/root/.vless-info` atau `/usr/local/etc/xray/config.json` di
server lama. Simpan di password manager, bukan di repo ini. Kalau skrip dijalankan
ulang di server yang Xray-nya sudah terpasang, UUID dan path yang ada dipakai lagi.

## Yang dikerjakan skrip

- pasang nginx, certbot, ufw, fail2ban
- buka port ssh (dideteksi dari sshd), 80, dan 443
- pasang Xray lewat installer resmi XTLS dan tulis config dari `templates/`
- pasang nginx dua tahap: HTTP dulu untuk validasi certbot, lalu HTTPS dengan
  proxy WebSocket ke Xray di 127.0.0.1:10000
- pasang hook supaya nginx reload setelah sertifikat diperpanjang

## Halaman depan

`site/index.html` disalin ke `/var/www/DOMAIN`. Ganti dengan halaman sendiri. Kalau
semua orang memakai halaman bawaan yang sama, servernya gampang dikenali.

## Catatan

- Login SSH dengan password tidak dimatikan otomatis. Lakukan manual setelah
  memastikan login pakai key berhasil.
- File config Xray dibuat `chmod 644`, jadi pakai server ini khusus untuk satu
  keperluan.
- Xray menandai transport WebSocket sebagai deprecated. Masih jalan sekarang.
- Jangan commit UUID, path, domain, atau link `vless://` ke repo. Skrip ini
  memang dibuat supaya tidak ada yang perlu disimpan di sini.
