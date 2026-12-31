@echo off
setlocal
pushd "%~dp0"

::
:: invoke-delphici found in: https://github.com/continuous-delphi/delphi-powershell-ci
::
:: VERIFIES ONLY -- this tags nothing and publishes nothing. It runs the same pipeline the
:: release gate runs, so you can answer "would tag-release.ps1 get past its pipeline step?"
:: without going near a tag. The release itself is still tools\tag-release.ps1, which adds
:: the version, CHANGELOG, clean-tree, branch, badge-freshness and archive preconditions
:: around this.
::
:: Slower than delphici-test.bat by design: format is CHECKED rather than rewritten, and the
:: suite is built and run on all four supported Delphi versions on both platforms, plus
:: Release as well as Debug on the installed one. Use delphici-test.bat for the dev loop.
::
pwsh -Command invoke-delphici -ConfigFile delphici-release.json

set "EXITCODE=%ERRORLEVEL%"

:: if errorlevel 1 pause
pause

popd
endlocal & exit /b %EXITCODE%
