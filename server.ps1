# =====================================================================
# 琴譜館 OpusNote — Local Static Server + Live Public-Domain Search API
# Proxies IMSLP & Internet Archive official search APIs cleanly
# =====================================================================
param(
  [int]$Port = 8765
)

$ErrorActionPreference = "Continue"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$Port/")
$listener.Start()
Write-Output "OpusNote server running at http://127.0.0.1:$Port/ (root: $root)"

$mime = @{
  ".html"     = "text/html; charset=utf-8"
  ".css"      = "text/css; charset=utf-8"
  ".js"       = "application/javascript; charset=utf-8"
  ".svg"      = "image/svg+xml"
  ".webmanifest" = "application/manifest+json; charset=utf-8"
  ".json"     = "application/json; charset=utf-8"
  ".png"      = "image/png"
  ".jpg"      = "image/jpeg"
  ".mxl"      = "application/vnd.recordare.musicxml"
  ".xml"      = "application/xml; charset=utf-8"
  ".musicxml" = "application/xml; charset=utf-8"
  ".mid"      = "audio/midi"
  ".midi"     = "audio/midi"
  ".abc"      = "text/plain; charset=utf-8"
}

function Send-Json($res, $obj, $code = 200) {
  $json = $obj | ConvertTo-Json -Depth 6 -Compress
  $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
  $res.StatusCode = $code
  $res.ContentType = "application/json; charset=utf-8"
  $res.Headers.Add("Access-Control-Allow-Origin", "*")
  $res.ContentLength64 = $bytes.Length
  $res.OutputStream.Write($bytes, 0, $bytes.Length)
}

while ($listener.IsListening) {
  $ctx = $listener.GetContext()
  $req = $ctx.Request
  $res = $ctx.Response
  try {
    $pathOnly = $req.Url.LocalPath

    # Live Search API: IMSLP + Internet Archive (legal public-domain scores)
    if ($pathOnly -eq "/api/search") {
      $q = [System.Uri]::UnescapeDataString(($req.QueryString["q"] + "").Trim())
      if (-not $q) {
        Send-Json $res @{ query = ""; results = @() }
        $res.Close(); continue
      }

      $results = New-Object System.Collections.ArrayList

      # 1. IMSLP OpenSearch API
      try {
        $imslpUrl = "https://imslp.org/api.php?action=opensearch&search=" + [System.Uri]::EscapeDataString($q) + "&limit=8&format=json"
        $imslpRaw = Invoke-RestMethod -Uri $imslpUrl -TimeoutSec 7 -Headers @{ "User-Agent" = "OpusNotePianoApp/2.0" }
        if ($imslpRaw -and $imslpRaw.Count -ge 4) {
          $titles = $imslpRaw[1]
          $urls = $imslpRaw[3]
          for ($i = 0; $i -lt $titles.Count; $i++) {
            $t = [string]$titles[$i]
            if ($t -and $t -notmatch "^Category:") {
              [void]$results.Add(@{
                source = "IMSLP"
                title  = $t
                creator = "公有領域原版樂譜 / 分譜"
                format = "PDF 總譜"
                url    = [string]$urls[$i]
              })
            }
          }
        }
      } catch {}

      # 2. Internet Archive Sheet Music Search API
      try {
        $iaQuery = "(" + $q + ") AND mediatype:texts AND (subject:scores OR subject:sheet OR subject:piano)"
        $iaUrl = "https://archive.org/advancedsearch.php?q=" + [System.Uri]::EscapeDataString($iaQuery) + "&fl[]=identifier,title,creator&rows=8&output=json"
        $iaRaw = Invoke-RestMethod -Uri $iaUrl -TimeoutSec 7 -Headers @{ "User-Agent" = "OpusNotePianoApp/2.0" }
        $docs = $iaRaw.response.docs
        if ($docs) {
          foreach ($d in $docs) {
            if ($d.identifier -and $d.title) {
              $creatorStr = if ($d.creator -is [array]) { ($d.creator -join ", ") } else { [string]$d.creator }
              [void]$results.Add(@{
                source  = "Archive.org"
                title   = [string]$d.title
                creator = if ($creatorStr) { $creatorStr } else { "Internet Archive 數位典藏" }
                format  = "線上閱覽 / PDF"
                url     = "https://archive.org/details/" + $d.identifier
              })
            }
          }
        }
      } catch {}

      Send-Json $res @{ query = $q; count = $results.Count; results = $results }
      $res.Close(); continue
    }

    # Static File Serving
    $rel = $pathOnly.TrimStart("/")
    if ([string]::IsNullOrEmpty($rel)) { $rel = "index.html" }
    $filePath = Join-Path $root ($rel -replace "/", "\")
    if ((Test-Path $filePath -PathType Leaf) -and ($filePath.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase))) {
      $ext = [System.IO.Path]::GetExtension($filePath).ToLower()
      $res.ContentType = if ($mime.ContainsKey($ext)) { $mime[$ext] } else { "application/octet-stream" }
      if ($filePath.EndsWith("\sw.js")) {
        $res.Headers.Add("Service-Worker-Allowed", "/")
      }
      $res.Headers.Add("Cache-Control", "no-cache")
      $bytes = [System.IO.File]::ReadAllBytes($filePath)
      $res.ContentLength64 = $bytes.Length
      $res.OutputStream.Write($bytes, 0, $bytes.Length)
    } else {
      $res.StatusCode = 404
    }
  } catch {
    $res.StatusCode = 500
  } finally {
    $res.Close()
  }
}
