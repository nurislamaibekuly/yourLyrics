param(
  [ValidateSet('info', 'seek')]
  [string]$Action = 'info',
  [double]$Position = 0,
  [switch]$Serve
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$WarningPreference = 'SilentlyContinue'
# The app starts this helper without a console window, so setting
# [Console]::OutputEncoding would throw "The handle is invalid". Talk to the
# raw stdin/stdout streams as UTF-8 instead.
$script:utf8 = [System.Text.UTF8Encoding]::new($false)
$script:stdout = [System.IO.StreamWriter]::new([Console]::OpenStandardOutput(), $script:utf8)
$script:stdout.AutoFlush = $true
$script:stdin = [System.IO.StreamReader]::new([Console]::OpenStandardInput(), $script:utf8)

# WinRT APIs are asynchronous. PowerShell can await the IAsyncOperation<T>
# objects exposed by Windows after converting them to .NET tasks.
Add-Type -AssemblyName System.Runtime.WindowsRuntime | Out-Null
$script:asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
  $_.Name -eq 'AsTask' -and
  $_.IsGenericMethod -and
  $_.GetParameters().Count -eq 1 -and
  $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
} | Select-Object -First 1)

if ($null -eq $script:asTaskGeneric) {
  throw 'Could not find the WinRT IAsyncOperation adapter.'
}

function Await($operation, [Type]$resultType, [int]$timeoutMs = 8000) {
  $task = $script:asTaskGeneric.MakeGenericMethod($resultType).Invoke($null, @($operation))
  if (-not $task.Wait($timeoutMs)) {
    throw 'The Windows media API timed out.'
  }
  if ($task.IsFaulted) {
    $inner = $task.Exception
    while ($null -ne $inner.InnerException) {
      $inner = $inner.InnerException
    }
    throw $inner.Message
  }
  return $task.Result
}

$script:managerType = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime]
$script:propsType = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties, Windows.Media.Control, ContentType = WindowsRuntime]
$script:streamType = [Windows.Storage.Streams.IRandomAccessStreamWithContentType, Windows.Storage.Streams, ContentType = WindowsRuntime]
$script:readerType = [Windows.Storage.Streams.DataReader, Windows.Storage.Streams, ContentType = WindowsRuntime]

$script:manager = $null
$script:emptyCount = 0
$script:lastSource = ''
$script:lastThumbKey = ''
$script:lastThumbData = $null
$script:lastThumbSentKey = ''
$script:lastThumbAttempt = [DateTime]::MinValue

function Get-Manager {
  if ($null -ne $script:manager) {
    return $script:manager
  }

  $managerType = $script:managerType
  try {
    $script:manager = Await ($managerType::RequestAsync()) ($managerType)
  } catch {
    $script:manager = $null
    throw
  }
  return $script:manager
}

function Get-AppLabel([string]$source) {
  if ($source -match 'AppleMusic|AppleInc') { return 'Apple Music' }
  if ($source -match 'Spotify') { return 'Spotify' }
  if ($source -match 'ZuneMusic|ZuneVideo|MediaPlayer') { return 'Media Player' }
  if ([string]::IsNullOrWhiteSpace($source)) { return 'Media' }
  return $source
}

function Get-SessionInfo($session) {
  if ($null -eq $session) {
    return $null
  }

  $props = Await ($session.TryGetMediaPropertiesAsync()) ($script:propsType)
  if ($null -eq $props) {
    return $null
  }

  $playback = $session.GetPlaybackInfo()
  $timeline = $session.GetTimelineProperties()
  $status = [string]$playback.PlaybackStatus
  $source = [string]$session.SourceAppUserModelId
  $title = [string]$props.Title
  $artist = [string]$props.Artist
  $album = [string]$props.AlbumTitle

  if ($source -match 'Spotify' -and
      [string]::IsNullOrWhiteSpace($artist) -and
      $title -match '^(.+?)\s+-\s+(.+)$') {
    $artist = $matches[1].Trim()
    $title = $matches[2].Trim()
  }

  $start = $timeline.StartTime
  $durationSeconds = ($timeline.EndTime - $start).TotalSeconds
  $positionSeconds = ($timeline.Position - $start).TotalSeconds
  if ([double]::IsNaN($durationSeconds) -or $durationSeconds -lt 0) {
    $durationSeconds = 0
  }
  if ([double]::IsNaN($positionSeconds) -or $positionSeconds -lt 0) {
    $positionSeconds = 0
  }

  $rate = 1.0
  $playbackRate = $playback.PlaybackRate
  if ($null -ne $playbackRate) {
    $candidate = [double]$playbackRate
    if ($candidate -gt 0 -and $candidate -le 16) {
      $rate = $candidate
    }
  }

  # Players publish the timeline irregularly (often only on state changes).
  # Send the raw position with the time it was sampled and let the app
  # project it, so an unchanged sample keeps the clock smooth instead of being
  # re-projected (and jittering) on every poll.
  $sampledAtMicros = 0
  $ageMs = ([DateTimeOffset]::UtcNow - $timeline.LastUpdatedTime).TotalMilliseconds
  if ($ageMs -ge 0 -and $ageMs -lt 86400000) {
    $sampledAtMicros = [long]($timeline.LastUpdatedTime.ToUnixTimeMilliseconds()) * 1000
  }

  return [pscustomobject]@{
    session = $session
    source = $source
    app = Get-AppLabel $source
    title = $title
    artist = $artist
    album = $album
    playbackStatus = $status
    playing = ($status -eq 'Playing')
    playbackRate = $rate
    position = $positionSeconds
    sampledAtMicros = $sampledAtMicros
    duration = $durationSeconds
    thumbnailRef = $props.Thumbnail
  }
}

