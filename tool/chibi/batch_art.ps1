param([string[]]$only = @())
# Runs the Kẹo bông feature icon, gift, app icon and print sticker jobs, four
# at a time. Skips sheets that already exist. Cut them with art_cut.py.
$d = if ($env:MIYORI_ART_WORK) { $env:MIYORI_ART_WORK } else { Join-Path $PSScriptRoot '..\..\build\chibi-art' }
New-Item -ItemType Directory -Force $d | Out-Null
$jobs = [ordered]@{
  # Feature icons; the order matches ICONS in art_cut.py.
  'icons-1'  = @('icons', 'a pink instant camera with a white round lens and a tiny yellow sparkle; a pink photo album with a small polaroid photo and a heart on the cover; a cream notebook with brown lines and a yellow pencil leaning on it; a lavender four-point star with tiny sparkles around it; a small sapling in a round terracotta pot with two green leaves and one pink bud; a round mint time-capsule jar with a wooden lid and a pink heart label; a white envelope with a red heart wax seal; a pink pennant flag on a wooden pole with a yellow star; a white desk calendar with a pink header, two rings and a small red heart')
  'icons-2'  = @('icons', 'a smiling pink flower with five round petals and a yellow centre; a mint speech bubble with a small pink heart inside; a glossy strawberry-red heart; a pink map pin with a white heart in the middle; a round pink hand mirror with a white sparkle on the glass; a winding ribbon path with three small pink heart milestones; a cream cog wheel with a pink heart in the centre; two cups of coffee with heart latte art; a pink shopping bag with a white heart')
  'icons-3'  = @('icons', 'a mint checklist clipboard with two green ticks; a peach wallet with a cream clasp; a yellow crayon drawing a pink heart squiggle; a butter-yellow ticket with a dashed tear line and a red heart; a pink gift box with a yellow bow; an open cupped hand holding a glossy pink heart; a golden fortune cookie with a white paper slip; a sky-blue passport with a white globe; a ribbon-tied stack of three polaroid photos with a little star')
  'icons-4'  = @('icons', 'a brown vinyl record with a lavender label and a tiny music note; a small sleepy grey cloud with closed eyes; two pink paper-cup telephones joined by a loose string; an open kraft-paper folder with a pink heart; a pink ribbon bookmark with a heart cut-out; a golden bell with a pink bow; a pink mailbox with a letter peeking out; a small hourglass with pink sand; a round brass compass with a heart-shaped needle')
  # Print stickers for the photobooth layer editor.
  'deco-1'   = @('deco', 'a glossy pink heart; a white daisy with a yellow centre; a yellow four-point sparkle star; a puffy white cloud with pink shading; a small rainbow arc; a lavender crescent moon with a tiny star; a red ribbon bow; a pink cherry blossom; a white snowflake with light-blue shading')
  'deco-2'   = @('deco', 'a strawberry with a green leaf top; a yellow smiling sun; a pink love-letter envelope; a cup of bubble tea with a pink straw; a small pink cupcake with a cherry; a mint four-leaf clover; a pastel pink and blue balloon pair; a cute yellow chick; a red rose')
  'deco-3'   = @('deco', 'a yellow five-point star; a green leaf; a pink butterfly; a pink scallop seashell; an orange starfish; a red mushroom with white dots; a pair of red cherries; a pink and white swirl lollipop; a red ladybug')
  # Painted sky pieces for SkyDecor and the flower hill for FlowerHill.
  'clouds'   = @('deco', 'nine different puffy white clouds with soft pink shading on their undersides: a big round three-bump cloud; a long flat wide cloud; a small round cloud; a tall stacked cloud; a two-bump cloud; a wide cloud with a flat bottom; a tiny cloud; a heart-ish rounded cloud; a medium four-bump cloud')
  'hill'     = @('hill', 'small white daisies, pink five-petal flowers, a few lavender flowers and grass tufts dotted along the hills, a gentle white highlight line on the back hill')
  # Empty, state and onboarding vignettes.
  'illus-journal'   = @('illus', 'Minh sitting cross-legged writing in a big open notebook with a pencil, An peeking over her shoulder and smiling, a few small hearts floating above')
  'illus-nopartner' = @('illus', 'An standing alone on a small grassy hill holding one pink paper-cup telephone whose string runs off to the right edge of the vignette, hopeful smile, a small heart above')
  'illus-offline'   = @('illus', 'An and Minh sitting together inside a cosy blanket fort made of a pink blanket, a warm glowing lantern beside them, a small sleepy grey cloud drifting outside. Quiet and safe, no symbols')
  'illus-error'     = @('illus', 'Minh sitting with small teardrops and a sad wobbly mouth, An standing beside her gently patting her head with a comforting smile, a small band-aid heart floating above')
  'illus-meet'      = @('illus', 'An and Minh meeting for the first time under one pink umbrella that An holds, light rain drops falling around the umbrella with tiny pink hearts among the drops, both blushing')
  'illus-together'  = @('illus', 'An and Minh sitting side by side on a big fluffy white cloud, sharing a big open scrapbook full of blank polaroid photos, happy smiles')
  'illus-private'   = @('illus', 'An and Minh sitting cosily together inside a small round glass snow-globe dome with a little pink house behind them and a small heart-shaped padlock on the dome base')
  # Virtual gifts (kept file names).
  'gift-bouquet'  = @('gift', 'a bouquet of pink roses, white daisies and baby''s breath wrapped in cream paper with a strawberry-pink ribbon bow')
  'gift-heart'    = @('gift', 'a big glossy strawberry-red heart balloon-like plush heart with a white highlight and a tiny pink ribbon')
  'gift-teddy'    = @('gift', 'a soft caramel-brown teddy bear sitting and hugging a small pink heart, with a pink bow on its neck')
  'gift-postcard' = @('gift', 'a cream postcard with a scalloped edge, a pink heart stamp in the corner and a little painted landscape of a pink sunset over mint hills (no writing)')
  'app-icon'      = @('appicon', '')
}
$running = @()
foreach ($n in $jobs.Keys) {
  if ($only.Count -and $only -notcontains $n) { continue }
  if (Test-Path "$d\sheet-$n.png") { continue }
  $j = $jobs[$n]
  $running += Start-Job -ArgumentList $n, $j -ScriptBlock {
    param($n, $j)
    & "$using:PSScriptRoot\gen_art.ps1" -kind $j[0] -name $n -what $j[1]
  }
  while (($running | Where-Object State -eq 'Running').Count -ge 4) { Start-Sleep 5 }
}
$running | Wait-Job | Receive-Job
