@echo off
title Switch Codex back to GPT
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0toggle_codex_provider.ps1" -Action gpt
pause
