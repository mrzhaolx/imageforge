# ImageForge 便携版本地引擎（零依赖，仅使用 Windows 自带 PowerShell）
# 调用同目录 tracedraw\tracedraw-cli.exe，监听 127.0.0.1:17865，文件不上传。
$ErrorActionPreference = 'Stop'
$BasePort = 17865
if($env:IMAGEFORGE_PORT){ $BasePort = [int]$env:IMAGEFORGE_PORT }
$Root = $PSScriptRoot
$Page = Join-Path $Root 'ImageForge.html'
# 便携 EXE 的临时解压目录会被 SFX 清理：启动时把网页缓存到内存、把 CLI 固化到持久目录
try { $PageBytes = [IO.File]::ReadAllBytes($Page) } catch { $PageBytes = $null }
$Persist = Join-Path $env:LOCALAPPDATA 'ImageForgePortable'
$SrcCli = Join-Path $Root 'tracedraw\tracedraw-cli.exe'
$Cli = Join-Path $Persist 'tracedraw\tracedraw-cli.exe'
try {
  if(Test-Path -LiteralPath $SrcCli){
    if(-not (Test-Path -LiteralPath (Split-Path -Parent $Cli))){ [IO.Directory]::CreateDirectory((Split-Path -Parent $Cli)) | Out-Null }
    Copy-Item -LiteralPath $SrcCli -Destination $Cli -Force
  }
  if(-not (Test-Path -LiteralPath $Cli)){ $Cli = $SrcCli }
  if($PageBytes -and (Test-Path -LiteralPath $Persist)){
    [IO.File]::WriteAllBytes((Join-Path $Persist 'ImageForge.html'), $PageBytes)
  }
} catch {
  if(-not (Test-Path -LiteralPath $Cli)){ $Cli = $SrcCli }
}
$Engine = 'TraceDraw v0.63.0'

$Versions = @(
  @(7,'CorelDRAW 7'),@(8,'CorelDRAW 8'),@(9,'CorelDRAW 9'),@(10,'CorelDRAW 10'),
  @(11,'CorelDRAW 11'),@(12,'CorelDRAW 12'),@(13,'CorelDRAW X3 (v13)'),
  @(14,'CorelDRAW X4 (v14)'),@(15,'CorelDRAW X5 (v15)'),@(16,'CorelDRAW X6 (v16)'),
  @(17,'CorelDRAW X7 (v17)'),@(18,'CorelDRAW X8 (v18)'),@(19,'CorelDRAW 2019 (v19)'),
  @(20,'CorelDRAW 2020 (v20)'),@(21,'CorelDRAW 2021 (v21)'),@(22,'CorelDRAW 2022 (v22)'),
  @(23,'CorelDRAW 2023 (v23)'),@(24,'CorelDRAW 2024 (v24)'),@(25,'CorelDRAW 2025 (v25)'),
  @(26,'CorelDRAW 2026 (v26)'),@(27,'CorelDRAW 2027 (v27)')
)
$Formats = @(
  @('cdr','CDR 矢量（可指定低版本）','application/x-cdr'),
  @('svg','SVG 矢量','image/svg+xml'),
  @('pdf','PDF 文档','application/pdf'),
  @('eps','EPS 印刷','application/postscript'),
  @('dxf','DXF 工程图','application/dxf'),
  @('png','PNG 图片','image/png'),
  @('psd','PSD 分层','image/vnd.adobe.photoshop'),
  @('emf','EMF 矢量','image/x-emf'),
  @('wmf','WMF 矢量','image/x-wmf'),
  @('html','HTML 预览','text/html'),
  @('tdraw','TDraw 原生','application/x-tdraw'),
  @('ps','PostScript','application/postscript'),
  @('prn','PRN 打印','application/octet-stream'),
  @('plt','HPGL / PLT','application/octet-stream')
)
$ValidFormats = @{}
foreach($f in $Formats){ $ValidFormats[$f[0]] = $true }
$ValidVersions = @{}
foreach($v in $Versions){ $ValidVersions[[string]$v[0]] = $true }

