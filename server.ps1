param(
  [int]$Port = 0,
  [switch]$NoBrowser
)

$Build = 'v6'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path

$mime = @{
  '.html'='text/html; charset=utf-8'
  '.js'='text/javascript; charset=utf-8'
  '.css'='text/css; charset=utf-8'
  '.json'='application/json; charset=utf-8'
  '.png'='image/png'
  '.jpg'='image/jpeg'
  '.jpeg'='image/jpeg'
  '.svg'='image/svg+xml'
  '.txt'='text/plain; charset=utf-8'
}

function Clean-Serial($v) {
  if($null -eq $v){ return '' }
  $s = [string]$v
  if([string]::IsNullOrWhiteSpace($s)){ return '' }
  $bad = @('SYSTEM SERIAL NUMBER','TO BE FILLED BY O.E.M.','TO BE FILLED BY OEM','DEFAULT STRING','UNKNOWN','NONE','N/A','NA','NOT SPECIFIED','NOT AVAILABLE','SERIAL')
  foreach($b in $bad){ if($s.Trim().ToUpperInvariant() -eq $b){ return '' } }
  return $s.Trim()
}

function Send($ctx,[int]$code,[string]$type,[byte[]]$bytes) {
  $ctx.Response.StatusCode = $code
  $ctx.Response.ContentType = $type
  $ctx.Response.Headers.Add('Cache-Control','no-store, no-cache, must-revalidate')
  $ctx.Response.ContentLength64 = $bytes.Length
  $ctx.Response.OutputStream.Write($bytes,0,$bytes.Length)
  $ctx.Response.OutputStream.Close()
}

function Json($ctx,$obj) {
  $bytes = [Text.Encoding]::UTF8.GetBytes(($obj | ConvertTo-Json -Compress -Depth 8))
  Send $ctx 200 $mime['.json'] $bytes
}

function Get-BatteryInfo {
  $batt = $null
  try { $batt = Get-CimInstance Win32_Battery -ErrorAction Stop | Select-Object -First 1 } catch {}
  if(-not $batt) {
    return [ordered]@{
      'Battery Present' = $false
      'Battery Charge %' = 0
      'Battery State' = ''
    }
  }
  $bstate = switch([int]$batt.BatteryStatus) {
    1 {'Discharging'}
    2 {'AC / Charging'}
    3 {'Fully Charged'}
    4 {'Low'}
    5 {'Critical'}
    6 {'Charging'}
    7 {'Charging / High'}
    8 {'Charging / Low'}
    9 {'Charging / Critical'}
    default {'Unknown'}
  }
  return [ordered]@{
    'Battery Present' = $true
    'Battery Charge %' = [int]$batt.EstimatedChargeRemaining
    'Battery State' = $bstate
  }
}

