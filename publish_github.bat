@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo ImageForge - one-click GitHub publish
echo Requires GitHub CLI (gh) installed and logged in: gh auth login
echo.
where gh >nul 2>&1
if errorlevel 1 (
  echo [ERROR] GitHub CLI not found. Install from https://cli.github.com/
  pause
  exit /b 1
)
git branch -M main
git remote remove origin 2>nul
gh repo create imageforge --public --source=. --remote=origin --push
if errorlevel 1 (
  echo [ERROR] Failed to create/push repository. Check: gh auth status
  pause
  exit /b 1
)
gh release create v1.0.0 dist\final\ImageForge-Portable.exe dist\final\ImageForge-Portable.zip dist\final\ImageForge-Web.zip --title "ImageForge v1.0.0" --notes "Offline image + vector format converter. See README.md."
echo.
echo DONE. Repository: https://github.com/%USERNAME%/imageforge
pause
