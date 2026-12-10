param([string]$name, [string]$recap, [string]$action, [string[]]$frames, [string]$tag = "", [switch]$bust)
# 12 fps action loop: a 3x3 sheet of nine frames of one smooth motion
# (frame 1 = the approved master), through the local Codex CLI.
# Image 1 = approved master, Image 2 = 3x3 anchor template from make_anchor_layout.py
# (see batch_action.ps1). Cut with `action_frames.py`.
. "$PSScriptRoot\find_codex.ps1"
$codex = Find-Codex
$d = if ($env:MIYORI_ART_WORK) { $env:MIYORI_ART_WORK } else { Join-Path $PSScriptRoot '..\..\build\chibi-art' }
Set-Location $d
if ($frames.Count -ne 8) { throw "need 8 frame descriptions (frames 2-9)" }
$aspect = if ($bust) { 'Square 1:1 image (1024x1024).' } else { 'Portrait 2:3 image (1024x1536).' }
$ground = if ($bust) { 'The flat bottom edge of the bust stays on the same line in all nine cells.' } else { 'The feet stay on the same ground line in all nine cells unless a frame says the character is in the air.' }
$list = ($frames | ForEach-Object -Begin { $i = 2 } -Process { "- Frame $i`: $_"; $i++ }) -join "`n"
$prompt = @"
Use your image generation tool to create exactly one image (do not write code, do not search). $aspect

Image 1 is the exact character identity and art reference: $recap Copy the face, hair, outfit, colours, outline weight, shading and rendering style exactly.
Image 2 is a scale-and-root template made from the same character: a 3x3 grid of nine equal cells, read left to right, top row first.
Keep Image 2's cell locations, camera distance, anatomical scale and padding in every cell. Never zoom or resize the character to fill a cell. $ground

This is a 9-frame animation sheet for a cute 2D chibi sticker character, played at 12 frames per second as one smooth loop: $action
Consecutive frames differ only by a small, even step, like real in-between animation drawings, so the loop plays smoothly without popping. Everything that a frame does not mention stays identical to Image 1 (same face, same outfit details, same hair shape and colours, same line weight).
- Frame 1 (top-left): exactly Image 1, unchanged.
$list

Same premium hand-painted cel-shaded chibi sticker art as Image 1: thick dark brown outline, soft highlights, crisp edges, no blur. No text, no letters, no numbers, no logo, no watermark, no border, no frame, no grid lines, no cell separators, no shadows on the ground. Background: solid flat pure white #FFFFFF everywhere outside the character. Nothing touches or crosses a cell edge.
After generating, reply with only the saved file path.
"@
$out = & $codex exec --skip-git-repo-check --image "$d\master-$name.png" "$d\anchor9-$name.png" -- $prompt 2>&1
$text = ($out | Out-String) -replace "`r?`n", ""
$m = [regex]::Matches($text, '[A-Za-z]:\\[^\s''"]*?\\\.codex\\generated_images\\[0-9a-f\-]+\\exec-[0-9a-f\-]+\.png')
if ($m.Count -gt 0) { Copy-Item $m[$m.Count - 1].Value "$d\sheet9-$name$tag.png"; "OK $name$tag" } else { "FAIL $name$tag"; $out | Select-Object -Last 8 }
