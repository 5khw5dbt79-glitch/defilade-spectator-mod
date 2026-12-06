@echo off
chcp 65001 >nul
title Defilade Spectator ModPack - Build Release
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0build_release.ps1"
pause
