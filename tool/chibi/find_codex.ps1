# Resolves the Codex CLI: $env:CODEX_EXE, then `codex` on PATH, then the newest
# copy bundled with the ChatGPT VS Code extension. (The codex.exe under
# ~\.codex\.sandbox-bin is a sandbox helper; its image tool cannot start.)
function Find-Codex {
  if ($env:CODEX_EXE) { return $env:CODEX_EXE }
  $onPath = Get-Command codex -ErrorAction SilentlyContinue
  if ($onPath) { return $onPath.Source }
  $bundled = Get-ChildItem "$HOME\.vscode\extensions\openai.chatgpt-*\bin\*\codex.exe" -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if ($bundled) { return $bundled.FullName }
  return 'codex'
}
