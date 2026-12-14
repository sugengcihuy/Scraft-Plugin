@echo off
setlocal EnableExtensions EnableDelayedExpansion
title SCRAFT - FigCraft to Roblox Studio Launcher

set "REPO_URL=https://github.com/sugengcihuy/Scraft-Plugin.git"
set "ZIP_URL=https://github.com/sugengcihuy/Scraft-Plugin/archive/refs/heads/main.zip"
set "PLUGINS_DIR=%LOCALAPPDATA%\Roblox\Plugins"

REM Pakai folder ini jika SCRAFT.bat berada di dalam repo, atau %LOCALAPPDATA%\Scraft-Plugin jika dijalankan terpisah
set "SELF_DIR=%~dp0"
if "%SELF_DIR:~-1%"=="\" set "SELF_DIR=%SELF_DIR:~0,-1%"

if exist "%SELF_DIR%\bridge.py" if exist "%SELF_DIR%\ScraftPlugin.rbxmx" (
    set "INSTALL_DIR=%SELF_DIR%"
) else (
    set "INSTALL_DIR=%LOCALAPPDATA%\Scraft-Plugin"
)

:FIND_PYTHON
set "PY_CMD="
where python >nul 2>&1
if not errorlevel 1 (
    python -c "import sys; sys.exit(0 if sys.version_info[0] >= 3 else 1)" >nul 2>&1
    if not errorlevel 1 set "PY_CMD=python"
)
if not defined PY_CMD (
    where py >nul 2>&1
    if not errorlevel 1 (
        py -3 -c "import sys; sys.exit(0)" >nul 2>&1
        if not errorlevel 1 set "PY_CMD=py -3"
    )
)

:MENU
cls
echo ============================================================
echo        SCRAFT - FigCraft to Roblox Studio Launcher
echo ============================================================
echo  Repo      : %REPO_URL%
echo  Install   : %INSTALL_DIR%
echo  Plugins   : %PLUGINS_DIR%
if defined PY_CMD (
    echo  Python    : Ready ^(%PY_CMD%^)
) else (
    echo  Python    : BELUM TERPASANG ^(dibutuhkan untuk bridge.py^)
)
echo ============================================================
echo.
echo   [1] Install / Update dari GitHub ^& Pasang Plugin ke Studio
echo   [2] Jalankan Local Bridge ^(bridge.py - port 8765^)
echo   [0] Keluar
echo.
set "CHOICE="
set /p "CHOICE=Pilih menu (1 / 2 / 0): "
if not defined CHOICE exit /b 0

if "%CHOICE%"=="1" (
    set "RUN_AFTER_INSTALL=0"
    goto DO_INSTALL
)
if "%CHOICE%"=="2" goto DO_BRIDGE
if "%CHOICE%"=="0" exit /b 0
goto MENU

:DO_INSTALL
echo.
echo [1/4] Mengambil versi terbaru dari GitHub...
set "DL_OK=0"

where git >nul 2>&1
if not errorlevel 1 (
    if exist "%INSTALL_DIR%\.git" (
        echo       Menjalankan git pull...
        pushd "%INSTALL_DIR%"
        git pull --ff-only
        if errorlevel 1 (
            echo       Mencoba OpenSSL backend...
            git -c http.sslBackend=openssl pull --ff-only
        )
        if not errorlevel 1 set "DL_OK=1"
        popd
    ) else if not exist "%INSTALL_DIR%\bridge.py" (
        echo       Menjalankan git clone...
        if exist "%INSTALL_DIR%" rmdir /s /q "%INSTALL_DIR%" >nul 2>&1
        git clone "%REPO_URL%" "%INSTALL_DIR%"
        if errorlevel 1 (
            echo       Mencoba OpenSSL backend...
            git -c http.sslBackend=openssl clone "%REPO_URL%" "%INSTALL_DIR%"
        )
        if not errorlevel 1 set "DL_OK=1"
    )
)

