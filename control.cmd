@echo off
setlocal
set "HASSLE_DRAW_DISTANCE_ROOT=%~dp0"
powershell.exe -NoLogo -NoProfile -Command ^
    "[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false);" ^
    "$directory = Join-Path $env:HASSLE_DRAW_DISTANCE_ROOT 'control';" ^
    "[void][IO.Directory]::CreateDirectory($directory);" ^
    "$encoding = [Text.UTF8Encoding]::new($false);" ^
    "[Console]::WriteLine('Type /fd, /dist, /sky, /colormod or /hudedit here. Press Enter on an empty line to exit.');" ^
    "while ($true) {" ^
    "    [Console]::Write('> ');" ^
    "    $line = [Console]::ReadLine();" ^
    "    if ([string]::IsNullOrWhiteSpace($line)) { break }" ^
    "    if ($encoding.GetByteCount($line) -gt 220) { [Console]::WriteLine('Command is too long.'); continue }" ^
    "    $id = [guid]::NewGuid().ToString('N');" ^
    "    $draft = Join-Path $directory ($id + '.request.tmp');" ^
    "    $request = Join-Path $directory 'request.txt';" ^
    "    $response = Join-Path $directory ($id + '.result');" ^
    "    try {" ^
    "        [IO.File]::WriteAllText($draft, ($id + [char]10 + $line + [char]10), $encoding);" ^
    "        [IO.File]::Move($draft, $request);" ^
    "    } catch {" ^
    "        if ([IO.File]::Exists($request)) { [Console]::WriteLine('A command is pending. Check that the game and mod are running.') }" ^
    "        else { [Console]::WriteLine($_.Exception.Message) }" ^
    "        continue" ^
    "    } finally {" ^
    "        if ([IO.File]::Exists($draft)) { [IO.File]::Delete($draft) }" ^
    "    }" ^
    "    $timer = [Diagnostics.Stopwatch]::StartNew();" ^
    "    while (-not [IO.File]::Exists($response) -and $timer.Elapsed.TotalSeconds -lt 8) { Start-Sleep -Milliseconds 100 }" ^
    "    if ([IO.File]::Exists($response)) {" ^
    "        [Console]::WriteLine([IO.File]::ReadAllText($response, $encoding).TrimEnd());" ^
    "        [IO.File]::Delete($response)" ^
    "    } else { [Console]::WriteLine('Response timed out. Check HassleDrawDistance.log or UE4SS.log.') }" ^
    "}"
