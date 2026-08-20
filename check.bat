@echo off
setlocal EnableDelayedExpansion
title Gawain - Environment Health Check

echo ================================================================
echo    Gawain - Environment Health Check
echo ================================================================
echo.

REM ---- 1. Backend --------------------------------------------------------------
echo [1/5] Backend  ^(http://localhost:8000^)
curl -sf http://localhost:8000/api/health > "%TEMP%\gawain_health.json" 2>NUL
if errorlevel 1 (
    echo    STATUS : NOT RUNNING  ^(start with: python -m uvicorn main:app --port 8000^)
) else (
    echo    STATUS : OK
    echo    HEALTH :
    type "%TEMP%\gawain_health.json"
)
echo.

REM ---- 2. Frontend ------------------------------------------------------------
echo [2/5] Frontend  ^(http://localhost:5173^)
curl -sf http://localhost:5173 >NUL 2>NUL
if errorlevel 1 (
    echo    STATUS : NOT RUNNING  ^(start with: npm run dev  in .\frontend^)
) else (
    echo    STATUS : OK
)
echo.

REM ---- 3. Ollama --------------------------------------------------------------
echo [3/5] Ollama  ^(http://localhost:11434^)
curl -sf http://localhost:11434/api/tags > "%TEMP%\gawain_ollama.json" 2>NUL
if errorlevel 1 (
    echo    STATUS : NOT RUNNING  ^(start with: ollama serve  or docker compose up ollama^)
) else (
    echo    STATUS : OK
    echo    MODELS :
    findstr /i "name" "%TEMP%\gawain_ollama.json" 2>NUL
)
echo.

REM ---- 4. SQL Server ----------------------------------------------------------
echo [4/5] SQL Server  ^(port 1433^)
netstat -ano | findstr ":1433" >NUL 2>&1
if errorlevel 1 (
    echo    STATUS : NOT LISTENING on 1433  ^(instance may be stopped or on a dynamic port^)
) else (
    echo    STATUS : LISTENING on 1433
)
echo.

REM ---- 5. Docker containers ---------------------------------------------------
echo [5/5] Docker containers
where docker >NUL 2>&1
if errorlevel 1 (
    echo    Docker not found on PATH - skipping container checks.
) else (
    docker compose ps
    echo.
    echo    ---- App log tail (last 15 lines) ----
    docker compose logs --tail=15 app 2>NUL
)
echo.

echo ================================================================
echo    Done.
echo ================================================================

REM ---- Cleanup temp files -----------------------------------------------------
del /q "%TEMP%\gawain_health.json" 2>NUL
del /q "%TEMP%\gawain_ollama.json" 2>NUL

endlocal
