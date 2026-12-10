param([string]$name, [string]$recap, [string]$b, [string]$c, [string]$dd, [string]$tag = "", [string]$aspect = "Portrait 2:3 image (1024x1536).")
# Generates a 2x2 idle sheet for one chibi sprite through the local Codex CLI.
# Image 1 = approved master, Image 2 = 2x2 anchor template from make_anchor_layout.py.
. "$PSScriptRoot\find_codex.ps1"
$codex = Find-Codex
$d = if ($env:MIYORI_ART_WORK) { $env:MIYORI_ART_WORK } else { Join-Path $PSScriptRoot '..\..\build\chibi-art' }
New-Item -ItemType Directory -Force $d | Out-Null
Set-Location $d
$prompt = @"
Use your image generation tool to create exactly one image (do not write code, do not search). $aspect

Image 1 is the exact character identity and art reference: $recap Copy the face, hair, outfit, colours, outline weight, shading and rendering style exactly.
Image 2 is a scale-and-root template made from the same accepted character: a 2x2 grid of four equal cells, read left to right, top row first.
Keep Image 2's cell locations, camera distance, anatomical scale, feet position and padding in every cell. Never zoom or resize the character to fill a cell. The feet stay on the same ground line in all four cells. Change only what each cell describes; everything not mentioned stays pixel-identical to Image 1.

This is a 4-frame idle animation sheet for a cute 2D chibi sticker character (frames of one subtle loop, not different poses):
- Top-left (frame A): exactly Image 1, unchanged.
- Top-right (frame B): $b
- Bottom-left (frame C): $c
- Bottom-right (frame D): $dd

Same premium hand-painted cel-shaded chibi sticker art as Image 1: thick dark brown outline, soft highlights, crisp edges, no blur. No text, no letters, no numbers, no logo, no watermark, no border, no frame, no grid lines, no cell separators, no shadows on the ground. Background: solid flat pure white #FFFFFF everywhere outside the character. Nothing touches or crosses a cell edge.
After generating, reply with only the saved file path.
"@
$out = & $codex exec --skip-git-repo-check --image "$d\master-$name.png" "$d\anchor-$name.png" -- $prompt 2>&1
$text = ($out | Out-String) -replace "`r?`n", ""
$m = [regex]::Matches($text, '[A-Za-z]:\\[^\s''"]*?\\\.codex\\generated_images\\[0-9a-f\-]+\\exec-[0-9a-f\-]+\.png')
if ($m.Count -gt 0) { Copy-Item $m[$m.Count - 1].Value "$d\sheet-$name$tag.png"; "OK $name$tag" } else { "FAIL $name$tag"; $out | Select-Object -Last 8 }
