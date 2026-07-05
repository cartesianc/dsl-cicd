@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0sdk-lowering.ps1" %*
