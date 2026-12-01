@echo off
rem Needs the .NET 10 SDK. Creates out\TerminalWidgetPrototype.exe (runs without an installed .NET).
cd /d "%~dp0"
dotnet publish App\App.csproj -c Release -r win-x64 --self-contained -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:PublishReadyToRun=true -o out
pause