function Select-Session($manager) {
  $current = $null
  try {
    $current = $manager.GetCurrentSession()
  } catch {
    $current = $null
  }

  $sessions = @($manager.GetSessions() | Where-Object { $null -ne $_ })
  if ($sessions.Count -eq 0) {
    $script:emptyCount += 1
    if ($script:emptyCount -ge 4) {
      $script:emptyCount = 0
      $script:manager = $null
    }
    if ($null -ne $current) {
      try {
        $info = Get-SessionInfo $current
        if ($null -ne $info) {
          return [pscustomobject]@{ session = $current; info = $info }
        }
      } catch {
        return $null
      }
    }
    return $null
  }
  $script:emptyCount = 0

  $currentSource = if ($null -ne $current) { [string]$current.SourceAppUserModelId } else { '' }
  $best = $null
  $bestScore = -100000

  foreach ($session in $sessions) {
    try {
      $info = Get-SessionInfo $session
    } catch {
      continue
    }
    if ($null -eq $info) {
      continue
    }

    $score = 0
    if ($info.playing) { $score += 1000 }
    elseif ($info.playbackStatus -eq 'Paused') { $score += 200 }
    if (-not [string]::IsNullOrWhiteSpace($info.title)) { $score += 100 }
    if ($info.source -match 'AppleMusic|AppleInc') { $score += 30 }
    if ($info.source -eq $script:lastSource) { $score += 20 }
    if ($info.source -eq $currentSource) { $score += 10 }
    if ($info.source -match 'ShellExperienceHost|System|Windows') { $score -= 500 }
    if ($info.title -match 'Microsoft|Windows|Operating System') { $score -= 500 }

    if ($score -gt $bestScore) {
      $bestScore = $score
      $best = [pscustomobject]@{ session = $session; info = $info }
    }
  }

  if ($null -ne $best) {
    return $best
  }
  if ($null -ne $current) {
    try {
      return [pscustomobject]@{
        session = $current
        info = Get-SessionInfo $current
      }
    } catch {
      return $null
    }
  }
  return $null
}

# Image type from the file's own header; the stream's ContentType is often
# missing or wrong. Anything else is not usable artwork.
function Get-ImageType([byte[]]$bytes) {
  if ($bytes.Length -lt 12) { return $null }
  if ($bytes[0] -eq 0xFF -and $bytes[1] -eq 0xD8) { return 'image/jpeg' }
  if ($bytes[0] -eq 0x89 -and $bytes[1] -eq 0x50 -and $bytes[2] -eq 0x4E -and $bytes[3] -eq 0x47) { return 'image/png' }
  if ($bytes[0] -eq 0x47 -and $bytes[1] -eq 0x49 -and $bytes[2] -eq 0x46) { return 'image/gif' }
  if ($bytes[0] -eq 0x52 -and $bytes[1] -eq 0x49 -and $bytes[2] -eq 0x46 -and $bytes[3] -eq 0x46 -and
      $bytes[8] -eq 0x57 -and $bytes[9] -eq 0x45 -and $bytes[10] -eq 0x42 -and $bytes[11] -eq 0x50) { return 'image/webp' }
  if ($bytes[0] -eq 0x42 -and $bytes[1] -eq 0x4D) { return 'image/bmp' }
  return $null
}

