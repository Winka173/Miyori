param([string]$kind, [string]$name, [string]$what, [string]$who = "")
# Wardrobe art through the local Codex CLI.
#   kind=acc      : 3x3 accessory sheet, $what = the nine items in reading order.
#   kind=stand    : 2x2 idle sheet of $who wearing costume $what.
#   kind=bust     : 2x2 bust sheet (smile, blink, happy, heart eyes) of $who in $what.
. "$PSScriptRoot\find_codex.ps1"
$codex = Find-Codex
$d = if ($env:MIYORI_ART_WORK) { $env:MIYORI_ART_WORK } else { Join-Path $PSScriptRoot '..\..\build\chibi-art' }
New-Item -ItemType Directory -Force $d | Out-Null
Set-Location $d
$style = "Same premium hand-painted cel-shaded chibi sticker art as the reference: thick dark brown outline, soft highlights, crisp edges, pastel candy colours, no blur."
$bans = "No text, no letters, no numbers, no logo, no watermark, no border, no frame, no grid lines, no cell separators, no shadows. Background: solid flat pure white #FFFFFF everywhere. Nothing touches or crosses a cell edge."
$an = "a chibi boy with messy brown hair and big brown eyes"
$minh = "a chibi girl with very long straight brown hair, a small pink heart hair clip and big brown eyes"
$char = if ($who -eq 'minh') { $minh } else { $an }
switch ($kind) {
  'acc' {
    $refs = @("$d\master-an-stand.png")
    $prompt = @"
Use your image generation tool to create exactly one image (do not write code, do not search). Square 1:1 image (1024x1024).
The attached image shows the art style only (do not draw the character). $style
Draw a 3x3 grid of nine separate wardrobe accessories for chibi stickers, read left to right, top row first, each one alone and centred in its own equal cell with about 18 percent empty margin, shown from the front (as worn by a character facing the viewer, but with no character, no head, no body): $what.
Every accessory is drawn at a size that fits a chibi head about the size of one cell. Opaque solid colours only. $bans
After generating, reply with only the saved file path.
"@
  }
  'stand' {
    $refs = @("$d\master-$who-stand.png", "$d\anchor-$who-stand.png")
    $prompt = @"
Use your image generation tool to create exactly one image (do not write code, do not search). Portrait 2:3 image (1024x1536).
Image 1 is the exact character identity and art reference: $char. Copy the face, hair, proportions, outline weight, shading and rendering style exactly, but dress the character in a NEW outfit: $what. Keep the same standing pose with arms relaxed, facing the viewer. The outfit colours must stay clearly different from skin colour (no beige, cream or peach clothing).
Image 2 is a scale-and-root template made from the same character: a 2x2 grid of four equal cells, read left to right, top row first. Keep Image 2's cell locations, camera distance, anatomical scale, feet position and padding in every cell. Never zoom or resize the character to fill a cell. The feet stay on the same ground line in all four cells.
This is a 4-frame idle animation sheet (frames of one subtle loop, the same outfit in every cell):
- Top-left (frame A): the character in the new outfit, open happy smile.
- Top-right (frame B): breathing in: the same, shoulders and chest lifted very slightly, head about 2 percent higher; feet unchanged.
- Bottom-left (frame C): blink: identical to frame A except both eyes gently closed as happy curved lines.
- Bottom-right (frame D): head tilted about 6 degrees toward one shoulder with a cheerful smile, body sways slightly the same way; feet unchanged.
$style $bans
After generating, reply with only the saved file path.
"@
  }
  'bust' {
    $refs = @("$d\master-$who-bust-smile.png", "$d\anchor-$who-bust-smile.png")
    $prompt = @"
Use your image generation tool to create exactly one image (do not write code, do not search). Square 1:1 image (1024x1024).
Image 1 is the exact character identity and art reference: a head-and-shoulders bust of $char, cut off flat just below the shoulders. Copy the face, hair, proportions, outline weight, shading and rendering style exactly, but dress the character in a NEW outfit (only the neckline and shoulders show): $what. The outfit colours must stay clearly different from skin colour.
Image 2 is a scale-and-root template: a 2x2 grid of four equal cells, read left to right, top row first. Keep Image 2's cell locations, camera distance, head size and the flat bottom edge on the same line in every cell. Never zoom or resize.
Four expressions of the same bust in the same outfit:
- Top-left: gentle closed-mouth smile, eyes open.
- Top-right: identical to top-left but both eyes gently closed as happy curved lines (a blink).
- Bottom-left: big happy open-mouth grin with eyes closed as happy curves.
- Bottom-right: heart-shaped pink eyes and an open happy smile.
$style $bans
After generating, reply with only the saved file path.
"@
  }
}
$out = & $codex exec --skip-git-repo-check --image @refs -- $prompt 2>&1
$text = ($out | Out-String) -replace "`r?`n", ""
$m = [regex]::Matches($text, '[A-Za-z]:\\[^\s''"]*?\\\.codex\\generated_images\\[0-9a-f\-]+\\exec-[0-9a-f\-]+\.png')
if ($m.Count -gt 0) { Copy-Item $m[$m.Count - 1].Value "$d\sheet-$name.png"; "OK $name" } else { "FAIL $name"; ($out | Select-Object -Last 3) -join ' ' }
