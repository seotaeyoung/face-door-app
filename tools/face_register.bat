@echo off
chcp 65001 >nul
title Face register
set /p NAME=Name to register (english, e.g. taeyoung):
if "%NAME%"=="" goto :eof
echo.
echo   1 = standard (new person / add normal photos)
echo   2 = add a situation (glasses, hat, night)
set /p MODE=Choose 1 or 2:

set "FILTER=2>&1 | grep -vE 'Applied providers|find model|set det-size|FutureWarning|tform'"

if "%MODE%"=="2" goto situation

set /p RESET=Start over? Old photos of this person go to a backup folder (y/n):
set R=
if /i "%RESET%"=="y" set R=mkdir -p faces/_backup ^&^& mv faces/%NAME% faces/_backup/%NAME%_$(date +%%Y%%m%%d_%%H%%M%%S) 2^>/dev/null; echo '== old photos moved to faces/_backup';
set "STEPS=%R% echo '== STEP 1/2: stand about 1 m from the camera, look at it, slowly turn your head'; python register.py %NAME% 20 %FILTER%; echo '== STEP 2/2: walk toward the door from 2-4 m away, several times'; python register.py %NAME% 36 far %FILTER%;"
goto run

:situation
set /p NIGHT=Is it night now (camera in black-and-white mode)? (y/n):
set NF=
if /i "%NIGHT%"=="y" set NF=night
echo.
echo   Wear the glasses / hat now, the same way you usually do.
set "STEPS=echo '== STEP 1/2: about 1 m from the camera, look at it, slowly turn your head'; python register.py %NAME% +12 %NF% %FILTER%; echo '== STEP 2/2: walk toward the door from 2-4 m away, several times'; python register.py %NAME% +8 far %NF% %FILTER%;"

:run
rem Open the camera preview about 12 seconds later (after the models load)
start "" /min cmd /c "timeout /t 12 >nul & start http://100.110.2.84:8080"

ssh -t seoyunsoo@100.110.2.84 "cd ~/face_ai && source venv/bin/activate && sudo systemctl stop face-door; %STEPS% python build_db.py %FILTER%; sudo systemctl start face-door; echo '== door system restarted'"

echo.
pause
