#Requires -Version 5.1
<#
.SYNOPSIS
    TUI interactiva para desinstalar y limpiar residuos de Autodesk con respaldo .reg, log y discriminación FLEXnet.
#>

# Validación de privilegios de Administrador
$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "`n[ERROR] Ejecuta PowerShell como Administrador para usar esta herramienta." -ForegroundColor Red
    Write-Host "Sugerencia: Clic derecho en el menú Inicio -> Terminal (Administrador)." -ForegroundColor Gray
    return
}

# Estado global de configuración de la TUI
$script:Config = [ordered]@{
    DryRun         = $true
    BackupUserData = $true
    KeepUserData   = $false
    BackupPath     = "$env:USERPROFILE\Desktop\Autodesk_Backup_$(Get-Date -Format 'yyyyMMdd_HHmmss')"
}

$script:UninstallPaths = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
)

function Get-AutodeskAudit {
    $apps = Get-ItemProperty $script:UninstallPaths -ErrorAction SilentlyContinue |
        Where-Object { $_.Publisher -like "*Autodesk*" -or $_.DisplayName -like "*Autodesk*" } |
        Sort-Object DisplayName -Unique

    $flexFiles = @()
    if (Test-Path "$env:ProgramData\FLEXnet") {
        $flexFiles = Get-ChildItem -Path "$env:ProgramData\FLEXnet" -Filter "adskflex*" -ErrorAction SilentlyContinue
    }

    $regCount = 0
    foreach ($k in @("HKCU:\SOFTWARE\Autodesk", "HKLM:\SOFTWARE\Autodesk", "HKLM:\SOFTWARE\WOW6432Node\Autodesk")) {
        if (Test-Path $k) { $regCount++ }
    }

    return [PSCustomObject]@{
        Apps      = $apps
        FlexFiles = $flexFiles
        RegRoots  = $regCount
    }
}