function J([string]$s){
  if($null -eq $s){ return '""' }
  return (ConvertTo-Json -InputObject $s -Compress)
}
function Send-Json($resp, [string]$json, [int]$code = 200){
  $bytes = [Text.Encoding]::UTF8.GetBytes($json)
  $resp.StatusCode = $code
  $resp.ContentType = 'application/json; charset=utf-8'
  $resp.Headers.Add('Access-Control-Allow-Origin','*')
  $resp.Headers.Add('Access-Control-Allow-Methods','GET, POST, OPTIONS')
  $resp.Headers.Add('Access-Control-Allow-Headers','Content-Type')
  $resp.ContentLength64 = $bytes.Length
  $resp.OutputStream.Write($bytes,0,$bytes.Length)
  $resp.OutputStream.Close()
}
function Send-Bytes($resp, [byte[]]$bytes, [string]$mime){
  $resp.StatusCode = 200
  $resp.ContentType = $mime
  $resp.ContentLength64 = $bytes.Length
  $resp.OutputStream.Write($bytes,0,$bytes.Length)
  $resp.OutputStream.Close()
}
function Status-Json {
  $ok = (Test-Path -LiteralPath $Cli)
  $vs = ($Versions | ForEach-Object { '{"v":' + $_[0] + ',"label":' + (J $_[1]) + '}' }) -join ','
  $fs = ($Formats | ForEach-Object { '{"id":' + (J $_[0]) + ',"label":' + (J $_[1]) + ',"mime":' + (J $_[2]) + '}' }) -join ','
  return '{"online":' + ($ok.ToString().ToLower()) + ',"engine":' + (J $Engine) +
    ',"corelVersion":' + (J $(if($ok){$Engine}else{'tracedraw-cli 未找到'})) +
    ',"minVersion":7,"maxVersion":27,"versions":[' + $vs + '],"outputFormats":[' + $fs + '],"error":""}'
}
function Verify-Output([string]$path, [string]$fmt, [int]$ver){
  $fs = [IO.File]::OpenRead($path)
  try { $buf = New-Object byte[] 512; $n = $fs.Read($buf,0,512) } finally { $fs.Close() }
  if($n -le 0){ return $false }
  $head = $buf[0..([Math]::Min($n,512)-1)]
  $ascii = [Text.Encoding]::ASCII.GetString($head)
  switch($fmt){
    'cdr' {
      if($ver -le 14){ return $ascii.Contains('CDR' + $ver) }
      return ($n -ge 2 -and $head[0] -eq 0x50 -and $head[1] -eq 0x4B)
    }
    'svg' { return ($ascii.Contains('<svg') -or $ascii.Contains('<?xml')) }
    'pdf' { return $ascii.StartsWith('%PDF') }
    'eps' { return $ascii.StartsWith('%!PS') }
    'ps'  { return $ascii.StartsWith('%!PS') }
    'png' { return ($n -ge 8 -and $head[0] -eq 0x89 -and $head[1] -eq 0x50) }
    'psd' { return $ascii.StartsWith('8BPS') }
    'dxf' { return ($ascii.Contains('SECTION') -or $ascii.Contains('ENTITIES')) }
    'html'{ return $ascii.Contains('<') }
  }
  return $true
}
function Safe-Name([string]$origin, [string]$fmt, [int]$ver, [hashtable]$used){
  $origin = [IO.Path]::GetFileName($origin)
  if([string]::IsNullOrWhiteSpace($origin)){ $origin = 'drawing.cdr' }
  $stem = [IO.Path]::GetFileNameWithoutExtension($origin)
  $stem = [regex]::Replace($stem, '_v\d{1,2}$', '')
  $stem = [regex]::Replace($stem, '[\\/:*?"<>|]', '_')
  if([string]::IsNullOrWhiteSpace($stem)){ $stem = 'drawing' }
  $cand = if($fmt -eq 'cdr'){ '{0}_v{1}.cdr' -f $stem,$ver } else { '{0}.{1}' -f $stem,$fmt }
  $k = 2
  while($used.ContainsKey($cand) -or $cand -eq $origin){
    $cand = if($fmt -eq 'cdr'){ '{0}_v{1}_{2}.cdr' -f $stem,$ver,$k } else { '{0}_{1}.{2}' -f $stem,$k,$fmt }
    $k++
  }
  $used[$cand] = $true
  return $cand
}
function Clean-Err([string]$err){
  $lines = @($err -split "`r?`n" | Where-Object { $_ -and ($_ -notmatch 'WARN') -and ($_ -notmatch 'fontdb') })
  if($lines.Count -eq 0){ return '' }
  return (($lines | Select-Object -Last 2) -join ' | ')
}
function Run-Cli([string]$src, [string]$dst, [string]$fmt, [int]$ver, [int]$dpi, [int]$page){
  $psi = New-Object Diagnostics.ProcessStartInfo
  $psi.FileName = $Cli
  $psi.Arguments = '"convert" "' + $src.Replace('"','\"') + '" "' + $dst.Replace('"','\"') + '"'
  $psi.UseShellExecute = $false
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.CreateNoWindow = $true
  if($fmt -eq 'cdr'){ $psi.EnvironmentVariables['TRACEDRAW_CDR_VERSION'] = [string]$ver }
  if($dpi -gt 0){ $psi.EnvironmentVariables['TRACEDRAW_DPI'] = [string]$dpi }
  if($page -gt 1){ $psi.EnvironmentVariables['TRACEDRAW_PAGE'] = [string]$page }
  $p = [Diagnostics.Process]::Start($psi)
  $so = $p.StandardOutput.ReadToEndAsync()
  $se = $p.StandardError.ReadToEndAsync()
  if(-not $p.WaitForExit(180000)){ try{ $p.Kill() }catch{}; throw '转换超时（180 秒）' }
  $err = $se.Result
  if($p.ExitCode -ne 0){
    $msg = Clean-Err $err
    if(-not $msg){ $msg = 'tracedraw-cli 退出码 ' + $p.ExitCode }
    throw $msg
  }
  if(-not (Test-Path -LiteralPath $dst) -or (Get-Item -LiteralPath $dst).Length -eq 0){
    $msg = Clean-Err $err
    if(-not $msg){ $msg = '未生成输出文件' }
    throw $msg
  }
  if(-not (Verify-Output $dst $fmt $ver)){ throw ('输出不是有效的 ' + $fmt.ToUpper() + ' 文件') }
}

