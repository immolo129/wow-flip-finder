@echo off
rem Gold Forge -> website: uploads your Gold Forge data (encrypted) for the My gold page.
rem Double-click after playing (the game saves Gold Forge's data when you log out or /reload).
cd /d "%~dp0"
.venv\Scripts\python -c "import cryptography" 2>nul || .venv\Scripts\python -m pip install -q cryptography
.venv\Scripts\python tools\sync_addon.py
echo.
pause
