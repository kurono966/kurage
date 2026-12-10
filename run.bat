@echo off
chcp 65001 >nul
setlocal
rem Butsuri をゲームとして起動する
rem Godot の場所が変わったら下の GODOT_EXE を書き換えるか、環境変数 GODOT_EXE を設定してください

if not defined GODOT_EXE set "GODOT_EXE=D:\ダウンロード\Godot_v4.6.3-stable_win64.exe\Godot_v4.6.3-stable_win64.exe"

if not exist "%GODOT_EXE%" (
    echo Godot が見つかりません: %GODOT_EXE%
    echo run.bat の GODOT_EXE を正しいパスに書き換えてください。
    pause
    exit /b 1
)

start "" "%GODOT_EXE%" --path "%~dp0."