$script:lastDiagnostic = ''
function Write-Diagnostic([string]$message) {
  if ($message -eq $script:lastDiagnostic) { return }
  $script:lastDiagnostic = $message
  try { [Console]::Error.WriteLine('artwork: ' + $message) } catch { }
}

function Read-Thumbnail($info) {
  if ($null -eq $info -or $null -eq $info.thumbnailRef) {
    return $null
  }

  $stream = $null
  $inputStream = $null
  $reader = $null
  try {
    $stream = Await ($info.thumbnailRef.OpenReadAsync()) ($script:streamType)
    if ($null -eq $stream) {
      return $null
    }
    if ($stream.Size -le 0 -or $stream.Size -gt 5242880) {
      Write-Diagnostic ('thumbnail stream has ' + $stream.Size + ' bytes')
      return $null
    }

    # Every wait goes through Await (with its timeout). A synchronous .NET
    # stream copy over a WinRT stream can block forever on this STA thread
    # and freeze the whole helper. ReadBuffer + ToArray returns a new array
    # rather than filling one in place, which PowerShell can hand over empty.
    $inputStream = $stream.GetInputStreamAt(0)
    $readerType = $script:readerType
    $reader = $readerType::new($inputStream)
    $loaded = Await ($reader.LoadAsync([uint32]$stream.Size)) ([uint32])
    if ($loaded -le 0) {
      Write-Diagnostic 'thumbnail stream returned no data'
      return $null
    }
    $buffer = $reader.ReadBuffer([uint32]$loaded)
    $bytes = [System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeBufferExtensions]::ToArray($buffer)

    $type = Get-ImageType $bytes
    if ($null -eq $type) {
      Write-Diagnostic ('unrecognised thumbnail data (' + $bytes.Length + ' bytes)')
      return $null
    }
    return 'data:' + $type + ';base64,' + [Convert]::ToBase64String($bytes)
  } catch {
    Write-Diagnostic $_.Exception.Message
    return $null
  } finally {
    if ($null -ne $reader) { try { $reader.Dispose() } catch { } }
    if ($null -ne $inputStream) { try { $inputStream.Dispose() } catch { } }
    if ($null -ne $stream) { try { $stream.Dispose() } catch { } }
  }
}

function Get-InfoPayload {
  $manager = Get-Manager
  $selection = Select-Session $manager

  if ($null -eq $selection -or $null -eq $selection.info -or
      [string]::IsNullOrWhiteSpace($selection.info.title)) {
    $script:lastThumbSentKey = ''
    return @{
      ok = $true
      active = $false
      title = ''
    }
  }

  $info = $selection.info
  $script:lastSource = $info.source
  $key = @($info.source, $info.title, $info.artist, $info.album) -join '|'
  if ($key -ne $script:lastThumbKey) {
    $script:lastThumbKey = $key
    $script:lastThumbData = $null
    $script:lastThumbSentKey = ''
    # A new browser track must not inherit the previous track's retry delay.
    $script:lastThumbAttempt = [DateTime]::MinValue
  }

  if ($null -eq $script:lastThumbData -and
      ([DateTime]::UtcNow - $script:lastThumbAttempt).TotalSeconds -ge 2) {
    $script:lastThumbAttempt = [DateTime]::UtcNow
    $thumbnail = Read-Thumbnail $info
    if ($null -ne $thumbnail) {
      $script:lastThumbData = $thumbnail
    }
  }

  $thumbnailOut = $null
  if ($null -ne $script:lastThumbData -and $key -ne $script:lastThumbSentKey) {
    $thumbnailOut = $script:lastThumbData
    $script:lastThumbSentKey = $key
  }

  return @{
    ok = $true
    active = $true
    app = $info.app
    source = $info.source
    title = $info.title
    artist = $info.artist
    album = $info.album
    playbackStatus = $info.playbackStatus
    playing = $info.playing
    playbackRate = $info.playbackRate
    position = [Math]::Round($info.position, 3)
    sampledAtMicros = $info.sampledAtMicros
    duration = [Math]::Round($info.duration, 3)
    thumbnail = $thumbnailOut
  }
}

