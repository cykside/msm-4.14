# FSociety UCLAMP profiles for FK Kernel Manager

Profil ini ditujukan untuk **FK Kernel Manager → Scripts Manager**, bukan menu
Governor profiles. Governor profiles FKM hanya menyimpan parameter governor,
sedangkan UCLAMP Assist menggunakan berkas cpu-cgroup.

## Instalasi

1. Salin skrip yang diinginkan ke perangkat, atau langsung pilih **Import script**
   di FKM.
2. FKM menyimpan skrip impor di:
   `/sdcard/franco.kernel_updater/scripts/`
3. Jalankan skrip sebagai root melalui Scripts Manager.
4. Untuk aplikasi tertentu, hubungkan skrip ke profil/per-app action FKM jika
   versi FKM yang digunakan menyediakan pilihan script.

## Profil

- `FSociety-Uclamp-Balanced.sh` — profil yang direkomendasikan dan sama dengan
  default UCLAMP Assist kernel. `top-app` tidak dipaksa boosted/prefer-idle;
  scheduler tetap dapat memakai core cepat berdasarkan beban nyata.
- `FSociety-Uclamp-Performance.sh` — menaikkan minimum foreground/top-app dan
  melonggarkan batas background; konsumsi daya dan suhu dapat meningkat.
- `FSociety-Uclamp-Battery.sh` — membatasi maksimum foreground/background;
  dapat mengurangi performa game atau workload berat.

Skrip mendeteksi mount CPU cgroup, mendukung nama berkas `uclamp.*` maupun
`cpu.uclamp.*`, melewati grup yang tidak tersedia, dan tidak mengubah governor,
frekuensi CPU/GPU, thermal, cpuset, atau SchedTune.

## Nilai profil

Nilai `min` dan `max` adalah persentase kapasitas CPU. Kolom `latency` dan
`boosted` menggunakan nilai boolean 0/1.

| Group | Balanced min/max | Performance min/max | Battery min/max |
|---|---:|---:|---:|
| top-app | 0/100 | 20/100 | 0/85 |
| foreground | 0/100 | 10/100 | 0/80 |
| foreground_window | 0/100 | 10/100 | 0/80 |
| camera-daemon | 10/100 | 20/100 | 0/85 |
| audio-app | 0/100 | 10/100 | 0/80 |
| nnapi-hal | 0/100 | 10/100 | 0/80 |
| rt | 0/100 | 10/100 | 0/100 |
| background | 0/50 | 0/70 | 0/35 |
| system-background | 0/50 | 0/70 | 0/35 |
| restricted | 0/50 | 0/70 | 0/35 |
| dex2oat | 0/60 | 0/80 | 0/40 |
