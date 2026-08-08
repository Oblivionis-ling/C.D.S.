@echo off
title Codex Provider Status
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0toggle_codex_provider.ps1" -Action status
pause
