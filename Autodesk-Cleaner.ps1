#Requires -Version 5.1
<#
.SYNOPSIS
    TUI interactiva para desinstalar y limpiar residuos de Autodesk con respaldo .reg, log y discriminacion FLEXnet.
.VERSION
    1.1.0
.NOTES
    Ejecutar en PowerShell elevado (Windows PowerShell 5.1 o PowerShell 7+).
    Compatible con ejecucion local; para irm | iex requiere consola interactiva y elevacion previa.
#>

$script:ToolVersion = '1.1.0'

# Validacion de privilegios de Administrador
$script:IsAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $script:IsAdmin) {
    Write-Host "`n[ERROR] Ejecuta PowerShell como Administrador para usar esta herramienta." -ForegroundColor Red
    Write-Host "Sugerencia: clic derecho en Inicio -> Terminal (Administrador), luego ejecuta el script." -ForegroundColor Gray
    Write-Host "Nota: para irm | iex no se realiza auto-elevacion; abre primero una consola elevada." -ForegroundColor DarkGray
    return
}

# Estado global de configuracion de la TUI
$script:Config = [ordered]@{
    DryRun         = $true
    BackupUserData = $true
    KeepUserData   = $false
    BackupPath     = "$env:USERPROFILE\Desktop\Autodesk_Backup_$(Get-Date -Format 'yyyyMMdd_HHmmss')"
}

$script:UninstallPaths = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
)

function Get-AutodeskAudit {
    $apps = Get-ChildItem -Path $script:UninstallPaths -ErrorAction SilentlyContinue |
        ForEach-Object {
            try { Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction Stop } catch { $null }
        } |
        Where-Object { $_ -and ($_.Publisher -like "*Autodesk*" -or $_.DisplayName -like "*Autodesk*") } |
        Sort-Object -Property PSPath -Unique

    $flexFiles = @()
    if (Test-Path -LiteralPath "$env:ProgramData\FLEXnet") {
        $flexFiles = Get-ChildItem -LiteralPath "$env:ProgramData\FLEXnet" -Filter "adskflex*" -File -ErrorAction SilentlyContinue
    }

    $regCount = 0
    foreach ($k in @("HKCU:\SOFTWARE\Autodesk", "HKLM:\SOFTWARE\Autodesk", "HKLM:\SOFTWARE\WOW6432Node\Autodesk")) {
        if (Test-Path -LiteralPath $k) { $regCount++ }
    }

    return [PSCustomObject]@{
        Apps      = @($apps)
        FlexFiles = @($flexFiles)
        RegRoots  = $regCount
    }
}

function Read-MenuKey {
    param([string]$Prompt)
    if ($Prompt) { Write-Host $Prompt -NoNewline -ForegroundColor Cyan }
    try {
        if ($Host -and $Host.UI -and $Host.UI.RawUI -and $Host.Name -eq 'ConsoleHost') {
            $rk = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
            $ch = [string]$rk.Character
            if ([string]::IsNullOrEmpty($ch) -or $ch -eq [char]0) { return '' }
            return $ch.ToUpperInvariant()
        }
    } catch {
        # Fallback below
    }
    $line = Read-Host
    if ($null -eq $line -or $line.Length -eq 0) { return '' }
    return $line.Substring(0,1).ToUpperInvariant()
}

function Wait-ForMenuReturn {
    param([string]$Message = "`nPresiona cualquier tecla para volver al menu...")
    Write-Host $Message -ForegroundColor Yellow
    try {
        if ($Host -and $Host.UI -and $Host.UI.RawUI -and $Host.Name -eq 'ConsoleHost') {
            $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
            return
        }
    } catch {
        # Fallback below
    }
    [void](Read-Host "Presiona Enter para volver al menu")
}

