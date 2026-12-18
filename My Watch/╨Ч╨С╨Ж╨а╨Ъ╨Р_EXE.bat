@echo off
chcp 65001 >nul
title My Watch - Build
echo Перевіряю Node.js та npm...
node -v
if errorlevel 1 (
 echo Не знайдено Node.js. Встанови LTS з https://nodejs.org/
 pause
 exit /b 1
)
echo Встановлюю залежності...
call npm install
if errorlevel 1 goto error
echo Створюю інсталятор My Watch...
call npm run dist
if errorlevel 1 goto error
echo.
echo Готово! Інсталятор шукай у папці dist.
pause
exit /b 0
:error
echo.
echo Збірка не вдалася. Перевір повідомлення вище.
pause
