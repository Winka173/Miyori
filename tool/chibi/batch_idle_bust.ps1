param([string[]]$names)
# Idle sheets for the head-and-shoulders chibis, three Codex jobs at a time.
$d = if ($env:MIYORI_ART_WORK) { $env:MIYORI_ART_WORK } else { Join-Path $PSScriptRoot '..\..\build\chibi-art' }
New-Item -ItemType Directory -Force $d | Out-Null
# Scripts of an agent-sprite-forge checkout (github.com/0x0funky/agent-sprite-forge).
$asf = Join-Path $env:ASF_ROOT "skills\generate2dsprite\scripts"
$src = Join-Path $PSScriptRoot '..\..\assets\illustrations\keobong'
$cut = " The character is a head-and-shoulders bust cut off flat just below the shoulders; that flat bottom edge counts as the feet and stays on the same line, same width, in all four cells."
$an = "a chibi boy bust with messy brown hair, big brown eyes, light blue V-neck T-shirt.$cut"
$minh = "a chibi girl bust with very long straight brown hair falling past the shoulders, a small pink heart hair clip, big brown eyes, a pink puff-sleeve dress.$cut"
$breath = "breathing in: the head and shoulders lifted about 2 percent, hair tufts bounce up a tiny bit; the bottom edge unchanged."
$blink = "blink: identical to frame A except both eyes are gently closed as happy curved lines."
$tilt = "head tilted about 7 degrees toward one shoulder with the same expression; the bottom edge unchanged."
$hair = " The long hair ends swing slightly the same way."
$jobs = @{
  'an-bust-smile'   = @("$an Gentle closed-mouth smile.", $breath, $blink, $tilt)
  'an-bust-happy'   = @("$an Big happy open-mouth grin with eyes closed as happy curves.", $breath, "a little laugh: head bounced about 2 percent lower, mouth opened wider, eyes still happy curves.", $tilt)
  'an-bust-love'    = @("$an Heart-shaped pink eyes and an open happy smile.", "$breath The heart eyes pulse about 10 percent bigger.", "the heart eyes about 5 percent smaller than frame A; everything else unchanged.", $tilt)
  'minh-bust-smile' = @("$minh Gentle closed-mouth smile.", $breath, $blink, "$tilt$hair")
  'minh-bust-happy' = @("$minh Big happy open-mouth grin with eyes closed as happy curves.", $breath, "a little laugh: head bounced about 2 percent lower, mouth opened wider, eyes still happy curves.", "$tilt$hair")
  'minh-bust-love'  = @("$minh Heart-shaped pink eyes and an open happy smile.", "$breath The heart eyes pulse about 10 percent bigger.", "the heart eyes about 5 percent smaller than frame A; everything else unchanged.", "$tilt$hair")
}
foreach ($n in $names) {
  if (-not (Test-Path "$d\anchor-$n.png")) {
    py -3 -I "$asf\make_anchor_layout.py" --input "$src\chibi-$n.webp" --rows 2 --cols 2 --cell-width 512 --cell-height 512 --subject-height-ratio .8 --feet-ratio .93 --background-mode native_alpha --output "$d\anchor-$n-rgba.png" | Out-Null
    py -3 -c "from PIL import Image;import sys;a=Image.open(sys.argv[1]).convert('RGBA');b=Image.new('RGBA',a.size,'white');b.alpha_composite(a);b.convert('RGB').save(sys.argv[2])" "$d\anchor-$n-rgba.png" "$d\anchor-$n.png"
    py -3 -c "from PIL import Image;import sys;a=Image.open(sys.argv[1]).convert('RGBA');b=Image.new('RGBA',a.size,'white');b.alpha_composite(a);b.convert('RGB').save(sys.argv[2])" "$src\chibi-$n.webp" "$d\master-$n.png"
  }
}
$running = @()
foreach ($n in $names) {
  $j = $jobs[$n]
  $running += Start-Job -ArgumentList $d, $n, $j[0], $j[1], $j[2], $j[3] -ScriptBlock {
    param($d, $n, $r, $b, $c, $dd)
    & "$using:PSScriptRoot\gen_idle.ps1" -name $n -recap $r -b $b -c $c -dd $dd -aspect "Square 1:1 image (1024x1024)." | Select-Object -First 1
  }
  while (($running | Where-Object State -eq 'Running').Count -ge 3) { Start-Sleep 5 }
}
$running | Wait-Job | Receive-Job
