param([string]$kind, [string]$name, [string]$what)
# Kẹo bông art through the local Codex CLI (docs/art-direction-keobong.md §4.4–4.8).
#   kind=icons   : 3x3 sheet of nine feature icons, $what = the nine objects in reading order.
#   kind=gift    : one large virtual-gift object, $what = the object.
#   kind=appicon : the 1024x1024 app icon (An and Minh cheek to cheek).
#   kind=deco    : 3x3 sheet of small decoration stickers for a photo-strip theme.
#   kind=hill    : a wide strip of rolling flower hills (white sky above, cut away).
#   kind=illus   : a small scene of An and Minh, $what = what they do (white background, cut away).
. "$PSScriptRoot\find_codex.ps1"
$codex = Find-Codex
$d = if ($env:MIYORI_ART_WORK) { $env:MIYORI_ART_WORK } else { Join-Path $PSScriptRoot '..\..\build\chibi-art' }
New-Item -ItemType Directory -Force $d | Out-Null
Set-Location $d
$style = "Same premium hand-painted cel-shaded kawaii sticker art as the reference: chunky rounded shapes, thick warm dark-brown outline (#5E3340, never black), flat pastel candy fills with one darker shade tone on the lower-right of every shape and a small white highlight stroke on the upper-left, crisp edges, no blur, no gradients."
$lite = "Single object icon, chunky rounded shape, slightly tilted three-quarter view ('3D lite'), reads clearly at 40 pixels."
$bans = "No text, no letters, no numbers, no logo, no watermark, no border, no frame, no grid lines, no cell separators, no ground shadow. Background: solid flat pure white #FFFFFF everywhere. Nothing touches or crosses a cell edge."
switch ($kind) {
  'icons' {
    $refs = @("$d\master-an-stand.png", "$d\sheet-acc-hats1.png")
    $prompt = @"
Use your image generation tool to create exactly one image (do not write code, do not search). Square 1:1 image (1024x1024).
The attached images show the art style only (do not draw the character). $style
Draw a 3x3 grid of nine separate app feature icons, read left to right, top row first, each one alone and centred in its own equal cell with about 16 percent empty margin, all at the same visual size and weight: $what.
$lite Opaque solid colours only. $bans
After generating, reply with only the saved file path.
"@
  }
  'deco' {
    $refs = @("$d\master-an-stand.png", "$d\sheet-acc-hats1.png")
    $prompt = @"
Use your image generation tool to create exactly one image (do not write code, do not search). Square 1:1 image (1024x1024).
The attached images show the art style only (do not draw the character). $style
Draw a 3x3 grid of nine separate small decoration stickers for a photo-strip frame, read left to right, top row first, each one alone and centred in its own equal cell with about 20 percent empty margin: $what.
Opaque solid colours only. $bans
After generating, reply with only the saved file path.
"@
  }
  'gift' {
    $refs = @("$d\master-an-stand.png", "$d\sheet-acc-hats1.png")
    $prompt = @"
Use your image generation tool to create exactly one image (do not write code, do not search). Square 1:1 image (1024x1024).
The attached images show the art style only (do not draw the character). $style
Draw one single large virtual gift, centred, filling about 70 percent of the image, more detailed than an icon but in the same sticker style: $what.
$lite Opaque solid colours only. $bans
After generating, reply with only the saved file path.
"@
  }
  'hill' {
    $refs = @("$d\master-an-stand.png", "$d\sheet-acc-hats1.png")
    $prompt = @"
Use your image generation tool to create exactly one image (do not write code, do not search). Landscape 3:2 image (1536x1024).
The attached images show the art style only (do not draw the character). $style
Draw only a landscape strip of three layers of rolling mint-green hills filling the bottom 45 percent of the image, running off the left, right and bottom edges: $what.
The top 55 percent is solid flat pure white #FFFFFF with nothing in it (no sky, no clouds, no sun). The hills have the warm brown outline only on their top edges. No text, no letters, no logo, no watermark, no border, no frame.
After generating, reply with only the saved file path.
"@
  }
  'illus' {
    $refs = @("$d\master-an-stand.png", "$d\master-minh-stand.png")
    $prompt = @"
Use your image generation tool to create exactly one image (do not write code, do not search). Landscape 3:2 image (1536x1024).
Image 1 is An (a chibi boy with messy brown hair and big brown eyes, sky-blue tee) and Image 2 is Minh (a chibi girl with very long straight brown hair, a small pink heart hair clip and big brown eyes, powder-pink dress). Copy their faces, hair, outfits, proportions, outline weight, shading and rendering style exactly. $style
A small self-contained sticker vignette, centred, filling about 80 percent of the width, with all props standing on one small soft ground patch: $what.
Opaque solid colours only. Background: solid flat pure white #FFFFFF around the vignette, nothing touches the image edges. No text, no letters, no numbers, no logo, no watermark, no border, no frame.
After generating, reply with only the saved file path.
"@
  }
  'appicon' {
    $refs = @("$d\master-an-bust-happy.png", "$d\master-minh-bust-happy.png")
    $prompt = @"
Use your image generation tool to create exactly one image (do not write code, do not search). Square 1:1 image (1024x1024).
Image 1 and Image 2 are the exact character references: An (a chibi boy with messy brown hair, sky-blue tee) and Minh (a chibi girl with very long straight brown hair and a small pink heart hair clip, powder-pink dress). Copy their faces, hair, outline weight and rendering exactly.
App icon artwork: only the two chibi heads and shoulders of An (left) and Minh (right), cheek to cheek, both with big happy smiles and closed happy eyes, one small glossy white heart floating above between them. They sit inside a full-bleed glossy strawberry-pink (#DE4A74 to #E4507A) background with a soft lighter highlight band across the top. The two heads together fill the central 62 percent of the image (keep everything important inside the central safe circle, because the launcher crops to a circle); nothing important near the edges.
$style Readable at 48 pixels. No text, no letters, no logo, no watermark, no border, no rounded corners (the background fills the whole square edge to edge).
After generating, reply with only the saved file path.
"@
  }
}
$out = & $codex exec --skip-git-repo-check --image @refs -- $prompt 2>&1
$text = ($out | Out-String) -replace "`r?`n", ""
$m = [regex]::Matches($text, '[A-Za-z]:\\[^\s''"]*?\\\.codex\\generated_images\\[0-9a-f\-]+\\exec-[0-9a-f\-]+\.png')
if ($m.Count -gt 0) { Copy-Item $m[$m.Count - 1].Value "$d\sheet-$name.png"; "OK $name" } else { "FAIL $name"; ($out | Select-Object -Last 3) -join ' ' }
