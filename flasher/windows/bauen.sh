#!/bin/zsh
# Baut NanoVNA-Flasher.exe nach $1, braucht das .NET SDK ab Version 8 (dotnet). Geht auch auf dem Mac.
set -e
Z=$(mktemp -d); cp "${0:A:h}"/{Kern.cs,Fenster.cs,Flasher.csproj,app.manifest,symbol.ico} $Z; cd $Z; ${DOTNET:-dotnet} build Flasher.csproj -c Release -o "$1"