function Invoke-AutodeskClean {
    param([hashtable]$Cfg)

    # Normalizar configuracion para evitar estados inseguros
    $effectiveCfg = @{}
    foreach ($k in $Cfg.Keys) { $effectiveCfg[$k] = $Cfg[$k] }
    if (-not $effectiveCfg.BackupUserData) { $effectiveCfg.KeepUserData = $true }

    $script:Failures = New-Object System.Collections.Generic.List[string]
    $script:SuccessCount = 0
    $script:SkipCount = 0

    $logFile = $null
    $regBackupDir = $null
    $transcriptStarted = $false

    function Invoke-Action {
        param(
            [string]$Description,
            [scriptblock]$Action,
            [switch]$AlsoInDryRun
        )
        if ($effectiveCfg.DryRun -and -not $AlsoInDryRun) {
            Write-Host "[SIMULACION] $Description" -ForegroundColor DarkGray
            $script:SkipCount++
            return $true
        }
        Write-Host "[EJECUTANDO] $Description" -ForegroundColor Cyan
        try {
            $result = & $Action
            if ($result -is [bool]) { return $result }
            $script:SuccessCount++
            return $true
        } catch {
            $msg = "Error en: $Description -> $($_.Exception.Message)"
            Write-Warning $msg
            $script:Failures.Add($msg) | Out-Null
            return $false
        }
    }

    function Convert-RegistryPathToNative {
        param([string]$PsRegPath)
        if ([string]::IsNullOrWhiteSpace($PsRegPath)) { return $null }
        $p = $PsRegPath.Trim()
        $map = @(
            @{ Prefix = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\'; Native = 'HKLM\' },
            @{ Prefix = 'Microsoft.PowerShell.Core\Registry::HKEY_CURRENT_USER\';  Native = 'HKCU\' },
            @{ Prefix = 'Microsoft.PowerShell.Core\Registry::HKEY_USERS\';         Native = 'HKU\'  },
            @{ Prefix = 'Microsoft.PowerShell.Core\Registry::HKEY_CLASSES_ROOT\';  Native = 'HKCR\' },
            @{ Prefix = 'Microsoft.PowerShell.Core\Registry::HKEY_CURRENT_CONFIG\'; Native = 'HKCC\' },
            @{ Prefix = 'Registry::HKEY_LOCAL_MACHINE\'; Native = 'HKLM\' },
            @{ Prefix = 'Registry::HKEY_CURRENT_USER\';  Native = 'HKCU\' },
            @{ Prefix = 'Registry::HKEY_USERS\';         Native = 'HKU\'  },
            @{ Prefix = 'Registry::HKEY_CLASSES_ROOT\';  Native = 'HKCR\' },
            @{ Prefix = 'Registry::HKEY_CURRENT_CONFIG\'; Native = 'HKCC\' },
            @{ Prefix = 'HKLM:\'; Native = 'HKLM\' },
            @{ Prefix = 'HKCU:\'; Native = 'HKCU\' },
            @{ Prefix = 'HKU:\';  Native = 'HKU\'  },
            @{ Prefix = 'HKCR:\'; Native = 'HKCR\' },
            @{ Prefix = 'HKCC:\'; Native = 'HKCC\' },
            @{ Prefix = 'HKEY_LOCAL_MACHINE\'; Native = 'HKLM\' },
            @{ Prefix = 'HKEY_CURRENT_USER\';  Native = 'HKCU\' },
            @{ Prefix = 'HKEY_USERS\';         Native = 'HKU\'  },
            @{ Prefix = 'HKEY_CLASSES_ROOT\';  Native = 'HKCR\' },
            @{ Prefix = 'HKEY_CURRENT_CONFIG\'; Native = 'HKCC\' }
        )
        foreach ($m in $map) {
            if ($p.StartsWith($m.Prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                return $m.Native + $p.Substring($m.Prefix.Length)
            }
        }
        # Si ya viene en formato nativo HKLM\...
        if ($p -match '^(HKLM|HKCU|HKU|HKCR|HKCC)\\') { return $p }
        return $null
    }

    function New-SafeFileName {
        param([string]$Name, [int]$MaxLength = 120)
        if ([string]::IsNullOrWhiteSpace($Name)) { $Name = 'registro' }
        $safe = ($Name -replace '[\\/:*?"<>|\s\.\{\}\[\]]+', '_').Trim('_', '.')
        if ([string]::IsNullOrWhiteSpace($safe)) { $safe = 'registro' }
        if ($safe.Length -gt $MaxLength) { $safe = $safe.Substring(0, $MaxLength).TrimEnd('_', '.') }
        if ([string]::IsNullOrWhiteSpace($safe)) { $safe = 'registro' }
        return $safe
    }

    function Export-RegBackup {
        param([string]$PsRegPath, [string]$FileLabel)
        $nativePath = Convert-RegistryPathToNative -PsRegPath $PsRegPath
        if (-not $nativePath) {
            $msg = "Backup .reg omitido: ruta de registro no soportada -> $PsRegPath"
            Write-Warning $msg
            $script:Failures.Add($msg) | Out-Null
            return $false
        }

        $safeName = New-SafeFileName -Name $FileLabel -MaxLength 120
        $outFile = Join-Path $regBackupDir "$safeName.reg"

        $ok = Invoke-Action "Backup .reg: $nativePath -> $outFile" {
            if (-not (Test-Path -LiteralPath $regBackupDir)) {
                New-Item -ItemType Directory -Path $regBackupDir -Force -ErrorAction Stop | Out-Null
            }
            $outDir = Split-Path -Parent $outFile
            if (-not (Test-Path -LiteralPath $outDir)) {
                New-Item -ItemType Directory -Path $outDir -Force -ErrorAction Stop | Out-Null
            }
            & reg.exe export "$nativePath" "$outFile" /y 2>&1 | Out-Null
            $code = $LASTEXITCODE
            if ($code -ne 0) {
                throw "reg.exe export fallo (codigo $code) para $nativePath"
            }
            if (-not (Test-Path -LiteralPath $outFile)) {
                throw "reg.exe export no genero el archivo esperado: $outFile"
            }
            $script:SuccessCount++
            return $true
        }
        if (-not $ok) {
            $msg = "No se borrara la clave porque el respaldo fallo: $nativePath"
            Write-Warning $msg
            $script:Failures.Add($msg) | Out-Null
            return $false
        }
        return $true
    }

    function Get-UninstallCommand {
        param([object]$App)
        $cmd = $null
        if ($App.QuietUninstallString) { $cmd = [string]$App.QuietUninstallString }
        elseif ($App.UninstallString) { $cmd = [string]$App.UninstallString }
        if ([string]::IsNullOrWhiteSpace($cmd)) { return $null }
        return $cmd.Trim()
    }

    function Split-CommandLine {
        param([string]$CommandLine)
        $s = $CommandLine.Trim()
        if ($s -match '^"([^"]+)"\s*(.*)$') {
            return @{ FilePath = $Matches[1]; Args = $Matches[2].Trim() }
        }
        if ($s -match '^(\S+)\s*(.*)$') {
            return @{ FilePath = $Matches[1]; Args = $Matches[2].Trim() }
        }
        return @{ FilePath = $s; Args = '' }
    }

    function Test-IsMsiUninstall {
        param([object]$App, [string]$CommandLine)
        if (-not $CommandLine) { return $false }
        if ($CommandLine -match '(?i)\bmsiexec(\.exe)?\b') { return $true }
        if ($App.WindowsInstaller -eq 1 -and $App.PSChildName -match '^\{[A-F0-9-]+\}$') { return $true }
        return $false
    }

    function Test-IsReparsePoint {
        param([string]$Path)
        try {
            $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
            return (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)
        } catch {
            return $false
        }
    }

    try {
        if (-not $effectiveCfg.DryRun) {
            if (-not (Test-Path -LiteralPath $effectiveCfg.BackupPath)) {
                New-Item -ItemType Directory -Path $effectiveCfg.BackupPath -Force -ErrorAction Stop | Out-Null
            }
            $logFile = Join-Path $effectiveCfg.BackupPath "Clean-Autodesk_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"
            $regBackupDir = Join-Path $effectiveCfg.BackupPath "RegistryBackup"
            try {
                Start-Transcript -Path $logFile -Append -ErrorAction Stop | Out-Null
                $transcriptStarted = $true
            } catch {
                Write-Warning "No se pudo iniciar transcript: $($_.Exception.Message)"
            }
        } else {
            $logFile = Join-Path $effectiveCfg.BackupPath "Clean-Autodesk_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"
            $regBackupDir = Join-Path $effectiveCfg.BackupPath "RegistryBackup"
        }

        Clear-Host
        Write-Host "=== EJECUTANDO LIMPIEZA AUTODESK (DryRun: $($effectiveCfg.DryRun)) ===" -ForegroundColor Yellow
        Write-Host "Version: $script:ToolVersion" -ForegroundColor DarkGray
        if ($effectiveCfg.DryRun) {
            Write-Host "Modo simulacion: no se crean carpetas, logs, respaldos ni cambios en el sistema." -ForegroundColor DarkGray
        } else {
            Write-Host "Log: $logFile" -ForegroundColor DarkGray
        }

        # 1. Respaldo de preferencias y complementos
        $userDataPaths = @(
            "$env:APPDATA\Autodesk\ApplicationPlugins",
            "$env:ProgramData\Autodesk\ApplicationPlugins",
            "$env:ProgramFiles\Autodesk\ApplicationPlugins",
            "$env:LOCALAPPDATA\Autodesk",
            "$env:APPDATA\Autodesk"
        )
        if ($effectiveCfg.BackupUserData -and -not $effectiveCfg.KeepUserData) {
            foreach ($path in ($userDataPaths | Where-Object { Test-Path -LiteralPath $_ })) {
                $dest = Join-Path $effectiveCfg.BackupPath (($path -replace '[:\\]', '_').Trim('_'))
                Invoke-Action "Respaldar '$path' -> '$dest'" {
                    if (Test-Path -LiteralPath $dest) {
                        throw "El destino de respaldo ya existe: $dest"
                    }
                    $parent = Split-Path -Parent $dest
                    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
                        New-Item -ItemType Directory -Path $parent -Force -ErrorAction Stop | Out-Null
                    }
                    Copy-Item -LiteralPath $path -Destination $dest -Recurse -Force -ErrorAction Stop
                    $script:SuccessCount++
                    return $true
                } | Out-Null
            }
        } elseif ($effectiveCfg.KeepUserData) {
            Write-Host "[INFO] Se conservaran datos de usuario (no se respaldan ni eliminan perfiles de usuario)." -ForegroundColor DarkGray
        }

        # 2. Desinstalacion silenciosa (ODIS / MSI)
        $apps = Get-ChildItem -Path $script:UninstallPaths -ErrorAction SilentlyContinue |
            ForEach-Object {
                try { Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction Stop } catch { $null }
            } |
            Where-Object {
                $_ -and
                ($_.Publisher -like "*Autodesk*" -or $_.DisplayName -like "*Autodesk*") -and
                $_.DisplayName -notlike "*Genuine Service*" -and
                $_.SystemComponent -ne 1
            } |
            Sort-Object -Property PSPath -Unique

        foreach ($app in $apps) {
            $display = if ($app.DisplayName) { $app.DisplayName } else { $app.PSChildName }
            $cmdLine = Get-UninstallCommand -App $app
            if (-not $cmdLine) {
                Write-Host "[INFO] Sin comando de desinstalacion: $display" -ForegroundColor DarkGray
                continue
            }

            $isOdis = $cmdLine -match '(?i)AdODIS.*Installer\.exe'
            $isMsi = Test-IsMsiUninstall -App $app -CommandLine $cmdLine

            if ($isOdis) {
                $parts = Split-CommandLine -CommandLine $cmdLine
                $exe = $parts.FilePath
                $argsList = $parts.Args
                if (-not (Test-Path -LiteralPath $exe)) {
                    $fallbackOdis = "C:\Program Files\Autodesk\AdODIS\V1\Installer.exe"
                    if (Test-Path -LiteralPath $fallbackOdis) { $exe = $fallbackOdis }
                }
                if ($argsList -notmatch '(?i)(^|\s)-q(\s|$)') { $argsList = "-q $argsList".Trim() }
                if ($argsList -notmatch '(?i)(^|\s)--mode(\s|$)') { $argsList = "$argsList --mode unattended".Trim() }
                Invoke-Action "Desinstalar (ODIS): $display" {
                    $proc = Start-Process -FilePath $exe -ArgumentList $argsList -Wait -PassThru -ErrorAction Stop
                    if ($proc.ExitCode -ne 0) { throw "ODIS salio con codigo $($proc.ExitCode)" }
                    $script:SuccessCount++
                    return $true
                } | Out-Null
            } elseif ($isMsi) {
                $guid = $null
                if ($app.PSChildName -match '^\{[A-F0-9-]+\}$') { $guid = $app.PSChildName }
                elseif ($cmdLine -match '(\{[A-F0-9-]+\})') { $guid = $Matches[1] }
                if (-not $guid) {
                    $parts = Split-CommandLine -CommandLine $cmdLine
                    Invoke-Action "Desinstalar (MSI): $display" {
                        $proc = Start-Process -FilePath $parts.FilePath -ArgumentList $parts.Args -Wait -PassThru -ErrorAction Stop
                        if ($proc.ExitCode -ne 0) { throw "MSI salio con codigo $($proc.ExitCode)" }
                        $script:SuccessCount++
                        return $true
                    } | Out-Null
                } else {
                    Invoke-Action "Desinstalar (MSI): $display" {
                        $proc = Start-Process -FilePath "msiexec.exe" -ArgumentList "/x $guid /qn /norestart" -Wait -PassThru -ErrorAction Stop
                        if ($proc.ExitCode -notin @(0, 3010, 1605)) { throw "msiexec salio con codigo $($proc.ExitCode)" }
                        $script:SuccessCount++
                        return $true
                    } | Out-Null
                }
            } else {
                $parts = Split-CommandLine -CommandLine $cmdLine
                Invoke-Action "Desinstalar (comando): $display" {
                    $proc = Start-Process -FilePath $parts.FilePath -ArgumentList $parts.Args -Wait -PassThru -ErrorAction Stop
                    if ($proc.ExitCode -ne 0) { throw "Desinstalador salio con codigo $($proc.ExitCode)" }
                    $script:SuccessCount++
                    return $true
                } | Out-Null
            }
        }

        # 3. Servicios base y Genuine Service
        $baseUninstallers = @(
            @{ Name = "ODIS"; Path = "C:\Program Files\Autodesk\AdODIS\V1\RemoveODIS.exe"; Args = "--mode unattended" },
            @{ Name = "Licensing Service"; Path = "C:\Program Files (x86)\Common Files\Autodesk Shared\AdskLicensing\uninstall.exe"; Args = "--mode unattended" },
            @{ Name = "Identity Manager"; Path = "C:\Program Files\Autodesk\AdskIdentityManager\uninstall.exe"; Args = "--mode unattended" }
        )
        foreach ($u in $baseUninstallers) {
            if (Test-Path -LiteralPath $u.Path) {
                Invoke-Action "Desinstalar servicio base: $($u.Name)" {
                    $proc = if ($u.Args) {
                        Start-Process -FilePath $u.Path -ArgumentList $u.Args -Wait -PassThru -ErrorAction Stop
                    } else {
                        Start-Process -FilePath $u.Path -Wait -PassThru -ErrorAction Stop
                    }
                    if ($proc.ExitCode -ne 0) { throw "Desinstalador salio con codigo $($proc.ExitCode)" }
                    $script:SuccessCount++
                    return $true
                } | Out-Null
            }
        }

        $genuineEntries = Get-ChildItem -Path $script:UninstallPaths -ErrorAction SilentlyContinue |
            ForEach-Object {
                try { Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction Stop } catch { $null }
            } |
            Where-Object { $_ -and $_.DisplayName -like "*Genuine Service*" -and $_.SystemComponent -ne 1 } |
            Sort-Object -Property PSPath -Unique
        foreach ($genuine in $genuineEntries) {
            $cmdLine = Get-UninstallCommand -App $genuine
            if ($cmdLine -and (Test-IsMsiUninstall -App $genuine -CommandLine $cmdLine)) {
                $guid = $null
                if ($genuine.PSChildName -match '^\{[A-F0-9-]+\}$') { $guid = $genuine.PSChildName }
                elseif ($cmdLine -match '(\{[A-F0-9-]+\})') { $guid = $Matches[1] }
                if ($guid) {
                    Invoke-Action "Desinstalar Autodesk Genuine Service ($guid)" {
                        $proc = Start-Process -FilePath "msiexec.exe" -ArgumentList "/x $guid /qn /norestart" -Wait -PassThru -ErrorAction Stop
                        if ($proc.ExitCode -notin @(0, 3010, 1605)) { throw "msiexec salio con codigo $($proc.ExitCode)" }
                        $script:SuccessCount++
                        return $true
                    } | Out-Null
                    continue
                }
            }
            if ($cmdLine) {
                $parts = Split-CommandLine -CommandLine $cmdLine
                Invoke-Action "Desinstalar Autodesk Genuine Service" {
                    $proc = Start-Process -FilePath $parts.FilePath -ArgumentList $parts.Args -Wait -PassThru -ErrorAction Stop
                    if ($proc.ExitCode -ne 0) { throw "Desinstalador salio con codigo $($proc.ExitCode)" }
                    $script:SuccessCount++
                    return $true
                } | Out-Null
            }
        }

        # 4. Detener servicios y procesos
        foreach ($svc in @("AdskLicensingService", "Autodesk Access Service Host", "AdskIdentityManager")) {
            $found = Get-Service -Name $svc -ErrorAction SilentlyContinue
            if ($found) {
                Invoke-Action "Detener servicio: $($found.Name)" {
                    Stop-Service -InputObject $found -Force -ErrorAction Stop
                    $script:SuccessCount++
                    return $true
                } | Out-Null
            }
        }
        Get-Process -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -like "*Autodesk*" -or $_.Name -like "*Adsk*" -or $_.Name -like "*AdODIS*" } |
            ForEach-Object {
                $proc = $_
                Invoke-Action "Finalizar proceso: $($proc.Name) (PID $($proc.Id))" {
                    Stop-Process -Id $proc.Id -Force -ErrorAction Stop
                    $script:SuccessCount++
                    return $true
                } | Out-Null
            }

        # 5. Eliminacion selectiva FLEXnet y carpetas
        $flexRoot = "$env:ProgramData\FLEXnet"
        if (Test-Path -LiteralPath $flexRoot) {
            Get-ChildItem -LiteralPath $flexRoot -Filter "adskflex*" -File -ErrorAction SilentlyContinue | ForEach-Object {
                $file = $_
                Invoke-Action "Eliminar licencia FLEXnet Autodesk: $($file.Name)" {
                    Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
                    $script:SuccessCount++
                    return $true
                } | Out-Null
            }
        }

        $folders = @(
            "$env:ProgramFiles\Autodesk",
            "$env:ProgramFiles\Common Files\Autodesk Shared",
            "${env:ProgramFiles(x86)}\Autodesk",
            "${env:ProgramFiles(x86)}\Common Files\Autodesk Shared",
            "$env:ProgramData\Autodesk"
        )
        if (-not $effectiveCfg.KeepUserData) {
            $folders += @("$env:LOCALAPPDATA\Autodesk", "$env:APPDATA\Autodesk")
        }

        # Limpiar solo temporales relacionados con Autodesk/Adsk/AdODIS
        $tempPatterns = @('Autodesk*', 'Adsk*', 'AdODIS*', '*Autodesk*', '*AdODIS*')
        foreach ($pattern in $tempPatterns) {
            Get-ChildItem -Path (Join-Path $env:TEMP $pattern) -Force -ErrorAction SilentlyContinue | ForEach-Object {
                $tempItem = $_
                Invoke-Action "Eliminar temporal Autodesk: $($tempItem.FullName)" {
                    if (Test-IsReparsePoint -Path $tempItem.FullName) {
                        throw "Se omite por ser reparse point/junction: $($tempItem.FullName)"
                    }
                    Remove-Item -LiteralPath $tempItem.FullName -Recurse -Force -ErrorAction Stop
                    $script:SuccessCount++
                    return $true
                } | Out-Null
            }
        }

        foreach ($f in $folders) {
            if (-not (Test-Path -LiteralPath $f)) { continue }
            Invoke-Action "Eliminar carpeta: $f" {
                if (Test-IsReparsePoint -Path $f) {
                    throw "Se omite por ser reparse point/junction: $f"
                }
                Remove-Item -LiteralPath $f -Recurse -Force -ErrorAction Stop
                $script:SuccessCount++
                return $true
            } | Out-Null
        }

        # 6. Backup .reg y limpieza de Registro
        $regKeys = @(
            @{ Path = "HKCU:\SOFTWARE\Autodesk"; Label = "HKCU_SOFTWARE_Autodesk" },
            @{ Path = "HKLM:\SOFTWARE\Autodesk"; Label = "HKLM_SOFTWARE_Autodesk" },
            @{ Path = "HKLM:\SOFTWARE\WOW6432Node\Autodesk"; Label = "HKLM_WOW6432Node_Autodesk" }
        )
        foreach ($entry in $regKeys) {
            if (Test-Path -LiteralPath $entry.Path) {
                $backupOk = Export-RegBackup -PsRegPath $entry.Path -FileLabel $entry.Label
                if ($backupOk -or $effectiveCfg.DryRun) {
                    Invoke-Action "Eliminar clave: $($entry.Path)" {
                        Remove-Item -LiteralPath $entry.Path -Recurse -Force -ErrorAction Stop
                        $script:SuccessCount++
                        return $true
                    } | Out-Null
                } else {
                    Write-Warning "Se omite eliminacion de clave por falta de respaldo valido: $($entry.Path)"
                    $script:Failures.Add("Eliminacion omitida (sin respaldo): $($entry.Path)") | Out-Null
                }
            }
        }

        $orphans = Get-ChildItem -Path $script:UninstallPaths -ErrorAction SilentlyContinue |
            ForEach-Object {
                try { Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction Stop } catch { $null }
            } |
            Where-Object { $_ -and ($_.Publisher -like "*Autodesk*" -or $_.DisplayName -like "*Autodesk*") } |
            Sort-Object -Property PSPath -Unique

        foreach ($item in $orphans) {
            $label = "Uninstall_$($item.DisplayName)_$($item.PSChildName)"
            $backupOk = Export-RegBackup -PsRegPath $item.PSPath -FileLabel $label
            if ($backupOk -or $effectiveCfg.DryRun) {
                Invoke-Action "Eliminar clave huerfana: $($item.DisplayName) [$($item.PSChildName)]" {
                    Remove-Item -LiteralPath $item.PSPath -Recurse -Force -ErrorAction Stop
                    $script:SuccessCount++
                    return $true
                } | Out-Null
            } else {
                Write-Warning "Se omite eliminacion de clave huerfana por falta de respaldo valido: $($item.PSPath)"
                $script:Failures.Add("Eliminacion omitida (sin respaldo): $($item.PSPath)") | Out-Null
            }
        }

        if ($effectiveCfg.DryRun) {
            Write-Host "`nSimulacion completada. No se realizaron cambios." -ForegroundColor Green
        } else {
            Write-Host "`nEjecucion completada." -ForegroundColor Green
            Write-Host "Log guardado en: $logFile" -ForegroundColor Green
        }
        if ($script:Failures.Count -gt 0) {
            Write-Host "Errores/avisos: $($script:Failures.Count)" -ForegroundColor Yellow
        }
    }
    finally {
        if ($transcriptStarted) {
            try { Stop-Transcript -ErrorAction SilentlyContinue | Out-Null } catch { }
        }
    }

    Wait-ForMenuReturn
}

function Show-AuditView {
    Clear-Host
    Write-Host "=== AUDITORIA ACTUAL DEL SISTEMA ===" -ForegroundColor Yellow
    $audit = Get-AutodeskAudit

    Write-Host "`n[Aplicaciones / claves Uninstall detectadas: $(@($audit.Apps).Count)]" -ForegroundColor Cyan
    if ($audit.Apps) {
        $audit.Apps | Select-Object DisplayName, DisplayVersion, Publisher, SystemComponent, PSChildName | Format-Table -AutoSize
    } else {
        Write-Host "  Ninguna." -ForegroundColor DarkGray
    }

    Write-Host "[Archivos FLEXnet exclusivos de Autodesk (adskflex*): $(@($audit.FlexFiles).Count)]" -ForegroundColor Cyan
    if ($audit.FlexFiles) {
        $audit.FlexFiles | Select-Object Name, Length, LastWriteTime | Format-Table -AutoSize
    } else {
        Write-Host "  Ninguno (no se tocan otros archivos FLEXnet de terceros)." -ForegroundColor DarkGray
    }

    Wait-ForMenuReturn
}

function Format-Flag([bool]$val) {
    if ($val) { return "[ ON ]" } else { return "[ OFF ]" }
}

# Bucle principal de la TUI
while ($true) {
    Clear-Host
    $audit = Get-AutodeskAudit

    Write-Host "+--------------------------------------------------------------+" -ForegroundColor Cyan
    Write-Host "|             AUTODESK CLEANER - TUI CLI TOOL                  |" -ForegroundColor Cyan
    Write-Host "+--------------------------------------------------------------+" -ForegroundColor Cyan
    Write-Host ("  Version   -> {0}" -f $script:ToolVersion) -ForegroundColor Gray
    Write-Host ("  Detectado -> Apps/Claves: {0} | adskflex*: {1} | Ramas Reg: {2}" -f @($audit.Apps).Count, @($audit.FlexFiles).Count, $audit.RegRoots) -ForegroundColor Gray
    Write-Host "  Carpeta   -> $($script:Config.BackupPath)" -ForegroundColor DarkGray
    Write-Host "+--------------------------------------------------------------+" -ForegroundColor DarkGray
    Write-Host ("  [1] Modo Simulacion (DryRun)      : {0}" -f (Format-Flag $script:Config.DryRun)) -ForegroundColor ($(if ($script:Config.DryRun) { "Green" } else { "Red" }))
    Write-Host ("  [2] Respaldar datos de usuario    : {0}" -f (Format-Flag $script:Config.BackupUserData)) -ForegroundColor White
    Write-Host ("  [3] Conservar datos de usuario    : {0}" -f (Format-Flag $script:Config.KeepUserData)) -ForegroundColor White
    Write-Host "  [4] Auditar en detalle (Apps, huerfanas y FLEXnet)" -ForegroundColor White
    Write-Host "----------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host "  [E] Ejecutar limpieza con la configuracion actual" -ForegroundColor Yellow
    Write-Host "  [Q] Salir" -ForegroundColor Gray
    Write-Host "+--------------------------------------------------------------+" -ForegroundColor DarkGray

    $key = Read-MenuKey -Prompt "`nSelecciona una opcion: "

    switch ($key) {
        "1" { $script:Config.DryRun = -not $script:Config.DryRun }
        "2" {
            $script:Config.BackupUserData = -not $script:Config.BackupUserData
            if ($script:Config.BackupUserData) { $script:Config.KeepUserData = $false }
            else { $script:Config.KeepUserData = $true }
        }
        "3" {
            $script:Config.KeepUserData = -not $script:Config.KeepUserData
            if ($script:Config.KeepUserData) { $script:Config.BackupUserData = $false }
            else { $script:Config.BackupUserData = $true }
        }
        "4" { Show-AuditView }
        "E" {
            if (-not $script:Config.DryRun) {
                Write-Host "`nATENCION: DryRun esta en OFF. Se aplicaran cambios reales." -ForegroundColor Red
                $confirm = Read-Host "Escribe SI para continuar"
                if ($confirm -ne "SI") { continue }
            }
            Invoke-AutodeskClean -Cfg $script:Config
        }
        "Q" { Clear-Host; break }
    }
    if ($key -eq "Q") { break }
}
