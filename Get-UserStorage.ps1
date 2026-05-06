$user = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
$paths = (
    "C:\Users\$user\Documents",
    "C:\Users\$user\Downloads",
    "C:\Users\$user\Pictures",
    "C:\Users\$user\Videos",
    "C:\Users\$user\Music",
    "C:\Users\$user\Desktop"
)
foreach ($path in $paths) {
    if (Test-Path -Path $path) {
        $size = (Get-ChildItem -Path $path -Recurse | Measure-Object -Property Length -Sum).Sum
        $files = Get-ChildItem -Path $path -Recurse | Measure-Object | Select-Object -ExpandProperty Count
        $filetypes = Get-ChildItem -Path $path -Recurse | Group-Object -Property Extension | Select-Object Name, Count
        Write-Host "Size of $path: $size bytes"
        Write-Host "Number of files in $path: $files"
        Write-Host "File types in $path:"
        $filetypes | ForEach-Object { Write-Host "  $($_.Name): $($_.Count)" }
    } else {
        Write-Host "Path does not exist: $path"
    }
}