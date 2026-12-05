# Render selected PDF pages for score review with the Windows PDF renderer.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Pdf,
    [Parameter(Mandatory = $true)][string]$Output,
    [Parameter(Mandatory = $true)][ValidateRange(1, 2147483647)][int[]]$Page,
    [ValidateRange(400, 5000)][int]$Width = 2000
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType = WindowsRuntime]
$null = [Windows.Data.Pdf.PdfPageRenderOptions, Windows.Data.Pdf, ContentType = WindowsRuntime]
$null = [Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapEncoder, Windows.Graphics.Imaging, ContentType = WindowsRuntime]

$taskMethods = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1
}
$operationTask = $taskMethods | Where-Object {
    $_.IsGenericMethodDefinition -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
} | Select-Object -First 1
$actionTask = $taskMethods | Where-Object {
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction'
} | Select-Object -First 1
$asStream = [System.IO.WindowsRuntimeStreamExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsStreamForRead' -and $_.GetParameters().Count -eq 1
} | Select-Object -First 1

function Wait-Result($Operation, [type]$ResultType) {
    $task = $operationTask.MakeGenericMethod($ResultType).Invoke($null, @($Operation))
    return $task.GetAwaiter().GetResult()
}

$file = Get-Item -LiteralPath $Pdf
if ($file.PSIsContainer -or $file.Extension -ne '.pdf') {
    throw 'Choose a PDF file.'
}
$storageFile = Wait-Result ([Windows.Storage.StorageFile]::GetFileFromPathAsync($file.FullName)) ([Windows.Storage.StorageFile])
$document = Wait-Result ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync($storageFile)) ([Windows.Data.Pdf.PdfDocument])
$pages = @($Page | Sort-Object -Unique)
$outputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
foreach ($number in $pages) {
    if ($number -gt $document.PageCount) {
        throw "Page $number is outside this $($document.PageCount)-page PDF."
    }
    $filename = Join-Path $outputPath ('page-{0:D3}.png' -f $number)
    if (Test-Path -LiteralPath $filename) {
        throw "The rendered page already exists at $filename."
    }
}

$null = [IO.Directory]::CreateDirectory($outputPath)
$options = [Windows.Data.Pdf.PdfPageRenderOptions]::new()
$options.DestinationWidth = [uint32]$Width
$options.BitmapEncoderId = [Windows.Graphics.Imaging.BitmapEncoder]::PngEncoderId
foreach ($number in $pages) {
    $pdfPage = $document.GetPage($number - 1)
    $memory = [Windows.Storage.Streams.InMemoryRandomAccessStream]::new()
    try {
        $action = $pdfPage.RenderToStreamAsync($memory, $options)
        $task = $actionTask.Invoke($null, @($action))
        $null = $task.GetAwaiter().GetResult()
        $image = $asStream.Invoke($null, @($memory.GetInputStreamAt(0)))
        try {
            $filename = Join-Path $outputPath ('page-{0:D3}.png' -f $number)
            $outputFile = [IO.File]::Open($filename, [IO.FileMode]::CreateNew)
            try {
                $image.CopyTo($outputFile)
            } finally {
                $outputFile.Dispose()
            }
            Write-Output $filename
        } finally {
            $image.Dispose()
        }
    } finally {
        $memory.Dispose()
        $pdfPage.Dispose()
    }
}