if "%DL_OK%"=="0" (
    echo       Mengunduh paket ZIP dari GitHub via PowerShell...
    set "TMP_ZIP=%TEMP%\scraft_plugin_main.zip"
    set "TMP_EXT=%TEMP%\scraft_plugin_extract"
    if exist "!TMP_ZIP!" del /f /q "!TMP_ZIP!"
    if exist "!TMP_EXT!" rmdir /s /q "!TMP_EXT!"
    powershell -NoProfile -ExecutionPolicy Bypass -Command ^
        "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; " ^
        "Invoke-WebRequest -Uri '%ZIP_URL%' -OutFile '!TMP_ZIP!' -UseBasicParsing; " ^
        "Expand-Archive -Path '!TMP_ZIP!' -DestinationPath '!TMP_EXT!' -Force"
    if errorlevel 1 (
        echo [ERROR] Gagal mengunduh dari GitHub. Cek koneksi internet atau pastikan repo sudah public.
        pause
        goto MENU
    )
    if not exist "%INSTALL_DIR%" mkdir "%INSTALL_DIR%"
    for /d %%D in ("!TMP_EXT!\Scraft-Plugin-*") do (
        robocopy "%%D" "%INSTALL_DIR%" /E /XD cache skin_cache .git >nul
    )
    if exist "!TMP_ZIP!" del /f /q "!TMP_ZIP!"
    if exist "!TMP_EXT!" rmdir /s /q "!TMP_EXT!"
    if exist "%INSTALL_DIR%\ScraftPlugin.rbxmx" set "DL_OK=1"
)

if not exist "%INSTALL_DIR%\ScraftPlugin.rbxmx" (
    echo [ERROR] ScraftPlugin.rbxmx tidak ditemukan di %INSTALL_DIR%.
    pause
    goto MENU
)

echo [2/4] Memasang ScraftPlugin.rbxmx ke Roblox Studio Plugins...
if not exist "%PLUGINS_DIR%" mkdir "%PLUGINS_DIR%"
copy /y "%INSTALL_DIR%\ScraftPlugin.rbxmx" "%PLUGINS_DIR%\ScraftPlugin.rbxmx" >nul
if errorlevel 1 (
    echo [ERROR] Gagal menyalin plugin ke %PLUGINS_DIR%.
    pause
    goto MENU
)
echo       Terpasang di: %PLUGINS_DIR%\ScraftPlugin.rbxmx

echo [3/4] Mengecek Python ^& FigCraft CLI...
if not defined PY_CMD (
    echo [PERINGATAN] Python 3 belum terdeteksi!
    echo              Download Python 3 dari https://www.python.org/downloads/
    echo              ^(Centang "Add Python to PATH" saat install^).
) else (
    echo       Python OK: %PY_CMD%
)

set "FC_FOUND=0"
where figcraft-cli >nul 2>&1 && set "FC_FOUND=1"
if exist "C:\Program Files\ArtCraft\FigCraft\figcraft-cli.exe" set "FC_FOUND=1"
if exist "%LOCALAPPDATA%\ArtCraft\FigCraft\figcraft-cli.exe" set "FC_FOUND=1"
if "%FC_FOUND%"=="1" (
    echo       FigCraft CLI terdeteksi.
) else (
    echo [INFO] FigCraft CLI belum ditemukan di path standar.
    echo        Pastikan aplikasi FigCraft terpasang jika ingin pakai fitur Sync FigCraft.
)

echo [4/4] Selesai!
echo.
echo  - Jika Roblox Studio sedang terbuka, klik Plugins ^> Reload Plugins
echo    atau restart Studio agar SCRAFT muncul di toolbar Plugins.
if "%RUN_AFTER_INSTALL%"=="1" (
    set "RUN_AFTER_INSTALL=0"
    goto DO_BRIDGE
)
echo  - Gunakan menu [2] untuk menyalakan bridge sebelum Sync dari FigCraft.
echo.
pause
goto MENU

:DO_BRIDGE
echo.
if not defined PY_CMD (
    echo [ERROR] Python 3 tidak ditemukan di PC ini!
    echo         Silakan install Python 3 lalu jalankan ulang SCRAFT.bat.
    pause
    goto MENU
)

if not exist "%INSTALL_DIR%\bridge.py" (
    echo [INFO] bridge.py belum terpasang di %INSTALL_DIR%.
    set "AUTO_DL=N"
    set /p "AUTO_DL=Download ^& install dari GitHub sekarang? (Y/N): "
    if /i "!AUTO_DL!"=="Y" (
        set "RUN_AFTER_INSTALL=1"
        goto DO_INSTALL
    ) else (
        goto MENU
    )
)

echo ============================================================
echo  Menjalankan SCRAFT Bridge di http://127.0.0.1:8765
echo  Pastikan aplikasi FigCraft juga sudah terbuka ^(port 9123^).
echo  Tekan Ctrl+C untuk berhenti.
echo ============================================================
echo.
%PY_CMD% "%INSTALL_DIR%\bridge.py"
echo.
echo [INFO] Bridge berhenti.
pause
goto MENU
