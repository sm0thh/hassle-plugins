@echo off
setlocal
for %%I in ("%~dp0..\..\..\..\..\Content\Paks") do set "HASSLE_PAKS=%%~fI"
if not exist "%HASSLE_PAKS%\pakchunk239-Windows_P.pak" (
    echo Open this installer from the installed HassleDrawDistance folder with the HMC pack in Content\Paks.
    pause
    exit /b 1
)
for %%E in (ucas utoc pak) do (
    copy /Y "%~dp0assets\chat\HassleDrawDistanceChat_9_P.%%E" "%HASSLE_PAKS%\HassleDrawDistanceChat_9_P.%%E" >nul
    if errorlevel 1 (
        echo The chat pack could not be copied.
        pause
        exit /b 1
    )
)
echo F6 chat commands will be available after the game restarts.
pause