# 端口被占用时自动向后尝试，避免多实例冲突
$listener = $null
$Port = $BasePort
for($p = $BasePort; $p -lt ($BasePort + 10); $p++){
  $candidate = New-Object Net.HttpListener
  try {
    $candidate.Prefixes.Add('http://127.0.0.1:' + $p + '/')
    $candidate.Start()
    $listener = $candidate
    $Port = $p
    break
  } catch {
    try { $candidate.Close() } catch {}
  }
}
if($null -eq $listener){
  try { Start-Process ('http://127.0.0.1:' + $BasePort + '/') } catch {}
  exit 0
}
try { [IO.File]::WriteAllText((Join-Path $Root 'port.txt'), [string]$Port) } catch {}

if($env:IMAGEFORGE_NO_BROWSER -ne '1'){
  try { Start-Process ('http://127.0.0.1:' + $Port + '/?api=http://127.0.0.1:' + $Port) } catch {}
}

while($true){
  $ctx = $null
  try { $ctx = $listener.GetContext() } catch { continue }
  $req = $ctx.Request
  $resp = $ctx.Response
  $path = $req.Url.AbsolutePath
  try {
    if($req.HttpMethod -eq 'OPTIONS'){
      $resp.StatusCode = 204
      $resp.Headers.Add('Access-Control-Allow-Origin','*')
      $resp.Headers.Add('Access-Control-Allow-Methods','GET, POST, OPTIONS')
      $resp.Headers.Add('Access-Control-Allow-Headers','Content-Type')
      $resp.ContentLength64 = 0
      $resp.OutputStream.Close()
      continue
    }
    if($req.HttpMethod -eq 'GET'){
      if($path -eq '/status' -or $path -eq '/api/status'){
        Send-Json $resp (Status-Json)
        continue
      }
      if($path -eq '/' -or $path -eq '/index.html'){
        if($PageBytes){ Send-Bytes $resp $PageBytes 'text/html; charset=utf-8'; continue }
        if(Test-Path -LiteralPath $Page){ Send-Bytes $resp ([IO.File]::ReadAllBytes($Page)) 'text/html; charset=utf-8'; continue }
      }
      Send-Json $resp '{"error":"not found"}' 404
      continue
    }
    if($req.HttpMethod -eq 'POST' -and ($path -eq '/convert' -or $path -eq '/api/convert')){
      $ms = New-Object IO.MemoryStream
      $req.InputStream.CopyTo($ms)
      $payload = [Text.Encoding]::UTF8.GetString($ms.ToArray()) | ConvertFrom-Json
      $files = @($payload.files)
      $fmt = [string]$payload.targetFormat
      if([string]::IsNullOrWhiteSpace($fmt)){ $fmt = 'cdr' }
      $fmt = $fmt.ToLower()
      $ver = 9
      if($payload.targetVersion){ $ver = [int]$payload.targetVersion }
      $dpi = 0
      if($payload.dpi){ $dpi = [int]$payload.dpi }
      $page = 1
      if($payload.page){ $page = [int]$payload.page }
      if($files.Count -lt 1 -or $files.Count -gt 60 -or -not $ValidFormats.ContainsKey($fmt)){
        throw '请求参数无效'
      }
      if($dpi -lt 0 -or $dpi -gt 2400 -or $page -lt 1 -or $page -gt 999){ throw 'DPI 或页码超出范围' }
      if(-not (Test-Path -LiteralPath $Cli)){ throw '找不到 tracedraw\tracedraw-cli.exe' }
      $tmp = Join-Path ([IO.Path]::GetTempPath()) ('if_vec_' + [Guid]::NewGuid().ToString('N'))
      [IO.Directory]::CreateDirectory($tmp) | Out-Null
      $used = @{}
      $items = New-Object 'System.Collections.Generic.List[string]'
      try {
        for($i=0; $i -lt $files.Count; $i++){
          $f = $files[$i]
          $name = [string]$f.name
          if([string]::IsNullOrWhiteSpace($name)){ $name = ('file_' + ($i+1) + '.cdr') }
          $name = [IO.Path]::GetFileName($name)
          $outName = Safe-Name $name $fmt $ver $used
          $ext = [IO.Path]::GetExtension($name)
          $ext = [regex]::Replace($ext, '[^A-Za-z0-9.]', '').ToLower()
          if($ext.Length -gt 10){ $ext = $ext.Substring(0,10) }
          $src = Join-Path $tmp ('in_' + $i + $ext)
          $dst = Join-Path $tmp ('out_' + $i + '.' + $fmt)
          $ok = $false; $size = 0; $data = ''; $err = ''
          try {
            $raw = [Convert]::FromBase64String([string]$f.data)
            if($raw.Length -eq 0){ throw '文件内容为空' }
            if($raw.Length -gt 83886080){ throw '单个文件超过 80 MB 限制' }
            [IO.File]::WriteAllBytes($src, $raw)
            Run-Cli $src $dst $fmt $ver $dpi $page
            $data = [Convert]::ToBase64String([IO.File]::ReadAllBytes($dst))
            $size = (Get-Item -LiteralPath $dst).Length
            $ok = $true
          } catch {
            $err = $_.Exception.Message
            if($err.Length -gt 300){ $err = $err.Substring(0,300) }
          }
          $items.Add('{"name":' + (J $name) + ',"outName":' + (J $outName) +
            ',"ok":' + ($ok.ToString().ToLower()) + ',"data":' + (J $data) +
            ',"size":' + $size + ',"format":' + (J $fmt) + ',"error":' + (J $err) + '}')
        }
      } finally {
        try { [IO.Directory]::Delete($tmp, $true) } catch {}
      }
      Send-Json $resp ('{"ok":true,"results":[' + ($items -join ',') + ']}')
      continue
    }
    Send-Json $resp '{"error":"not found"}' 404
  } catch {
    try { Send-Json $resp ('{"ok":false,"error":' + (J $_.Exception.Message) + '}') 400 } catch {}
  }
}
