<#
.SYNOPSIS
TUI interactivo para la limpieza y optimización del sistema operativo.
#>

$global:reporte = @()

function Registrar-Evento {
    param(
        [string]$Tarea,
        [string]$Estado,
        [string]$Detalle
    )
    $global:reporte += [PSCustomObject]@{
        Tarea   = $Tarea
        Estado  = $Estado
        Detalle = $Detalle
    }
}

function Ejecutar-PuntoRestauracion {
    Write-Host "`n[*] Creando punto de restauración..." -ForegroundColor Cyan
    try {
        Enable-ComputerRestore -Drive "C:\" -ErrorAction Stop
        Checkpoint-Computer -Description "Pre-Optimizacion-TUI" -RestorePointType "MODIFY_SETTINGS" -ErrorAction Stop
        Registrar-Evento "Punto de Restauración" "Success" "Punto 'Pre-Optimizacion-TUI' creado exitosamente."
        Write-Host "[+] Completado." -ForegroundColor Green
    } catch {
        Registrar-Evento "Punto de Restauración" "Error" $_.Exception.Message
        Write-Host "[-] Fallo: $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Ejecutar-LimpiezaUWP {
    Write-Host "`n[*] Desinstalando bloatware UWP..." -ForegroundColor Cyan
    $bloatware = @(
        "*BingNews*", "*GetHelp*", "*Getstarted*", "*Microsoft3DViewer*",
        "*MicrosoftOfficeHub*", "*MicrosoftSolitaireCollection*", "*NetworkSpeedTest*",
        "*News*", "*Sway*", "*Todos*", "*WindowsFeedbackHub*", "*ZuneVideo*",
        "*ZuneMusic*", "*People*", "*YourPhone*"
    )
    
    $erroresTotales = 0
    foreach ($app in $bloatware) {
        try {
            $paqueteActual = Get-AppxPackage -Name $app -ErrorAction SilentlyContinue
            if ($paqueteActual) {$paqueteActual | Remove-AppxPackage -ErrorAction Stop
            }
            
            $paqueteProvisionado = Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object DisplayName -like $app
            if ($paqueteProvisionado) {$paqueteProvisionado | Remove-AppxProvisionedPackage -Online -ErrorAction Stop
            }
        } catch {
            $erroresTotales++
        }
    }

    if ($erroresTotales -eq 0) {
        Registrar-Evento "Eliminar Bloatware UWP" "Success" "Todos los paquetes objetivo fueron procesados correctamente."
        Write-Host "[+] Completado." -ForegroundColor Green
    } else {
        Registrar-Evento "Eliminar Bloatware UWP" "Warning" "Se encontraron $erroresTotales advertencias (paquetes inexistentes o bloqueados por el sistema)."
        Write-Host "[!] Completado con advertencias (ver reporte)." -ForegroundColor Yellow
    }
}

function Ejecutar-DeshabilitarTelemetria {
    Write-Host "`n[*] Deshabilitando servicios de telemetría..." -ForegroundColor Cyan
    $services = @("DiagTrack", "dmwappushservice")
    $errores = 0

    foreach ($service in $services) {
        try {
            $svc = Get-Service -Name $service -ErrorAction SilentlyContinue
            if ($svc) {
                Stop-Service -Name $service -Force -ErrorAction Stop
                Set-Service -Name $service -StartupType Disabled -ErrorAction Stop
            }
        } catch {
            $errores++
            Registrar-Evento "Deshabilitar Telemetría ($service)" "Error" $_.Exception.Message
        }
    }

    if ($errores -eq 0) {
        Registrar-Evento "Deshabilitar Telemetría" "Success" "Servicios de recolección de datos detenidos y deshabilitados."
        Write-Host "[+] Completado." -ForegroundColor Green
    } else {
        Write-Host "[-] Fallo parcial en la desactivación de servicios." -ForegroundColor Red
    }
}

function Ejecutar-LimpiezaResidual {
    Write-Host "`n[*] Ejecutando limpieza profunda de componentes..." -ForegroundColor Cyan
    try {
        # Ejecuta DISM de forma silenciosa esperando el código de salida
        $procesoDISM = Start-Process -FilePath "DISM.exe" -ArgumentList "/Online /Cleanup-Image /StartComponentCleanup /ResetBase" -Wait -NoNewWindow -PassThru
        
        if ($procesoDISM.ExitCode -eq 0 -or$procesoDISM.ExitCode -eq 3010) {
            Remove-Item -Path "C:\Windows\Temp\*" -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -Path "$env:LOCALAPPDATA\Temp\*" -Recurse -Force -ErrorAction SilentlyContinue
            Registrar-Evento "Limpieza Residual" "Success" "Almacén de componentes (DISM) y archivos temporales purgados."
            Write-Host "[+] Completado." -ForegroundColor Green
        } else {
            throw "DISM finalizó con código de error: $($procesoDISM.ExitCode)"
        }
    } catch {
        Registrar-Evento "Limpieza Residual" "Error" $_.Exception.Message
        Write-Host "[-] Fallo: $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Mostrar-Menu {
    $salir =$false
    while (-not $salir) {
        Clear-Host
        Write-Host "=================================================" -ForegroundColor DarkGray
        Write-Host "      TUI: OPTIMIZACIÓN DE ENTORNO WINDOWS       " -ForegroundColor White
        Write-Host "=================================================" -ForegroundColor DarkGray
        Write-Host "[1] Crear Punto de Restauración de Seguridad"
        Write-Host "[2] Eliminar Bloatware UWP (Aplicaciones Nativas)"
        Write-Host "[3] Deshabilitar Telemetría y Rastreo"
        Write-Host "[4] Purgar Componentes Residuales y Caché (DISM)"
        Write-Host "[5] Ejecutar Secuencia Completa (1 a 4)"
        Write-Host "[0] Finalizar y Generar Reporte"
        Write-Host "=================================================" -ForegroundColor DarkGray
        
        $seleccion = Read-Host "`nSeleccione el número de la tarea a ejecutar"
        
        switch ($seleccion) {
            '1' { Ejecutar-PuntoRestauracion; Pause }
            '2' { Ejecutar-LimpiezaUWP; Pause }
            '3' { Ejecutar-DeshabilitarTelemetria; Pause }
            '4' { Ejecutar-LimpiezaResidual; Pause }
            '5' { 
                Ejecutar-PuntoRestauracion
                Ejecutar-LimpiezaUWP
                Ejecutar-DeshabilitarTelemetria
                Ejecutar-LimpiezaResidual
                Pause
            }
            '0' { $salir = $true }
            default { Write-Host "`nEntrada no válida. Intente nuevamente." -ForegroundColor Red; Start-Sleep -Seconds 1 }
        }
    }
}

# 1. Iniciar la interfaz TUI
Mostrar-Menu

# 2. Renderizar y exportar el reporte
Clear-Host
Write-Host "=================================================" -ForegroundColor DarkGray
Write-Host "             REPORTE DE EJECUCIÓN                " -ForegroundColor White
Write-Host "=================================================" -ForegroundColor DarkGray

if ($global:reporte.Count -gt 0) {
    # Imprimir en consola de manera estructurada
    $global:reporte | Format-Table -Property Tarea, Estado, Detalle -Wrap -AutoSize
    
    # Exportar el reporte al escritorio en formato de texto enriquecido/legible
    $rutaArchivo = "$env:USERPROFILE\Desktop\Reporte_Optimizacion_$(Get-Date -Format 'yyyyMMdd_HHmm').txt"
    $global:reporte | Format-List | Out-File -FilePath $rutaArchivo -Encoding UTF8
    Write-Host "`nSe ha guardado un registro detallado en: $rutaArchivo" -ForegroundColor DarkCyan
} else {
    Write-Host "`nEl script finalizó sin ejecutar tareas de modificación." -ForegroundColor Yellow
}
Write-Host "=================================================" -ForegroundColor DarkGray