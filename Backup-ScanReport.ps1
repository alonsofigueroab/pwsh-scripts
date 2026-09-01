<#
.SYNOPSIS
    TUI interactivo para identificar, seleccionar y respaldar configuraciones,
    credenciales y licencias de Windows antes de formatear.

.DESCRIPTION
    1) Escanea rutas conocidas (SSH, Git, PowerShell, VS Code, software de
       ingenieria, Bluebeam Revu, Google Antigravity CLI/IDE, navegadores, etc.)
    2) Te muestra un checklist navegable (flechas + espacio) para elegir qué
       respaldar, con checkboxes pre-marcados según prioridad.
    3) Te deja elegir la carpeta destino (por defecto, ruta manual, o explorador
       gráfico de carpetas).
    4) Copia lo seleccionado y genera un reporte en Markdown.

.PARAMETRO ReportPath
    Ruta del reporte .md de salida.
.PARAMETRO BackupDest
    Carpeta destino sugerida por defecto (se puede cambiar en el TUI).
.PARAMETRO IncludeAppDataScan
    Escaneo adicional (mas lento) de AppData buscando carpetas de licencias.
.PARAMETRO ReportOnly
    Si se pasa, solo genera el reporte con lo seleccionado, sin copiar archivos.
#>

[CmdletBinding()]
param(
    [string]$ReportPath = "$HOME\Desktop\Reporte-Respaldo-$(Get-Date -Format 'yyyyMMdd-HHmm').md",
    [string]$BackupDest = "$HOME\Desktop\Respaldo-PreFormateo",
    [switch]$IncludeAppDataScan,
    [switch]$ReportOnly
)

$ErrorActionPreference = 'SilentlyContinue'
$results = New-Object System.Collections.Generic.List[Object]

function Format-Size {
    param([long]$Bytes)
    if (-not $Bytes -or $Bytes -le 0) { return "-" }
    if ($Bytes -ge 1GB) { return "{0:N2} GB" -f ($Bytes/1GB) }
    if ($Bytes -ge 1MB) { return "{0:N1} MB" -f ($Bytes/1MB) }
    if ($Bytes -ge 1KB) { return "{0:N0} KB" -f ($Bytes/1KB) }
    return "$Bytes B"
}

function Add-Finding {
    # $Path puede incluir comodines (*) para casos como versiones de Revu/Antigravity
    param(
        [string]$Category,
        [string]$Item,
        [string]$Path,
        [string]$Prioridad = "Media",
        [string]$Nota = ""
    )
    $exists = $false
    $totalBytes = 0L
    $resolved = @()

    if ($Path) {
        $matches = Get-Item -Path $Path -Force -ErrorAction SilentlyContinue
        foreach ($m in $matches) {
            $exists = $true
            $resolved += $m.FullName
            if ($m.PSIsContainer) {
                $b = (Get-ChildItem $m.FullName -Recurse -Force -ErrorAction SilentlyContinue |
                      Measure-Object -Property Length -Sum).Sum
                if ($b) { $totalBytes += $b }
            } else {
                $totalBytes += $m.Length
            }
        }
    }

    $results.Add([PSCustomObject]@{
        Categoria      = $Category
        Item           = $Item
        RutaPatron     = $Path
        RutasResueltas = $resolved            # array de rutas reales encontradas
        Existe         = $exists
        Tamano         = Format-Size $totalBytes
        Prioridad      = $Prioridad
        Nota           = $Nota
        Seleccionado   = $false
    }) | Out-Null
}

Write-Host "Escaneando sistema..." -ForegroundColor Cyan

# --- 1. Credenciales y llaves ---
Add-Finding "Credenciales" "Llaves SSH"        "$HOME\.ssh"                          "Critica" "Copiar carpeta completa (privada, publica, config, known_hosts)"
Add-Finding "Credenciales" "Config Git global" "$HOME\.gitconfig"                    "Alta"    "Incluye nombre/email/firmas configuradas"
Add-Finding "Credenciales" "Credenciales AWS"  "$HOME\.aws"                          "Alta"
Add-Finding "Credenciales" "Llaves GPG"        "$HOME\AppData\Roaming\gnupg"         "Alta"

# --- 2. Entorno de desarrollo ---
Add-Finding "Dev" "Perfil PowerShell (CurrentUser)" $PROFILE.CurrentUserAllHosts     "Alta"
Add-Finding "Dev" "Perfil PowerShell (AllUsers)"    $PROFILE.AllUsersAllHosts        "Media"
Add-Finding "Dev" "VS Code - settings.json"    "$HOME\AppData\Roaming\Code\User\settings.json" "Alta"
Add-Finding "Dev" "VS Code - keybindings.json" "$HOME\AppData\Roaming\Code\User\keybindings.json" "Media"
Add-Finding "Dev" "VS Code - snippets"         "$HOME\AppData\Roaming\Code\User\snippets" "Media"
Add-Finding "Dev" "Terminal Windows settings"  "$HOME\AppData\Local\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json" "Media"