# The session whose metadata was last sent, looked up fresh each time: a cached
# WinRT session object can go stale when the player restarts its session.
function Get-ControlSession {
  $manager = Get-Manager
  $sessions = @($manager.GetSessions() | Where-Object { $null -ne $_ })
  $session = $null
  if (-not [string]::IsNullOrWhiteSpace($script:lastSource)) {
    $session = $sessions |
      Where-Object { [string]$_.SourceAppUserModelId -eq $script:lastSource } |
      Select-Object -First 1
  }
  if ($null -eq $session) {
    $session = $manager.GetCurrentSession()
  }
  return $session
}

function Invoke-Seek([double]$seconds) {
  if ([double]::IsNaN($seconds) -or [double]::IsInfinity($seconds) -or $seconds -lt 0) {
    return @{ ok = $false; action = 'seek'; error = 'bad_position' }
  }

  $session = Get-ControlSession
  if ($null -eq $session) {
    return @{ ok = $false; action = 'seek'; error = 'no_session' }
  }

  $playback = $session.GetPlaybackInfo()
  if ($null -eq $playback.Controls -or -not $playback.Controls.IsPlaybackPositionEnabled) {
    return @{ ok = $false; action = 'seek'; error = 'not_seekable' }
  }

  $timeline = $session.GetTimelineProperties()
  [long]$startTicks = $timeline.StartTime.Ticks
  [long]$minTicks = $timeline.MinSeekTime.Ticks
  [long]$maxTicks = $timeline.MaxSeekTime.Ticks
  if ($maxTicks -le $minTicks) {
    $minTicks = $startTicks
    $maxTicks = [long]$timeline.EndTime.Ticks
  }
  if ($maxTicks -le $minTicks) {
    return @{ ok = $false; action = 'seek'; error = 'not_seekable' }
  }

  [long]$targetTicks = $startTicks + [long][Math]::Round($seconds * [TimeSpan]::TicksPerSecond)
  if ($targetTicks -lt $minTicks) { $targetTicks = $minTicks }
  if ($targetTicks -gt $maxTicks) { $targetTicks = $maxTicks }

  $ok = Await ($session.TryChangePlaybackPositionAsync($targetTicks)) ([bool])
  return @{
    ok = [bool]$ok
    action = 'seek'
    error = $(if ($ok) { '' } else { 'seek_failed' })
    position = $seconds
  }
}

function Invoke-Playback([string]$command) {
  if (@('play', 'pause', 'previous', 'next') -cnotcontains $command) {
    return @{ ok = $false; action = $command; error = 'invalid_action' }
  }

  $session = Get-ControlSession
  if ($null -eq $session) {
    return @{ ok = $false; action = $command; error = 'no_session' }
  }

  $ok = switch -CaseSensitive ($command) {
    'play' { Await ($session.TryPlayAsync()) ([bool]) }
    'pause' { Await ($session.TryPauseAsync()) ([bool]) }
    'previous' { Await ($session.TrySkipPreviousAsync()) ([bool]) }
    'next' { Await ($session.TrySkipNextAsync()) ([bool]) }
  }
  return @{
    ok = [bool]$ok
    action = $command
    error = $(if ($ok) { '' } else { 'playback_failed' })
  }
}

function Write-Frame($payload) {
  $json = $payload | ConvertTo-Json -Compress -Depth 6
  $script:stdout.WriteLine('SMTC ' + $json)
}

if (-not $Serve) {
  try {
    $payload = Get-InfoPayload
    $payload.action = 'info'
    Write-Frame $payload
  } catch {
    Write-Frame @{ ok = $false; action = 'info'; error = $_.Exception.Message }
  }
  exit 0
}

while ($true) {
  $line = $script:stdin.ReadLine()
  if ($null -eq $line) {
    break
  }
  $line = $line.Trim()
  if ($line -eq '') {
    continue
  }

  $id = $null
  $requestAction = 'info'
  try {
    $request = $line | ConvertFrom-Json
    $id = $request.id
    $requestAction = [string]$request.action
    if ($requestAction -eq 'seek') {
      $payload = Invoke-Seek ([double]$request.position)
    } elseif (@('play', 'pause', 'previous', 'next') -ccontains $requestAction) {
      $payload = Invoke-Playback $requestAction
    } elseif ($requestAction -eq 'info') {
      $payload = Get-InfoPayload
      $payload.action = 'info'
    } else {
      $payload = @{ ok = $false; action = $requestAction; error = 'invalid_action' }
    }
    $payload.id = $id
    Write-Frame $payload
  } catch {
    if ($requestAction -eq 'info') {
      $script:manager = $null
    }
    Write-Frame @{
      id = $id
      ok = $false
      action = $requestAction
      error = $_.Exception.Message
    }
  }
}