function Get-LiveMetrics {
  $errors = New-Object System.Collections.Generic.List[string]
  $cpuVal = $null
  $cpuSource = ''

  # 1) WMI/CIM processor load. This is available on essentially all Windows desktop editions.
  try {
    $processors = Get-CimInstance Win32_Processor -ErrorAction Stop
    $vals = @($processors | ForEach-Object { if($null -ne $_.LoadPercentage){ [double]$_.LoadPercentage } })
    if($vals.Count -gt 0) {
      $cpuVal = [math]::Round((($vals | Measure-Object -Average).Average),0)
      $cpuSource = 'Win32_Processor.LoadPercentage'
    }
  } catch { $errors.Add('Win32_Processor: ' + $_.Exception.Message) }

  # 2) Formatted performance class fallback.
  if($null -eq $cpuVal) {
    try {
      $perf = Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction Stop
      if($perf -and $null -ne $perf.PercentProcessorTime) {
        $cpuVal = [math]::Round([double]$perf.PercentProcessorTime,0)
        $cpuSource = 'Win32_PerfFormattedData_PerfOS_Processor'
      }
    } catch { $errors.Add('PerfOS: ' + $_.Exception.Message) }
  }

  # 3) PerformanceCounter .NET fallback. Avoids localized Get-Counter path parsing when possible.
  if($null -eq $cpuVal) {
    try {
      $pc = New-Object System.Diagnostics.PerformanceCounter('Processor','% Processor Time','_Total',$true)
      [void]$pc.NextValue()
      Start-Sleep -Milliseconds 180
      $sample = $pc.NextValue()
      $pc.Close(); $pc.Dispose()
      if($null -ne $sample) {
        $cpuVal = [math]::Round([double]$sample,0)
        $cpuSource = '.NET PerformanceCounter'
      }
    } catch { $errors.Add('PerformanceCounter: ' + $_.Exception.Message) }
  }

  # Memory: use Win32_OperatingSystem first because it exposes both total and *current* free RAM.
  $totalGB = $null
  $freeGB = $null
  $usedGB = $null
  $memPct = $null
  $memSource = ''
  try {
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop | Select-Object -First 1
    if($os -and $null -ne $os.TotalVisibleMemorySize -and $null -ne $os.FreePhysicalMemory) {
      $totalGB = [math]::Round(([double]$os.TotalVisibleMemorySize * 1KB) / 1GB, 2)
      $freeGB  = [math]::Round(([double]$os.FreePhysicalMemory * 1KB) / 1GB, 2)
      if($totalGB -gt 0) {
        $usedGB = [math]::Max(0, [math]::Round($totalGB - $freeGB, 2))
        $memPct = [math]::Round(($usedGB / $totalGB) * 100, 0)
        $memSource = 'Win32_OperatingSystem'
      }
    }
  } catch { $errors.Add('Win32_OperatingSystem: ' + $_.Exception.Message) }

  # Fallback for total memory if OS total is unavailable; current free RAM is still required for usage.
  if($null -eq $totalGB -or $totalGB -le 0) {
    try {
      $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop | Select-Object -First 1
      if($cs -and $cs.TotalPhysicalMemory) {
        $totalGB = [math]::Round([double]$cs.TotalPhysicalMemory / 1GB, 2)
      }
    } catch { $errors.Add('Win32_ComputerSystem memory: ' + $_.Exception.Message) }
  }

  # Last-resort free-RAM value from the Memory performance class.
  if(($null -eq $freeGB) -and ($null -ne $totalGB) -and $totalGB -gt 0) {
    try {
      $memPerf = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory -ErrorAction Stop | Select-Object -First 1
      if($memPerf -and $null -ne $memPerf.AvailableBytes) {
        $freeGB = [math]::Round([double]$memPerf.AvailableBytes / 1GB, 2)
        $usedGB = [math]::Max(0,[math]::Round($totalGB-$freeGB,2))
        $memPct = [math]::Round(($usedGB/$totalGB)*100,0)
        $memSource = 'Win32_PerfFormattedData_PerfOS_Memory'
      }
    } catch { $errors.Add('PerfOS Memory: ' + $_.Exception.Message) }
  }

  $battery = Get-BatteryInfo
  return [ordered]@{
    'CPU Load %' = $cpuVal
    'CPU Source' = $cpuSource
    'Memory Used GB' = $usedGB
    'Memory Free GB' = $freeGB
    'Memory Total GB' = $totalGB
    'Memory Usage %' = $memPct
    'Memory Source' = $memSource
    'Battery Present' = $battery['Battery Present']
    'Battery Charge %' = $battery['Battery Charge %']
    'Battery State' = $battery['Battery State']
    'Metric Errors' = @($errors)
    'Timestamp' = (Get-Date).ToString('o')
  }
}

# Pick a free port automatically. This prevents an older WCPS Repair Station server
# left open on 8080 (or another port) from serving stale API code to a newer frontend.
$listener = $null
$chosenPort = $Port
$portsToTry = if($Port -gt 0){ @($Port) } else { @(8765..8799) }
foreach($p in $portsToTry) {
  try {
    $test = New-Object System.Net.HttpListener
    $test.Prefixes.Add("http://localhost:$p/")
    $test.Start()
    $listener = $test
    $chosenPort = $p
    break
  } catch {
    try { if($test){ $test.Close() } } catch {}
  }
}
if(-not $listener) {
  Write-Host 'Could not find a free local port between 8765 and 8799.' -ForegroundColor Red
  Read-Host 'Press Enter to close'
  exit 1
}