function Invoke-AutodeskClean {
    param([hashtable]$Cfg)

    if (-not (Test-Path $Cfg.BackupPath)) {
        New-Item -ItemType Directory -Path $Cfg.BackupPath -Force | Out-Null
    }
    $logFile = Join-Path $Cfg.BackupPath "Clean-Autodesk_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"
    $regBackupDir = Join-Path $Cfg.BackupPath "RegistryBackup"
    Start-Transcript -Path $logFile -Append | Out-Null

    function Invoke-Action {
        param([string]$Description, [scriptblock]$Action)
        if ($Cfg.DryRun) {
            Write-Host "[SIMULACION] $Description" -ForegroundColor DarkGray
        } else {
            Write-Host "[EJECUTANDO] $Description" -ForegroundColor Cyan
            try { & $Action } catch { Write-Warning "Error en: $Description -> $($_.Exception.Message)" }
        }
    }

    function Export-RegBackup {
        param([string]$PsRegPath, [string]$FileLabel)
        $nativePath = $PsRegPath `
            -replace '^Microsoft\.PowerShell\.Core\\Registry::HKEY_LOCAL_MACHINE\\', 'HKLM\' `
            -replace '^Microsoft\.PowerShell\.Core\\Registry::HKEY_CURRENT_USER\\', 'HKCU\' `
            -replace '^HKLM:\\', 'HKLM\' `
            -replace '^HKCU:\\', 'HKCU\'
        $safeName = ($FileLabel -replace '[\\/:*?"<>|\s\{\}]+', '_').Trim('_')
        $outFile = Join-Path $regBackupDir "$safeName.reg"

        Invoke-Action "Backup .reg: $nativePath -> $outFile" {
            if (-not (Test-Path $regBackupDir)) {
                New-Item -ItemType Directory -Path $regBackupDir -Force | Out-Null
            }
            & reg.exe export "$nativePath" "$outFile" /y | Out-Null
        }
    }

    try {
        Clear-Host
        Write-Host "=== EJECUTANDO LIMPIEZA AUTODESK (DryRun: $($Cfg.DryRun)) ===" -ForegroundColor Yellow

        # 1. Respaldo de preferencias y complementos
        $userDataPaths = @(
            "$env:APPDATA\Autodesk\ApplicationPlugins",
            "$env:ProgramData\Autodesk\ApplicationPlugins",
            "$env:ProgramFiles\Autodesk\ApplicationPlugins",
            "$env:LOCALAPPDATA\Autodesk",
            "$env:APPDATA\Autodesk"
        )
        if ($Cfg.BackupUserData -and -not $Cfg.KeepUserData) {
            foreach ($path in ($userDataPaths | Where-Object { Test-Path $_ })) {
                $dest = Join-Path $Cfg.BackupPath (($path -replace '[:\\]', '_').Trim('_'))
                Invoke-Action "Respaldar '$path' -> '$dest'" {
                    Copy-Item -Path $path -Destination $dest -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }

        # 2. Desinstalación silenciosa (ODIS / MSI)
        $apps = Get-ItemProperty $script:UninstallPaths -ErrorAction SilentlyContinue |
            Where-Object { ($_.Publisher -like "*Autodesk*" -or $_.DisplayName -like "*Autodesk*") -and $_.DisplayName -notlike "*Genuine Service*" } |
            Sort-Object DisplayName -Unique

        foreach ($app in $apps) {
            $uninst = $app.UninstallString
            if ($uninst -like "*AdODIS*Installer.exe*") {
                $argsList = ($uninst -replace '^"[^"]+"', '').Trim()
                Invoke-Action "Desinstalar (ODIS): $($app.DisplayName)" {
                    Start-Process -FilePath "C:\Program Files\Autodesk\AdODIS\V1\Installer.exe" -ArgumentList "-q $argsList" -Wait
                }
            } elseif ($app.PSChildName -match '^\{[A-F0-9-]+\}$') {
                Invoke-Action "Desinstalar (MSI): $($app.DisplayName)" {
                    Start-Process -FilePath "msiexec.exe" -ArgumentList "/x $($app.PSChildName) /qn /norestart" -Wait
                }
            }
        }

        # 3. Servicios base y Genuine Service
        $baseUninstallers = @(
            @{ Name = "ODIS"; Path = "C:\Program Files\Autodesk\AdODIS\V1\RemoveODIS.exe"; Args = "--mode unattended" },
            @{ Name = "Licensing Service"; Path = "C:\Program Files (x86)\Common Files\Autodesk Shared\AdskLicensing\uninstall.exe"; Args = "" },
            @{ Name = "Identity Manager"; Path = "C:\Program Files\Autodesk\AdskIdentityManager\uninstall.exe"; Args = "" }
        )
        foreach ($u in $baseUninstallers) {
            if (Test-Path $u.Path) {
                Invoke-Action "Desinstalar servicio base: $($u.Name)" {
                    if ($u.Args) { Start-Process -FilePath $u.Path -ArgumentList $u.Args -Wait }
                    else { Start-Process -FilePath $u.Path -Wait }
                }
            }
        }

        $genuine = Get-ItemProperty $script:UninstallPaths -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -like "*Genuine Service*" } | Select-Object -First 1
        if ($genuine -and $genuine.PSChildName -match '^\{[A-F0-9-]+\}$') {
            Invoke-Action "Desinstalar Autodesk Genuine Service" {
                Start-Process -FilePath "msiexec.exe" -ArgumentList "/x $($genuine.PSChildName) /qn /norestart" -Wait
            }
        }

        # 4. Detener servicios y procesos
        foreach ($svc in @("AdskLicensingService", "Autodesk Access Service Host", "AdskIdentityManager")) {
            $found = Get-Service -Name $svc -ErrorAction SilentlyContinue
            if ($found) { Invoke-Action "Detener servicio: $($found.Name)" { Stop-Service -InputObject $found -Force -ErrorAction SilentlyContinue } }
        }
        Get-Process | Where-Object { $_.Name -like "*Autodesk*" -or $_.Name -like "*Adsk*" -or $_.Name -like "*AdODIS*" } | ForEach-Object {
            Invoke-Action "Finalizar proceso: $($_.Name)" { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
        }

        # 5. Eliminación selectiva FLEXnet y carpetas
        if (Test-Path "$env:ProgramData\FLEXnet") {
            Get-ChildItem -Path "$env:ProgramData\FLEXnet" -Filter "adskflex*" -ErrorAction SilentlyContinue | ForEach-Object {
                Invoke-Action "Eliminar licencia FLEXnet Autodesk: $($_.Name)" { Remove-Item -Path $_.FullName -Force -ErrorAction SilentlyContinue }
            }
        }

        $folders = @(
            "$env:ProgramFiles\Autodesk",
            "$env:ProgramFiles\Common Files\Autodesk Shared",
            "${env:ProgramFiles(x86)}\Autodesk",
            "${env:ProgramFiles(x86)}\Common Files\Autodesk Shared",
            "$env:ProgramData\Autodesk",
            "$env:TEMP\*"
        )
        if (-not $Cfg.KeepUserData) { $folders += @("$env:LOCALAPPDATA\Autodesk", "$env:APPDATA\Autodesk") }

        foreach ($f in ($folders | Where-Object { Test-Path $_ })) {
            Invoke-Action "Eliminar carpeta: $f" { Remove-Item -Path $f -Recurse -Force -ErrorAction SilentlyContinue }
        }

        # 6. Backup .reg y limpieza de Registro
        $regKeys = @(
            @{ Path = "HKCU:\SOFTWARE\Autodesk"; Label = "HKCU_SOFTWARE_Autodesk" },
            @{ Path = "HKLM:\SOFTWARE\Autodesk"; Label = "HKLM_SOFTWARE_Autodesk" },
            @{ Path = "HKLM:\SOFTWARE\WOW6432Node\Autodesk"; Label = "HKLM_WOW6432Node_Autodesk" }
        )
        foreach ($entry in $regKeys) {
            if (Test-Path $entry.Path) {
                Export-RegBackup -PsRegPath $entry.Path -FileLabel $entry.Label
                Invoke-Action "Eliminar clave: $($entry.Path)" { Remove-Item -Path $entry.Path -Recurse -Force -ErrorAction SilentlyContinue }
            }
        }

        $orphans = Get-ItemProperty $script:UninstallPaths -ErrorAction SilentlyContinue |
            Where-Object { $_.Publisher -like "*Autodesk*" -or $_.DisplayName -like "*Autodesk*" }
        foreach ($item in $orphans) {
            Export-RegBackup -PsRegPath $item.PSPath -FileLabel "Uninstall_$($item.DisplayName)_$($item.PSChildName)"
            Invoke-Action "Eliminar clave huérfana: $($item.DisplayName)" { Remove-Item -Path $item.PSPath -Recurse -Force -ErrorAction SilentlyContinue }
        }

        Write-Host "`nLog guardado en: $logFile" -ForegroundColor Green
    }
    finally {
        Stop-Transcript | Out-Null
    }

    Write-Host "`nPresiona cualquier tecla para volver al menú..." -ForegroundColor Yellow
    $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
}

function Show-AuditView {
    Clear-Host
    Write-Host "=== AUDITORÍA ACTUAL DEL SISTEMA ===" -ForegroundColor Yellow
    $audit = Get-AutodeskAudit

    Write-Host "`n[Aplicaciones / Claves Uninstall detectadas: $($audit.Apps.Count)]" -ForegroundColor Cyan
    if ($audit.Apps) {
        $audit.Apps | Select-Object DisplayName, DisplayVersion, SystemComponent | Format-Table -AutoSize
    } else {
        Write-Host "  Ninguna." -ForegroundColor DarkGray
    }

    Write-Host "[Archivos FLEXnet exclusivos de Autodesk (adskflex*): $($audit.FlexFiles.Count)]" -ForegroundColor Cyan
    if ($audit.FlexFiles) {
        $audit.FlexFiles | Select-Object Name, Length, LastWriteTime | Format-Table -AutoSize
    } else {
        Write-Host "  Ninguno (licencias de terceros intactas)." -ForegroundColor DarkGray
    }

    Write-Host "Presiona cualquier tecla para volver al menú..." -ForegroundColor Yellow
    $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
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
    Write-Host ("  Detectado -> Apps/Claves: {0} | adskflex*: {1} | Ramas Reg: {2}" -f $audit.Apps.Count, $audit.FlexFiles.Count, $audit.RegRoots) -ForegroundColor Gray
    Write-Host "  Carpeta   -> $($script:Config.BackupPath)" -ForegroundColor DarkGray
    Write-Host "+--------------------------------------------------------------+" -ForegroundColor DarkGray
    Write-Host ("  [1] Modo Simulacion (DryRun)      : {0}" -f (Format-Flag $script:Config.DryRun)) -ForegroundColor ($(if ($script:Config.DryRun) { "Green" } else { "Red" }))
    Write-Host ("  [2] Respaldar datos de usuario    : {0}" -f (Format-Flag $script:Config.BackupUserData)) -ForegroundColor White
    Write-Host ("  [3] Conservar datos de usuario    : {0}" -f (Format-Flag $script:Config.KeepUserData)) -ForegroundColor White
    Write-Host "  [4] Auditar en detalle (Apps, huérfanas y FLEXnet)" -ForegroundColor White
    Write-Host "----------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host "  [E] Ejecutar limpieza con la configuración actual" -ForegroundColor Yellow
    Write-Host "  [Q] Salir" -ForegroundColor Gray
    Write-Host "+--------------------------------------------------------------+" -ForegroundColor DarkGray
    Write-Host "`nSelecciona una opción: " -NoNewline -ForegroundColor Cyan

    $key = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown").Character.ToString().ToUpper()

    switch ($key) {
        "1" { $script:Config.DryRun = -not $script:Config.DryRun }
        "2" {
            $script:Config.BackupUserData = -not $script:Config.BackupUserData
            if ($script:Config.BackupUserData) { $script:Config.KeepUserData = $false }
        }
        "3" {
            $script:Config.KeepUserData = -not $script:Config.KeepUserData
            if ($script:Config.KeepUserData) { $script:Config.BackupUserData = $false }
        }
        "4" { Show-AuditView }
        "E" {
            if (-not $script:Config.DryRun) {
                Write-Host "`nATENCIÓN: DryRun está en OFF. Se aplicarán cambios reales." -ForegroundColor Red
                $confirm = Read-Host "Escribe SI para continuar"
                if ($confirm -ne "SI") { continue }
            }
            Invoke-AutodeskClean -Cfg $script:Config
        }
        "Q" { Clear-Host; break }
    }
    if ($key -eq "Q") { break }
}
