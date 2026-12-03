# FSociety PowerHAL SDMMAGPIE

Modul KernelSU/Magisk systemless untuk MIUI 14 Android 12 pada Surya dengan SoC ID 365 (`SDMMAGPIE`). Modul mengganti hanya `/vendor/etc/perf/perfboostsconfig.xml`; partisi vendor asli tidak ditulis.

## Perubahan

Hanya entri `Target="sdmmagpie"` berikut yang dimoderasi:

| Hint | Bawaan | Modul |
|---|---|---|
| Main app launch | 2000 ms; BIG/LITTLE maksimum | 1000 ms; BIG 1324 MHz, LITTLE 1248 MHz |
| Resume | 400 ms; BIG/LITTLE maksimum | 400 ms; BIG 1324 MHz, LITTLE 1248 MHz |
| Animation | 400 ms; BIG 2438 MHz, LITTLE 1804 MHz | 400 ms; BIG 1324 MHz, LITTLE 1248 MHz |
| Rotation latency | 1500 ms; BIG/LITTLE maksimum | 800 ms; BIG 1324 MHz, LITTLE 1248 MHz |

Scroll, camera, sustained game, GPU, thermal, dan target `msmsteppe` tidak diubah.

## Instalasi

1. Impor `FSociety-PowerHAL-SDMMAGPIE-v1.0.zip` dari KernelSU Manager atau Magisk.
2. Reboot.
3. Pastikan modul aktif.
4. Ulangi audit `msm_performance` dan tes CoC dari suhu awal yang sama.

Installer menolak perangkat selain `soc_id=365` dan `machine=SDMMAGPIE`.

## Pemulihan

Nonaktifkan atau hapus modul dari manager, lalu reboot. Karena pemasangan systemless, file vendor asli otomatis digunakan kembali.

## Catatan audit

Log CoC menunjukkan CPU/GPU memang menerima sustained load. Selain itu terdapat beberapa interval ketika `msm_performance` mengunci seluruh CPU ke maksimum, termasuk sekitar detik 225–280. Modul ini membatasi resource launch/transition yang dapat menghasilkan floor maksimum, tetapi tidak memalsukan thermal limits dan tidak membatasi frekuensi maksimum saat beban nyata membutuhkannya.
