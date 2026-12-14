@echo off
setlocal EnableExtensions EnableDelayedExpansion
title SCRAFT - FigCraft to Roblox Studio Launcher

set "REPO_URL=https://github.com/sugengcihuy/Scraft-Plugin.git"
set "ZIP_URL=https://github.com/sugengcihuy/Scraft-Plugin/archive/refs/heads/main.zip"
set "CPU_ARCH=%PROCESSOR_ARCHITECTURE%"
if defined PROCESSOR_ARCHITEW6432 set "CPU_ARCH=%PROCESSOR_ARCHITEW6432%"
if /i "%CPU_ARCH%"=="ARM64" (
    set "PY_URL=https://www.python.org/ftp/python/3.12.8/python-3.12.8-arm64.exe"
) else if /i "%CPU_ARCH%"=="x86" (
    set "PY_URL=https://www.python.org/ftp/python/3.12.8/python-3.12.8.exe"
) else (
    set "PY_URL=https://www.python.org/ftp/python/3.12.8/python-3.12.8-amd64.exe"
)
set "PLUGINS_DIR=%LOCALAPPDATA%\Roblox\Plugins"

REM Pakai folder ini jika SCRAFT.bat berada di dalam repo, atau %LOCALAPPDATA%\Scraft-Plugin jika dijalankan terpisah
set "SELF_DIR=%~dp0"
if "%SELF_DIR:~-1%"=="\" set "SELF_DIR=%SELF_DIR:~0,-1%"

if exist "%SELF_DIR%\bridge.py" if exist "%SELF_DIR%\ScraftPlugin.rbxmx" (
    set "INSTALL_DIR=%SELF_DIR%"
) else (
    set "INSTALL_DIR=%LOCALAPPDATA%\Scraft-Plugin"
)

call :DETECT_PYTHON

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
    echo  Python    : Belum terpasang ^(otomatis dipasang saat [1]^)
)
echo ============================================================
echo.
echo   [1] Install Semua ^(Repo + Python + Plugin ke Studio^)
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

:DETECT_PYTHON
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
if not defined PY_CMD (
    for /d %%P in ("%LOCALAPPDATA%\Programs\Python\Python3*") do (
        if exist "%%~fP\python.exe" set "PY_CMD="%%~fP\python.exe""
    )
)
if not defined PY_CMD (
    for /d %%P in ("%ProgramFiles%\Python3*") do (
        if exist "%%~fP\python.exe" set "PY_CMD="%%~fP\python.exe""
    )
)
exit /b 0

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
        echo [ERROR] Gagal mengunduh dari GitHub. Cek koneksi internet atau pastikan repo public.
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

echo [2/4] Memastikan Python 3 terpasang...
call :DETECT_PYTHON
if not defined PY_CMD (
    echo       Python 3 belum ada - menginstall Python 3.12 otomatis...
    set "PY_INST_OK=0"
    where winget >nul 2>&1
    if not errorlevel 1 (
        winget install -e --id Python.Python.3.12 --scope user --silent --accept-package-agreements --accept-source-agreements >nul 2>&1
        if not errorlevel 1 set "PY_INST_OK=1"
    )
    if "!PY_INST_OK!"=="0" (
        echo       Mengunduh installer resmi Python 3.12.8 ^(%CPU_ARCH%^)...
        set "PY_EXE=%TEMP%\python-3.12.8-setup.exe"
        if exist "!PY_EXE!" del /f /q "!PY_EXE!"
        powershell -NoProfile -ExecutionPolicy Bypass -Command ^
            "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; " ^
            "Invoke-WebRequest -Uri '%PY_URL%' -OutFile '!PY_EXE!' -UseBasicParsing"
        if exist "!PY_EXE!" (
            echo       Memasang Python ^(mode senyap per-user, tanpa perlu Admin^)...
            start /wait "" "!PY_EXE!" /quiet InstallAllUsers=0 PrependPath=1 Include_test=0
            del /f /q "!PY_EXE!" >nul 2>&1
        )
    )
    call :DETECT_PYTHON
)
if defined PY_CMD (
    echo       Python OK: %PY_CMD%
) else (
    echo [PERINGATAN] Gagal auto-install Python. Anda masih bisa install manual dari python.org.
)

echo [3/4] Memasang ScraftPlugin.rbxmx ^& mengecek FigCraft / Studio...
if not exist "%PLUGINS_DIR%" mkdir "%PLUGINS_DIR%"
copy /y "%INSTALL_DIR%\ScraftPlugin.rbxmx" "%PLUGINS_DIR%\ScraftPlugin.rbxmx" >nul
if errorlevel 1 (
    echo [ERROR] Gagal menyalin plugin ke %PLUGINS_DIR%.
    pause
    goto MENU
)
echo       Plugin terpasang di: %PLUGINS_DIR%\ScraftPlugin.rbxmx

set "FC_FOUND=0"
where figcraft-cli >nul 2>&1 && set "FC_FOUND=1"
if exist "C:\Program Files\ArtCraft\FigCraft\figcraft-cli.exe" set "FC_FOUND=1"
if exist "%LOCALAPPDATA%\ArtCraft\FigCraft\figcraft-cli.exe" set "FC_FOUND=1"
if "%FC_FOUND%"=="1" (
    echo       FigCraft CLI terdeteksi.
) else (
    echo [INFO] FigCraft belum terdeteksi di path standar.
    echo        Install aplikasi FigCraft jika ingin Sync UI dari FigCraft ke Studio.
)

echo [4/4] Install selesai!
echo.
echo  - Jika Roblox Studio sedang terbuka, klik Plugins ^> Reload Plugins
echo    atau restart Studio agar SCRAFT muncul di toolbar Plugins.
if "%RUN_AFTER_INSTALL%"=="1" (
    set "RUN_AFTER_INSTALL=0"
    goto DO_BRIDGE
)
set "START_NOW=Y"
set /p "START_NOW=Langsung jalankan Local Bridge sekarang? (Y/N) [Y]: "
if /i "%START_NOW%"=="Y" goto DO_BRIDGE
goto MENU

:DO_BRIDGE
echo.
call :DETECT_PYTHON
if not exist "%INSTALL_DIR%\bridge.py" (
    echo [INFO] SCRAFT belum terinstall di PC ini.
    set "AUTO_DL=Y"
    set /p "AUTO_DL=Install semua ^(Repo + Python + Plugin^) otomatis sekarang? (Y/N) [Y]: "
    if /i "!AUTO_DL!"=="Y" (
        set "RUN_AFTER_INSTALL=1"
        goto DO_INSTALL
    ) else (
        goto MENU
    )
)
if not defined PY_CMD (
    echo [INFO] Python 3 belum terpasang.
    set "AUTO_PY=Y"
    set /p "AUTO_PY=Install Python 3 otomatis sekarang lewat menu [1]? (Y/N) [Y]: "
    if /i "!AUTO_PY!"=="Y" (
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
