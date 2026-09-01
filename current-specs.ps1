# Obtener información general del sistema y CPU
$cpu = Get-CimInstance Win32_Processor
$os = Get-CimInstance Win32_OperatingSystem
$system = Get-CimInstance Win32_ComputerSystem
$gpu = Get-CimInstance Win32_VideoController

[PSCustomObject]@{
    "OS"              = $os.Caption.Trim()
    "Version"         = $os.Version
    "CPU"             = $cpu.Name.Trim()
    "Cores/Threads"   = "$($cpu.NumberOfCores) Cores / $($cpu.NumberOfLogicalProcessors) Threads"
    "Total RAM"       = "$([math]::Round($system.TotalPhysicalMemory / 1GB, 2)) GB"
    "GPU(s)"          = ($gpu.Name -join ", ")
} | Format-List

Write-Host "`n--- DISCOS FÍSICOS Y PARTICIONAMIENTO ---" -ForegroundColor Cyan
$disks = Get-CimInstance Win32_DiskDrive
foreach ($disk in $disks) {
    $sizeGB = [math]::Round($disk.Size / 1GB, 2)
    [PSCustomObject]@{
        "Modelo"      = $disk.Model.Trim()
        "Tipo"        = $disk.InterfaceType
        "Tamaño"      = "$sizeGB GB"
        "Particiones" = $disk.Partitions
    }
}

Write-Host "`n--- PARTICIONES DETALLADAS POR UNIDAD ---" -ForegroundColor Cyan
Get-CimInstance Win32_DiskPartition | Select-Object DeviceID, Name, @{Name="Size(GB)";Expression={[math]::Round($_.Size / 1GB, 2)}}, Type, Bootable, PrimaryPartition | Format-Table -AutoSize

Write-Host "`n--- VOLÚMENES Y LETRAS ASIGNADAS ---" -ForegroundColor Cyan
Get-CimInstance Win32_Volume | Where-Object { $_.DriveLetter -ne $null } | Select-Object DriveLetter, Label, @{Name="Total(GB)";Expression={[math]::Round($_.Capacity / 1GB, 2)}}, @{Name="Free(GB)";Expression={[math]::Round($_.FreeSpace / 1GB, 2)}} | Format-Table -AutoSize