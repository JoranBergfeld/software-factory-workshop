# Runs a bash stand-in from PowerShell. A test copies this file to <stand-in>.ps1 beside an
# extensionless bash stand-in, which pwsh on Windows does not run, and pwsh then finds this one.
# The arguments travel in a file: Git Bash on Windows rewrites quotes, \ and * on its command line.
$file = (New-TemporaryFile).FullName
[IO.File]::WriteAllText($file, -join ($args | ForEach-Object { "$_`0" }))
& bash -c 'mapfile -d "" -t argv < "$1"; rm -f "$1"; exec bash "$2" "${argv[@]}"' stand-in ($file -replace '\\', '/') ($PSCommandPath -replace '\.ps1$' -replace '\\', '/')
exit $LASTEXITCODE