$url = "http://localhost:$chosenPort/"
Write-Host "WCPS IT Repair Station $Build running at $url" -ForegroundColor Green
Write-Host "Process ID: $PID" -ForegroundColor DarkGray
Write-Host 'Leave this window open while using the repair station.' -ForegroundColor Yellow
Write-Host 'Close this window to stop this specific server.' -ForegroundColor DarkGray

# Save diagnostics beside the USB files. Harmless if the drive is read-only.
try {
  Set-Content -LiteralPath (Join-Path $Root 'ACTIVE-SERVER.txt') -Value @(
    "Build=$Build"
    "URL=$url"
    "PID=$PID"
    "Started=$(Get-Date -Format o)"
  ) -Encoding UTF8
} catch {}

if(-not $NoBrowser) {
  Start-Process $url
}

while($listener.IsListening) {
  try {
    $ctx = $listener.GetContext()
    $path = [Uri]::UnescapeDataString($ctx.Request.Url.AbsolutePath)

    if($path -eq '/api/build') {
      Json $ctx ([ordered]@{'Build'=$Build;'Port'=$chosenPort;'PID'=$PID;'Root'=$Root})
      continue
    }

    if($path -eq '/api/metrics') {
      Json $ctx (Get-LiveMetrics)
      continue
    }

    if($path -eq '/api/system') {
      $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue | Select-Object -First 1
      $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue | Select-Object -First 1
      $bios = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue | Select-Object -First 1
      $csp = Get-CimInstance Win32_ComputerSystemProduct -ErrorAction SilentlyContinue | Select-Object -First 1
      $base = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue | Select-Object -First 1
      $processor = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
      $cpu = if($processor){ $processor.Name } else { '' }
      $ram = if($cs -and $cs.TotalPhysicalMemory){ [math]::Round([double]$cs.TotalPhysicalMemory/1GB,1) } else { '' }
      $serial = Clean-Serial $bios.SerialNumber; $source='Win32_BIOS'
      if(-not $serial){ $serial=Clean-Serial $csp.IdentifyingNumber; $source='Win32_ComputerSystemProduct' }
      if(-not $serial){ $serial=Clean-Serial $base.SerialNumber; $source='Win32_BaseBoard' }
      if(-not $serial){ $source='No usable Windows serial reported' }

      $obj=[ordered]@{
        'Computer Name'=$env:COMPUTERNAME
        'Manufacturer'=if($cs){$cs.Manufacturer}else{''}
        'Model'=if($cs){$cs.Model}else{''}
        'Serial Number'=$serial
        'Serial Source'=$source
        'CPU'=$cpu
        'RAM (GB)'=$ram
        'Windows'=if($os){$os.Caption}else{''}
        'Windows Version'=if($os){$os.Version}else{''}
        'Last Boot'=if($os -and $os.LastBootUpTime){$os.LastBootUpTime.ToString()}else{''}
      }
      Json $ctx $obj
      continue
    }

    $rel = $path.TrimStart('/').Replace('/','\')
    if([string]::IsNullOrWhiteSpace($rel)){ $rel='index.html' }
    $full = [IO.Path]::GetFullPath((Join-Path $Root $rel))
    $rootFull = [IO.Path]::GetFullPath($Root)
    if(-not $full.StartsWith($rootFull,[StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $full -PathType Leaf)) {
      Send $ctx 404 'text/plain; charset=utf-8' ([Text.Encoding]::UTF8.GetBytes('Not found'))
      continue
    }
    $ext=[IO.Path]::GetExtension($full).ToLowerInvariant()
    $type=if($mime.ContainsKey($ext)){$mime[$ext]}else{'application/octet-stream'}
    Send $ctx 200 $type ([IO.File]::ReadAllBytes($full))
  } catch {
    try {
      if($ctx -and $ctx.Response) {
        $msg=[Text.Encoding]::UTF8.GetBytes(('Server error: '+$_.Exception.Message))
        Send $ctx 500 'text/plain; charset=utf-8' $msg
      }
    } catch {}
  }
}
