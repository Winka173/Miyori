param([string[]]$only = @())
# 12 fps action loops (3x3 sheets, nine frames) for every base pose and the
# smile, happy and love busts, four Codex jobs at a time. Skips sheets that
# exist. Cut afterwards with action_frames.py, then masks.py and anchors.py.
$d = if ($env:MIYORI_ART_WORK) { $env:MIYORI_ART_WORK } else { Join-Path $PSScriptRoot '..\..\build\chibi-art' }
# Scripts of an agent-sprite-forge checkout (github.com/0x0funky/agent-sprite-forge).
$asf = Join-Path $env:ASF_ROOT "skills\generate2dsprite\scripts"
$src = Join-Path $PSScriptRoot '..\..\assets\illustrations\keobong'
$cut = ' The bust is cut off flat just below the shoulders.'
$who = @{
  'an'        = 'a chibi boy with messy brown hair, big brown eyes, light blue V-neck T-shirt, denim shorts, brown sneakers'
  'minh'      = 'a chibi girl with very long straight brown hair, a small pink heart hair clip, big brown eyes, a pink puff-sleeve dress with a row of white dots near the hem, pink shoes'
  'an-bust'   = "a chibi boy bust with messy brown hair, big brown eyes, light blue V-neck T-shirt.$cut"
  'minh-bust' = "a chibi girl bust with very long straight brown hair falling past the shoulders, a small pink heart hair clip, big brown eyes, a pink puff-sleeve dress.$cut"
}
$hair = ' Long hair ends follow the motion a moment later, swinging softly.'
# Blink, then a gentle head tilt and back: the idle "action" of still poses.
$blinkTilt = @(
  'eyes half closed',
  'eyes fully closed as happy curved lines',
  'eyes half open again',
  'eyes open; head starts to tilt toward one shoulder (about 2 degrees)',
  'head tilted about 4 degrees, a slightly bigger smile',
  'head tilted about 6 degrees, the furthest point of the tilt',
  'head coming back, tilted about 3 degrees',
  'head almost upright again, nearly identical to frame 1'
)
$poses = [ordered]@{
  'stand'  = @('standing relaxed with arms down', 'a calm idle: one soft blink, then a small friendly head tilt and back.', $blinkTilt)
  'camera' = @('holding a camera in both hands', 'a calm idle: one soft blink, then a small head tilt and back; the camera stays in the hands.', $blinkTilt)
  'wave'   = @('waving one raised hand', 'a friendly wave: the raised hand swings out and back like a metronome while the rest of the body stays still.', @(
    'the raised waving hand has moved a little outward (about 8 degrees), head tilts very slightly toward the hand',
    'the waving hand moves further outward (about 16 degrees), fingers spread',
    'the waving hand at the outer end of its swing (about 22 degrees out), a tiny lean of the body the same way',
    'the waving hand swinging back, halfway to the start position',
    'the waving hand back at the start position, slightly past it (about 6 degrees inward)',
    'the waving hand swings inward a little more (about 12 degrees inward), head tilts slightly the other way',
    'the waving hand returning outward, halfway back to the start; eyes gently closed in a happy blink',
    'the waving hand almost back at the start position; eyes open again'))
  'cheer'  = @('cheering with both arms up', 'a happy hop: crouch, jump up, land and settle, then the loop repeats.', @(
    'crouching a little before the jump: knees bent, body about 5 percent lower, arms slightly lower, feet flat on the ground',
    'take-off: legs straightening, arms swinging up, heels lifting, toes still touching the ground',
    'in the air, rising: whole body about 6 percent of its height above the ground line, arms up high',
    'top of the jump: about 9 percent above the ground line, arms fully up, eyes closed as happy curves, mouth wide open',
    'falling: about 5 percent above the ground line, arms coming down a little',
    'landing: feet back on the ground line, knees bent, small squash (body a little wider and shorter)',
    'standing up again from the landing, arms rising back up',
    'nearly identical to frame 1, arms swaying very slightly'))
  'heart'  = @('holding a big pink heart in both hands', 'a heartbeat: the heart pulses twice (beat, beat, rest) and the character blinks once.', @(
    'the heart about 6 percent bigger, shoulders rise a tiny bit',
    'the heart about 10 percent bigger with two small sparkles beside it, the character beams',
    'the heart back to normal size, sparkles gone',
    'the heart about 6 percent bigger again (second beat)',
    'the heart about 10 percent bigger again with two small sparkles',
    'the heart settling back to normal size',
    'eyes gently closed as happy curves (a blink), heart normal size',
    'eyes open again, nearly identical to frame 1'))
  'bust-smile' = @('', 'a calm idle: one soft blink, then a small head tilt and back.', $blinkTilt)
  'bust-happy' = @('with a big happy smile', 'a little laugh: the shoulders bounce twice with the laugh, then settle.', @(
    'mouth opens wider, shoulders rise about 2 percent',
    'eyes squeeze closed as happy curves, laughing, head tips back a little',
    'shoulders drop back down, still laughing with eyes closed',
    'second laugh bounce: shoulders rise about 2 percent, eyes closed as happy curves',
    'shoulders back down, eyes opening',
    'big smile, eyes open, head tilted about 3 degrees',
    'head coming back upright',
    'nearly identical to frame 1'))
  'bust-love'  = @('with pink heart-shaped eyes', 'love-struck: the heart eyes pulse twice, then a dreamy head tilt.', @(
    'the heart eyes about 10 percent bigger',
    'the heart eyes about 20 percent bigger with two tiny sparkles, cheeks a little pinker',
    'the heart eyes back to normal size',
    'the heart eyes about 15 percent bigger again (second pulse)',
    'the heart eyes back to normal size',
    'dreamy head tilt of about 5 degrees toward one shoulder',
    'head coming back, tilted about 2 degrees',
    'nearly identical to frame 1'))
}
$running = @()
foreach ($p in $poses.Keys) {
  foreach ($w in 'an', 'minh') {
    $name = "$w-$p"
    if ($only.Count -and $only -notcontains $name) { continue }
    if (Test-Path "$d\sheet9-$name.png") { continue }
    $bust = $p.StartsWith('bust')
    if (-not (Test-Path "$d\anchor9-$name.png")) {
      $h = if ($bust) { 512 } else { 768 }
      py -3 -I "$asf\make_anchor_layout.py" --input "$src\chibi-$name.webp" --rows 3 --cols 3 --cell-width 512 --cell-height $h --subject-height-ratio .8 --feet-ratio .93 --background-mode native_alpha --output "$d\anchor9-$name-rgba.png" | Out-Null
      py -3 -c "from PIL import Image;import sys;a=Image.open(sys.argv[1]).convert('RGBA');b=Image.new('RGBA',a.size,'white');b.alpha_composite(a);b.convert('RGB').save(sys.argv[2])" "$d\anchor9-$name-rgba.png" "$d\anchor9-$name.png"
    }
    $base = $who[$(if ($bust) { "$w-bust" } else { $w })]
    $pose = $poses[$p]
    $recap = ($base + $(if ($pose[0]) { ", $($pose[0])." } else { '' }))
    $action = $pose[1] + $(if ($w -eq 'minh') { $hair } else { '' })
    $running += Start-Job -ArgumentList $name, $recap, $action, $pose[2], $bust -ScriptBlock {
      param($name, $recap, $action, $frames, $bust)
      & "$using:PSScriptRoot\gen_action.ps1" -name $name -recap $recap -action $action -frames $frames -bust:$bust
    }
    while (($running | Where-Object State -eq 'Running').Count -ge 4) { Start-Sleep 5 }
  }
}
$running | Wait-Job | Receive-Job
