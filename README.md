# SCRAFT — FigCraft → Roblox Studio Plugin

Plugin floating `CoreGui` untuk **Roblox Studio** dengan auto-upload gambar paralel ke **Roblox Open Cloud** (**Public Open-Use**), **1:1 Live Preview**, **Smart `BAKE BG`**, kontrol **MOVE UI + FREE Layout**, serta **Animation Studio (4 Menu: `MASUK`, `HOVER`, `IDLE`, `KELUAR` + `Hover SFX` & `Click SFX`)** yang menghasilkan **1 `LocalScript` teroptimasi per `ScreenGui`**.

---

## Cara Pakai Cepat (1 File `SCRAFT.bat`)

Siapa pun cukup download **`SCRAFT.bat`** lalu klik dua kali:

1. **Pilih `[1]` — Install Semua (Repo + Python + Plugin ke Studio)**
   - Mengunduh file terbaru dari repo GitHub ini ke `%LOCALAPPDATA%\Scraft-Plugin` (mendukung `git` maupun unduh ZIP otomatis via PowerShell jika tidak punya Git).
   - Otomatis mengecek dan memasang **Python 3.12** per-user jika PC belum punya Python (tanpa perlu install manual).
   - Otomatis memasang `ScraftPlugin.rbxmx` ke `%LOCALAPPDATA%\Roblox\Plugins\ScraftPlugin.rbxmx`.
   - Menawarkan langsung menyalakan Local Bridge setelah selesai agar tidak perlu 2x kerja.
2. **Pilih `[2]` — Jalankan Local Bridge (`bridge.py`)**
   - Menyalakan server lokal `http://127.0.0.1:8765` untuk menghubungkan FigCraft (`127.0.0.1:9123`) dengan Roblox Studio.
3. **Setup Pertama Kali di Roblox Studio**
   - Restart Studio (atau **Reload Plugins**), lalu klik tombol **SCRAFT** di toolbar **Plugins**.
   - Jika muncul popup izin HTTP ke `127.0.0.1:8765`, pilih **Allow**.
   - Buka drawer **`OPEN CLOUD KEY, GROUP ID & UNIVERSE CONFIG [+]`**, masukkan **Open Cloud Key** (`asset:read`, `asset:write`, `asset-permissions:write`) & **User/Group ID** milik Anda, lalu klik **SAVE CONFIG** *(disimpan lokal di `cache/config.json` komputer Anda masing-masing)*.

---

## Persyaratan di PC Pengguna
- **Roblox Studio**
- Untuk **Sync / Auto-Upload dari FigCraft (`Tab 1`)**:
  - **Python 3** (hanya memakai library standar — tidak perlu `pip install`)
  - Aplikasi **FigCraft** aktif (`figcraft-cli` terpasang)
  - **Roblox Open Cloud API Key** akun Anda sendiri
- Untuk **`MOVE UI` / `FREE Layout` / `Animation Studio (Tab 2)`**: langsung berjalan di dalam Roblox Studio tanpa perlu `bridge.py`.

---

## Fitur Utama
- **Tab 1 — `SYNC & PREVIEW`:**
  - `SYNC` / `FETCH`: Koneksi & 1:1 live preview seleksi FigCraft tanpa langsung membuat instance.
  - `PREVIEW` / `HIDE`: Overlay preview 1:1 di viewport Studio.
  - `BUILD` / `1-IMG`: Membangun UI ke `StarterGui` menggunakan `Scale` responsif + `UIAspectRatioConstraint`, paralel upload gambar ke Roblox dengan **Public Open-Use (`subjectType = "All"`)**, plus cache SHA-256 deduplikasi.
  - `MOVE UI` + **`FREE`**: Menggeser posisi UI per item (`Button`, `Frame`, atau `ScreenGui`), dengan tombol **`FREE`** / auto-unlock `UIListLayout` & `UIGridLayout` (0 px lompatan visual, undoable via `Ctrl+Z`).
- **Tab 2 — `ANIMATION STUDIO`:**
  - **4 Menu Topbar Scrollable (42 Efek):**
    - **`MASUK`:** `_popin`, `_zoomin`, `_slideup`, `_dropin`, `_slideleft`, `_slideright`, `_fadein`, `_cascade`, `_flipin`, `_elasticin`, `_expandx`, `_expandy`.
    - **`HOVER`:** `_3dpress`, `_gleam`, `_lean`, `_tiltleft`, `_jump`, `_wobble`, `_glow`, `_brighten`, `_burst`, `_ripple`, `_shake`, `_smooth`.
    - **`IDLE`:** `_float`, `_breathe`, `_pulse`, `_sway`, `_glowloop`, `_shimmer`, `_spin`, `_bobble`, `_jellyidle`.
    - **`KELUAR`:** `_popout`, `_zoomout`, `_slidedown`, `_slideout`, `_slideoutleft`, `_fadeout`, `_shrink`, `_flipout`, `_close`.
  - **Physics & SFX Tuning:** `Hover Scale`, `Press Scale`, `Duration (sec)`, **`Click SFX ID`**, dan **`Hover SFX ID`** (`AudioPlayer` + `Wire` + `AudioDeviceOutput`).
  - **1 `LocalScript` teroptimasi per `ScreenGui` (`ScraftUIAnimator`)**: Loop `RenderStepped` & `_shimmer` tunggal bersama, skip UI yang tersembunyi (`Visible = false`), weak-key GC table, dan efek `_gleam`/`_ripple` ter-clip di dalam `CanvasGroup`.

---

## Struktur Repo
- `SCRAFT.bat` — Launcher interaktif Windows (`[1]` Install & Pasang Plugin, `[2]` Jalankan Bridge).
- `bridge.py` — Local Bridge Python (universal, port `8765`).
- `ScraftPlugin.rbxmx` — File plugin siap pakai untuk Roblox Studio.
- `ScraftPlugin.plugin.luau` — Source code plugin Studio.
- `ScraftAnimator.luau` — Source runtime `ScraftUIAnimator`.
- `build_rbxmx.py` — Packager `.plugin.luau` → `.rbxmx`.
- `skin_assets.json` — Peta 19 aset skin `rbxassetid://`.
