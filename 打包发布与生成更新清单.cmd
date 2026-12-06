@echo off
chcp 65001 >nul
title Defilade 观战指挥整合包 - 发布打包工具
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0build_release.ps1"
pause
