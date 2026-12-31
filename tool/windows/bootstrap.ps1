# flutter pub get, then the plugin links a Windows build needs. Flutter makes
# them as symbolic links, which Windows allows only in Developer Mode;
# junctions work without it. Run it again after a plugin is added or updated.
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Push-Location $root
try {
  flutter pub get
  $links = Join-Path $root 'windows/flutter/ephemeral/.plugin_symlinks'
  New-Item -ItemType Directory -Force -Path $links | Out-Null
  $plugins = Get-Content -LiteralPath '.flutter-plugins-dependencies' -Raw -Encoding utf8 | ConvertFrom-Json
  foreach ($plugin in $plugins.plugins.windows) {
    $link = Join-Path $links $plugin.name
    $old = Get-Item -LiteralPath $link -Force -ErrorAction Ignore
    if ($old -and $old.Target -and ("$($old.Target)".TrimEnd('\') -eq $plugin.path.TrimEnd('\'))) { continue }
    # Removes the link, never what it points to.
    if ($old) { $old.Delete() }
    New-Item -ItemType Junction -Path $link -Target $plugin.path | Out-Null
  }
  flutter pub get
  if ($LASTEXITCODE -ne 0) { throw 'flutter pub get failed' }
} finally { Pop-Location }
