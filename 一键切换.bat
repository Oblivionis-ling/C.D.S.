@echo off
title Codex Toggle: DeepSeek <-> GPT
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0toggle_codex_provider.ps1" -Action toggle
pause
