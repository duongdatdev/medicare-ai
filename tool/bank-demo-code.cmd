@echo off
title Clinic Bank Demo Code
powershell.exe -NoProfile -File "%~dp0deploy-bank-web.ps1" -ShowDemoCode
pause
