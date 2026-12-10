param([string[]]$names)
# Builds anchors and generates idle sheets, three Codex jobs at a time.
$d = if ($env:MIYORI_ART_WORK) { $env:MIYORI_ART_WORK } else { Join-Path $PSScriptRoot '..\..\build\chibi-art' }
New-Item -ItemType Directory -Force $d | Out-Null
# Scripts of an agent-sprite-forge checkout (github.com/0x0funky/agent-sprite-forge).
$asf = Join-Path $env:ASF_ROOT "skills\generate2dsprite\scripts"
$src = Join-Path $PSScriptRoot '..\..\assets\illustrations\keobong'
$an = "a chibi boy with messy brown hair, big brown eyes, light blue V-neck T-shirt, denim shorts, brown sneakers"
$minh = "a chibi girl with very long straight brown hair, a small pink heart hair clip, big brown eyes, a pink puff-sleeve dress with a row of white dots near the hem, pink shoes"
$breath = "breathing in: the same pose, shoulders and chest lifted very slightly, head about 2 percent higher; feet unchanged."
$blink = "blink: identical to frame A except both eyes are gently closed as happy curved lines."
$tilt = "head tilted about 6 degrees toward one shoulder with a cheerful smile, body sways slightly the same way; feet unchanged."
$hairL = " The ends of the long hair swing a little to the left."
$hairR = " The ends of the long hair swing a little to the right."
$jobs = @{
  'an-wave'     = @("$an, waving with one hand raised beside his head, open happy mouth, two small pink motion lines next to the hand.", "the waving hand swung outward, away from the head, by about 20 degrees at the wrist; motion lines on the outer side; everything else unchanged.", $blink, "the waving hand swung inward toward the head by about 15 degrees, head tilted 4 degrees the same way; everything else unchanged.")
  'an-cheer'    = @("$an, jumping with both arms raised, eyes closed in a big happy grin, two small yellow four-point sparkles.", "top of the jump: the whole body about 3 percent higher, arms stretched a little higher, sparkles slightly bigger.", "landing squash: body about 2 percent lower and slightly wider, knees a little bent, arms a little lower, sparkles slightly smaller.", "arms waving: both arms tilted about 10 degrees to one side, head tilted 5 degrees, sparkles twinkle with a different shape size.")
  'an-camera'   = @("$an, holding a pink instant camera at chest height with both hands, cheerful open smile.", $breath, $blink, "the camera raised about 3 percent higher toward his face, head tilted 5 degrees, a tiny white four-point sparkle on the camera lens.")
  'an-heart'    = @("$an, heart-shaped pink eyes, holding a big glossy red heart against his chest with both hands, happy open smile.", "the red heart pulses about 8 percent bigger, shoulders lifted very slightly; heart eyes unchanged.", "the red heart about 4 percent smaller than frame A, body settled very slightly lower; heart eyes unchanged.", "head tilted about 6 degrees with a happy smile, heart eyes unchanged, the red heart tilted a little the same way.")
  'minh-stand'  = @("$minh, standing facing the viewer with arms relaxed, open happy smile.", "$breath$hairL", $blink, "$tilt$hairR")
  'minh-wave'   = @("$minh, heart-shaped pink eyes, waving with one hand raised beside her head, open happy mouth, two small pink motion lines next to the hand.", "the waving hand swung outward, away from the head, by about 20 degrees at the wrist; motion lines on the outer side;$hairL", "the hair ends swing a little to the right; heart eyes and everything else unchanged.", "the waving hand swung inward toward the head by about 15 degrees, head tilted 4 degrees the same way; everything else unchanged.")
  'minh-cheer'  = @("$minh, jumping with both arms raised, eyes closed in a big happy grin, two small yellow four-point sparkles.", "top of the jump: the whole body about 3 percent higher, arms stretched a little higher, long hair lifting slightly, sparkles slightly bigger.", "landing squash: body about 2 percent lower and slightly wider, knees a little bent, arms a little lower, long hair settling down, sparkles slightly smaller.", "arms waving: both arms tilted about 10 degrees to one side, head tilted 5 degrees, sparkles twinkle with a different size.")
  'minh-camera' = @("$minh, holding a pink instant camera at chest height with both hands, cheerful open smile.", "$breath$hairL", $blink, "the camera raised about 3 percent higher toward her face, head tilted 5 degrees, a tiny white four-point sparkle on the camera lens.$hairR")
  'minh-heart'  = @("$minh, heart-shaped pink eyes, holding a big glossy red heart against her chest with both hands, happy open smile.", "the red heart pulses about 8 percent bigger, shoulders lifted very slightly;$hairL", "the red heart about 4 percent smaller than frame A, body settled very slightly lower;$hairR", "head tilted about 6 degrees with a happy smile, heart eyes unchanged, the red heart tilted a little the same way.")
}
foreach ($n in $names) {
  if (-not (Test-Path "$d\anchor-$n.png")) {
    py -3 -I "$asf\make_anchor_layout.py" --input "$src\chibi-$n.webp" --rows 2 --cols 2 --cell-width 512 --cell-height 768 --subject-height-ratio .8 --feet-ratio .93 --background-mode native_alpha --output "$d\anchor-$n-rgba.png" | Out-Null
    py -3 -c "from PIL import Image;import sys;a=Image.open(sys.argv[1]).convert('RGBA');b=Image.new('RGBA',a.size,'white');b.alpha_composite(a);b.convert('RGB').save(sys.argv[2])" "$d\anchor-$n-rgba.png" "$d\anchor-$n.png"
    py -3 -c "from PIL import Image;import sys;a=Image.open(sys.argv[1]).convert('RGBA');b=Image.new('RGBA',a.size,'white');b.alpha_composite(a);b.convert('RGB').save(sys.argv[2])" "$src\chibi-$n.webp" "$d\master-$n.png"
  }
}
$running = @()
foreach ($n in $names) {
  $j = $jobs[$n]
  $running += Start-Job -ArgumentList $d, $n, $j[0], $j[1], $j[2], $j[3] -ScriptBlock {
    param($d, $n, $r, $b, $c, $dd)
    & "$using:PSScriptRoot\gen_idle.ps1" -name $n -recap $r -b $b -c $c -dd $dd | Select-Object -First 1
  }
  while (($running | Where-Object State -eq 'Running').Count -ge 3) { Start-Sleep 5 }
}
$running | Wait-Job | Receive-Job
