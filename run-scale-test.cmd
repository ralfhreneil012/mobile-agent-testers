@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0run-scale-test.ps1" %*