# --- 3. Google Antigravity (CLI + IDE, comparten ~/.gemini) ---
Add-Finding "Antigravity" "Instrucciones globales (GEMINI.md)"     "$HOME\.gemini\GEMINI.md"                 "Alta"    "Reglas/persona global leidas en cada sesion"
Add-Finding "Antigravity" "Config Antigravity CLI (agy)"           "$HOME\.gemini\antigravity-cli\settings.json" "Alta"
Add-Finding "Antigravity" "Config Antigravity Desktop/IDE"         "$HOME\.gemini\antigravity"               "Alta"
Add-Finding "Antigravity" "Config general (config.json, proyectos)" "$HOME\.gemini\config"                  "Media"
Add-Finding "Antigravity" "Skills/plugins globales"                "$HOME\.gemini\skills"                    "Media"    "En proyectos individuales revisar tambien .agents/skills"
Add-Finding "Antigravity" "Carpeta completa ~/.gemini (respaldo total)" "$HOME\.gemini" "Alta" "Cubre CLI, IDE, MCP servers, skills e historial; respalda esta si prefieres no ir item por item"

# --- 4. Software de ingenieria ---
Add-Finding "Ingenieria" "RISA (config/licencia)"      "$HOME\AppData\Roaming\RISA Technologies" "Critica" "Verificar tipo de licencia (dongle/red/standalone)"
Add-Finding "Ingenieria" "ETABS/SAP2000 (CSI, config)" "$HOME\AppData\Roaming\Computers and Structures" "Critica" "Anotar numero de serie antes de formatear"
Add-Finding "Ingenieria" "BricsCAD (perfiles/config)"  "$HOME\AppData\Roaming\Bricsys"           "Alta"
Add-Finding "Ingenieria" "Advance Steel (config)"      "$HOME\AppData\Roaming\Autodesk"          "Alta"    "Revisar tambien licencia de red Autodesk (deactivate license)"
Add-Finding "Ingenieria" "Revit (config/plantillas)"   "$HOME\AppData\Roaming\Autodesk\Revit"    "Alta"
Add-Finding "Ingenieria" "Bluebeam Revu (perfiles, tool chest, stamps)" "$HOME\AppData\Roaming\Bluebeam Software\Revu\*" "Critica" "Incluye Profiles (.bpx), Tool Sets/toolboxes (.btx) y Stamps; mejor usar Bluebeam Administrator > Backup Settings si esta disponible"
Add-Finding "Ingenieria" "Licencias FLEXlm/otras (C:\)" "C:\FLEXlm"                              "Media"   "Revisar si existe; comun en software con licencia de red"

# --- 5. Navegadores ---
Add-Finding "Navegador" "Chrome - perfil"  "$HOME\AppData\Local\Google\Chrome\User Data\Default" "Media" "Mejor usar sync de cuenta Google que copiar carpeta"
Add-Finding "Navegador" "Edge - perfil"    "$HOME\AppData\Local\Microsoft\Edge\User Data\Default" "Baja"
Add-Finding "Navegador" "Firefox - perfil" "$HOME\AppData\Roaming\Mozilla\Firefox\Profiles"       "Media"

# --- 6. Nube ---
Add-Finding "Nube" "OneDrive"    "$HOME\OneDrive"      "Baja" "Ya sincronizado en la nube, verificar antes de formatear"
Add-Finding "Nube" "Nextcloud"   "$HOME\Nextcloud"     "Baja"

# --- 7. Escaneo opcional profundo en AppData ---
if ($IncludeAppDataScan) {
    Write-Host "Escaneo profundo de AppData en busca de carpetas de licencias..." -ForegroundColor Yellow
    foreach ($root in @("$HOME\AppData\Roaming", "$HOME\AppData\Local")) {
        Get-ChildItem $root -Directory -ErrorAction SilentlyContinue | Where-Object {
            $_.Name -match 'licen|activation|serial'
        } | ForEach-Object {
            Add-Finding "AppData (auto)" $_.Name $_.FullName "Media" "Detectado por escaneo automatico"
        }
    }
}

# ============== TUI: checklist interactivo ==============
function Show-Checklist {
    param([System.Collections.Generic.List[Object]]$Items)

    if ($Items.Count -eq 0) {
        Write-Host "No se encontro nada existente para respaldar." -ForegroundColor Yellow
        return $false
    }

    $cursor = 0
    $top = 0

    while ($true) {
        Clear-Host
        Write-Host "=== Selecciona que respaldar ===" -ForegroundColor Cyan
        Write-Host "Arriba/Abajo mover | Espacio marcar | A todo | N ninguno | Enter continuar | Q cancelar`n" -ForegroundColor DarkGray

        $pageSize = [Math]::Max(5, [Console]::WindowHeight - 8)
        if ($cursor -lt $top) { $top = $cursor }
        if ($cursor -ge $top + $pageSize) { $top = $cursor - $pageSize + 1 }

        $lastCat = $null
        for ($i = $top; $i -lt [Math]::Min($Items.Count, $top + $pageSize); $i++) {
            $it = $Items[$i]
            if ($it.Categoria -ne $lastCat) {
                Write-Host "-- $($it.Categoria) --" -ForegroundColor Yellow
                $lastCat = $it.Categoria
            }
            $marker = if ($it.Seleccionado) { "[x]" } else { "[ ]" }
            $texto = " $marker $($it.Item)  ($($it.Tamano), prioridad $($it.Prioridad))"
            if ($i -eq $cursor) {
                Write-Host ">$texto" -ForegroundColor Black -BackgroundColor White
            } else {
                Write-Host " $texto"
            }
        }

        $key = [Console]::ReadKey($true)
        switch ($key.Key) {
            'UpArrow'   { if ($cursor -gt 0) { $cursor-- } }
            'DownArrow' { if ($cursor -lt $Items.Count - 1) { $cursor++ } }
            'Spacebar'  { $Items[$cursor].Seleccionado = -not $Items[$cursor].Seleccionado }
            'A'         { foreach ($it in $Items) { $it.Seleccionado = $true } }
            'N'         { foreach ($it in $Items) { $it.Seleccionado = $false } }
            'Enter'     { return $true }
            'Q'         { return $false }
        }
    }
}

