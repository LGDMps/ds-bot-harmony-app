# Scans this repository for secrets and machine-specific paths.
#   pwsh -File scripts/check-privacy.ps1
# Exit code 1 means something needs a look before you commit.
param([string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path)

$patterns = @(
  @{ n = 'local-abs-path';  r = '(?i)\b[A-Z]:\\{1,2}Users\\' },
  @{ n = 'home-path';       r = '(?i)/Users/[A-Za-z0-9._-]+/' },
  @{ n = 'email';           r = '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' },
  @{ n = 'password-field';  r = '(?i)(password|passwd|storepassword|keypassword|passphrase)\s*[:=]' },
  @{ n = 'key-prefix';      r = '(sk-[A-Za-z0-9]{8,}|ghp_[A-Za-z0-9]{8,}|xox[bp]-[A-Za-z0-9-]{8,}|AKIA[0-9A-Z]{12,})' },
  @{ n = 'bearer-token';    r = '(?i)bearer\s+[A-Za-z0-9._\-]{8,}' },
  @{ n = 'private-ip';      r = '(192\.168\.\d{1,3}\.\d{1,3}|10\.\d{1,3}\.\d{1,3}\.\d{1,3}|172\.(1[6-9]|2[0-9]|3[01])\.\d{1,3}\.\d{1,3})' },
  @{ n = 'device-id';       r = '(?i)(udid|imei|oaid|android_?id|device_?sn|serialno)\s*[:=]' },
  @{ n = 'mac-address';     r = '([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}' },
  @{ n = 'phone-number';    r = '(?<!\d)1[3-9]\d{9}(?!\d)' }
)

# Build output, dependencies, signing material and the generated web bundle are
# never published, so they are not scanned. docs/history holds unpublished personal notes.
$files = Get-ChildItem -LiteralPath $Root -Recurse -File -Force | Where-Object {
  $_.FullName -notmatch '\\(\.git|build|\.hvigor|oh_modules|node_modules|\.idea|\.sign|\.upstream|history)\\' -and
  $_.FullName -notmatch '\\rawfile\\web\\'
}

Write-Output "scanned: $($files.Count) files under $Root"
$hits = 0
foreach ($file in $files) {
  $text = Get-Content -LiteralPath $file.FullName -Raw -ErrorAction SilentlyContinue
  if ([string]::IsNullOrEmpty($text)) { continue }
  foreach ($p in $patterns) {
    foreach ($m in [regex]::Matches($text, $p.r)) {
      $hits++
      $line = ($text.Substring(0, $m.Index) -split "`n").Count
      "{0,-15} {1}:{2}  {3}" -f $p.n, $file.FullName, $line, ($m.Value -replace '\s+', ' ')
    }
  }
}
Write-Output "hits: $hits"
exit ([int]($hits -gt 0))
