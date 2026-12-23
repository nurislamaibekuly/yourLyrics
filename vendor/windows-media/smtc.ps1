param(
  [ValidateSet('info', 'seek')]
  [string]$Action = 'info',
  [double]$Position = 0,
  [string]$PipeName,
  [switch]$Serve
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$WarningPreference = 'SilentlyContinue'
# The app starts this helper without a console window, so setting
# [Console]::OutputEncoding would throw "The handle is invalid". Talk to the
# raw stdin/stdout streams as UTF-8 instead.
$script:utf8 = [System.Text.UTF8Encoding]::new($false)
if ($PipeName) {
  $pipe = [System.IO.Pipes.NamedPipeClientStream]::new('.', $PipeName, [System.IO.Pipes.PipeDirection]::InOut)
  $pipe.Connect(4000)
  $script:stdout = [System.IO.StreamWriter]::new($pipe, $script:utf8)
  $script:stdin = [System.IO.StreamReader]::new($pipe, $script:utf8)
} else {
  $script:stdout = [System.IO.StreamWriter]::new([Console]::OpenStandardOutput(), $script:utf8)
  $script:stdin = [System.IO.StreamReader]::new([Console]::OpenStandardInput(), $script:utf8)
}
$script:stdout.AutoFlush = $true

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

function Start-WinRtTask($operation, [Type]$resultType) {
  return $script:asTaskGeneric.MakeGenericMethod($resultType).Invoke($null, @($operation))
}

function Await($operation, [Type]$resultType, [int]$timeoutMs = 1500) {
  $task = Start-WinRtTask $operation $resultType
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
$randomAccessStream = [Windows.Storage.Streams.IRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
# These WinRT interfaces can arrive as untyped COM objects in Windows PowerShell.
$script:streamSize = $randomAccessStream.GetProperty('Size')
$script:streamInputAt = $randomAccessStream.GetMethod('GetInputStreamAt')
$script:bufferToArray = [System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeBufferExtensions].GetMethods() |
  Where-Object { $_.Name -eq 'ToArray' -and $_.GetParameters().Count -eq 1 } |
  Select-Object -First 1
$script:dispose = [IDisposable].GetMethod('Dispose')

$script:manager = $null
$script:followedSource = ''
$script:controlSession = $null
$script:lastTimelineTrack = ''
$script:lastTimeline = $null
$script:previousTrackTimeline = $null
$script:lastThumbKey = ''
$script:thumbnailRequest = $null
$script:currentCoverHash = ''
$script:publishedCover = $null
$script:previousCover = $null
$script:lastThumbAttempt = [DateTime]::MinValue

function Get-CurrentSession {
  # A long-lived manager can keep returning the old playback state and timeline
  # after a browser changes tracks. Read the OS-selected session afresh.
  $managerType = $script:managerType
  $manager = Await ($managerType::RequestAsync()) ($managerType)
  $script:manager = $manager
  # The app picked in yourLyrics wins as long as it is open.
  if ($script:followedSource) {
    foreach ($session in $manager.GetSessions()) {
      if ([string]$session.SourceAppUserModelId -ceq $script:followedSource) { return $session }
    }
  }
  return $manager.GetCurrentSession()
}

function Get-SourceName([string]$source) {
  $label = Get-AppLabel $source
  if ($label -cne $source) { return $label }
  switch -Regex ($source) {
    'Chrome' { return 'Google Chrome' }
    'MSEdge|MicrosoftEdge' { return 'Microsoft Edge' }
    'Firefox|308046B0AF4A39CB' { return 'Firefox' }
    'Brave' { return 'Brave' }
    'Opera' { return 'Opera' }
    'Vivaldi' { return 'Vivaldi' }
    'TIDAL' { return 'TIDAL' }
    'Deezer' { return 'Deezer' }
    'foobar2000' { return 'foobar2000' }
    'vlc' { return 'VLC' }
  }
  # "Publisher.App_hash!Entry", "C:\...\player.exe" or "player.exe"
  $name = ($source -split '[\\/]')[-1] -replace '\.exe$', '' -replace '!.*$', '' -replace '_[0-9a-z]{13}$', ''
  $name = ($name -split '\.')[-1]
  if ([string]::IsNullOrWhiteSpace($name)) { return $source }
  return $name.Substring(0, 1).ToUpperInvariant() + $name.Substring(1)
}

# Every app with a song, one entry per app. An app that does not answer is left out.
function Get-Sources {
  $found = [ordered]@{}
  if ($null -eq $script:manager) { return @() }
  foreach ($session in $script:manager.GetSessions()) {
    try {
      $source = [string]$session.SourceAppUserModelId
      if ([string]::IsNullOrWhiteSpace($source)) { continue }
      $playing = [string]$session.GetPlaybackInfo().PlaybackStatus -eq 'Playing'
      if ($found.Contains($source) -and -not $playing) { continue }
      $props = Await ($session.TryGetMediaPropertiesAsync()) ($script:propsType) 400
      if ($null -eq $props -or [string]::IsNullOrWhiteSpace($props.Title)) { continue }
      $found[$source] = @{
        id = $source
        name = Get-SourceName $source
        title = [string]$props.Title
        artist = [string]$props.Artist
        playing = $playing
      }
    } catch { }
  }
  return @($found.Values)
}

function Get-AppLabel([string]$source) {
  if ($source -match 'AppleMusic|AppleInc') { return 'Apple Music' }
  if ($source -match 'Spotify') { return 'Spotify' }
  if ($source -match 'ZuneMusic|ZuneVideo|MediaPlayer') { return 'Media Player' }
  if ([string]::IsNullOrWhiteSpace($source)) { return 'Media' }
  return $source
}

function Get-CurrentSessionInfo {
  $session = Get-CurrentSession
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
    playing = ($status -eq 'Playing')
    playbackRate = $rate
    position = $positionSeconds
    sampledAtMicros = $sampledAtMicros
    duration = $durationSeconds
    thumbnailRef = $props.Thumbnail
  }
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

function Clear-ThumbnailRequest {
  $pending = $script:thumbnailRequest
  $script:thumbnailRequest = $null
  if ($null -ne $pending) {
    if ($null -ne $pending.reader) { try { $pending.reader.Dispose() } catch { } }
    if ($null -ne $pending.stream) { try { [void]$script:dispose.Invoke($pending.stream, $null) } catch { } }
  }
}

function Update-Thumbnail($info, [string]$key) {
  try {
    if ($null -eq $script:thumbnailRequest) {
      $retryMs = if ($script:currentCoverHash) { 3000 } else { 500 }
      if ($null -eq $info.thumbnailRef -or ([DateTime]::UtcNow - $script:lastThumbAttempt).TotalMilliseconds -lt $retryMs) {
        return $null
      }
      $script:lastThumbAttempt = [DateTime]::UtcNow
      $script:thumbnailRequest = @{
        task = Start-WinRtTask ($info.thumbnailRef.OpenReadAsync()) ($script:streamType)
        stream = $null
        reader = $null
      }
    }
    $pending = $script:thumbnailRequest
    if (-not $pending.task.IsCompleted) {
      if (([DateTime]::UtcNow - $script:lastThumbAttempt).TotalSeconds -gt 4) {
        Clear-ThumbnailRequest
      }
      return $null
    }

    if ($null -eq $pending.reader) {
      $pending.stream = $pending.task.GetAwaiter().GetResult()
      $size = $script:streamSize.GetValue($pending.stream)
      if ($size -le 0 -or $size -gt 5242880) {
        throw "Thumbnail stream has $size bytes."
      }
      $inputStream = $script:streamInputAt.Invoke($pending.stream, @([uint64]0))
      $pending.reader = $script:readerType::new($inputStream)
      $pending.task = Start-WinRtTask ($pending.reader.LoadAsync([uint32]$size)) ([uint32])
      $pending.size = $size
    }

    if (-not $pending.task.IsCompleted) {
      return $null
    }
    $loaded = $pending.task.GetAwaiter().GetResult()
    if ($loaded -ne $pending.size) {
      throw "Thumbnail stream returned $loaded of $($pending.size) bytes."
    }
    $buffer = $pending.reader.ReadBuffer([uint32]$loaded)
    $bytes = $script:bufferToArray.Invoke($null, @($buffer))
    $type = Get-ImageType $bytes
    if ($null -eq $type) {
      throw "Unrecognised thumbnail data ($($bytes.Length) bytes)."
    }
    Clear-ThumbnailRequest

    $sha256 = [Security.Cryptography.SHA256]::Create()
    try { $hash = [Convert]::ToBase64String($sha256.ComputeHash($bytes)) }
    finally { $sha256.Dispose() }

    if ($hash -ceq $script:currentCoverHash) { return $null }

    # Browsers can attach the previous image to the new title for several polls.
    # A known shared album can legitimately reuse that cover.
    $previous = $script:previousCover
    if ($null -ne $previous -and $previous.source -ceq $info.source -and
        $previous.key -cne $key -and $previous.hash -ceq $hash -and
        (!$info.album -or $previous.album -cne $info.album -or $previous.artist -cne $info.artist)) {
      return $null
    }

    $script:currentCoverHash = $hash
    $script:publishedCover = @{
      key = $key
      source = $info.source
      album = $info.album
      artist = $info.artist
      hash = $hash
    }
    return 'data:' + $type + ';base64,' + [Convert]::ToBase64String($bytes)
  } catch {
    Clear-ThumbnailRequest
    Write-Diagnostic $_.Exception.Message
    return $null
  }
}

function Get-InfoPayload {
  $info = Get-CurrentSessionInfo
  if ($null -eq $info -or [string]::IsNullOrWhiteSpace($info.title)) {
    $script:controlSession = $null
    $script:lastTimelineTrack = ''
    $script:lastTimeline = $null
    $script:previousTrackTimeline = $null
    $script:lastThumbKey = ''
    Clear-ThumbnailRequest
    return @{
      ok = $true
      active = $false
      title = ''
    }
  }

  $script:controlSession = $info.session
  $key = @($info.source, $info.title, $info.artist, $info.album) -join [char]31
  $timelineTrack = @($info.source, $info.title) -join [char]31
  $timeline = @($info.source, $info.sampledAtMicros, $info.position, $info.duration) -join [char]31
  # Browsers can publish the new title and cover before they update the timeline.
  if ($timelineTrack -cne $script:lastTimelineTrack -and
      $info.sampledAtMicros -gt 0 -and $timeline -ceq $script:lastTimeline) {
    $script:previousTrackTimeline = $timeline
  } elseif ($timeline -cne $script:previousTrackTimeline) {
    $script:previousTrackTimeline = $null
  }
  $script:lastTimelineTrack = $timelineTrack
  $script:lastTimeline = $timeline
  $timelineReady = $null -eq $script:previousTrackTimeline

  if ($key -cne $script:lastThumbKey) {
    Clear-ThumbnailRequest
    $script:previousCover = $script:publishedCover
    $script:lastThumbKey = $key
    $script:currentCoverHash = ''
    $script:lastThumbAttempt = [DateTime]::MinValue
  }

  return @{
    ok = $true
    active = $true
    app = $info.app
    source = $info.source
    title = $info.title
    artist = $info.artist
    album = $info.album
    playing = $info.playing
    playbackRate = $info.playbackRate
    position = $(if ($timelineReady) { [Math]::Round($info.position, 3) } else { 0 })
    sampledAtMicros = $(if ($timelineReady) { $info.sampledAtMicros } else { 0 })
    duration = $(if ($timelineReady) { [Math]::Round($info.duration, 3) } else { 0 })
    thumbnail = Update-Thumbnail $info $key
  }
}

function Invoke-Seek([double]$seconds) {
  if ([double]::IsNaN($seconds) -or [double]::IsInfinity($seconds) -or $seconds -lt 0) {
    return @{ ok = $false; action = 'seek'; error = 'bad_position' }
  }

  $session = $script:controlSession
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
  [long]$targetTicks = $startTicks + [long][Math]::Round($seconds * [TimeSpan]::TicksPerSecond)
  if ($maxTicks -gt $minTicks) {
    $targetTicks = [Math]::Max($minTicks, [Math]::Min($targetTicks, $maxTicks))
  }

  $ok = Await ($session.TryChangePlaybackPositionAsync($targetTicks)) ([bool])
  return @{
    ok = [bool]$ok
    action = 'seek'
    error = $(if ($ok) { '' } else { 'seek_failed' })
    position = ($targetTicks - $startTicks) / [double][TimeSpan]::TicksPerSecond
  }
}

function Invoke-Playback([string]$command) {
  if (@('play', 'pause', 'previous', 'next') -cnotcontains $command) {
    return @{ ok = $false; action = $command; error = 'invalid_action' }
  }

  $session = $script:controlSession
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
    if ($Action -eq 'seek') {
      $script:controlSession = Get-CurrentSession
      $payload = Invoke-Seek $Position
    } else {
      $payload = Get-InfoPayload
      $payload.action = 'info'
    }
    Write-Frame $payload
  } catch {
    Write-Frame @{ ok = $false; action = $Action; error = $_.Exception.Message }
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
      $script:followedSource = [string]$request.follow
      $payload = Get-InfoPayload
      $payload.action = 'info'
      if ($request.sources) { $payload.sources = @(Get-Sources) }
    } else {
      $payload = @{ ok = $false; action = $requestAction; error = 'invalid_action' }
    }
    $payload.id = $id
    Write-Frame $payload
  } catch {
    Write-Frame @{
      id = $id
      ok = $false
      action = $requestAction
      error = $_.Exception.Message
    }
  }
}