function Select-BackupFolder {
    param([string]$Default)
    Write-Host "`nDestino del respaldo. Por defecto: $Default" -ForegroundColor Cyan
    Write-Host "[Enter] usar por defecto | escribe una ruta | 'B' para explorador de carpetas" -ForegroundColor DarkGray
    $resp = Read-Host "Ruta"
    if ([string]::IsNullOrWhiteSpace($resp)) { return $Default }
    if ($resp -match '^[Bb]$') {
        Add-Type -AssemblyName System.Windows.Forms
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = "Selecciona carpeta destino del respaldo"
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dlg.SelectedPath }
        return $Default
    }
    return $resp
}

function Invoke-Backup {
    param([System.Collections.Generic.List[Object]]$Items, [string]$Dest)
    if (-not (Test-Path $Dest)) { New-Item -ItemType Directory -Path $Dest -Force | Out-Null }
    $toCopy = $Items | Where-Object { $_.Seleccionado -and $_.RutasResueltas.Count -gt 0 }
    Write-Host "`nRespaldando $($toCopy.Count) item(s) hacia $Dest ..." -ForegroundColor Cyan
    foreach ($r in $toCopy) {
        $destSub = Join-Path $Dest ($r.Categoria -replace '[\\/:*?"<>|]', '_')
        New-Item -ItemType Directory -Path $destSub -Force | Out-Null
        foreach ($rutaReal in $r.RutasResueltas) {
            try {
                Copy-Item -Path $rutaReal -Destination $destSub -Recurse -Force -ErrorAction Stop
                Write-Host "  Copiado: $($r.Item) <- $rutaReal" -ForegroundColor Green
            } catch {
                Write-Host "  Error copiando $($r.Item) ($rutaReal): $_" -ForegroundColor Red
            }
        }
    }
}

# --- Pre-seleccion por defecto: existentes con prioridad Critica/Alta ---
foreach ($r in $results) {
    if ($r.Existe -and $r.Prioridad -in @('Critica', 'Alta')) { $r.Seleccionado = $true }
}

$existentes = [System.Collections.Generic.List[Object]]($results | Where-Object { $_.Existe })
$continuar = Show-Checklist -Items $existentes

Clear-Host
if (-not $continuar) {
    Write-Host "Cancelado por el usuario. No se copio ni genero nada." -ForegroundColor Yellow
    return
}

$destino = $null
if (-not $ReportOnly) {
    $destino = Select-BackupFolder -Default $BackupDest
}

# --- Reporte Markdown ---
$md = New-Object System.Text.StringBuilder
[void]$md.AppendLine("# Reporte de respaldo pre-formateo")
[void]$md.AppendLine("Generado: $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
[void]$md.AppendLine("")
foreach ($cat in ($results | Select-Object -ExpandProperty Categoria -Unique)) {
    [void]$md.AppendLine("## $cat")
    [void]$md.AppendLine("")
    [void]$md.AppendLine("| Item | Existe | Seleccionado | Tamano | Prioridad | Ruta / Nota |")
    [void]$md.AppendLine("|---|---|---|---|---|---|")
    foreach ($r in ($results | Where-Object { $_.Categoria -eq $cat })) {
        $marcaExiste = if ($r.Existe) { "OK" } else { "-" }
        $marcaSel = if ($r.Seleccionado) { "Si" } else { "No" }
        $rutaONota = if ($r.RutaPatron) { "``$($r.RutaPatron)``" } else { $r.Nota }
        [void]$md.AppendLine("| $($r.Item) | $marcaExiste | $marcaSel | $($r.Tamano) | $($r.Prioridad) | $rutaONota |")
    }
    [void]$md.AppendLine("")
}
$md.ToString() | Out-File -FilePath $ReportPath -Encoding utf8

# --- Respaldo real ---
if (-not $ReportOnly) {
    Invoke-Backup -Items $existentes -Dest $destino
}

Write-Host "`nReporte guardado en: $ReportPath" -ForegroundColor Cyan
if (-not $ReportOnly) { Write-Host "Respaldo copiado en: $destino" -ForegroundColor Cyan }