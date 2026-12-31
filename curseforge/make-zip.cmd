@echo off
rem Makes the zip for CurseForge. Double-click this file: the zip appears next to it.
rem The zip holds one folder, "Statify", with Statify.toc, the files named in it and the license.
setlocal
set "REPO=%~dp0.."
set "WORK=%TEMP%\statify-zip-%RANDOM%%RANDOM%"
set "FILES=Statify.toc LICENSE.txt"
set "COUNT=0"
set "VERSION="
set "PROBLEM="

for /f "usebackq tokens=1-3 delims=: " %%a in ("%REPO%\Statify.toc") do if "%%a %%b"=="## Version" set "VERSION=%%c"
if not defined VERSION set "PROBLEM=there is no version in Statify.toc"
set "ZIP=Statify-%VERSION%.zip"
del "%~dp0%ZIP%" >nul 2>&1

rem Copy the files into a temporary folder called "Statify"
for /f "usebackq eol=# tokens=1" %%n in ("%REPO%\Statify.toc") do call set "FILES=%%FILES%% %%n"
md "%WORK%\Statify"
for %%f in (%FILES%) do (
	copy /y "%REPO%\%%f" "%WORK%\Statify\" >nul 2>&1
	if not exist "%WORK%\Statify\%%f" set "PROBLEM=%%f could not be copied"
	set /a COUNT+=1
)

rem Pack that folder with the zip tool that comes with Windows
if not defined PROBLEM (
	"%SystemRoot%\System32\tar.exe" -a -c -f "%~dp0%ZIP%" -C "%WORK%" Statify || set "PROBLEM=%ZIP% could not be written"
)
rd /s /q "%WORK%"

echo.
if defined PROBLEM (
	echo No zip was made: %PROBLEM%.
) else (
	echo Done: %ZIP% with %COUNT% files is now next to this script.
)
echo.
pause
if defined PROBLEM exit /b 1
