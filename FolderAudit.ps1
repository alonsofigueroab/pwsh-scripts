# Solicitar al usuario que ingrese la ruta a auditar
$path = Read-Host "Enter the path to audit"

# Verificar que la ruta existe antes de intentar auditarla
if (Test-Path $path) {
    # Si la ruta existe, proceder con la auditoría
    Write-Host "Auditing size and files for $path"

    # Calcular el tamaño total de los archivos en la ruta
    $size = (Get-ChildItem -Path $path -Recurse -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
    # Contar el número total de archivos en la ruta
    $fileCount = (Get-ChildItem -Path $path -Recurse -ErrorAction SilentlyContinue | Measure-Object).Count

    # Mostrar los resultados de la auditoría
    if ($size -lt 1GB) {
        # Si el tamaño es menor a 1 GB, mostrarlo en MB
        Write-Host "Total Size: $($size / 1MB) MB"
    } else {
        # Si el tamaño es mayor o igual a 1 GB, mostrarlo en GB
        Write-Host "Total Size: $($size / 1GB) GB"
    }
    
    # Mostrar el número total de archivos
    Write-Host "Total Files: $fileCount"
} else {
    # Si la ruta no existe, mostrar un mensaje de error
    Write-Host "The path '$path' does not exist. Please enter a valid path."
}