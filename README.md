# Herramientas de Auditoria y Optimizacion (PowerShell)

Coleccion de scripts PowerShell disenados para automatizar la auditoria, respaldo y optimizacion de sistemas Windows.

## Scripts disponibles

| Script | Version | Proposito | Ejecucion recomendada |
|--------|---------|-----------|------------------------|
| **WS_Audit.ps1** | - | Auditoria tecnica detallada (BIOS, RAM, TPM, Red) para informes de soporte. | `.\WS_Audit.ps1` |
| **Backup-ScanReport.ps1** | - | Escaneo y respaldo TUI de credenciales, licencias y perfiles antes de formatear. | `.\Backup-ScanReport.ps1` |
| **Optimization_TUI.ps1** | - | Menu interactivo para limpieza de bloatware, telemetria y temporales. | `.\Optimization_TUI.ps1` |
| **Autodesk-Cleaner.ps1** | 1.1.0 | TUI para desinstalar/limpiar residuos de Autodesk con respaldo .reg, log y discriminacion FLEXnet (`adskflex*`). | `.\Autodesk-Cleaner.ps1` (Terminal elevada) |

## Requisitos generales

- PowerShell 5.1 o superior.
- Ejecucion como Administrador (recomendado para todas las funciones).
- Permisos de ejecucion de scripts: `Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope Process`

## Notas de Autodesk-Cleaner.ps1 (v1.1.0)

- `DryRun` esta activado por defecto y en simulacion no crea carpetas/logs ni modifica el sistema.
- Antes de eliminar claves de registro exporta respaldo `.reg`; si el respaldo falla, no elimina la clave.
- La limpieza de TEMP se limita a entradas relacionadas con Autodesk/Adsk/AdODIS (no borra todo `$env:TEMP`).
- La deteccion de desinstalacion incluye HKCU/HKLM, prefiere `QuietUninstallString` y excluye `SystemComponent = 1`.
- Para `irm | iex` no hay auto-elevacion: abre primero una consola de PowerShell elevada.

## Licencia

Este proyecto esta bajo la Licencia MIT.
