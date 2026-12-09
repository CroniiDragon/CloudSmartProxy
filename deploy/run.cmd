@echo off
rem Lansator pentru scripturile deploy\*.sh din PowerShell/CMD. Foloseste Git Bash (NU WSL, care este "bash" implicit in PATH).
rem   .\deploy\run.cmd ec2.sh status     .\deploy\run.cmd ec2.sh start     .\deploy\run.cmd test-cloud.sh
set "GB="
if exist "D:\Apps\Git\bin\bash.exe" set "GB=D:\Apps\Git\bin\bash.exe"
if not defined GB if exist "C:\Program Files\Git\bin\bash.exe" set "GB=C:\Program Files\Git\bin\bash.exe"
if not defined GB (echo Nu gasesc Git Bash. Instaleaza Git for Windows. & exit /b 1)
"%GB%" "%~dp0%~1" %2 %3 %4 %5
exit /b %ERRORLEVEL%
