<#
.SYNOPSIS
    Escanea el sistema Windows en busca de configuraciones, credenciales, licencias
    y datos de usuario potencialmente sujetos a respaldo antes de formatear.

.DESCRIPTION
    No copia ni mueve nada. Solo INSPECCIONA rutas conocidas, reporta si existen,
    su tamaño aproximado y una prioridad sugerida, y genera un resumen en Markdown.

.NOTAS
    - Ejecutar en PowerShell (no requiere admin para la mayoría de las rutas,
      pero algunas claves de registro / licencias de red sí lo requieren).
    - Pensado para perfil de ingeniería: SSH, Git, VS Code, PowerShell profiles,
      software CAD/estructural (RISA, ETABS, SAP2000, BricsCAD, Revit, Advance Steel),
      Nextcloud/OneDrive, licencias, drivers de impresora/plotter, Wi-Fi.
#>

[CmdletBinding()]
param(
    [string]$ReportPath = "$HOME\Desktop\Reporte-Respaldo-$(Get-Date -Format 'yyyyMMdd-HHmm').md",
    [switch]$IncludeAppDataScan  # escaneo más profundo (más lento) de AppData buscando carpetas de licencias
)

$ErrorActionPreference = 'SilentlyContinue'
$results = New-Object System.Collections.Generic.List[Object]

function Add-Finding {
    param(
        [string]$Category,
        [string]$Item,
        [string]$Path,
        [string]$Prioridad = "Media",
        [string]$Nota = ""
    )
    $exists = $false
    $sizeStr = "-"
    if ($Path -and (Test-Path $Path)) {
        $exists = $true
        try {
            $item = Get-Item $Path -Force
            if ($item.PSIsContainer) {
                $bytes = (Get-ChildItem $Path -Recurse -Force -ErrorAction SilentlyContinue |
                          Measure-Object -Property Length -Sum).Sum
            } else {
                $bytes = $item.Length
            }
            if ($bytes -ge 1GB) { $sizeStr = "{0:N2} GB" -f ($bytes/1GB) }
            elseif ($bytes -ge 1MB) { $sizeStr = "{0:N1} MB" -f ($bytes/1MB) }
            elseif ($bytes -ge 1KB) { $sizeStr = "{0:N0} KB" -f ($bytes/1KB) }
            else { $sizeStr = "$bytes B" }
        } catch { $sizeStr = "?" }
    }
    $results.Add([PSCustomObject]@{
        Categoria = $Category
        Item      = $Item
        Ruta      = $Path
        Existe    = $exists
        Tamano    = $sizeStr
        Prioridad = $Prioridad
        Nota      = $Nota
    }) | Out-Null
}

Write-Host "Escaneando sistema... esto puede tardar unos segundos." -ForegroundColor Cyan

# --- 1. Credenciales y llaves ---
Add-Finding "Credenciales" "Llaves SSH"        "$HOME\.ssh"                          "Crítica" "Copiar carpeta completa (privada, pública, config, known_hosts)"
Add-Finding "Credenciales" "Config Git global" "$HOME\.gitconfig"                    "Alta"    "Incluye nombre/email/firmas configuradas"
Add-Finding "Credenciales" "Credenciales AWS"  "$HOME\.aws"                          "Alta"
Add-Finding "Credenciales" "Llaves GPG"        "$HOME\AppData\Roaming\gnupg"         "Alta"
Add-Finding "Credenciales" "Wi-Fi guardadas"   ""                                     "Media"   "No hay carpeta; usar 'netsh wlan export profile' para exportarlas (ver script aparte)"

# --- 2. Configuración de entorno de desarrollo ---
Add-Finding "Dev" "Perfil PowerShell (CurrentUser)" $PROFILE.CurrentUserAllHosts     "Alta"
Add-Finding "Dev" "Perfil PowerShell (AllUsers)"    $PROFILE.AllUsersAllHosts        "Media"
Add-Finding "Dev" "VS Code - settings.json"    "$HOME\AppData\Roaming\Code\User\settings.json" "Alta"
Add-Finding "Dev" "VS Code - keybindings.json" "$HOME\AppData\Roaming\Code\User\keybindings.json" "Media"
Add-Finding "Dev" "VS Code - snippets"         "$HOME\AppData\Roaming\Code\User\snippets" "Media"
Add-Finding "Dev" "Extensiones VS Code (lista)" "$HOME\.vscode\extensions"           "Media"   "Mejor exportar lista con 'code --list-extensions' que copiar la carpeta"
Add-Finding "Dev" "Terminal Windows settings"  "$HOME\AppData\Local\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json" "Media"
Add-Finding "Dev" "Repos Git locales (Documents)" "$HOME\Documents" "Media" "Revisar manualmente si hay repos no subidos a GitHub"

