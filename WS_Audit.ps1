# ==============================================================================
# SCRIPT DE AUDITORÍA TÉCNICA - SERVICIOS INFORMÁTICOS
# ==============================================================================
# Propósito: Registrar estado de hardware, software y licencias pre/post servicio.
# Salida: Archivo de texto plano en C:\IT_Registros
# ==============================================================================

# 1. Configuración de privilegios y entorno
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")) {
    Write-Warning "Este script requiere privilegios de Administrador para extraer la clave de la BIOS."
    break
}

# 2. Definición de rutas y nombres
$DirectorioLogs = "C:\IT_Registros"
if (!(Test-Path -Path $DirectorioLogs)) { 
    New-Item -ItemType Directory -Force -Path $DirectorioLogs | Out-Null 
}

$FechaActual = Get-Date -Format "yyyy-MM-dd_HHmm"
Write-Host "--- INICIANDO SISTEMA DE AUDITORÍA ---" -ForegroundColor Cyan
$Fase = Read-Host "Ingrese la fase del servicio (PREVIO / POSTERIOR)"
$Fase = $Fase.ToUpper()

$NombreEquipo = $env:COMPUTERNAME
$ArchivoLog = "$DirectorioLogs\Reporte_${Fase}_${NombreEquipo}_${FechaActual}.txt"

# 3. Función para escribir en consola y archivo simultáneamente
function Write-Log {
    param([string]$Message)
    $Message | Out-File -FilePath $ArchivoLog -Append -Encoding utf8
    Write-Host $Message
}

# 4. Recopilación de Datos
Write-Log "======================================================================"
Write-Log "        INFORME TÉCNICO DE ESTADO DE EQUIPO COMPUTACIONAL             "
Write-Log "======================================================================"
Write-Log "FECHA Y HORA    : $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss')"
Write-Log "FASE DE SERVICIO: $Fase"
Write-Log "ID DE EQUIPO    : $NombreEquipo"
Write-Log "======================================================================"
Write-Log ""

# --- INFORMACIÓN DEL SISTEMA ---
Write-Log "[+] INFORMACIÓN DEL SISTEMA"
$OS = Get-CimInstance Win32_OperatingSystem
$CS = Get-CimInstance Win32_ComputerSystem
$CPU = Get-CimInstance Win32_Processor
Write-Log "Sistema Operativo : $($OS.Caption) ($($OS.OSArchitecture))"
Write-Log "Versión/Build     : $($OS.Version)"
Write-Log "Procesador        : $($CPU.Name)"
Write-Log "Memoria RAM       : $([math]::Round($CS.TotalPhysicalMemory / 1GB, 2)) GB"
Write-Log ""

# --- ALMACENAMIENTO ---
Write-Log "[+] ESTADO DE ALMACENAMIENTO"
$Disks = Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3"
foreach ($Disk in $Disks) {
    $Size = [math]::Round($Disk.Size / 1GB, 2)
    $Free = [math]::Round($Disk.FreeSpace / 1GB, 2)
    $Percent = [math]::Round(($Free / $Size) * 100, 2)
    Write-Log "Unidad $($Disk.DeviceID) ($($Disk.VolumeName)) -> Total: $Size GB | Libre: $Free GB ($Percent%)"
}
Write-Log ""

# --- LICENCIA Y ACTIVACIÓN (CRÍTICO) ---
Write-Log "[+] LICENCIA Y ACTIVACIÓN"
try {
    $ClaveOEM = (Get-CimInstance -ClassName SoftwareLicensingService).OA3xOriginalProductKey
    if ($ClaveOEM) {
        Write-Log "Clave de Producto (BIOS/UEFI): $ClaveOEM"
        Write-Log "NOTA TÉCNICA: Si es Win8 y desea Win10, verifique registro digital previo."
    } else {
        Write-Log "Clave de Producto (BIOS/UEFI): No detectada en placa base (Posible ensamble manual o Retail)."
    }
} catch {
    Write-Log "Error al intentar acceder a la clave de la BIOS."
}

$LicenseStatus = Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey is not null" | Select-Object -First 1
Write-Log "Estado de Activación Actual : $($LicenseStatus.Description)"
Write-Log "ID Parcial de Clave Activa  : $($LicenseStatus.PartialProductKey)"
Write-Log ""

# --- NOTAS DEL TÉCNICO ---
Write-Log "['+'] OBSERVACIONES ADICIONALES"
$Notas = Read-Host "Ingrese observaciones manuales (o presione Enter para omitir)"
if ($Notas) { Write-Log "Notas: $Notas" }
Write-Log ""

Write-Log "======================================================================"
Write-Log "        FIN DEL REPORTE - ARCHIVO GENERADO EN $ArchivoLog             "
Write-Log "======================================================================"

Write-Host "`nReporte guardado exitosamente." -ForegroundColor Green