@echo off
title Enable DeepSeek for Codex
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0toggle_codex_provider.ps1" -Action deepseek
pause