# --- 3. Software de ingeniería (rutas típicas de config/licencias) ---
Add-Finding "Ingeniería" "RISA (config/licencia)"      "$HOME\AppData\Roaming\RISA Technologies" "Crítica" "Verificar tipo de licencia (dongle/red/standalone)"
Add-Finding "Ingeniería" "ETABS/SAP2000 (CSI, config)" "$HOME\AppData\Roaming\Computers and Structures" "Crítica" "Anotar número de serie antes de formatear"
Add-Finding "Ingeniería" "BricsCAD (perfiles/config)"  "$HOME\AppData\Roaming\Bricsys"           "Alta"
Add-Finding "Ingeniería" "Advance Steel (config)"      "$HOME\AppData\Roaming\Autodesk"          "Alta"    "Revisar también licencia de red Autodesk (deactivate license)"
Add-Finding "Ingeniería" "Revit (config/plantillas)"   "$HOME\AppData\Roaming\Autodesk\Revit"    "Alta"
Add-Finding "Ingeniería" "Licencias FLEXlm/otras (C:\)" "C:\FLEXlm"                              "Media"   "Revisar si existe; común en software con licencia de red"

# --- 4. Navegadores (perfiles, no contraseñas) ---
Add-Finding "Navegador" "Chrome - perfil"  "$HOME\AppData\Local\Google\Chrome\User Data\Default" "Media" "Mejor usar sync de cuenta Google que copiar carpeta"
Add-Finding "Navegador" "Edge - perfil"    "$HOME\AppData\Local\Microsoft\Edge\User Data\Default" "Baja"
Add-Finding "Navegador" "Firefox - perfil" "$HOME\AppData\Roaming\Mozilla\Firefox\Profiles"       "Media"

# --- 5. Sincronización / nube ---
Add-Finding "Nube" "OneDrive"    "$HOME\OneDrive"      "Baja" "Ya sincronizado en la nube, verificar antes de formatear"
Add-Finding "Nube" "Nextcloud"   "$HOME\Nextcloud"     "Baja"

# --- 6. Sistema ---
Add-Finding "Sistema" "Licencia de Windows (product key)" "" "Alta" "Ejecutar: (Get-WmiObject -query 'select * from SoftwareLicensingService').OA3xOriginalProductKey"
Add-Finding "Sistema" "Lista de programas instalados"      "" "Media" "Ejecutar: Get-ItemProperty HKLM:\Software\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\* | Select DisplayName,DisplayVersion"
Add-Finding "Sistema" "Impresoras/Plotters configurados"   "" "Media" "Ejecutar: Get-Printer"
Add-Finding "Sistema" "Unidades de red mapeadas"           "" "Media" "Ejecutar: Get-SmbMapping"
Add-Finding "Sistema" "Variables de entorno personalizadas" "" "Media" "Ejecutar: [Environment]::GetEnvironmentVariables('User')"

# --- 7. Escaneo opcional más profundo de AppData buscando carpetas relacionadas a "licen" ---
if ($IncludeAppDataScan) {
    Write-Host "Escaneo profundo de AppData en busca de carpetas de licencias..." -ForegroundColor Yellow
    $roots = @("$HOME\AppData\Roaming", "$HOME\AppData\Local")
    foreach ($root in $roots) {
        Get-ChildItem $root -Directory -ErrorAction SilentlyContinue | Where-Object {
            $_.Name -match 'licen|activation|serial'
        } | ForEach-Object {
            Add-Finding "AppData (auto)" $_.Name $_.FullName "Media" "Detectado por escaneo automático"
        }
    }
}

# --- Generar reporte ---
$totalCrit = ($results | Where-Object { $_.Existe -and $_.Prioridad -eq 'Crítica' }).Count
$totalAlta = ($results | Where-Object { $_.Existe -and $_.Prioridad -eq 'Alta' }).Count

$md = New-Object System.Text.StringBuilder
[void]$md.AppendLine("# Reporte de respaldo pre-formateo")
[void]$md.AppendLine("Generado: $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
[void]$md.AppendLine("")
[void]$md.AppendLine("Encontrados: **$totalCrit crítico(s)**, **$totalAlta de prioridad alta**.")
[void]$md.AppendLine("")

foreach ($cat in ($results | Select-Object -ExpandProperty Categoria -Unique)) {
    [void]$md.AppendLine("## $cat")
    [void]$md.AppendLine("")
    [void]$md.AppendLine("| Item | Existe | Tamaño | Prioridad | Ruta / Acción |")
    [void]$md.AppendLine("|---|---|---|---|---|")
    foreach ($r in ($results | Where-Object { $_.Categoria -eq $cat })) {
        $marca = if ($r.Existe) { "✅" } else { "—" }
        $rutaONota = if ($r.Ruta) { "``$($r.Ruta)``" } else { $r.Nota }
        [void]$md.AppendLine("| $($r.Item) | $marca | $($r.Tamano) | $($r.Prioridad) | $rutaONota |")
    }
    [void]$md.AppendLine("")
}

$md.ToString() | Out-File -FilePath $ReportPath -Encoding utf8

# --- Resumen en consola ---
Write-Host "`n=== RESUMEN ===" -ForegroundColor Green
$results | Where-Object { $_.Existe } | Sort-Object @{Expression={
    switch ($_.Prioridad) {"Crítica"{0}"Alta"{1}"Media"{2}default{3}}
}}, Categoria | Format-Table Categoria, Item, Tamano, Prioridad -AutoSize

Write-Host "`nReporte completo guardado en:" -ForegroundColor Cyan
Write-Host $ReportPath -ForegroundColor White
Write-Host "`nItems no encontrados en tu sistema no aparecen marcados, pero quedan listados en el .md como referencia de qué revisar manualmente." -ForegroundColor DarkGray
