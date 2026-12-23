@echo off
rem Builds the client and its tests and runs the tests.
rem   build.cmd            release build
rem   build.cmd Debug      debug build
setlocal
set CONFIG=%1
if "%CONFIG%"=="" set CONFIG=Release
call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat"
cd /d "%~dp0"
rem The IDE sets this one itself; it is where common_delphi_units lives.
if not defined BDSPROJECTSDIR for %%d in ("%~dp0..\..\..") do set BDSPROJECTSDIR=%%~fd
msbuild tests\attests.dproj /t:Build /p:Config=%CONFIG% /p:Platform=Win64 /v:minimal /nologo || exit /b 1
tests\Win64\%CONFIG%\bin\attests.exe || exit /b 1
msbuild atclient.dproj /t:Build /p:Config=%CONFIG% /p:Platform=Win64 /v:minimal /nologo || exit /b 1
echo Built %~dp0Win64\%CONFIG%\bin\atclient.exe
